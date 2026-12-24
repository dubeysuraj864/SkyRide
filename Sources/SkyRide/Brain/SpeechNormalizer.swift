import Foundation

/// Normalizes speech-recognition artifacts, Indian/Hinglish/accented homophones,
/// spelled-out numbers, and mid-sentence self-corrections before intent parsing.
enum SpeechNormalizer {
    private static let phraseReplacements: [(String, String)] = [
        ("get hub", "github"),
        ("git hub", "github"),
        ("ex code", "xcode"),
        ("x code", "xcode"),
        ("apple xcode", "xcode"),
        ("what's app desktop", "whatsapp"),
        ("whats app desktop", "whatsapp"),
        ("whatsapp desktop", "whatsapp"),
        ("what's app", "whatsapp"),
        ("whats app", "whatsapp"),
        ("anti gravity ide", "antigravity"),
        ("anti gravity", "antigravity"),
        ("e q mac", "eqmac"),
        ("eq mac", "eqmac"),
        ("e queue mac", "eqmac"),
        ("react o tron", "reactotron"),
        ("you tube", "youtube"),
        ("precious tab", "previous tab"),
        ("chat gpt", "chatgpt"),
        ("stack overflow", "stackoverflow"),
        ("mac os", "macos"),
        ("cue four", "q4"),
        ("cue three", "q3"),
        ("cue two", "q2"),
        ("cue one", "q1"),
        ("wifi", "wi-fi"),
        ("vs code", "vscode"),
        ("i term", "iterm"),
        ("face time", "facetime"),
        ("app store", "app store")
    ]

    private static let tensMap: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
        "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90
    ]

    private static let unitsMap: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
        "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19
    ]

    static func normalize(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }

        // 1. Handle trailing negation correction: e.g. "volume 35, not 50" -> "volume 35"
        if let notRange = s.range(of: #",?\s+not\s+\S+(?:\s+\S+)?$"#, options: [.regularExpression, .caseInsensitive]) {
            let prefix = String(s[..<notRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty {
                s = prefix
            }
        }

        // 2. Replace common STT/accent homophones case-insensitively
        var lower = s.lowercased()
        for (wrong, right) in phraseReplacements {
            if lower.contains(wrong) {
                s = s.replacingOccurrences(of: wrong, with: right, options: .caseInsensitive)
                lower = s.lowercased()
            }
        }

        // 3. Domain-aware correction: "shift" -> "swift" when talking about coding/Reddit/Xcode
        if lower.contains("shift") && (lower.contains("reddit") || lower.contains("concurrency") || lower.contains("xcode") || lower.contains("tutorial")) {
            s = s.replacingOccurrences(of: "shift", with: "swift", options: .caseInsensitive)
        }

        // 4. Convert spelled-out numbers (e.g. "thirty-five" / "thirty five" -> "35")
        s = replaceSpokenNumbers(in: s)

        // 5. Collapse repeated whitespace and trim trailing stray punctuation
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))

        return s
    }

    private static func replaceSpokenNumbers(in input: String) -> String {
        var result = input.replacingOccurrences(of: "-", with: " ")
        let words = result.split(separator: " ").map(String.init)
        var out: [String] = []
        var i = 0

        while i < words.count {
            let w = words[i].lowercased().trimmingCharacters(in: .punctuationCharacters)
            if let tens = tensMap[w] {
                if i + 1 < words.count {
                    let next = words[i + 1].lowercased().trimmingCharacters(in: .punctuationCharacters)
                    if let unit = unitsMap[next], unit < 10 {
                        out.append("\(tens + unit)")
                        i += 2
                        continue
                    }
                }
                out.append("\(tens)")
                i += 1
                continue
            }
            if let num = unitsMap[w], i > 0 {
                let prev = words[i - 1].lowercased()
                if prev == "to" || prev == "volume" || prev == "about" || prev == "brightness" || prev == "percent" {
                    out.append("\(num)")
                    i += 1
                    continue
                }
            }
            out.append(words[i])
            i += 1
        }

        result = out.joined(separator: " ")
        return result
    }
}
