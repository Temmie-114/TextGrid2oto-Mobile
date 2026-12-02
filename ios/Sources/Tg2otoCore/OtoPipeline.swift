import Foundation

/// 一次 CVVC 生成的完整结果。
public struct OtoResult {
    public var cvLines: [String] = []
    public var vcLines: [String] = []
    public var autoOto: [OtoEntry] = []
    public var otoPath: String = ""
    public var presampPath: String?
    public var droppedCV = 0
    public var droppedVC = 0
    public var addedInitial = 0
    public var log: [String] = []
}

public struct OtoOptions {
    public var cvSum: [Double] = [1, 3, 1.5, 1, 2]
    public var vcSum: [Double] = [3, 0, 2, 1, 2]
    public var vvSum: [Double] = [3, 3, 1.5, 1, 3]
    public var ignore: [String] = []
    public var pitch = ""
    public var cover = "y"
    public var style: OtoStyle = .ou
    public var encoding = "UTF-8"
    public var writePresamp = true
    public var templatePath: String?

    public init() {}
}

public enum OtoPipeline {
    /// 复刻 `oto_fmt.convert_line`：utau 风格时把第 3、5 位互换。
    static func convertLine(_ line: String, style: OtoStyle) -> String {
        guard style == .utau, line.contains("=") else { return line }
        let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return line }
        var rest = String(parts[1])
        let trailingNL = rest.hasSuffix("\n")
        if trailingNL { rest.removeLast() }
        let fields = rest.split(separator: ",", omittingEmptySubsequences: false)
        guard fields.count == 6 else { return line }
        let alias = fields[0], left = fields[1], fixed = fields[2]
        let rightNeg = fields[3], cons = fields[4], cross = fields[5]
        return "\(parts[0])=\(alias),\(left),\(fixed),\(cross),\(cons),\(rightNeg)\(trailingNL ? "\n" : "")"
    }

    /// 主流程：presamp + word_phone.json → cv_oto.ini / vc_oto.ini / auto_oto.ini / oto.ini / presamp.ini
    public static func run(presampPath: String,
                           wordPhonePath: String,
                           wavDir: String,
                           options: OtoOptions) throws -> OtoResult {
        var result = OtoResult()
        let table = try PresampTable(contentsOf: presampPath)
        let data = try CvvcGenerator.loadWordPhone(path: wordPhonePath)
        let gen = CvvcGenerator(table: table, cvSum: options.cvSum, vcSum: options.vcSum,
                                vvSum: options.vvSum, ignore: options.ignore)

        // 1. cv_oto.ini
        let rawCV = gen.cvLines(data)
        let dCV = OtoDedup.dedup(rawCV)
        result.droppedCV = dCV.dropped
        let cvText = dCV.lines.map { convertLine($0, style: options.style) }.joined()
        let cvPath = (wavDir as NSString).appendingPathComponent("cv_oto.ini")
        try cvText.data(using: .utf8)!.write(to: URL(fileURLWithPath: cvPath))

        // 2. vc_oto.ini
        let rawVC = gen.vcLines(data)
        let dVC = OtoDedup.dedup(rawVC)
        result.droppedVC = dVC.dropped
        let vcText = dVC.lines.map { convertLine($0, style: options.style) }.joined()
        let vcPath = (wavDir as NSString).appendingPathComponent("vc_oto.ini")
        try vcText.data(using: .utf8)!.write(to: URL(fileURLWithPath: vcPath))
        result.cvLines = dCV.lines
        result.vcLines = dVC.lines

        // 3. 合并 + 补句首
        var merged = try OtoIO.read(cvPath) + OtoIO.read(vcPath)
        let filled = OtoDedup.fillInitialAliases(merged)
        merged = filled.entries
        result.addedInitial = filled.added

        let autoPath = (wavDir as NSString).appendingPathComponent("auto_oto.ini")
        _ = try OtoIO.write(path: autoPath, entries: merged, pitch: "",
                            cover: "y", style: options.style, encoding: options.encoding)
        result.autoOto = merged

        // 4. 模板
        var final = merged
        if let tpl = options.templatePath, FileManager.default.fileExists(atPath: tpl) {
            final = try applyTemplate(final, templatePath: tpl, pitch: options.pitch)
        }

        // 5. oto.ini
        let otoPath = (wavDir as NSString).appendingPathComponent("oto.ini")
        result.otoPath = try OtoIO.write(path: otoPath, entries: final, pitch: options.pitch,
                                         cover: options.cover, style: options.style,
                                         encoding: options.encoding)

        // 6. presamp.ini
        if options.writePresamp {
            result.presampPath = writePresamp(table: table, wavDir: wavDir, log: &result.log)
        }
        return result
    }

    // MARK: - 模板

    /// 复刻 `oto_apply_template`：以模板的行与顺序为准，能对上的沿用生成值。
    static func applyTemplate(_ origin: [OtoEntry], templatePath: String, pitch: String) throws -> [OtoEntry] {
        let text = try OtoIO.decode(Data(contentsOf: URL(fileURLWithPath: templatePath)))
        var templateRows: [(String, String, [Int])] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, line.contains("=") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let wav = String(parts[0])
            let fields = parts[1].split(separator: ",", omittingEmptySubsequences: false)
            guard let first = fields.first else { continue }
            var alias = String(first)
            if !pitch.isEmpty && alias.hasSuffix(pitch) {
                alias = String(alias.dropLast(pitch.count))
            }
            var nums: [Int] = []
            for s in fields.dropFirst() {
                if let d = Double(String(s)) { nums.append(Num.roundToInt(d)) } else { nums = [0,0,0,0,0]; break }
            }
            while nums.count < 5 { nums.append(0) }
            templateRows.append((wav, alias, nums))
        }
        guard !templateRows.isEmpty else { return origin }

        var lookup: [String: OtoEntry] = [:]
        for e in origin { lookup[e.wav + "\u{1}" + e.alias] = e }

        var out: [OtoEntry] = []
        for (wav, alias, nums) in templateRows {
            let key = wav + "\u{1}" + alias
            if let hit = lookup[key] {
                out.append(hit)
                lookup.removeValue(forKey: key)
            } else {
                out.append(OtoEntry(wav: wav, alias: alias, left: nums[0], fixed: nums[1],
                                    right: nums[2], pre: nums[3], cross: nums[4]))
            }
        }
        return out
    }

    // MARK: - presamp.ini

    /// 写一份与产物自洽的 presamp.ini。韵母/声母名直接取所选表的命名。
    static func writePresamp(table: PresampTable, wavDir: String, log: inout [String]) -> String? {
        guard !table.vowelOfSyllable.isEmpty || !table.consonantOfSyllable.isEmpty else { return nil }

        var rhyme: [String: [String]] = [:]
        for (syllable, vowel) in table.vowelOfSyllable {
            rhyme[vowel, default: []].append(syllable)
        }
        var onset: [String: [String]] = [:]
        for (syllable, cons) in table.consonantOfSyllable {
            onset[cons, default: []].append(syllable)
        }

        var lines = ["[VOWEL]"]
        for v in rhyme.keys.sorted() {
            let syllables = Set(rhyme[v]!).sorted().joined(separator: ",")
            lines.append("\(v)=\(v)=\(syllables)=100")
        }
        if !onset.isEmpty {
            lines.append("[CONSONANT]")
            for c in onset.keys.sorted() {
                let syllables = Set(onset[c]!).sorted().joined(separator: ",")
                lines.append("\(c)=\(syllables)=1")
            }
        }
        lines.append("[REPLACE]")

        let path = (wavDir as NSString).appendingPathComponent("presamp.ini")
        let fm = FileManager.default
        if fm.fileExists(atPath: path) {
            let bak = (wavDir as NSString).appendingPathComponent("presamp.ini.bak")
            if !fm.fileExists(atPath: bak) {
                try? fm.copyItem(atPath: path, toPath: bak)
                log.append("[presamp] 原有 presamp.ini 已备份为 presamp.ini.bak")
            }
        }
        let body = lines.joined(separator: "\n") + "\n"
        do {
            try body.data(using: .utf8)!.write(to: URL(fileURLWithPath: path))
        } catch {
            return nil
        }
        log.append("[presamp] 已写出 presamp.ini（韵母 \(rhyme.count) / 声母 \(onset.count)）")
        return path
    }
}
