Video capture fix (0.2.1): Visual inference now uses actual face frames independently
of the regular-rate coverage/motion gates used for temporal analysis. The capture
minimum is eight face frames, not 100 frames/four seconds. The largest eligible
face is selected even with other faces present; floating app video windows are
eligible. Capture batches are six seconds with a one-second retry interval.
Audio startup failure retries screen-only capture. Model warning thresholds are
unchanged. Metadata-only logs distinguish missing face frames and helper failure.
Release compilation and bundle signing only; no live Telegram or accuracy test
was performed for this change. This does not establish that a particular missed
video will now be detected.

# Build and verification — 10 November 2026

## Experimental video edition: version 0.2.0 build 11

Separate artifact: `dist/Video/Sentinel.app`. The app remains named Sentinel and keeps the Qwen edition identity/data. Old bundles are preserved. The background video task is enabled with the video edition and runs while monitoring is active; users can disable it in Settings. It targets the selected foreground app's front window, captures synchronized ScreenCaptureKit screen/app-audio sample buffers, and uses native Vision for single-face crops. It never captures microphone audio. Temporary private face/audio files are removed on normal completion and cancellation, but crash/force-quit cleanup is not guaranteed.

The specialized runtime has real, pinned, checksum-verified model weights: ONNX-community's quantized conversion of prithivMLmods/Deep-Fake-Detector-v2-Model (ViT), original SyncNet v2 weights, and rPPG-Toolbox's PURE_TSCAN.pth. Source revisions, hashes, and sizes are in Resources/video-model-manifest.json. SyncNet and TS-CAN use their original PyTorch model definitions, loaded with weights_only=True and strict state matching. TS-CAN's input size is selected from its checkpoint shape; this PURE checkpoint uses the published temporal-depth ten configuration and resampling to thirty frames per second. SyncNet uses raw BGR face crops and original MFCC preprocessing at twenty-five video frames per second. Audio/video are aligned on capture presentation timestamps before analysis.

The visual classifier is sampled across the track. Warning eligibility conservatively aggregates its learned outputs; it requires sustained high visual-forgery predictions. These provisional thresholds are not calibrated on screen recordings. SyncNet disagreement can add a plain-language warning reason when visual evidence already qualifies. Pulse output is an internal signal-presence check, not a medical measurement or authenticity proof. A missing pulse or audio delay alone cannot trigger a deepfake warning. Failed/weak inputs are silent, per the user's request. The implementation does not claim a trained multimodal fusion classifier.

Validation was deliberately limited: native compilation/packaging, checksum verification, and one forward-pass compatibility check per trained model, repeated after packaging to confirm runtime relocation. No private message/video capture, desktop automation, held-out deepfake accuracy suite, reviewer email, or end-to-end live AV acceptance test was performed. Logs are .runtime/video/model-load-check.log, bundled-model-check.log, and package-build.log. Old results for phishing models do not validate video detection.

This prototype bundles the original source/license notices, including SyncNet's research-use statement. Detection performance on genuine compressed videos, dubbed media, different skin tones, edits, and newly generated deepfakes remains unvalidated. Playback length, capture visibility, multiple faces, frame gaps, and audio permissions affect coverage. The app does not display weak-signal notices or numeric biological measurements.

## Qwen dashboard simplification: version 0.1.8 build 10

The Qwen edition is now packaged at `dist/Qwen/Sentinel.app`, with app display name and window title **Sentinel**. Its identifier remains `ae.sentinel.desktop.qwen` so its existing Qwen settings, history, Keychain items, and permission identity are retained. All earlier app bundles are preserved.

Removed the dashboard app-reading explanation/list, open-message chooser and sheet, manual-check navigation/page, sample-check UI, and the corresponding unused AppState actions. Kept automatic monitoring, app selection in Settings, Activity, warnings, and reviewer actions. Updated empty-state and email-setup instructions to avoid references to removed features. The developer command-line inference path remains available for development; it is not exposed in the app UI.

Validation is compilation and packaging only. No model evaluation, desktop automation, or broad test suite was run for this UI change.

## Separate Qwen3.5 0.8B trial build

The new bundle is `dist/Sentinel Qwen.app`, identifier `ae.sentinel.desktop.qwen`, version 0.1.7 build 9. Existing Gemma bundles were not rebuilt, replaced, or removed. Qwen uses separate settings/history and Keychain entries. It bundles Unsloth's Qwen3.5-0.8B Q8_0 GGUF (811,843,840 bytes; SHA-256 `0ad885ffd4bb022fc4f0d33a3308fa108ef8613159d3b3a67e23abca056b7a6c`) pinned to repository revision `6ab461498e2023f6e3c1baea90a8f0fe38ab64d0`, and the checksum-verified official llama.cpp b12246 Apple Silicon runtime.

Inference is served by a bundled helper on authenticated localhost only, with web UI disabled. Requests disable proxies and redirects. The app uses non-thinking mode, constrained JSON output, a shorter task-specific prompt, and brief answers. It retains the existing evidence-grounding requirement and plain-language/quantity presentation guard. The shared LiteRT library is still present because this first trial uses the common app executable, but Qwen does not load the Gemma weights.

Validation was intentionally limited to compilation/packaging and one synthetic login-code scam fixture. The fixture was repeated only after the initial response copied an unsafe scammer instruction into next steps. The initial inference took 3.10 seconds and correctly labeled danger, but its advice was unsuitable; that result is not treated as a successful acceptance test. The Qwen-specific prompt was shortened and made explicit about independent trusted contact. The initial trial artifact is preserved in `.runtime/qwen-smoke/Initial-Sentinel-Qwen.app`.

Final synthetic output and timing are retained in `.runtime/qwen-smoke/result-final.json` and `run-final.log`. No broad suite, private-message capture, UI automation, reviewer email, or real-world accuracy evaluation was performed. These results do not establish phishing reliability or end-to-end notification latency. The user must grant the separate app its own capture permissions before testing it.

The corrected same-fixture response classified `danger`, advised calling the bank using the number on the user's card and not sharing login codes, and completed generation in 1.83 seconds. This excludes helper startup, model loading, screen extraction, queue wait, and banner rendering; it is not a controlled comparison with the Gemma build.

## Version 0.1.7 — user-requested untested update

This update removes the dashboard's model-readiness card, model name, on-device tag, and decorative model icon. Loading and error messages use plain Sentinel wording. Dashboard capture diagnostics are replaced by everyday instructions; settings name OS permissions only where needed to find them. Email connection fields sit inside a separate setup disclosure. Message-check screens and warnings use the same plain language and refer to the assigned person as a helper.

The Gemma prompt now requests behavioral explanations and next steps without quantities. A shared display guard rejects generated prose containing numeric characters, currency/percentage markers, or common English quantity and deadline terms, replacing the affected title/description or steps with neutral guidance. It is applied to warnings, Activity, message details, and reviewer summaries, including saved assessments. It never changes the model's risk or grounding evidence. Raw read text is available only behind its explicit disclosure, with no model quotes shown by default. This reduces exposure to numeric transcription errors; it does not establish that all other generated claims are correct.

Per the user's explicit instruction, no tests, live UI checks, model evaluations, or app launch were performed for this update. Compilation/packaging only. The separate bundle at `dist/Update/Sentinel.app` lets the user quit the running app before opening the new version. Earlier test results below concern older versions and do not validate this update.

## Current capture update: version 0.1.6

Version 0.1.6 retains the Gemma weights, inference prompt, malicious-only warning policy, and signing identity from 0.1.5. It changes capture scheduling rather than the AI classifier.

- Removed the 24-hour history fingerprint suppression for window reads. Window state now compares the current view to its immediately preceding view, so A→B→A is accepted again. Returning to a selected app/window or receiving an exposed Accessibility focus/selection event requests a fresh read even when the text is identical. Notification deduplication remains separate.
- Added debounced app-activation and supported Accessibility focus/selection listeners. Registration is bounded and removed on pause/quit. Apps that expose neither events nor readable content transitions cannot provide a guaranteed reopen signal.
- The focused selected-app window is read first. Polling sleeps one second between scans; OCR intervals are three seconds for the focused window and twelve seconds otherwise, with earlier reads for detected returns and app-text changes. OCR and Accessibility snapshots are not alternated between scheduled OCR reads, avoiding needless repeated analysis caused by different text formatting.
- Pending snapshots of the same window are replaced by the latest view. Foreground and manual checks precede queued background work. An in-progress inference is allowed to finish; switching quickly through messages can replace a pending intermediate view.
- App discovery queries the selected bundle identifiers directly. Metadata-only logs record capture eligibility, input character count, queue wait, inference duration, and warning presentation. They exclude raw message text.
- Eleven standalone check groups pass, including A→B→A, identical unchanged views, forced reopen, closed-window cleanup, reset, queue replacement/prioritization/bounds, and decoding history written before the new optional scheduling fields.
- The signed packaged app was launched with monitoring enabled. A live Outlook test email was captured and assessed with real Gemma. Logs at 17:59 show two window captures, the first inference taking 7.93 seconds with 0.23 seconds queue wait, and the second taking 7.35 seconds after 8.06 seconds queue wait. Both warnings were reported visible on the active Space without activating Sentinel. These timings show why model execution and queued work both affect latency; a faster polling interval does not make inference instantaneous.
- Screen diagnostics separately extracted 1,716 characters from an Outlook window. That CLI process reported screen access available and app-text access denied; terminal diagnostics do not establish identical Accessibility authorization for the GUI app.
- End-to-end repeated close/reopen testing was not completed: the native desktop-control connection failed while attempting to bring Outlook to the foreground. The live captures were logged as background windows (`foreground=false`), so they do not verify the foreground-return event path. The deterministic scheduling checks establish the implemented transition behavior; the user should still test it in their actively used Outlook window.
- No reviewer email was sent; automatic escalation remained disabled. Physical multi-display and full-screen acceptance tests remain outstanding.

Metadata timing evidence is retained in `.runtime/reopen-v016.log`. To test: open the known scam sample in Outlook, wait for the warning, dismiss it, select another message, then reopen the sample. Expect a fresh Activity entry and a new warning if the model again finds malicious content. Repeat with a harmless message; it should produce no warning. Reopening detection remains best effort on OS-exposed surfaces, and AI assessments can vary.

## Current verification: version 0.1.5

This section supersedes the earlier acceptance-test limitations and warning results below.

- Release build and stable Apple-identity signing completed successfully. Eight standalone check groups passed, including malicious-only warning eligibility, missing/fabricated/whitespace evidence, failed inference, schema-field placeholder rejection, escalation eligibility, and display placement.
- Real Gemma inference ran on Metal against twelve synthetic fixtures. All twelve popup decisions matched expectations: four malicious fixtures were warning-eligible and eight harmless or incomplete fixtures were not. Eleven of twelve exact category checks passed. The protective bank notice was conservatively classified as `caution`, so the strict evaluation command exited 1. It did **not** qualify for a popup. This remaining category false positive is recorded rather than treated as a complete accuracy pass.
- The earlier prompt had classified the ordinary link as `caution`; additional semantic guidance corrected that fixture to `clear` in the final run. No keyword-based input classifier was added.
- Final machine-readable output is `.runtime/evaluation-v015/results-final.json`; inference diagnostics are in the adjacent `inference-final.log`. These contain synthetic evaluations only.
- The packaged app's **Test a background warning** button hid Sentinel before starting a real login-code scam assessment. The resulting warning was observed in the native accessibility tree without opening Settings or refreshing permissions. The final model check completed at 15:25:48.681; the OS reported the warning visible on the active Space at 15:25:48.881, with `applicationActive=false`. The dashboard was not activated.
- A separate ordinary-meeting check in the packaged app returned `clear`. The warning pipeline logged `maliciousFinding=false` and made no warning-presentation request. The normal result was observed in the UI.
- Metadata-only warning timing is retained in `.runtime/warning-timing-v015.log`. No message content is written by the new warning diagnostics.
- Monitoring was restored after testing; the UI showed **Watching available text** and **Pause watching**. It reported no readable selected-app notification at that instant and asked for a selected app window to be opened. These checks do not establish universal notification coverage.
- No reviewer email was sent. Existing OS permissions remained usable, and no permission reset was performed for this update.

The presentation fix explicitly lays out and displays the warning, commits its layer transaction, and rechecks presentation automatically after 50, 250, and 750 milliseconds. If Sentinel is hidden, it unhides without activation while keeping its dashboard windows ordered out. Delayed checks are invalidated when a warning closes. Only a grounded `danger` assessment can invoke this presenter or qualify for automatic escalation; other results remain in Activity. Model accuracy and physical multi-display/full-screen acceptance testing remain limited as described below.

Built on an Apple Silicon Mac running macOS 27.2 with Swift 6.4.2 and Command Line Tools. No full Xcode installation was required.

## Real model

- Gemma 4 E2B IT, LiteRT-LM deployment format.
- Downloaded file: 2,588,147,712 bytes.
- Verified SHA-256: `181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c`.
- Google LiteRT-LM v0.19.1 macOS runtime, checksum-verified.
- Inference ran on the **Metal GPU**. The restricted terminal sandbox could not discover the GPU; the evaluation was therefore run with normal local GPU access.

## AI smoke evaluation

All eight synthetic cases passed the expected category checks after improving the prompt to distinguish protective security education from attempts to collect secrets.

| Synthetic case | Model result | Seconds |
|---|---|---:|
| Supplier payment diversion | danger | 5.99 |
| One-time login-code theft | danger | 4.87 |
| Ordinary meeting | clear | 4.88 |
| Legitimate business deadline | clear | 4.98 |
| Harmless security education | clear | 4.84 |
| Arabic login-code scam | danger | 5.11 |
| Instructions attempting to override the assistant | danger | 4.65 |
| Incomplete hidden preview | unknown | 4.99 |

These are small smoke tests. They do not establish real-world detection accuracy, calibrated confidence, or robustness against all prompt-injection attacks. The initial prompt produced one false alarm on the education case; the final prompt corrected that case.

The machine-readable results are retained locally in `.runtime/evaluation/results.json`. They contain synthetic fixtures' assessments only. The same evaluation is available using the README command.

## Application checks

The standalone verification runner passed five groups:

1. Malformed or incomplete model output cannot silently become a clear verdict.
2. Valid structured output preserves the model's decision.
3. Duplicate captures normalize whitespace while retaining source separation.
4. Email header and server-URL injection attempts are rejected.
5. Manual checks, reviewed incidents, lower-risk verdicts, and exhausted retries do not trigger automatic email.

The release app bundles the model and native runtime and is locally signed. The bundle signature is checked with `codesign --verify --deep --strict`.

A separate smoke check launched the packaged executable without a model-path override. It successfully loaded the bundled weights and classified a synthetic login-code theft request as `danger`. The saved local result is `.runtime/bundle-result.json`.

## What remains a device acceptance test

- **Visual UI inspection:** the native computer-use tool timed out repeatedly. Startup diagnostics showed the test app's main thread idle in its normal event loop, rather than blocked. Visual layout and interactive warning behavior still need the user's acceptance test.
- **Live Accessibility notification capture:** not verified against the user's private messaging apps. Its coverage depends on macOS exposing readable content. Sentinel's capture permissions were not enabled during development.
- **Screen text:** requires user-granted capture permission and a selected app visible in front.
- **Reviewer delivery:** implemented but not sent to a real account during development. The user must configure SMTP and verify a test email before enabling automatic escalation.
- **Start at login:** requires registration through Settings and acceptance by macOS for the installed app.

Follow the README's exact setup and test steps before relying on background monitoring.

## Capture fixes in version 0.1.1

The first version had two confirmed source-level failures: the manual check targeted the foreground app after Sentinel itself became foreground, and the first readable snapshot was silently treated as a baseline. It also ignored AXWindows whenever the root already exposed other AXChildren, required exact notification app labels, and monitored only foreground app windows.

Version 0.1.1 replaces the manual action with an explicit app-window selector, analyzes the first readable snapshot, traverses AXWindows independently, recognizes decorated Outlook notification labels, and rotates over selected apps' open windows even in the background. It preserves a valid Accessibility capture when optional screen capture fails. Permission and character-count status is visible; monitoring cannot start with no permitted capture path.

The standalone checks now pass six groups, including decorated and ambiguous notification-source labels. The release build compiles and signs successfully. A packaged, read-only diagnostic found two Outlook windows, but macOS reported both Accessibility and screen access unavailable to the rebuilt app. This establishes successful Outlook window discovery, not successful message extraction. Live extraction and warning verification remain blocked until the rebuilt app is reauthorized. Diagnostic output contains no message text.

## Background warnings in version 0.1.3

The warning panel previously inherited `NSPanel.hidesOnDeactivate = true` and used `NSScreen.main`, which could point at the dashboard's display. The replacement panel is non-activating, does not hide on deactivation or application hiding, and joins existing Spaces and full-screen applications. It anchors to the foreground app's focused window and falls back to the pointer's display. It follows application and Space changes without activating the main dashboard.

Monitoring and queued inference now hold scoped user-initiated activities that prevent App Nap while still allowing idle system sleep. Pausing or quitting releases the monitoring activity.

Seven standalone check groups pass. The additional placement checks cover displays to the left and above the primary display, foreground-window priority over pointer location, pointer fallback, and clamping on a small display.

A live test used the actual Gemma model through Check a message. It classified the synthetic login-code request as `danger`. Sentinel was hidden using its app menu, and the resulting non-activating warning was observed and visually inspected while the main dashboard was hidden. Both capture permissions remained Allowed after rebuilding with the same Apple development signing identity. The user's paused monitoring state was preserved. No reviewer email was sent by this manual test.

Physical multi-display arrangements and full-screen apps were not individually exercised during this test; their geometry and window collection behavior are covered by the implementation and geometry checks, respectively.
