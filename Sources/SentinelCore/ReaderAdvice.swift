import Foundation

/// Presentation only. The model's risk and grounding evidence remain unchanged.
/// If generated advice repeats quantities, show neutral advice instead of repeating them.
public enum ReaderAdvice {
    private static let quantityWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
        "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety", "hundred", "thousand",
        "million", "billion", "trillion", "first", "second", "third", "fourth", "fifth", "half", "quarter",
        "dozen", "percent", "percentage", "aed", "dirham", "dirhams", "dollar", "dollars", "usd",
        "eur", "euro", "euros", "gbp", "pound", "pounds", "minutes", "hours", "days", "weeks",
        "months", "years", "today", "tomorrow", "tonight", "noon", "midnight"
    ]
    private static func usable(_ text: String) -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !text.contains(where: { $0.isNumber || "$€£¥%٪".contains($0) }) else { return false }
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        return quantityWords.isDisjoint(with: words)
    }
    public static func title(_ assessment: Assessment) -> String {
        if usable(assessment.title) { return assessment.title }
        switch assessment.risk {
        case .danger: return "Pause before you act"
        case .caution: return "Ask someone you trust"
        case .clear: return "No clear warning signs"
        case .unknown: return "This message needs another look"
        }
    }
    public static func explanation(_ assessment: Assessment) -> String {
        if usable(assessment.explanation) { return assessment.explanation }
        switch assessment.risk {
        case .danger: return "This message may be trying to trick you. Check who sent it before sending money or sharing private information."
        case .caution: return "Something in this message needs checking. Ask someone you trust before acting on it."
        case .clear: return "No clear warning signs were found. Continue with your usual care."
        case .unknown: return "Sentinel could not read enough to check this message. Open it and try again."
        }
    }
    public static func nextSteps(_ assessment: Assessment) -> [String] {
        if !assessment.nextSteps.isEmpty, assessment.nextSteps.allSatisfy(usable) { return assessment.nextSteps }
        if assessment.risk == .clear { return ["Continue with your usual care.", "Ask someone you trust if anything feels wrong."] }
        return ["Pause before sending money or sharing passwords or login codes.",
                "Contact the sender using a phone number you already trust.",
                "Ask your assigned helper if you are unsure."]
    }
}

public extension Assessment {
    var readerTitle: String { ReaderAdvice.title(self) }
    var readerExplanation: String { ReaderAdvice.explanation(self) }
    var readerNextSteps: [String] { ReaderAdvice.nextSteps(self) }
}
