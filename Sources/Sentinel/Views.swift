import SwiftUI
import SentinelCore

// Use the property-wrapper type explicitly; some command-line SDKs omit SwiftUI's new macro plugin.
typealias ViewState<Value> = SwiftUI.State<Value>

enum Theme {
    static let ink = Color(red: 0.10, green: 0.18, blue: 0.18)
    static let muted = Color(red: 0.40, green: 0.47, blue: 0.47)
    static let accent = Color(red: 0.09, green: 0.43, blue: 0.35)
    static let mint = Color(red: 0.89, green: 0.96, blue: 0.92)
    static let canvas = Color(red: 0.96, green: 0.97, blue: 0.96)
    static let line = Color(red: 0.88, green: 0.91, blue: 0.89)
    static let amber = Color(red: 0.64, green: 0.36, blue: 0.06)
    static let red = Color(red: 0.73, green: 0.22, blue: 0.20)
    static func color(_ risk: Risk) -> Color {
        switch risk { case .clear: return accent; case .danger: return red; case .caution, .unknown: return amber }
    }
    static func symbol(_ risk: Risk) -> String {
        switch risk { case .clear: return "checkmark.shield"; case .danger: return "hand.raised.fill"; case .caution, .unknown: return "exclamationmark.bubble" }
    }
}

struct SolidButton: ButtonStyle {
    var secondary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 17).padding(.vertical, 11)
            .foregroundStyle(secondary ? Theme.ink : .white)
            .background(secondary ? Color.white : Theme.accent, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(secondary ? Theme.line : .clear))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Surface<Content: View>: View {
    var padding: CGFloat = 22
    @ViewBuilder var content: Content
    var body: some View {
        content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line.opacity(0.8)))
    }
}

struct RiskPill: View {
    let risk: Risk
    var body: some View {
        Label(risk.label, systemImage: Theme.symbol(risk)).font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.color(risk)).padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.color(risk).opacity(0.08), in: Capsule())
    }
}

struct RootView: View {
    @ObservedObject var state: AppState
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(Theme.line).frame(width: 1)
            VStack(spacing: 0) {
                HStack {
                    Text("YOUR MESSAGE SAFETY").font(.system(size: 10, weight: .semibold)).tracking(1.5)
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    if state.busy { ProgressView().controlSize(.mini); Text("Checking a message…").font(.system(size: 12)).foregroundStyle(Theme.muted) }
                    Circle().fill(state.monitoring && state.captureAccessReady ? Theme.accent : Theme.amber).frame(width: 7, height: 7)
                    Text(state.monitoring ? "Watching your messages" : "Watching is paused").font(.system(size: 12, weight: .medium))
                }.padding(.horizontal, 32).frame(height: 58).background(.white.opacity(0.6))
                if let error = state.errorMessage {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.amber)
                        Text(error).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button { state.errorMessage = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    }.padding(14).background(Theme.amber.opacity(0.09)).padding(.horizontal, 32).padding(.top, 14)
                }
                ScrollView {
                    Group {
                        switch state.tab {
                        case "Activity": ActivityView(state: state)
                        case "Settings": SettingsView(state: state)
                        default: OverviewView(state: state)
                        }
                    }.padding(32).frame(maxWidth: 1100, alignment: .leading).frame(maxWidth: .infinity)
                }
            }.background(Theme.canvas)
        }.foregroundStyle(Theme.ink).font(.system(size: 13)).preferredColorScheme(.light)
            .frame(minWidth: 1000, minHeight: 720)
            .sheet(item: $state.selectedIncident) { incident in
                IncidentDetail(incident: state.incidents.first(where: { $0.id == incident.id }) ?? incident, state: state)
                    .frame(width: 640, height: 700)
            }
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled").font(.system(size: 25, weight: .semibold)).foregroundStyle(Theme.accent)
                Text("sentinel").font(.system(size: 27, weight: .bold, design: .rounded)).tracking(-1)
            }.padding(.bottom, 6)
            Text("A little more peace of mind.").font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.bottom, 40)
            ForEach([("Overview", "square.grid.2x2"), ("Activity", "tray"), ("Settings", "slider.horizontal.3")], id: \.0) { name, icon in
                Button { state.tab = name } label: {
                    HStack(spacing: 12) {
                        Image(systemName: icon).font(.system(size: 15)).frame(width: 20)
                        Text(name).font(.system(size: 13, weight: state.tab == name ? .semibold : .medium))
                        Spacer()
                        if name == "Activity" && !state.attention.isEmpty {
                            Text("\(state.attention.count)").font(.system(size: 10, weight: .bold)).padding(5)
                                .background(Theme.accent.opacity(0.12), in: Circle())
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 13)
                        .foregroundStyle(state.tab == name ? Theme.accent : Theme.muted)
                        .background(state.tab == name ? Theme.mint : .clear, in: RoundedRectangle(cornerRadius: 9))
                }.buttonStyle(.plain).padding(.bottom, 6)
            }
            Spacer(minLength: 40)
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "lock.shield").font(.system(size: 20)).foregroundStyle(Theme.accent)
                Text("Your messages stay here.").font(.system(size: 12, weight: .semibold))
                Text("Messages are checked on your Mac. A summary is emailed to your helper only when you choose to share it.")
                    .font(.system(size: 11)).foregroundStyle(Theme.muted).lineSpacing(3)
            }.padding(14).background(Theme.canvas, in: RoundedRectangle(cornerRadius: 12))
            Text("SENTINEL CARE").font(.system(size: 8, weight: .medium)).tracking(1).foregroundStyle(Theme.muted)
                .padding(.top, 20)
        }.padding(22).frame(width: 225).background(.white)
    }
}

struct PageHeading: View {
    let eyebrow: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(eyebrow).font(.system(size: 10, weight: .semibold)).tracking(1.8).foregroundStyle(Theme.accent)
            Text(title).font(.system(size: 30, weight: .semibold)).tracking(-0.8)
            Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.muted).lineSpacing(3)
        }
    }
}

struct OverviewView: View {
    @ObservedObject var state: AppState
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .top) {
                PageHeading(eyebrow: "YOUR DAILY SAFETY CHECK", title: "A second look before you act.",
                            subtitle: "Clear advice when a message asks you to take a risk.")
                Spacer()
                Button { state.monitoring ? state.pauseWatching() : state.startWatching() } label: {
                    Label(state.checkingCaptureAccess ? "Checking access…" : (state.monitoring ? "Pause watching" : "Start watching"), systemImage: state.monitoring ? "pause" : "play.fill")
                }.buttonStyle(SolidButton()).disabled(!state.modelReady || state.checkingCaptureAccess).padding(.top, 23)
            }
            HStack(spacing: 14) {
                metric("Messages checked", value: state.incidents.count, icon: "text.bubble", note: "Your message history")
                metric("Need your attention", value: state.attention.count, icon: "hand.raised", note: "Waiting for a review")
                metric("Sent to your helper", value: state.sentCount, icon: "person.crop.circle.badge.checkmark", note: "Check with them for a reply")
            }
            if !state.modelReady {
                Surface {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(state.modelLoading ? "Getting ready to help…" : "Sentinel needs attention")
                                .font(.system(size: 17, weight: .semibold))
                            Text(state.modelLoading ? "Please wait before checking a message." : "Sentinel cannot check messages yet. Try again or ask someone to help.")
                                .font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        if state.modelLoading { ProgressView().controlSize(.small) }
                        else { Button("Try again") { Task { await state.loadModel() } }.buttonStyle(SolidButton(secondary: true)) }
                    }
                }
            }
            if !state.accessibilityAllowed {
                Surface {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("One permission to get started", systemImage: "key.horizontal").font(.system(size: 16, weight: .semibold))
                        Text("Allow Sentinel to read messages in the apps you choose. Your Mac calls this permission “Accessibility”. You can turn it off at any time.")
                            .foregroundStyle(Theme.muted).lineSpacing(3)
                        HStack {
                            Button("Allow message reading") { CaptureService.requestAccessibility() }.buttonStyle(SolidButton())
                            Button("Check permission again") { state.refreshPermissions() }.buttonStyle(SolidButton(secondary: true))
                        }
                    }
                }
            }
            HStack { Text("Latest activity").font(.system(size: 17, weight: .semibold)); Spacer(); Button("See all") { state.tab = "Activity" }.buttonStyle(.plain).foregroundStyle(Theme.accent) }
            if state.incidents.isEmpty {
                EmptyActivity()
            } else {
                VStack(spacing: 10) { ForEach(state.incidents.prefix(3)) { IncidentRow(incident: $0, state: state) } }
            }
        }
    }
    private func metric(_ title: String, value: Int, icon: String, note: String) -> some View {
        Surface(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack { Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted); Spacer(); Image(systemName: icon).foregroundStyle(Theme.accent) }
                Text("\(value)").font(.system(size: 32, weight: .semibold)).monospacedDigit()
                Text(note).font(.system(size: 10)).foregroundStyle(Theme.muted)
            }
        }
    }
}

struct EmptyActivity: View {
    var body: some View {
        Surface {
            HStack(spacing: 18) {
                Image(systemName: "tray").font(.system(size: 27)).foregroundStyle(Theme.muted)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your checked messages will appear here.").font(.system(size: 13, weight: .medium))
                    Text("Start watching, then open your messages as usual.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }.padding(.vertical, 12)
        }
    }
}

struct ActivityView: View {
    @ObservedObject var state: AppState
    @ViewState private var onlyAttention = false
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeading(eyebrow: "A CLEAR RECORD", title: "One place to follow up.", subtitle: "Read the advice, ask your helper, and mark messages as reviewed.")
            Toggle("Only show messages that need attention", isOn: $onlyAttention).toggleStyle(.switch).controlSize(.small)
            let values = onlyAttention ? state.attention : state.incidents
            if values.isEmpty { EmptyActivity() }
            ForEach(values) { IncidentRow(incident: $0, state: state) }
        }
    }
}

struct IncidentRow: View {
    let incident: Incident
    @ObservedObject var state: AppState
    var body: some View {
        Button { state.selectedIncident = incident } label: {
            Surface(padding: 18) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: Theme.symbol(incident.assessment?.risk ?? .unknown)).font(.system(size: 19))
                        .foregroundStyle(Theme.color(incident.assessment?.risk ?? .unknown)).frame(width: 38, height: 38)
                        .background(Theme.color(incident.assessment?.risk ?? .unknown).opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 7) {
                        HStack { Text(incident.item.source).font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.muted)
                            if incident.item.isTest { Text("Requested by you").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.accent) }
                            if incident.reviewed { Label("Reviewed", systemImage: "checkmark").font(.system(size: 10)).foregroundStyle(Theme.accent) }
                        }
                        Text(incident.assessment?.readerTitle ?? "This message was not checked").font(.system(size: 14, weight: .semibold))
                        Text(incident.assessment?.readerExplanation ?? "Sentinel could not finish this check. Please try again.").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 10) {
                        Text(incident.item.date, style: .time).font(.system(size: 10)).foregroundStyle(Theme.muted)
                        RiskPill(risk: incident.assessment?.risk ?? .unknown)
                    }
                }
            }
        }.buttonStyle(.plain)
    }
}
