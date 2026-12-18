import Foundation
import SentinelCore

actor EscalationService {
    func send(_ incident: Incident, settings: AppSettings) async throws {
        guard MailSafety.validAddress(settings.reviewerEmail), MailSafety.validAddress(settings.senderEmail),
              MailSafety.validHost(settings.smtpHost), [465, 587].contains(settings.smtpPort),
              !settings.smtpUsername.isEmpty, !settings.smtpUsername.contains(where: \.isNewline),
              !settings.smtpUsername.contains("\0") else {
            throw SentinelError.message("Add a valid reviewer email, sender email, mail server, and sign-in name in Settings.")
        }
        guard let passwordData = try SecureStore.read("smtp-password"),
              let password = String(data: passwordData, encoding: .utf8), !password.isEmpty else {
            throw SentinelError.message("Save your email app password in Settings before sending.")
        }
        let assessment = incident.assessment
        var body = """
        Sentinel review request
        \(incident.item.isTest ? "TEST MESSAGE — this is a test of Sentinel.\n" : "")
        App: \(incident.item.source)
        Read from: \(incident.item.method)
        Time: \(incident.item.date.formatted(date: .abbreviated, time: .shortened))
        Reference: \(incident.id.uuidString)

        \(assessment?.readerTitle ?? "This message needs a review")
        \(assessment?.readerExplanation ?? "Sentinel could not finish checking this message.")

        What to do next:
        \((assessment?.readerNextSteps ?? ["Contact the person using a phone number you already trust."]).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))

        Please contact the person using this Mac to confirm the next action.
        Sentinel can make mistakes. Confirm who sent the message before acting on it.
        """
        if settings.includeOriginal { body += "\n\nOriginal captured text (untrusted):\n" + String(incident.item.text.prefix(10000)) }
        // Model output is body text only. It cannot choose recipients, headers, URLs or commands.
        let base64 = Array(Data(body.utf8).base64EncodedString())
        let encodedBody = stride(from: 0, to: base64.count, by: 76).map {
            String(base64[$0..<min($0 + 76, base64.count)])
        }.joined(separator: "\n")
        let message = """
        From: \(settings.senderEmail)
        To: \(settings.reviewerEmail)
        Subject: \(incident.item.isTest ? "[TEST] " : "")Sentinel - please review a message
        MIME-Version: 1.0
        Content-Type: text/plain; charset=UTF-8
        Content-Transfer-Encoding: base64
        Message-ID: <\(UUID().uuidString)@sentinel.local>

        \(encodedBody)
        """.replacingOccurrences(of: "\n", with: "\r\n")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("sentinel-mail-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let bodyURL = directory.appendingPathComponent("message.eml")
        try Data(message.utf8).write(to: bodyURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: bodyURL.path)
        func quote(_ value: String) -> String {
            value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\r", with: "\\r").replacingOccurrences(of: "\n", with: "\\n")
        }
        let protocolName = settings.smtpPort == 465 ? "smtps" : "smtp"
        let config = """
        url = "\(protocolName)://\(settings.smtpHost):\(settings.smtpPort)"
        ssl-reqd
        user = "\(quote(settings.smtpUsername + ":" + password))"
        mail-from = "\(quote(settings.senderEmail))"
        mail-rcpt = "\(quote(settings.reviewerEmail))"
        upload-file = "\(quote(bodyURL.path))"
        connect-timeout = 15
        max-time = 45
        silent
        show-error
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = ["--disable", "--config", "-"] // Ignore a user's unrelated .curlrc settings.
        let input = Pipe()
        process.standardInput = input; process.standardError = FileHandle.nullDevice; process.standardOutput = FileHandle.nullDevice
        try process.run()
        // Credentials are provided through an anonymous pipe, never command-line arguments or a config file.
        try input.fileHandleForWriting.write(contentsOf: Data(config.utf8))
        try input.fileHandleForWriting.close()
        let status = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            DispatchQueue.global(qos: .utility).async { process.waitUntilExit(); continuation.resume(returning: process.terminationStatus) }
        }
        guard status == 0 else {
            // Do not surface raw curl output: server text may contain private account information.
            throw SentinelError.message("Email was not sent (delivery code \(status)). Check the mail settings and app password. Sentinel will show the failed delivery.")
        }
    }
}
