import Foundation

/// presamp.ini 的 [VOWEL] / [CONSONANT] 两张表。
/// 对应 Python `presamp_read`：`CV_V[音节] = 韵母名`，`CV_C[音节] = 声母名`。
public struct PresampTable {
    public let vowelOfSyllable: [String: String]
    public let consonantOfSyllable: [String: String]
    /// 纯韵母音节（在 VOWEL 里但不在 CONSONANT 里），保持插入顺序。
    public let pureVowels: [String]

    public init(vowelOfSyllable: [String: String],
                consonantOfSyllable: [String: String],
                pureVowels: [String]) {
        self.vowelOfSyllable = vowelOfSyllable
        self.consonantOfSyllable = consonantOfSyllable
        self.pureVowels = pureVowels
    }

    /// 取 `[HEADER]` 到下一个 `[` 之间的正文。
    static func block(_ text: String, header: String) -> String? {
        guard let hRange = text.range(of: header) else { return nil }
        let after = text[hRange.upperBound...]
        guard let nextBracket = after.firstIndex(of: "[") else { return nil }
        return String(after[..<nextBracket]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 解析 presamp.ini。缺 [CONSONANT] 时给空表（项目自带的樗儿式 VCV、ARPAsing 表就是只有 VOWEL）。
    public init(contentsOf path: String) throws {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        self = PresampTable(parsing: text)
    }

    public init(parsing text: String) {
        var cvV: [String: String] = [:]
        var cvC: [String: String] = [:]
        var vowelOrder: [String] = []

        if let vowels = PresampTable.block(text, header: "[VOWEL]") {
            for line in vowels.split(separator: "\n", omittingEmptySubsequences: true) {
                let parts = line.split(separator: "=", omittingEmptySubsequences: false)
                guard parts.count >= 3 else { continue }
                let name = String(parts[0])
                for sound in parts[2].split(separator: ",", omittingEmptySubsequences: false) {
                    let s = String(sound)
                    if cvV[s] == nil { vowelOrder.append(s) }
                    cvV[s] = name
                }
            }
        }
        if let consonants = PresampTable.block(text, header: "[CONSONANT]") {
            for line in consonants.split(separator: "\n", omittingEmptySubsequences: true) {
                let parts = line.split(separator: "=", omittingEmptySubsequences: false)
                guard parts.count >= 2 else { continue }
                let name = String(parts[0])
                for sound in parts[1].split(separator: ",", omittingEmptySubsequences: false) {
                    cvC[String(sound)] = name
                }
            }
        }
        // 纯韵母：在 VOWEL 里但不在 CONSONANT 里，按 VOWEL 出现顺序。
        let pure = vowelOrder.filter { cvC[$0] == nil }
        self.init(vowelOfSyllable: cvV, consonantOfSyllable: cvC, pureVowels: pure)
    }
}
