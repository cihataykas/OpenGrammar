import Foundation

/// Spelling rules without exceptions that the model does not always follow.
enum TurkishRules {
    /// Names of languages take their endings without an apostrophe: "İngilizceye".
    private static let languages = [
        "Türkçe", "İngilizce", "Almanca", "Fransızca", "İspanyolca", "İtalyanca", "Portekizce",
        "Rusça", "Arapça", "Farsça", "Kürtçe", "Yunanca", "Japonca", "Çince", "Korece",
        "Felemenkçe", "Ukraynaca", "Lehçe", "Latince", "Azerice", "Osmanlıca",
    ]

    private static let apostrophe = try! NSRegularExpression(
        pattern: "\\b(\(languages.joined(separator: "|")))['’](?=\\p{Ll})")
    private static let title = try! NSRegularExpression(pattern: "\\b([Üü])nvan")

    static func apply(to text: String) -> String {
        guard text.contains("'") || text.contains("’") || text.contains("nvan") else { return text }
        let all = { (text: String) in NSRange(location: 0, length: (text as NSString).length) }
        var result = apostrophe.stringByReplacingMatches(in: text, range: all(text), withTemplate: "$1")
        for match in title.matches(in: result, range: all(result)).reversed() {
            let range = Range(match.range(at: 1), in: result)!
            result.replaceSubrange(range, with: result[range] == "Ü" ? "U" : "u")
        }
        return result
    }
}
