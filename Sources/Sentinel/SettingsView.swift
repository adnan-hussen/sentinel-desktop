import SwiftUI
import SentinelCore

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ViewState private var password = ""
    @ViewState private var confirmClear = false
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeading(eyebrow: "MAKE SENTINEL YOURS", title: "Simple setup. Clear choices.", subtitle: "Choose what to read and who should help when a message looks risky.")
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    sectionTitle("1", "Allow message reading")
                    permissionRow("Read messages", detail: "In Mac Settings, turn on the permission called Accessibility.", allowed: state.accessibilityAllowed) {
                        CaptureService.requestAccessibility()
                    }
                    permissionRow("Read messages from the screen", detail: "Allow Screen Recording in Mac Settings. Screen pictures are not kept after checking.", allowed: state.screenAllowed) {
                        CaptureService.requestScreen()
                    }
                    Button("Check permissions again") { state.refreshPermissions() }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                        .disabled(state.checkingCaptureAccess)
                    if state.checkingCaptureAccess { ProgressView("Checking permissions…").controlSize(.small) }
                    if !state.captureAccessDetail.isEmpty {
                        Text(state.captureAccessReady ? "Message reading is allowed." : "Allow message reading above, then check again.").font(.system(size: 11)).foregroundStyle(Theme.muted).textSelection(.enabled)
                    }
                    Text("If macOS asks you to restart Sentinel after granting permission, quit from the menu bar and open it again.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                }
            }
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    sectionTitle("2", "Choose your apps")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(SourceApp.all) { app in
                            Button { state.toggleSource(app.id) } label: {
                                HStack {
                                    Image(systemName: app.icon).foregroundStyle(Theme.accent).frame(width: 20)
                                    Text(app.name).font(.system(size: 12, weight: .medium)); Spacer()
                                    Image(systemName: state.settings.enabledApps.contains(app.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(state.settings.enabledApps.contains(app.id) ? Theme.accent : Theme.muted)
                                }.padding(13).background(Theme.canvas, in: RoundedRectangle(cornerRadius: 9))
                            }.buttonStyle(.plain)
                        }
                    }
                    Toggle("Read new message previews", isOn: $state.settings.readNotifications)
                    Toggle("Read messages in my chosen apps", isOn: $state.settings.readVisibleWindows)
                    Toggle("Also read messages shown on the screen", isOn: $state.settings.useOCR)
                    if VideoMonitor.available {
                        Toggle("Check videos while they play", isOn: Binding(get: { state.settings.checkVideos != false }, set: { state.settings.checkVideos = $0 }))
                        Text("Keep the video open and its sound on. Video and sound are checked on this Mac and removed after the check.")
                            .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Text("Keep the email or conversation open. Sentinel may also read older messages and your replies. Hidden or closed messages may not be available to check.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted).lineSpacing(3)
                }.toggleStyle(.switch).controlSize(.small)
            }
            Surface {
                VStack(alignment: .leading, spacing: 16) {
                    sectionTitle("3", "Choose how Sentinel helps")
                    Toggle("Warn me when a message looks like a scam", isOn: $state.settings.showWarnings)
                    Text("Other results stay in Activity without interrupting you.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    Toggle("Open Sentinel when I log in", isOn: Binding(get: { state.loginEnabled }, set: { state.setLogin($0) }))
                    Text("Closing the main window keeps Sentinel in the menu bar. Monitoring pauses while the Mac sleeps or you log out.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                }.toggleStyle(.switch).controlSize(.small)
            }
            Surface {
                VStack(alignment: .leading, spacing: 17) {
                    sectionTitle("4", "Assign someone to help")
                    HStack(spacing: 16) {
                        field("Helper's name", placeholder: "For example, Amal", text: $state.settings.reviewerName)
                        field("Helper's email", placeholder: "amal@yourbusiness.ae", text: $state.settings.reviewerEmail)
                    }
                    Divider()
                    DisclosureGroup("Email account setup · ask for help if needed") {
                        VStack(alignment: .leading, spacing: 17) {
                    Text("Sending account").font(.system(size: 13, weight: .semibold))
                    Text("Ask the person who manages your email to help with these details. Some providers require a separate password for sending email from apps.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted).lineSpacing(3)
                    HStack(spacing: 16) {
                        field("From email", placeholder: "sentinel@yourbusiness.ae", text: $state.settings.senderEmail)
                        field("Sign-in name", placeholder: "Usually the same email", text: $state.settings.smtpUsername)
                    }
                    HStack(spacing: 16) {
                        field("Mail server", placeholder: "smtp.gmail.com", text: $state.settings.smtpHost)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Secure connection").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                            Picker("Connection", selection: $state.settings.smtpPort) {
                                Text("Secure mail · 465").tag(465); Text("Secure mail · 587").tag(587)
                            }.labelsHidden().frame(maxWidth: .infinity)
                        }
                    }
                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Email app password").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                            SecureField(state.passwordSaved ? "Password saved · enter to replace" : "Paste your email app password", text: $password)
                                .textFieldStyle(.roundedBorder)
                        }
                        Button("Save password") { state.savePassword(password); password = "" }.buttonStyle(SolidButton(secondary: true)).disabled(password.isEmpty)
                    }
                        }.padding(.top, 12)
                    }
                    Toggle("Automatically email my helper for “Stop and check” messages", isOn: $state.settings.autoEscalate)
                    Toggle("Include the full message in emails to my helper", isOn: $state.settings.includeOriginal)
                    Text("Automatic emails are sent only while watching is on. Check Activity to see whether an email was sent. Even a short summary may contain private information.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted).lineSpacing(3)
                    if state.settings.autoEscalate && (state.settings.reviewerEmail.isEmpty || !state.passwordSaved) {
                        Label("Finish the email setup before turning on automatic emails.", systemImage: "exclamationmark.circle")
                            .font(.system(size: 12)).foregroundStyle(Theme.amber)
                    }
                    Text("Settings save automatically. To ask for help, open a message result in Activity and choose Email my helper.")
                        .font(.system(size: 11)).foregroundStyle(Theme.accent)
                }.toggleStyle(.switch).controlSize(.small)
            }
            Surface {
                VStack(alignment: .leading, spacing: 15) {
                    Text("Your message history").font(.system(size: 15, weight: .semibold))
                    Picker("Keep checked messages for", selection: $state.settings.retentionDays) {
                        Text("1 day").tag(1); Text("7 days").tag(7); Text("30 days").tag(30)
                    }.frame(maxWidth: 320)
                    Text("Your history is kept safely on this Mac. Video and sound used for a check are removed afterward.")
                        .font(.system(size: 11)).foregroundStyle(Theme.muted)
                    Button("Delete check history") { confirmClear = true }.buttonStyle(.plain).foregroundStyle(Theme.red)
                }
            }
        }.confirmationDialog("Delete all check history?", isPresented: $confirmClear) {
            Button("Delete history", role: .destructive) { state.clearHistory() }
        } message: { Text("This cannot be undone. Reviewer emails already sent are not deleted.") }
    }
    private func sectionTitle(_ number: String, _ title: String) -> some View {
        HStack(spacing: 11) {
            Text(number).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent).frame(width: 26, height: 26).background(Theme.mint, in: Circle())
            Text(title).font(.system(size: 16, weight: .semibold))
        }
    }
    private func field(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
            TextField(placeholder, text: text).textFieldStyle(.roundedBorder)
        }.frame(maxWidth: .infinity)
    }
    private func permissionRow(_ title: String, detail: String, allowed: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 5) { Text(title).font(.system(size: 13, weight: .medium)); Text(detail).font(.system(size: 11)).foregroundStyle(Theme.muted) }
            Spacer()
            if allowed { Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.accent) }
            else { Button("Allow", action: action).buttonStyle(SolidButton(secondary: true)) }
        }
    }
}
