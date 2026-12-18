#!/usr/bin/env python3
"""Local, bounded video inference. No network calls or identity/heart-rate reporting."""
import argparse
import hashlib
import json
from pathlib import Path
import sys


def verify(assets):
    manifest = json.loads((assets / 'video-model-manifest.json').read_text())
    for entry in manifest['files']:
        path = assets / entry['path']
        h = hashlib.sha256()
        with path.open('rb') as handle:
            for chunk in iter(lambda: handle.read(4 * 1024 * 1024), b''):
                h.update(chunk)
        if h.hexdigest() != entry['sha256']:
            raise ValueError('Video model integrity failure')


class Models:
    def __init__(self, assets):
        import numpy as np
        import torch
        import onnxruntime as ort
        verify(assets)
        sys.path.insert(0, str(assets / 'vendor'))
        from SyncNetModel import S
        from TS_CAN import TSCAN
        torch.set_num_threads(2)
        options = ort.SessionOptions()
        options.intra_op_num_threads = 2; options.inter_op_num_threads = 1
        self.forgery = ort.InferenceSession(str(assets / 'models/forgery.onnx'), options, providers=['CPUExecutionProvider'])
        self.processor = json.loads((assets / 'models/preprocessor_config.json').read_text())
        config = json.loads((assets / 'models/config.json').read_text())
        self.fake_index = next(int(key) for key, value in config['id2label'].items() if value.lower() == 'deepfake')
        self.sync = S()
        state = torch.load(assets / 'models/syncnet-pinned.model', map_location='cpu', weights_only=True)
        self.sync.load_state_dict(state, strict=True); self.sync.eval()
        self.sync_device = 'mps' if torch.backends.mps.is_available() else 'cpu'
        self.sync.to(self.sync_device)
        state = torch.load(assets / 'models/PURE_TSCAN.pth', map_location='cpu', weights_only=True)
        state = {key.removeprefix('module.'): value for key, value in state.items()}
        self.pulse_size = 72 if state['final_dense_1.weight'].shape[1] == 16384 else 36
        self.pulse = TSCAN(frame_depth=10, img_size=self.pulse_size)
        self.pulse.load_state_dict(state, strict=True); self.pulse.eval()

    def forge(self, frames):
        import numpy as np
        scores = []
        for index in np.linspace(0, len(frames) - 1, min(12, len(frames)), dtype=int):
            image = frames[index].astype(np.float32) * self.processor['rescale_factor']
            image = (image - np.array(self.processor['image_mean'], dtype=np.float32)) / np.array(self.processor['image_std'], dtype=np.float32)
            image = image.transpose(2, 0, 1)[None].copy()
            logits = self.forgery.run(None, {self.forgery.get_inputs()[0].name: image})[0][0]
            probabilities = np.exp(logits - np.max(logits)); probabilities /= probabilities.sum()
            scores.append(float(probabilities[self.fake_index]))
        return float(np.mean(scores)), float(np.mean(np.array(scores) >= 0.9)), len(scores)

    def lips(self, frames, audio, audio_rate, coverage):
        import numpy as np
        import torch
        from scipy.signal import resample_poly
        from python_speech_features import mfcc
        from math import gcd
        if coverage < 0.8 or len(frames) < 50 or np.sqrt(np.mean(audio ** 2)) < 0.001:
            return None, None
        common = gcd(int(audio_rate), 16000)
        audio = resample_poly(audio, 16000 // common, int(audio_rate) // common)
        audio = np.clip(audio * 32767, -32768, 32767).astype(np.int16)
        features = mfcc(audio, 16000).T.astype(np.float32)
        # The original SyncNet weights expect BGR face crops, raw 0..255, 25 fps.
        count = min(len(frames), len(audio) // 640, 125) - 5
        if count < 40:
            return None, None
        visual, speech = [], []
        with torch.inference_mode():
            for first in range(0, count, 8):
                positions = range(first, min(first + 8, count))
                images = np.stack([frames[i:i+5, :, :, ::-1].transpose(3, 0, 1, 2) for i in positions]).astype(np.float32).copy()
                sounds = np.stack([features[:, i*4:i*4+20][None] for i in positions]).copy()
                visual.append(self.sync.forward_lip(torch.from_numpy(images).to(self.sync_device)).cpu().numpy())
                speech.append(self.sync.forward_aud(torch.from_numpy(sounds).to(self.sync_device)).cpu().numpy())
        visual, speech = np.concatenate(visual), np.concatenate(speech)
        distances = []
        for shift in range(-10, 11):
            start, end = max(0, -shift), min(count, count - shift)
            distances.append(float(np.linalg.norm(visual[start:end] - speech[start+shift:end+shift], axis=1).mean()))
        best = int(np.argmin(distances))
        confidence = float(np.median(distances) - distances[best])
        return (best - 10) / 25.0, confidence

    def pulse_signal(self, frames):
        import numpy as np
        import torch
        from PIL import Image
        from scipy.signal import detrend, butter, sosfiltfilt
        if len(frames) < 180:
            return None
        small = np.stack([np.asarray(Image.fromarray(frame).resize((self.pulse_size, self.pulse_size), Image.Resampling.BILINEAR)) for frame in frames]).astype(np.float32)
        # Training configuration: DiffNormalized + Standardized, 30 fps, temporal depth 10.
        differences = (small[1:] - small[:-1]) / (small[1:] + small[:-1] + 1e-7)
        differences /= max(float(differences.std()), 1e-7)
        differences = np.concatenate([differences, np.zeros_like(differences[:1])])
        raw = (small - small.mean()) / max(float(small.std()), 1e-7)
        data = np.concatenate([differences, raw], axis=3).transpose(0, 3, 1, 2).copy()
        count = len(data) // 10 * 10
        outputs = []
        with torch.inference_mode():
            for first in range(0, count, 60):
                outputs.append(self.pulse(torch.from_numpy(data[first:min(count, first+60)])).numpy().reshape(-1))
        waveform = detrend(np.cumsum(np.concatenate(outputs)))
        waveform = sosfiltfilt(butter(3, [0.7, 3.0], btype='bandpass', fs=30, output='sos'), waveform)
        energy = np.abs(np.fft.rfft(waveform)) ** 2
        frequencies = np.fft.rfftfreq(len(waveform), 1/30)
        band = (frequencies >= 0.7) & (frequencies <= 3.0)
        # Only an internal signal-presence measure. Never absence=deepfake or presence=authentic.
        power = energy[band]
        return bool(np.isfinite(power).all() and len(power) and power.max() / max(float(power.mean()), 1e-12) > 5)


def regular_frames(frames, timestamps, rate):
    import numpy as np
    grid = np.arange(0, timestamps[-1], 1/rate)
    after = np.searchsorted(timestamps, grid).clip(0, len(timestamps) - 1)
    before = np.maximum(0, after - 1)
    chosen = np.where(np.abs(timestamps[after] - grid) < np.abs(timestamps[before] - grid), after, before)
    coverage = np.mean(np.abs(timestamps[chosen] - grid) < 0.12)
    return frames[chosen], float(coverage)


def main():
    import numpy as np
    parser = argparse.ArgumentParser()
    parser.add_argument('--assets', type=Path, required=True)
    parser.add_argument('--clip', type=Path)
    parser.add_argument('--check-models', action='store_true')
    args = parser.parse_args()
    models = Models(args.assets)
    if args.check_models:
        # One minimal compatibility check, not a detector accuracy evaluation.
        import torch
        with torch.inference_mode():
            models.forge(np.zeros((1, 224, 224, 3), dtype=np.uint8))
            models.sync.forward_lip(torch.zeros((1, 3, 5, 224, 224), device=models.sync_device))
            models.sync.forward_aud(torch.zeros((1, 1, 13, 20), device=models.sync_device))
            models.pulse(torch.zeros((10, 6, models.pulse_size, models.pulse_size)))
        print('Loaded all trained weights and completed one forward pass per model.')
        return
    meta = json.loads((args.clip / 'clip.json').read_text())
    times = np.array(meta['timestamps'], dtype=np.float64)
    frames = np.memmap(args.clip / 'faces.rgba', dtype=np.uint8, mode='r', shape=(len(times), 224, 224, 4))[..., :3]
    sampled, coverage = regular_frames(frames, times, 25)
    output = None
    # Visual inference uses actual captured frames. ScreenCaptureKit may deliver
    # sparse/variable-rate frames; temporal coverage is only relevant to lip/pulse.
    if len(frames) >= 8:
        probability, fraction, count = models.forge(frames)
        audio = np.fromfile(args.clip / 'audio.f32', dtype=np.float32)
        try:
            offset, confidence = models.lips(sampled, audio, meta['audioRate'], meta['audioCoverage'])
        except Exception:
            offset, confidence = None, None
        pulse_frames, pulse_coverage = regular_frames(frames, times, 30)
        try:
            pulse = models.pulse_signal(pulse_frames) if pulse_coverage >= 0.8 else None
        except Exception:
            pulse = None
        output = dict(forgeryProbability=probability, suspiciousFrameFraction=fraction, analyzedFrames=count,
                      clipDuration=float(meta['duration']), lipSyncOffset=offset, lipSyncConfidence=confidence,
                      pulseSignalDetected=pulse, model='Deep-Fake-Detector-v2/SyncNet-v2/TS-CAN-PURE')
    (args.clip / 'result.json').write_text(json.dumps(output, allow_nan=False))


if __name__ == '__main__':
    main()
