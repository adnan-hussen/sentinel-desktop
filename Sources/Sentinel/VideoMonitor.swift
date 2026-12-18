import AppKit
import ScreenCaptureKit
import Vision
import CoreImage
import AVFoundation
import OSLog
import SentinelCore

private struct FaceClip: Sendable { let directory: URL; let duration: Double }

/// Keeps only temporary face crops and app audio, with both streams on the same capture clock.
private final class FaceClipWriter: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "ae.sentinel.video.frames", qos: .utility)
    let directory: URL
    private let frames: FileHandle
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var timestamps: [Double] = []
    private var face: CGRect?
    private var frameNumber = 0
    private var sounds: [(Double, Data)] = []
    private var audioRate = 48000.0
    private var finished = false

    init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let file = directory.appendingPathComponent("faces.rgba")
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw SentinelError.message("Video checking could not start.")
        }
        frames = try FileHandle(forWritingTo: file)
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard !finished, sampleBuffer.isValid else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard time.isFinite else { return }
        if type == .audio {
            guard sounds.count < 2000,
                  let description = CMSampleBufferGetFormatDescription(sampleBuffer),
                  let format = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
                  format.mFormatID == kAudioFormatLinearPCM, format.mChannelsPerFrame == 1,
                  format.mBitsPerChannel == 32, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
                  let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
            let count = min(CMBlockBufferGetDataLength(block), CMSampleBufferGetNumSamples(sampleBuffer) * 4)
            var bytes = Data(count: count)
            let status = bytes.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count, destination: $0.baseAddress!) }
            if status == kCMBlockBufferNoErr { sounds.append((time, bytes)); audioRate = format.mSampleRate }
            return
        }
        guard type == .screen, timestamps.count < 400,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameNumber += 1
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        if frameNumber % 5 == 1 {
            let request = VNDetectFaceRectanglesRequest()
            do {
                try VNImageRequestHandler(cvPixelBuffer: buffer, orientation: .up).perform([request])
                let results = request.results ?? []
                if let box = results.map(\.boundingBox).filter({
                    $0.width * Double(width) >= 64 && $0.height * Double(height) >= 64
                }).max(by: { $0.width * $0.height < $1.width * $1.height }) { face = box }
                else { face = nil }
            } catch { face = nil }
        }
        guard let face else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        let side = max(face.width * Double(width), face.height * Double(height)) * 1.5
        let area = CGRect(x: face.midX * Double(width) - side / 2,
                          y: face.midY * Double(height) - side / 2 - face.height * Double(height) * 0.08,
                          width: side, height: side).intersection(image.extent)
        guard !area.isEmpty, let cropped = context.createCGImage(image, from: area) else { return }
        var bytes = Data(count: 224 * 224 * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let canvas = CGContext(data: raw.baseAddress, width: 224, height: 224, bitsPerComponent: 8, bytesPerRow: 224 * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            canvas.interpolationQuality = .high
            canvas.draw(cropped, in: CGRect(x: 0, y: 0, width: 224, height: 224))
            return true
        }
        if drawn, (try? frames.write(contentsOf: bytes)) != nil { timestamps.append(time) }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { }
    func finish() throws -> FaceClip? {
        try queue.sync {
            finished = true; try frames.close()
            guard timestamps.count >= 8, let start = timestamps.first, let end = timestamps.last, end > start else { return nil }
            let duration = end - start
            let count = min(Int((duration + 0.1) * audioRate), 800_000)
            var audio = [Float](repeating: 0, count: max(0, count))
            var audioSamples = 0
            for (time, data) in sounds {
                let position = Int(((time - start) * audioRate).rounded())
                let samples = data.count / 4
                let low = max(0, -position), high = min(samples, audio.count - position)
                if high > low {
                    data.withUnsafeBytes { raw in
                        for index in low..<high {
                            audio[position + index] = raw.loadUnaligned(fromByteOffset: index * 4, as: Float.self)
                        }
                    }
                    audioSamples += high - low
                }
            }
            let sound = audio.withUnsafeBytes { Data($0) }
            try sound.write(to: directory.appendingPathComponent("audio.f32"), options: .atomic)
            let metadata: [String: Any] = ["timestamps": timestamps.map { $0 - start }, "duration": duration,
                "audioRate": audioRate, "audioCoverage": min(1, Double(audioSamples) / Double(max(1, count)))]
            try JSONSerialization.data(withJSONObject: metadata).write(to: directory.appendingPathComponent("clip.json"), options: .atomic)
            return FaceClip(directory: directory, duration: duration)
        }
    }
}

@MainActor final class VideoMonitor {
    static var available: Bool { Bundle.main.object(forInfoDictionaryKey: "SentinelVideoEnabled") as? Bool == true }
    private var stream: SCStream?
    private var worker: Process?
    private let logger = Logger(subsystem: "ae.sentinel.desktop.qwen", category: "VideoAnalysis")
    private var lastWarning: [String: Date] = [:]

    func stop() {
        if let stream { Task { try? await stream.stopCapture() } }; stream = nil
        if let worker, worker.isRunning { worker.terminate() }; worker = nil
    }
    func check(settings: AppSettings, screenAllowed: Bool) async -> Incident? {
        guard Self.available, settings.checkVideos != false, screenAllowed,
              let app = NSWorkspace.shared.frontmostApplication,
              SourceApp.all.contains(where: { settings.enabledApps.contains($0.id) && $0.matches(bundleID: app.bundleIdentifier ?? "") }) else { return nil }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sentinel-video-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let windows = content.windows.filter { $0.owningApplication?.processID == app.processIdentifier && $0.frame.width > 200 && $0.frame.height > 160 }
            let ordered = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let frontID = ordered.first(where: { ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == app.processIdentifier && Set(windows.map(\.windowID)).contains(($0[kCGWindowNumber as String] as? UInt32) ?? 0) })?[kCGWindowNumber as String] as? UInt32
            guard let window = windows.first(where: { $0.windowID == frontID }) ?? windows.first else { return nil }
            let writer = try FaceClipWriter(directory: directory)
            let config = SCStreamConfiguration()
            let scale = min(1, 1280 / window.frame.width)
            config.width = max(1, Int(window.frame.width * scale)); config.height = max(1, Int(window.frame.height * scale))
            config.minimumFrameInterval = CMTime(value: 1, timescale: 25); config.queueDepth = 3
            config.pixelFormat = kCVPixelFormatType_32BGRA; config.showsCursor = false
            config.capturesAudio = true; config.sampleRate = 48000; config.channelCount = 1; config.excludesCurrentProcessAudio = true
            let capture = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: writer)
            try capture.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
            try capture.addStreamOutput(writer, type: .audio, sampleHandlerQueue: writer.queue)
            stream = capture
            do { try await capture.startCapture() }
            catch {
                // App-audio access must never prevent the independent visual check.
                try? await capture.stopCapture()
                try? capture.removeStreamOutput(writer, type: .audio)
                config.capturesAudio = false
                try await capture.updateConfiguration(config)
                try await capture.startCapture()
            }
            do { try await Task.sleep(for: .seconds(6)) }
            catch { try? await capture.stopCapture(); stream = nil; _ = try? writer.finish(); return nil }
            try? await capture.stopCapture(); stream = nil
            guard !Task.isCancelled else { return nil }
            guard let clip = try writer.finish() else {
                logger.notice("Video capture finished without enough face frames.")
                return nil
            }
            logger.notice("Video face capture ready; duration=\(clip.duration)")
            guard let finding = try await analyze(clip), !Task.isCancelled else { return nil }
            logger.notice("Video models completed; frameCount=\(finding.analyzedFrames), warning=\(finding.shouldWarn)")
            guard finding.shouldWarn else { return nil }
            let source = SourceApp.all.first { $0.matches(bundleID: app.bundleIdentifier ?? "") }?.name ?? "Video"
            let key = "\(app.processIdentifier)-\(window.windowID)"
            guard Date().timeIntervalSince(lastWarning[key] ?? .distantPast) > 90 else { return nil }
            lastWarning[key] = Date()
            let item = CapturedItem(source: source, method: "Video check", text: "A video was checked while playing in \(source).")
            let speechMismatch = (finding.lipSyncConfidence ?? 0) > 1.5 && abs(finding.lipSyncOffset ?? 0) > 0.12
            let assessment = Assessment(risk: .danger, title: "This video may have been altered",
                explanation: speechMismatch
                    ? "The face shows signs of possible editing, and the speech may not match the person's mouth movements. Check with the person before acting."
                    : "The face in this video shows signs of possible editing. Check with the person before acting on what they ask.",
                nextSteps: ["Pause before sending money or sharing private information.", "Call the person using a phone number you already trust.", "Ask your helper if you are unsure."], evidence: [])
            var incident = Incident(item: item, assessment: assessment, error: nil, duration: clip.duration)
            incident.videoFinding = finding
            return incident
        } catch {
            stop()
            // No weak-signal notices, missing-signal verdicts, or raw audio/video in logs.
            logger.error("A video check could not complete.")
            return nil
        }
    }
    private func analyze(_ clip: FaceClip) async throws -> VideoFinding? {
        let base = Bundle.main.resourceURL!.appendingPathComponent("Video")
        let process = Process(); worker = process
        process.executableURL = base.appendingPathComponent("python/bin/python3")
        process.arguments = ["-I", "-B", base.appendingPathComponent("video_worker.py").path, "--clip", clip.directory.path,
                             "--assets", base.path]
        process.environment = ["PATH": "/usr/bin:/bin", "PYTORCH_ENABLE_MPS_FALLBACK": "1", "OMP_NUM_THREADS": "2", "OPENBLAS_NUM_THREADS": "2"]
        process.standardInput = FileHandle.nullDevice; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run()
        let start = Date()
        while process.isRunning {
            if Task.isCancelled || Date().timeIntervalSince(start) > 90 {
                process.terminate(); worker = nil
                // Give the owned helper a short opportunity to release its temporary files.
                for _ in 0..<10 where process.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
                return nil
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        worker = nil
        guard process.terminationStatus == 0 else {
            logger.error("Video inference helper failed; exit=\(process.terminationStatus)")
            return nil
        }
        let file = clip.directory.appendingPathComponent("result.json")
        guard let data = try? Data(contentsOf: file), data.count < 16_384 else { return nil }
        return try JSONDecoder().decode(VideoFinding.self, from: data)
    }
}
