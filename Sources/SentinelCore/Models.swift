import Foundation
import CryptoKit

public enum Risk: String, Codable, CaseIterable {
    case clear, caution, danger, unknown
    public var label: String {
        switch self {
        case .clear: return "No clear warning signs"
        case .caution: return "Check before you act"
        case .danger: return "Stop and check"
        case .unknown: return "Needs a closer look"
        }
    }
    public var needsAttention: Bool { self != .clear }
}

public struct Assessment: Codable, Equatable {
    public var risk: Risk
    public var title: String
    public var explanation: String
    public var nextSteps: [String]
    public var evidence: [String]

    public init(risk: Risk, title: String, explanation: String, nextSteps: [String], evidence: [String]) {
        self.risk = risk; self.title = title; self.explanation = explanation
        self.nextSteps = nextSteps; self.evidence = evidence
    }

    public static func decodeModelOutput(_ text: String) throws -> Assessment {
        // Output framing only. This never classifies the input or invents a verdict.
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else {
            throw SentinelError.message("The AI did not return a complete answer. Try checking this message again.")
        }
        let result = try JSONDecoder().decode(Assessment.self, from: Data(text[start...end].utf8))
        guard !result.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !result.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (1...5).contains(result.nextSteps.count), result.evidence.count <= 5,
              result.title.count <= 160, result.explanation.count <= 1800,
              result.nextSteps.allSatisfy({ !$0.isEmpty && $0.count <= 500 }) else {
            throw SentinelError.message("The AI answer was incomplete. This message has not been cleared.")
        }
        let fields = Set(["risk", "title", "explanation", "nextsteps", "evidence"])
        let prose = [result.title, result.explanation] + result.nextSteps
        guard prose.allSatisfy({ !fields.contains($0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) }) else {
            throw SentinelError.message("The AI returned field names instead of an assessment. This message was not checked.")
        }
        return result
    }

    /// Gemma supplies the classification; the application requires evidence from the actual input.
    public func isGroundedMaliciousFinding(in text: String) -> Bool {
        risk == .danger && evidence.contains { quote in
            !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.contains(quote)
        }
    }
}

public struct CapturedItem: Codable, Identifiable, Equatable {
    public var id: UUID = UUID()
    public var date: Date = Date()
    public var source: String
    public var method: String
    public var text: String
    public var isTest: Bool = false
    // Optional for compatibility with history saved by earlier releases.
    public var windowKey: String?
    public var foregroundCapture: Bool?
    public init(source: String, method: String, text: String, isTest: Bool = false) {
        self.source = source; self.method = method; self.text = text; self.isTest = isTest
    }
    public var fingerprint: String {
        let normalized = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return SHA256.hash(data: Data("\(source)|\(normalized)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public struct Incident: Codable, Identifiable {
    public var id: UUID
    public var item: CapturedItem
    public var assessment: Assessment?
    public var error: String?
    public var duration: Double
    public var reviewed = false
    public var escalation = "Not sent"
    public var escalationAttempts = 0
    public var retryAfter: Date?
    public var videoFinding: VideoFinding?
    public init(item: CapturedItem, assessment: Assessment?, error: String?, duration: Double) {
        self.id = item.id; self.item = item; self.assessment = assessment
        self.error = error; self.duration = duration
    }
    public var shouldShowWarning: Bool {
        if let videoFinding { return error == nil && videoFinding.shouldWarn }
        return error == nil && (assessment?.isGroundedMaliciousFinding(in: item.text) ?? false)
    }
}

public struct SourceApp: Identifiable, Hashable {
    public let id: String
    public let name: String
    public let icon: String
    public let aliases: [String]
    public func matches(bundleID: String) -> Bool {
        id == bundleID || (id == "ru.keepcoder.Telegram" && bundleID == "com.tdesktop.Telegram")
    }
    public static let all: [SourceApp] = [
        .init(id: "net.whatsapp.WhatsApp", name: "WhatsApp", icon: "message.fill", aliases: ["WhatsApp"]),
        .init(id: "com.apple.MobileSMS", name: "Messages", icon: "bubble.left.and.bubble.right.fill", aliases: ["Messages"]),
        .init(id: "com.apple.mail", name: "Mail", icon: "envelope.fill", aliases: ["Mail"]),
        .init(id: "com.microsoft.Outlook", name: "Outlook", icon: "envelope.badge.fill", aliases: ["Outlook", "Microsoft Outlook"]),
        .init(id: "ru.keepcoder.Telegram", name: "Telegram", icon: "paperplane.fill", aliases: ["Telegram"]),
        .init(id: "com.tinyspeck.slackmacgap", name: "Slack", icon: "number", aliases: ["Slack"])
    ]
}

public struct AppSettings: Codable {
    public var watchAtLaunch = false
    public var enabledApps = SourceApp.all.map(\.id)
    public var readNotifications = true
    public var readVisibleWindows = true
    public var useOCR = false
    public var showWarnings = true
    public var reviewerName = ""
    public var reviewerEmail = ""
    public var senderEmail = ""
    public var smtpHost = "smtp.gmail.com"
    public var smtpPort = 465
    public var smtpUsername = ""
    public var autoEscalate = false
    public var includeOriginal = false
    public var retentionDays = 7
    public var checkVideos: Bool?
    public init() {}
}

public enum CaptureRouting {
    // Recognize an app's notification label, not the message's threat level.
    public static func notificationSource(labels: [String], apps: [SourceApp]) -> SourceApp? {
        let matches = apps.filter { app in
            labels.contains { label in
                let value = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return app.aliases.contains { alias in
                    let name = alias.lowercased()
                    return value == name || [",", ":", " ·", " •", " notification"].contains { value.hasPrefix(name + $0) }
                        || value.hasPrefix("notification from " + name + ",") || value == "notification from " + name
                }
            }
        }
        return matches.count == 1 ? matches.first : nil
    }
}

public enum SentinelError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}

public enum MailSafety {
    public static func validAddress(_ value: String) -> Bool {
        guard value.count <= 254, !value.contains(where: { $0.isWhitespace || $0.isNewline }),
              !value.contains("<"), !value.contains(">"), !value.contains(","), !value.contains("\""),
              !value.contains("\\"), !value.contains(":"), !value.contains(";"), !value.contains("\0") else { return false }
        let pieces = value.split(separator: "@", omittingEmptySubsequences: false)
        return pieces.count == 2 && !pieces[0].isEmpty && pieces[1].contains(".") && !pieces[1].hasPrefix(".")
    }
    public static func validHost(_ value: String) -> Bool {
        !value.isEmpty && value.count < 254 && value.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || $0 == "." || $0 == "-"
        }
    }
    public static func shouldAutomaticallyEscalate(_ incident: Incident, settings: AppSettings) -> Bool {
        settings.autoEscalate && !incident.item.isTest && !incident.reviewed &&
        incident.shouldShowWarning && incident.escalation != "Sent" && incident.escalationAttempts < 3
    }
}
