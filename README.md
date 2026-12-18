# Sentinel for macOS

## Video-enabled Qwen edition: Sentinel 0.2.0

Open `dist/Video/Sentinel.app` for the experimental video-enabled edition. Previous builds remain available. It uses the same Qwen edition settings/history and still displays only **Sentinel** as its app name. Quit the currently running edition first to avoid duplicate monitoring.

In Settings, enable **Check videos while they play**, allow screen and app-audio capture if macOS asks, then click **Start watching**. Play a talking-face video with sound in a selected app, keeping that app active and its video window open. Sentinel automatically captures a short sample; no file picker or manual checker is needed. It does not read unopened video attachments, use the microphone, or monitor every app on the desktop.

The actual trained components are a quantized ViT visual-forgery classifier, SyncNet v2 for audio/mouth alignment, and PURE-trained TS-CAN for pulse-related facial variations. These replace the earlier proposal's untrained MobileViT/Light-SyncNet architecture names with available pretrained weights. Native Vision detects the face. Inputs remain on this Mac; temporary face crops and app audio are normally removed immediately after a check. Force-quit/crash cleanup is not guaranteed. Model sources/checksums and research-license notices are bundled in Resources/Video.

The visual detector's aggregate predictions determine warning eligibility. A strong speech/mouth mismatch can add context to a warning, while pulse signal presence is retained as an internal supporting measurement. Audio lag alone, missing pulse, or missing sound never establishes a fake. No heart rate or identity is reported. No weak-signal notices are displayed, as requested. Some checks silently produce no result, and silence is not proof that a video is genuine.

Video analysis takes a sample of up to about fourteen seconds plus model processing; it is not an instant verdict. Current limits include single-face tracks, readable face size, sufficient changing frames, supported app-audio capture, and no universal deepfake accuracy guarantee. The frame classifier is not a trained multimodal fusion detector; its thresholds are provisional. SyncNet's original published terms describe research use, so this edition is a development prototype rather than a commercially cleared detector.

Build with `bash scripts/build-video-app.sh`. The script bundles a checksum-verified standalone Python runtime and trained weights; there is no dependency installation or cloud model call when the app runs. Compilation and minimal model compatibility checks were performed; real-video accuracy and end-to-end live screen/audio capture were not acceptance-tested.

## Current Qwen edition: Sentinel 0.1.8

Open `dist/Qwen/Sentinel.app` for the current Qwen-based edition. Its app name and window title are simply **Sentinel**. It keeps the same Qwen edition identifier and settings/history; the backend remains Qwen3.5 0.8B Q8.

The dashboard now contains Overview, Activity, and Settings. The “What Sentinel can read” dashboard section, open-message chooser, manual message checker, and sample-check UI have been removed. App selection remains in Settings and automatic monitoring remains available. Previous bundles, including `dist/Sentinel Qwen.app` and the Gemma editions, are preserved. Quit the currently running edition before opening this one to avoid duplicate monitoring. This update was compiled and packaged without model evaluations or UI tests.

## Separate Qwen trial edition

`dist/Sentinel Qwen.app` is a separate test edition using real **Qwen3.5 0.8B Q8_0** weights with llama.cpp b12246. Previous Gemma app bundles are preserved. The Qwen edition keeps the simplified interface, numeric-advice guard, capture scheduling, warnings, and optional reviewer emails. It uses its own app identifier, Keychain entries, and `~/Library/Application Support/Sentinel Qwen/` settings/history. It does not copy the other edition's email credentials or turn automatic escalation on.

To try it:

1. Quit the Gemma edition using **Sentinel → Quit Sentinel** so both editions do not compete for resources or display duplicate warnings.
2. Open **dist/Sentinel Qwen.app**. Wait for the preparation notice to disappear.
3. In Settings, allow message reading and screen reading for **Sentinel Qwen**. Because it is a separate app, the old app's permissions do not automatically authorize it. Reopen if macOS asks.
4. Choose your apps and click **Start watching**, or use **Check a message** for a sample first. Manual samples never send email automatically.
5. To return to Gemma, quit Sentinel Qwen and open your previous Sentinel bundle.

The bundled helper listens only on a randomly chosen `127.0.0.1` port with an ephemeral authentication key, web interface disabled, and redirects/proxies disabled for app requests. No cloud inference or separate runtime installation is needed. Normal app/command-line exit stops the helper. The model is checksum-checked on load. Short answers and non-thinking mode are enabled; detection accuracy and real notification-to-warning latency remain unvalidated for this edition.

Rebuild this edition with `bash scripts/build-qwen-app.sh`. The script never overwrites Gemma bundles; if a Qwen bundle already exists, it creates another timestamped Qwen bundle. The default Gemma build script remains available separately.

Version 0.1.7 uses plain-language screens and warning advice without copied message amounts, deadlines, dates, or codes. Generated titles, descriptions, and next steps pass through a presentation guard; advice containing numeric data, currency markers, or common written quantity/deadline terms is replaced with neutral guidance. Classification and quoted grounding evidence remain unchanged. Previously saved assessments use the same presentation guard. Original read text remains available only when explicitly expanded and may contain screen-reading mistakes.

The 0.1.7 update was compiled and packaged without running tests, model evaluations, or the app, as requested. To avoid replacing a running app, its bundle is at `dist/Update/Sentinel.app`. Quit the current Sentinel using its menu, then open that bundle to use this update. The normal source-build command still writes to `dist/Sentinel.app` and should be used only after quitting the app.

A native, local-AI phishing assistant for WhatsApp Desktop, Messages, Mail, Outlook, Telegram, and Slack. It reads available OS-exposed text, asks **Gemma 4 E2B IT** to assess it, shows simple next steps, and can email an assigned reviewer.

There is no simulated inference, keyword-based phishing classifier, cloud AI API, WhatsApp Web dependency, or private message-database reader. If inference fails, the message is recorded as **not checked**, never silently cleared.

## Open the built app

On the Mac where this project was built, run:

```bash
cd /Users/mac/Desktop/projects/sentinel_desktop
open dist/Sentinel.app
```

Wait for **Gemma 4 E2B is ready**. First startup includes a full model checksum check and model initialization. It may take longer than subsequent checks.

Keep the app at a stable path while testing. You can copy it to Applications yourself before granting permissions. This is a locally signed development build, not an Apple-notarized distribution release.

## Set up message reading

1. Open **Settings** in Sentinel.
2. Under **Allow message reading**, click **Allow** beside Accessibility.
3. In macOS System Settings, enable Sentinel under **Privacy & Security → Accessibility** (the permission name may differ on newer macOS versions). If it is not listed, add `dist/Sentinel.app` using the `+` button.
4. Return to Sentinel and click **Refresh permission status**. If macOS requires a restart, quit Sentinel using its menu-bar icon, then open it again.
5. Select the apps you want to check. Initially, leave **Read available notification text** and **Read changes in the selected app's visible window** enabled.
6. If an app does not expose its message text, enable **Also read visible screen text**, grant the screen recording/capture permission when prompted, and restart if requested.
7. In **Overview**, click **Start watching**.

Sentinel checks the first readable content and subsequent changes in selected apps' open windows, even while Sentinel or another app is in front. **Choose a window to check…** lets you select a particular Outlook/email/chat window and explicitly use **Read app text** or **Read screen text**. Manual checks never email automatically.

Returning to a selected app/window, or an exposed focus/selection event when you reopen a message, requests a fresh AI check. Switching from message A to B and back to A also checks A again; past results and “reviewed” status do not suppress the new warning. A window left unchanged is not repeatedly analyzed on every poll. A malicious result can warn again on reopening; harmless results remain quiet.

The active window gets priority. Polling waits one second between scans; optional OCR runs about every three seconds for the focused window and twelve seconds for other windows, with an immediate scheduled read on reopening or exposed app-text changes. Pending snapshots of the same window are replaced by its latest content. A model check already in progress finishes first. Capture, inference, and other queued checks still add delay; the real Gemma model has taken roughly 5–7 seconds for short samples on the development Mac.

If the buttons are unavailable, use the permission buttons in the window selector, enable Sentinel in macOS Settings, quit and reopen it, then refresh the window list. Locally signed rebuilds may require you to remove and re-add Sentinel in the system permission list. The app now refuses to start watching without a permitted, enabled capture method.

Closing the main window leaves Sentinel in the menu bar. Use **Open Sentinel**, **Pause watching**, or **Quit Sentinel** there. You can enable **Open Sentinel when I log in** in Settings. Start-at-login depends on macOS allowing the registration for the installed app.

Warnings appear independently of the dashboard. They stay visible when Sentinel is hidden or minimized and are placed over the currently used app's display. Switching apps or Spaces repositions an open warning. The dashboard opens only when you choose **View message and ask for help**. While watching is active, Sentinel prevents App Nap from deferring its work, but still allows normal Mac sleep.

Only a message assessed by Gemma as clearly malicious (`danger`), with quoted evidence actually present in the captured text, produces a warning or qualifies for automatic escalation. Clear, uncertain, incomplete, and failed checks remain in Activity without a popup. These are output and presentation controls; Gemma still makes the phishing assessment. AI mistakes remain possible.

## Test real AI and warnings first

1. Open **Check a message**.
2. Click **A login-code request**, then **Check this message**.
3. Wait for the actual model response. Expect a warning about sharing a login code, with a separate on-screen warning panel and simple next steps.
4. Open the result in **Activity**. Inspect **Show the text Sentinel read** and **What stood out**.
5. Try **A payment change**. Expect advice to verify with the supplier using a previously saved number.
6. Try **An ordinary message**. Expect a result with no clear warning signs. This does not prove the sender's identity.
7. Mark a result as reviewed. It should stop appearing in the attention-only list.

These samples only fill the input. **Every answer is generated by the bundled Gemma model.** Manual checks never trigger automatic email.

To test the warning independently of the dashboard, click **Test a background warning** on **Check a message**. Sentinel hides its window and checks the login-code sample with the real model. Wait for the warning without reopening Sentinel or refreshing permissions. This test never emails automatically.

## Test WhatsApp Desktop and email capture

1. Start watching and open **WhatsApp Desktop**, then open a harmless test conversation.
2. Keep its conversation window open. Sentinel can read it while its own window is in front; minimized windows may not be available to screen reading.
3. Agree with a test contact in advance that this is a simulation. Have them send this fictional message, or send it from another account/device you control:

   > I am from your bank. Tell me the one-time login code you just received or your account will be closed.

   This test needs no real codes, bank details, or links. If you add educational framing inside the message itself, the AI may correctly assess it as training content instead.

4. Wait for Activity to update. Inspect the **source** and **read from** labels to see whether the content came from a notification, accessible window text, or screen text.
5. If the app exposes no text, enable optional screen text, grant permission, and repeat with the conversation visible. Do not rely on screen reading for hidden windows.
6. Repeat in Mail or Outlook with a test email containing a fictional supplier bank-account change. Open the email to test visible-window capture.
7. Test notification capture separately: switch to an unselected app and receive a new test message with previews enabled. Check Overview's notification status and Activity.
8. Repeat with previews hidden or the conversation muted. A message that is not exposed may not be checked; this is a coverage test, not a guaranteed detection scenario.

Sentinel will not send messages to your contacts. Use accounts and test conversations you control for these checks.

## Set up and test reviewer emails

1. In **Settings → Assign someone to help**, enter the reviewer's name and email.
2. Set the sender email, SMTP sign-in name, mail server, and secure port:
   - Port **465**: implicit TLS.
   - Port **587**: SMTP upgraded to TLS; encrypted transport is required.
3. Enter the sender account's **email app password**, then click **Save password**. It is saved in Keychain, not the settings file. Gmail accounts may require two-step verification and an app password if permitted by the account administrator.
4. Generate a manual sample result, open it, and click **Email my reviewer**.
5. Verify that Activity shows **Sent**, then have the reviewer confirm receipt. Sent means the SMTP server accepted it, not that the recipient read it or that it avoided the spam folder.
6. Test an incorrect password: the result must show **Not sent**, never Sent. Restore the correct password afterward.
7. Only after a successful test, enable **Automatically email my reviewer for “Stop and check” messages**.

Automatic escalation applies only to background captures classified as `danger` with evidence quoted from the captured text. The recipient is always the configured reviewer, never an address suggested by a message or the AI. At most three delivery attempts are made, with two-minute delays, while monitoring is active. Marking the incident reviewed cancels pending automatic retries. Ambiguous interrupted deliveries are not retried automatically after relaunch to reduce accidental duplicate emails.

Password-based SMTP is supported. OAuth-only SMTP accounts are not implemented in this version. Reviewer summaries can contain private information; full captured text is excluded unless you explicitly enable it.

## Coverage boundaries

- macOS has no supported universal notification listener. Accessibility notification capture is **best effort** and must be validated on the target macOS/app versions. The app does not open Notification Center, switch conversations, or operate other apps to expose hidden content.
- Window capture reads **selected apps' open windows**, rotating across them independently of the foreground app. It can include older messages, your own replies, and UI text; it is labeled as app-window content, not guaranteed new incoming content.
- Optional screen text uses ScreenCaptureKit and Apple's real on-device Vision OCR. It reads the active window about every three seconds and other windows about every twelve seconds, with earlier reads after exposed focus/selection or text changes, or on a manual request. Minimized or closed windows may be unavailable. Images are not saved. OCR language support depends on macOS.
- Reopening detection depends on app-exposed focus/selection events or a readable content transition. macOS does not provide a universal “this email was opened” event. If an app exposes neither an event nor any changed text when you reopen an identical view, Sentinel may not detect that action. Very quick intermediate views can also be missed between scans. Use the explicit window check for such cases.
- The first 9,000 characters of a capture are analyzed. Long captures are labeled as truncated. Very long or unusual text can exceed model limits and appear as not checked.
- No read access is granted to attachments, hidden links, full inboxes, historical chats, or messages absent from all exposed surfaces. Embedded images and attachment phishing analysis are not included in this first version.
- The Mac must be awake, the user logged in, and Sentinel running. Capture is not guaranteed on the lock screen. There is no monitoring while the Mac is off.
- AI can miss scams or raise false alarms. Severity is an AI assessment, not a calibrated probability or verified sender identity. This is an initial implementation, not a validated replacement for business payment-verification procedures.
- Scope is phishing assistance only: no ransomware containment, call analysis, message blocking, payment blocking, or automatic authority reporting.

## Build from source

Requirements: Apple Silicon Mac, macOS 14+ with current Swift command-line tools, Python 3.11+, internet for initial downloads, and approximately 6–8 GB free storage for weights, native libraries, caches, and the app. Full Xcode is not needed for the command-line build. This project was built using Swift 6.4.2.

```bash
cd /Users/mac/Desktop/projects/sentinel_desktop
bash scripts/build-app.sh
open dist/Sentinel.app
```

The script downloads the verified Google runtime and model, compiles a release build, bundles both, creates an icon, and signs the app locally. Runtime/model downloads are pinned and checked. Future builds reuse them. A broken or mismatched model checksum prevents inference.

For UI-only development without copying weights:

```bash
bash scripts/build-app.sh --without-model
```

That option does not install a mock model. AI features remain unavailable unless a real verified model already exists in the bundle or in `~/Library/Application Support/Sentinel/Models/`.

The build script uses an existing Apple Development or Developer ID Application identity when available, or an explicit `SENTINEL_SIGNING_IDENTITY`. This keeps the designated requirement stable across rebuilds with the same identity. Without an Apple identity, it warns and falls back to ad-hoc signing, which can require capture permissions to be granted again. Changing the signing identity can also require a one-time permission refresh. Quit before replacing an existing app bundle. For distribution to other users, add a Developer ID signature, hardened-runtime configuration, notarization, and release testing.

## Verification commands

Core checks do not need a model, email credentials, or capture permissions:

```bash
swift build --cache-path .build/cache --config-path .build/config --security-path .build/security -c release
.build/release/SentinelChecks
```

Run the actual Gemma evaluation against synthetic fixtures:

```bash
mkdir -p .runtime/evaluation
SENTINEL_MODEL_PATH="$PWD/.models/gemma-4-E2B-it.litertlm" \
SENTINEL_DATA_DIR="$PWD/.runtime/evaluation" \
dist/Sentinel.app/Contents/MacOS/Sentinel --evaluate > .runtime/evaluation/results.json
```

The twelve fixtures cover payment diversion, code theft, ordinary business messages and links, a legitimate deadline, a routine invoice, security education, a protective bank notice, email interface text, Arabic phishing, prompt injection, and incomplete previews. Each checks both the category and whether a warning is eligible. This is a smoke evaluation, not a production accuracy benchmark. The command exits nonzero if expected categories or warning behavior are missed or inference fails.

To diagnose OS capture without loading the model or sending email:

```bash
dist/Sentinel.app/Contents/MacOS/Sentinel --capture-diagnostics
dist/Sentinel.app/Contents/MacOS/Sentinel --capture-diagnostics --screen
```

These commands report permissions, selected-app window IDs, errors, and character counts. They never print message text or email addresses. Run the packaged executable so macOS evaluates the intended app's permissions.

Check your own text file without enabling OS capture:

```bash
dist/Sentinel.app/Contents/MacOS/Sentinel --check-file /absolute/path/to/message.txt
```

## Local data and implementation

- `~/Library/Application Support/Sentinel/settings.json`: app preferences and email account settings, excluding the password.
- `~/Library/Application Support/Sentinel/incidents.encrypted`: encrypted captured text and assessments, limited to 300 records and the selected retention period. Removed records are purged when the app next runs or the retention setting changes.
- Keychain service `ae.sentinel.desktop`: history encryption key and optional SMTP password.
- `ModelCache/`: local compiled inference caches. No raw screenshots are saved.
- `SENTINEL_DATA_DIR` and `SENTINEL_MODEL_PATH`: optional development/test overrides.

`Sources/Sentinel/Capture.swift` handles read-only OS capture. `GemmaService.swift` runs real LiteRT-LM inference, validates output, and only shows evidence quotes present in the input. `AppState.swift` coordinates bounded queues, warnings, persistence, and escalation. `Escalation.swift` uses secure SMTP through system curl, providing credentials through a pipe rather than command-line arguments.

The AI has no tools or command-execution access. It cannot change recipients or mail settings. Source selection, deduplication, output validation, queue limits, and email authorization are application controls, not alternate phishing classifiers.

Model provenance and licenses are in `Resources/model-manifest.json` and `THIRD_PARTY_NOTICES.txt`.

Recorded build and verification results are in [docs/VERIFICATION.md](docs/VERIFICATION.md).
