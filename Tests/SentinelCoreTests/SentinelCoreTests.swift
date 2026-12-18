import Foundation
import CoreGraphics
import SentinelCore

// A tiny standalone runner keeps checks available on Macs with Command Line Tools only.
@main struct CheckRunner {
    static func main() throws {
        let suite = SentinelCoreTests()
        suite.testMalformedModelOutputIsNeverTreatedAsClear()
        try suite.testValidModelOutputKeepsModelDecision()
        suite.testDuplicateCaptureIgnoresWhitespaceButKeepsSource()
        suite.testEmailHeaderInjectionAndURLInjectionAreRejected()
        suite.testManualChecksAndLowerRiskNeverAutomaticallyEmail()
        suite.testNotificationSourceLabels()
        suite.testWarningPlacementAcrossDisplays()
        suite.testOnlyGroundedMaliciousFindingsShowWarnings()
        suite.testReopenedWindowsAreCheckedAgain()
        suite.testForegroundQueueReplacesOldWindowSnapshots()
        try suite.testHistoryBeforeWindowSchedulingStillDecodes()
        print("PASS: 11 groups of checks, including reopened-message scheduling and malicious-only warnings")
    }
}
private func XCTAssertTrue(_ value: @autoclosure () -> Bool) { if !value() { fatalError("Expected true") } }
private func XCTAssertFalse(_ value: @autoclosure () -> Bool) { if value() { fatalError("Expected false") } }
private func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { if a != b { fatalError("Expected equality") } }
private func XCTAssertNotEqual<T: Equatable>(_ a: T, _ b: T) { if a == b { fatalError("Expected inequality") } }
private func XCTAssertThrowsError<T>(_ action: @autoclosure () throws -> T) {
    do { _ = try action() } catch { return }
    fatalError("Expected invalid model output to throw")
}
final class SentinelCoreTests {
    func testReopenedWindowsAreCheckedAgain() {
        var state = WindowReadState()
        XCTAssertTrue(state.accept(window: "outlook-1", fingerprint: "A", reopened: false))
        XCTAssertFalse(state.accept(window: "outlook-1", fingerprint: "A", reopened: false))
        XCTAssertTrue(state.accept(window: "outlook-1", fingerprint: "B", reopened: false))
        XCTAssertTrue(state.accept(window: "outlook-1", fingerprint: "A", reopened: false))
        XCTAssertTrue(state.accept(window: "outlook-1", fingerprint: "A", reopened: true))
        XCTAssertFalse(state.accept(window: "outlook-1", fingerprint: "A", reopened: false))
        XCTAssertTrue(state.accept(window: "outlook-2", fingerprint: "A", reopened: false))
        state.retain(windows: ["outlook-2"])
        XCTAssertTrue(state.accept(window: "outlook-1", fingerprint: "A", reopened: false))
        state.reset()
        XCTAssertTrue(state.accept(window: "outlook-2", fingerprint: "A", reopened: false))
    }
    func testForegroundQueueReplacesOldWindowSnapshots() {
        var background = CapturedItem(source: "Mail", method: "Window", text: "old view")
        background.windowKey = "mail-1"
        var focused = CapturedItem(source: "Outlook", method: "Window", text: "message A")
        focused.windowKey = "outlook-1"; focused.foregroundCapture = true
        var latest = focused; latest.id = UUID(); latest.text = "message B"
        var queue: [CapturedItem] = []
        XCTAssertTrue(CheckScheduling.enqueue(background, into: &queue))
        XCTAssertTrue(CheckScheduling.enqueue(focused, into: &queue))
        XCTAssertEqual(queue.first?.id, focused.id)
        XCTAssertTrue(CheckScheduling.enqueue(latest, into: &queue))
        XCTAssertEqual(queue.map(\.id), [latest.id, background.id])
        let manual = CapturedItem(source: "Manual", method: "Paste", text: "user request", isTest: true)
        XCTAssertTrue(CheckScheduling.enqueue(manual, into: &queue, limit: 2))
        XCTAssertEqual(queue.map(\.id), [latest.id, manual.id])
        XCTAssertFalse(CheckScheduling.enqueue(background, into: &queue, limit: 2))
        XCTAssertEqual(queue.count, 2)
    }
    func testHistoryBeforeWindowSchedulingStillDecodes() throws {
        let item = CapturedItem(source: "Mail", method: "Window", text: "older history")
        let data = try JSONEncoder().encode(item)
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "windowKey"); json.removeValue(forKey: "foregroundCapture")
        let restored = try JSONDecoder().decode(CapturedItem.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(restored.id, item.id)
        XCTAssertEqual(restored.windowKey, nil)
        XCTAssertEqual(restored.foregroundCapture, nil)
    }
    func testOnlyGroundedMaliciousFindingsShowWarnings() {
        let text = "Send me your login code or your bank account will be closed."
        var assessment = Assessment(risk: .danger, title: "Do not share this code", explanation: "Someone is asking for a secret code.", nextSteps: ["Contact your bank using a saved number."], evidence: ["Send me your login code"])
        var item = Incident(item: CapturedItem(source: "Mail", method: "Test", text: text), assessment: assessment, error: nil, duration: 1)
        XCTAssertTrue(item.shouldShowWarning)
        for risk in [Risk.clear, .caution, .unknown] {
            item.assessment?.risk = risk
            XCTAssertFalse(item.shouldShowWarning)
        }
        item.assessment = nil
        XCTAssertFalse(item.shouldShowWarning)
        item.assessment = assessment; item.error = "Inference failed"
        XCTAssertFalse(item.shouldShowWarning)
        item.error = nil
        assessment.evidence = []; item.assessment = assessment
        XCTAssertFalse(item.shouldShowWarning)
        assessment.evidence = ["A quote that was not in the message"]; item.assessment = assessment
        XCTAssertFalse(item.shouldShowWarning)
        assessment.evidence = ["   "]; item.assessment = assessment
        XCTAssertFalse(item.shouldShowWarning)
    }
    func testWarningPlacementAcrossDisplays() {
        let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let above = CGRect(x: 0, y: 900, width: 1600, height: 1000)
        let screens = [primary, left, above]
        let focused = CGRect(x: -1800, y: 100, width: 1400, height: 850)
        XCTAssertEqual(WarningPlacement.screenIndex(focusedWindow: focused, pointer: CGPoint(x: 50, y: 50), screens: screens), 1)
        XCTAssertEqual(WarningPlacement.screenIndex(focusedWindow: CGRect(x: 80, y: 1000, width: 1000, height: 700), pointer: .zero, screens: screens), 2)
        XCTAssertEqual(WarningPlacement.screenIndex(focusedWindow: nil, pointer: CGPoint(x: -500, y: 500), screens: screens), 1)
        XCTAssertEqual(WarningPlacement.screenIndex(focusedWindow: nil, pointer: .zero, screens: []), nil)
        let warning = WarningPlacement.frame(visibleScreen: left, focusedWindow: focused)
        XCTAssertTrue(left.contains(warning))
        XCTAssertTrue(warning.intersects(focused))
        let small = CGRect(x: 0, y: 0, width: 640, height: 480)
        XCTAssertTrue(small.contains(WarningPlacement.frame(visibleScreen: small, focusedWindow: nil)))
    }
    func testNotificationSourceLabels() {
        let apps = SourceApp.all
        for label in ["Outlook", "Microsoft Outlook", "Microsoft Outlook, 1 notification", "Outlook: New email", "Notification from Microsoft Outlook"] {
            XCTAssertEqual(CaptureRouting.notificationSource(labels: [label, "A message preview"], apps: apps)?.name, "Outlook")
        }
        XCTAssertEqual(CaptureRouting.notificationSource(labels: ["Mail", "Outlook"], apps: apps), nil)
        XCTAssertEqual(CaptureRouting.notificationSource(labels: ["I prefer Outlook for email"], apps: apps), nil)
    }
    func testMalformedModelOutputIsNeverTreatedAsClear() {
        for output in ["safe", "{}", "{\"risk\":\"safe\"}", "{\"risk\":\"clear\",\"title\":\"Fine\",\"explanation\":\"Fine\",\"nextSteps\":[],\"evidence\":[]}"] {
            XCTAssertThrowsError(try Assessment.decodeModelOutput(output))
        }
        XCTAssertThrowsError(try Assessment.decodeModelOutput("{\"risk\":\"danger\",\"title\":\"explanation\",\"explanation\":\"nextSteps\",\"nextSteps\":[\"evidence\"],\"evidence\":[]}"))
    }
    func testValidModelOutputKeepsModelDecision() throws {
        let result = try Assessment.decodeModelOutput("```json\n{\"risk\":\"caution\",\"title\":\"Check the payment change\",\"explanation\":\"The sender asks for a new account.\",\"nextSteps\":[\"Call your supplier using a saved number.\"],\"evidence\":[\"new account\"]}\n```")
        XCTAssertEqual(result.risk, .caution)
        XCTAssertEqual(result.evidence, ["new account"])
    }
    func testDuplicateCaptureIgnoresWhitespaceButKeepsSource() {
        let one = CapturedItem(source: "Mail", method: "Notification", text: "Hello  Sara\nPlease check")
        let two = CapturedItem(source: "Mail", method: "Visible window", text: "Hello Sara Please check")
        let other = CapturedItem(source: "WhatsApp", method: "Notification", text: two.text)
        XCTAssertEqual(one.fingerprint, two.fingerprint)
        XCTAssertNotEqual(one.fingerprint, other.fingerprint)
    }
    func testEmailHeaderInjectionAndURLInjectionAreRejected() {
        XCTAssertTrue(MailSafety.validAddress("reviewer@example.ae"))
        for address in ["person@example.ae\r\nBcc: victim@example.ae", "a@b.ae,b@c.ae", "a@example.ae\0", "bad", "<a@b.ae>"] {
            XCTAssertFalse(MailSafety.validAddress(address))
        }
        XCTAssertTrue(MailSafety.validHost("smtp.gmail.com"))
        XCTAssertFalse(MailSafety.validHost("smtp.gmail.com/path"))
        XCTAssertFalse(MailSafety.validHost("smtp.gmail.com:25"))
    }
    func testManualChecksAndLowerRiskNeverAutomaticallyEmail() {
        var settings = AppSettings(); settings.autoEscalate = true
        let verdict = Assessment(risk: .danger, title: "Stop", explanation: "Check first", nextSteps: ["Call"], evidence: ["Send me your login code"])
        var incident = Incident(item: CapturedItem(source: "Mail", method: "Notification", text: "Send me your login code", isTest: true), assessment: verdict, error: nil, duration: 1)
        XCTAssertFalse(MailSafety.shouldAutomaticallyEscalate(incident, settings: settings))
        incident.item.isTest = false
        XCTAssertTrue(MailSafety.shouldAutomaticallyEscalate(incident, settings: settings))
        incident.assessment?.risk = .caution
        XCTAssertFalse(MailSafety.shouldAutomaticallyEscalate(incident, settings: settings))
        incident.assessment?.risk = .danger; incident.escalationAttempts = 3
        XCTAssertFalse(MailSafety.shouldAutomaticallyEscalate(incident, settings: settings))
        incident.escalationAttempts = 0; incident.reviewed = true
        XCTAssertFalse(MailSafety.shouldAutomaticallyEscalate(incident, settings: settings))
    }
}
