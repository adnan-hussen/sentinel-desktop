import SwiftUI
import SentinelCore

enum Samples {
    static let payment = "Hi, this is your supplier. Our bank account has changed. Please pay today's invoice to the new account in the attached message. It is urgent. Do not call our usual office number because the finance team is unavailable. Keep this change between us."
    static let code = "This is the bank security team. Your account will be blocked in 10 minutes. Tell me the one-time login code you just received so I can keep your account open."
    static let ordinary = "Hi Sara, the meeting is confirmed for tomorrow at 10. Please bring the stock report. There are no changes to this month's payment details. Thanks, Amal."
}

struct NextSteps: View {
    let steps: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("What to do now").font(.system(size: 17, weight: .semibold))
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.accent)
                        .frame(width: 25, height: 25).background(Theme.mint, in: Circle())
                    Text(step).font(.system(size: 14)).lineSpacing(4).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                }
            }
        }
    }
}

struct IncidentDetail: View {
    let incident: Incident
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 23) {
                HStack { Text("MESSAGE REVIEW").font(.system(size: 10, weight: .semibold)).tracking(1.6).foregroundStyle(Theme.accent); Spacer(); Button("Done") { dismiss() }.buttonStyle(SolidButton(secondary: true)) }
                RiskPill(risk: incident.assessment?.risk ?? .unknown)
                Text(incident.assessment?.readerTitle ?? "This message was not checked").font(.system(size: 27, weight: .semibold))
                Text(incident.assessment?.readerExplanation ?? "Sentinel could not finish this check. Please try again.").font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                Text("\(incident.item.source)\n\(incident.item.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(size: 11)).foregroundStyle(Theme.muted).lineSpacing(4)
                Divider()
                NextSteps(steps: incident.assessment?.readerNextSteps ?? ["Do not act on this message until you have checked it.", "Contact the person using a number you already trust."])
                DisclosureGroup("Show the message text that was read") {
                    Text(incident.item.text).font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                }.font(.system(size: 12, weight: .medium))
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Helper: \(state.settings.reviewerName.isEmpty ? "Not assigned" : state.settings.reviewerName)").font(.system(size: 12, weight: .medium))
                    Text("Email status: \(incident.escalation)").font(.system(size: 11)).foregroundStyle(Theme.muted).textSelection(.enabled)
                    if !state.settings.includeOriginal { Text("Only a summary and suggested next steps are shared. The full message is not included.").font(.system(size: 11)).foregroundStyle(Theme.muted) }
                    HStack {
                        Button(state.settings.reviewerEmail.isEmpty ? "Choose a helper" : "Email my helper") {
                            if state.settings.reviewerEmail.isEmpty { state.tab = "Settings"; dismiss() }
                            else { Task { await state.sendIncident(incident.id) } }
                        }.buttonStyle(SolidButton()).disabled(state.sendingIDs.contains(incident.id) || incident.escalation == "Sent")
                        Button(incident.reviewed ? "Reviewed" : "Mark as reviewed") { state.markReviewed(incident.id) }
                            .buttonStyle(SolidButton(secondary: true)).disabled(incident.reviewed)
                    }
                }
                Text("Sentinel can miss a scam or make a mistake. If you are unsure, contact the sender using a number you already trust.")
                    .font(.system(size: 10)).foregroundStyle(Theme.muted)
            }.padding(30)
        }.background(.white).foregroundStyle(Theme.ink).preferredColorScheme(.light)
    }
}

struct WarningView: View {
    let incident: Incident
    @ObservedObject var state: AppState
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 21) {
                HStack {
                    Label("sentinel", systemImage: "shield.lefthalf.filled").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    Spacer()
                    if incident.item.isTest { Text("REQUESTED BY YOU").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted) }
                }
                Image(systemName: Theme.symbol(incident.assessment?.risk ?? .unknown)).font(.system(size: 28))
                    .foregroundStyle(Theme.color(incident.assessment?.risk ?? .unknown)).frame(width: 62, height: 62)
                    .background(Theme.color(incident.assessment?.risk ?? .unknown).opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 10) {
                    Text(incident.videoFinding == nil ? "Warning" : (incident.assessment?.readerTitle ?? "Warning")).font(.system(size: 26, weight: .semibold)).tracking(-0.5)
                    Text(incident.assessment?.readerExplanation ?? "Please check with someone you trust before acting on this message.")
                        .font(.system(size: 14)).foregroundStyle(Theme.muted).lineSpacing(4)
                }
                Text(incident.item.isTest ? "Checked at your request" : "Seen in \(incident.item.source)").font(.system(size: 10)).foregroundStyle(Theme.muted)
                Divider()
                NextSteps(steps: incident.assessment?.readerNextSteps ?? ["Do not send money or share login codes yet.", "Check with the person using a number you already trust."])
                Button("View message and ask for help") {
                    state.tab = "Activity"; state.selectedIncident = incident
                    AppDelegate.shared?.showMainWindow()
                }.buttonStyle(SolidButton()).frame(maxWidth: .infinity)
                Text("Sentinel has not blocked this message or stopped a payment.").font(.system(size: 10)).foregroundStyle(Theme.muted)
            }.padding(28).padding(.top, 12)
        }.background(.white).foregroundStyle(Theme.ink).preferredColorScheme(.light)
    }
}
