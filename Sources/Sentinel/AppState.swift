import SwiftUI
import AppKit
import ServiceManagement
import SentinelCore
import OSLog

@MainActor final class AppState: ObservableObject {
    @Published var tab = "Overview"
    @Published var settings = AppSettings() {
        didSet {
            if initialized {
                saveSettings()
                if settings.retentionDays != oldValue.retentionDays { pruneHistory() }
                if settings.checkVideos != oldValue.checkVideos || settings.enabledApps != oldValue.enabledApps {
                    videoTask?.cancel(); videoMonitor.stop()
                    if monitoring, settings.checkVideos != false { beginVideoWatching() }
                }
            }
        }
    }
    @Published var incidents: [Incident] = []
    @Published var modelStatus = "Getting ready…"
    @Published var modelReady = false
    @Published var modelLoading = false
    @Published var modelBackend = ""
    @Published var monitoring = false
    @Published var busy = false
    @Published var queueCount = 0
    @Published var droppedItems = 0
    @Published var errorMessage: String?
    @Published var notificationStatus = "Start watching to check access"
    @Published var windowStatus = "Start watching to check access"
    @Published var accessibilityAllowed = CaptureService.accessibilityAllowed
    @Published var screenAllowed = CaptureService.screenAllowed
    @Published var checkingCaptureAccess = false
    @Published var captureAccessDetail = ""
    @Published var lastCapture: Date?
    @Published var selectedIncident: Incident?
    @Published var passwordSaved = false
    @Published var sendingIDs: Set<UUID> = []
    @Published var loginEnabled = SMAppService.mainApp.status == .enabled
    let gemma = GemmaService()
    private let capture = CaptureService()
    private let readEvents = AppReadEvents()
    private let escalation = EscalationService()
    private let store = LocalStore()
    private var initialized = false
    private var watchTask: Task<Void, Never>?
    private var videoTask: Task<Void, Never>?
    private let videoMonitor = VideoMonitor()
    private var processingTask: Task<Void, Never>?
    private var queue: [CapturedItem] = []
    private let warningPresenter = WarningPresenter()
    private var monitoringActivity: NSObjectProtocol?
    private let warningLogger = Logger(subsystem: "ae.sentinel.desktop", category: "WarningPipeline")

    var attention: [Incident] { incidents.filter { !$0.reviewed && ($0.assessment?.risk.needsAttention ?? true) } }
    var sentCount: Int { incidents.filter { $0.escalation == "Sent" }.count }
    var captureEnabled: Bool { settings.readNotifications || settings.readVisibleWindows || settings.useOCR }
    var captureAccessReady: Bool {
        ((settings.readNotifications || settings.readVisibleWindows) && accessibilityAllowed) || (settings.useOCR && screenAllowed)
    }

    func bootstrap() async {
        do {
            settings = try store.loadSettings()
            try store.unlock()
            incidents = try store.loadIncidents()
            for i in incidents.indices where incidents[i].escalation == "Sending…" {
                incidents[i].escalation = "Delivery interrupted — check with reviewer before retrying"
                incidents[i].retryAfter = nil
            }
            passwordSaved = try SecureStore.read("smtp-password")?.isEmpty == false
        } catch { errorMessage = error.localizedDescription }
        initialized = true
        pruneHistory()
        await loadModel()
        if settings.watchAtLaunch && modelReady { startWatching() }
    }

    func loadModel() async {
        guard !modelLoading else { return }
        modelLoading = true; modelStatus = "Getting ready to check messages…"
        defer { modelLoading = false }
        do {
            modelBackend = try await gemma.load()
            modelReady = true; modelStatus = "Ready to check messages"
        } catch {
            modelReady = false; modelStatus = "Sentinel needs attention"; errorMessage = "Sentinel could not get ready. Try again. If this continues, ask someone to help with the app."
        }
    }
    func startWatching() {
        guard !checkingCaptureAccess, !monitoring else { return }
        guard modelReady, captureEnabled, !settings.enabledApps.isEmpty else {
            errorMessage = "Wait until Sentinel is ready, then choose the apps to read in Settings."; return
        }
        Task {
            await verifyCaptureAccess()
            guard captureAccessReady else {
                errorMessage = "Allow message reading in Settings, then try Start watching again."
                return
            }
            errorMessage = nil
            beginWatching()
        }
    }
    private func beginWatching() {
        if monitoringActivity == nil {
            monitoringActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                reason: "Check selected messages and show warnings while Sentinel is in the background")
        }
        monitoring = true; settings.watchAtLaunch = true
        beginVideoWatching()
        readEvents.start { [weak self] pid in
            guard let self, self.monitoring else { return }
            Task { await self.capture.requestRecheck(pid: pid) }
        }
        watchTask?.cancel()
        watchTask = Task { [weak self] in
            guard let self else { return }
            await self.capture.resetBaseline()
            while !Task.isCancelled {
                self.readEvents.update(pids: Set(CaptureService.selectedApplications(settings: self.settings).map(\.processIdentifier)))
                let report = await self.capture.scan(settings: self.settings)
                guard !Task.isCancelled, self.monitoring else { break }
                self.notificationStatus = report.notificationStatus; self.windowStatus = report.windowStatus
                for item in report.items { self.enqueue(item) }
                await self.retryPendingEmails()
                self.pruneHistory()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    private func beginVideoWatching() {
        videoTask?.cancel()
        guard VideoMonitor.available else { return }
        videoTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.monitoring {
                if let incident = await self.videoMonitor.check(settings: self.settings, screenAllowed: self.screenAllowed), !Task.isCancelled, self.monitoring {
                    self.incidents.insert(incident, at: 0); self.pruneHistory(); self.saveHistory()
                    if self.settings.showWarnings { self.showWarning(incident) }
                    if MailSafety.shouldAutomaticallyEscalate(incident, settings: self.settings) { await self.sendIncident(incident.id) }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    func pauseWatching() {
        videoTask?.cancel(); videoTask = nil; videoMonitor.stop()
        readEvents.stop()
        endMonitoringActivity()
        monitoring = false; settings.watchAtLaunch = false; watchTask?.cancel(); watchTask = nil
        queue.removeAll { !$0.isTest }; queueCount = queue.count
        notificationStatus = "Paused"; windowStatus = "Paused"
    }
    func shutdown() { videoTask?.cancel(); videoMonitor.stop(); QwenHelper.shared.stop(); readEvents.stop(); watchTask?.cancel(); endMonitoringActivity(); warningPresenter.dismissAll() }
    private func endMonitoringActivity() {
        if let activity = monitoringActivity { ProcessInfo.processInfo.endActivity(activity); monitoringActivity = nil }
    }
    private func enqueue(_ incoming: CapturedItem) {
        var item = incoming
        if item.text.count > 9000 {
            item.text = String(item.text.prefix(9000)); item.method += " · first 9,000 characters"
        }
        guard modelReady else { errorMessage = "Sentinel is not ready yet. Please wait and try again."; return }
        guard CheckScheduling.enqueue(item, into: &queue) else { droppedItems += 1; return }
        queueCount = queue.count; lastCapture = Date()
        guard processingTask == nil else { return }
        processingTask = Task { [weak self] in await self?.processQueue() }
    }
    private func processQueue() async {
        let inferenceActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Finish a requested message check and show its warning")
        busy = true
        defer {
            ProcessInfo.processInfo.endActivity(inferenceActivity)
            busy = false; processingTask = nil
        }
        while !queue.isEmpty {
            let item = queue.removeFirst(); queueCount = queue.count
            let start = Date()
            let queueWait = max(0, start.timeIntervalSince(item.date))
            var incident: Incident
            do {
                let assessment = try await gemma.analyze(item)
                incident = Incident(item: item, assessment: assessment, error: nil, duration: Date().timeIntervalSince(start))
            } catch {
                incident = Incident(item: item, assessment: nil, error: "This message was not checked. " + error.localizedDescription, duration: Date().timeIntervalSince(start))
            }
            incidents.insert(incident, at: 0); pruneHistory(); saveHistory()
            warningLogger.notice("AI check finished; elapsedSeconds=\(incident.duration), queueWaitSeconds=\(queueWait), maliciousFinding=\(incident.shouldShowWarning), warningsEnabled=\(self.settings.showWarnings), monitoring=\(self.monitoring), manualCheck=\(item.isTest)")
            if settings.showWarnings && incident.shouldShowWarning && (monitoring || item.isTest) {
                showWarning(incident)
            }
            if MailSafety.shouldAutomaticallyEscalate(incident, settings: settings) { await sendIncident(incident.id) }
        }
    }
    func markReviewed(_ id: UUID) {
        guard let i = incidents.firstIndex(where: { $0.id == id }) else { return }
        incidents[i].reviewed = true; incidents[i].retryAfter = nil; saveHistory()
        warningPresenter.dismiss(id)
        if selectedIncident?.id == id { selectedIncident = incidents[i] }
    }
    func sendIncident(_ id: UUID) async {
        guard !sendingIDs.contains(id), let index = incidents.firstIndex(where: { $0.id == id }), incidents[index].escalation != "Sent" else { return }
        sendingIDs.insert(id)
        incidents[index].escalation = "Sending…"; incidents[index].escalationAttempts += 1
        let current = incidents[index]; let currentSettings = settings
        saveHistory()
        do {
            try await escalation.send(current, settings: currentSettings)
            if let i = incidents.firstIndex(where: { $0.id == id }) {
                incidents[i].escalation = "Sent"; incidents[i].retryAfter = nil
            }
        } catch {
            if let i = incidents.firstIndex(where: { $0.id == id }) {
                incidents[i].escalation = "Not sent — " + error.localizedDescription
                incidents[i].retryAfter = current.escalationAttempts < 3 && !current.item.isTest ? Date().addingTimeInterval(120) : nil
            }
            errorMessage = error.localizedDescription
        }
        sendingIDs.remove(id); saveHistory()
        if selectedIncident?.id == id { selectedIncident = incidents.first(where: { $0.id == id }) }
    }
    private func retryPendingEmails() async {
        let ids = incidents.filter {
            MailSafety.shouldAutomaticallyEscalate($0, settings: settings) && ($0.retryAfter.map { $0 < Date() } ?? false)
        }.map(\.id)
        for id in ids { await sendIncident(id) }
    }
    func savePassword(_ password: String) {
        guard !password.isEmpty else { return }
        do { try SecureStore.write(Data(password.utf8), account: "smtp-password"); passwordSaved = true }
        catch { errorMessage = error.localizedDescription }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginEnabled = SMAppService.mainApp.status == .enabled
        } catch { errorMessage = "Could not change start-at-login: " + error.localizedDescription }
    }
    func toggleSource(_ id: String) {
        if settings.enabledApps.contains(id) { settings.enabledApps.removeAll { $0 == id } }
        else { settings.enabledApps.append(id) }
    }
    func refreshPermissions() {
        warningLogger.notice("Permission refresh requested; no warning presentation is called by this action")
        Task { await verifyCaptureAccess() }
    }
    private func verifyCaptureAccess() async {
        checkingCaptureAccess = true
        defer { checkingCaptureAccess = false }
        let report = await capture.checkAccess(settings: settings, probeScreen: settings.useOCR)
        accessibilityAllowed = report.accessibility
        screenAllowed = report.screen
        captureAccessDetail = report.detail
    }
    func clearHistory() {
        incidents.removeAll(); selectedIncident = nil; saveHistory()
        warningPresenter.dismissAll()
    }
    private func pruneHistory() {
        let cutoff = Date().addingTimeInterval(-Double(settings.retentionDays) * 86400)
        let retained = Array(incidents.filter { $0.item.date > cutoff }.prefix(300))
        if retained.count != incidents.count {
            incidents = retained
            if initialized { saveHistory() }
        }
    }
    private func saveSettings() {
        do { try store.saveSettings(settings) } catch { errorMessage = error.localizedDescription }
    }
    private func saveHistory() {
        do { try store.saveIncidents(incidents) } catch { errorMessage = error.localizedDescription }
    }
    func showWarning(_ incident: Incident) {
        guard incident.shouldShowWarning else { return }
        warningPresenter.show(incident, state: self)
    }
}
