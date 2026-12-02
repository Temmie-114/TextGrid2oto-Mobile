import Foundation

public enum OtoIOError: Error, CustomStringConvertible {
    case fileMissing(String)
    case undecodable(String)
    case unencodable(String)

    public var description: String {
        switch self {
        case .fileMissing(let p): return "文件不存在：\(p)"
        case .undecodable(let p): return "无法用 utf-8 / shift-jis / gbk 读取：\(p)"
        case .unencodable(let d): return "无法用可用编码写入：\(d)"
        }
    }
}

public enum OtoIO {
    // MARK: - 编码

    /// 与 Python 的 `['utf-8','shift-jis','gbk']` 顺序一致；返回第一个成功的。
    public static func decode(_ data: Data, candidates: [String.Encoding] = [.utf8, .shiftJIS, gbk]) throws -> String {
        for enc in candidates {
            if let s = String(data: data, encoding: enc) {
                return s
            }
        }
        throw OtoIOError.undecodable("<data>")
    }

    /// GBK（CFStringEncodings.GB_18030_2000）。
    /// Apple 平台（iOS/macOS）走 CoreFoundation，能真正读写 GBK；
    /// Linux 上 Foundation 没有这个编码，退回 utf-8（仅用于在 Linux 做单元对拍，
    /// 不影响 iOS 端行为）。
    public static var gbk: String.Encoding {
        #if os(iOS) || os(macOS) || os(tvOS) || os(watchOS) || os(visionOS)
        let cf = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        return String.Encoding(rawValue: cf)
        #else
        return .utf8
        #endif
    }

    // MARK: - 读

    /// 读 oto.ini，转成条目并做「右边界从文件末尾倒推」的修正。
    public static func read(_ path: String) throws -> [OtoEntry] {
        guard FileManager.default.fileExists(atPath: path) else {
            throw OtoIOError.fileMissing(path)
        }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let text = try decode(data)
        var entries: [OtoEntry] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, line.contains("=") else { continue }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let wav = String(parts[0])
            let rest = parts[1].split(separator: ",", omittingEmptySubsequences: false)
            guard rest.count >= 6 else { continue }
            let alias = String(rest[0])
            var nums: [Int] = []
            var ok = true
            for s in rest[1...] {
                guard let d = Double(String(s).trimmingCharacters(in: .whitespaces)) else { ok = false; break }
                nums.append(Num.roundToInt(d))
            }
            guard ok, nums.count >= 5 else { continue }
            entries.append(OtoEntry(wav: wav, alias: alias, left: nums[0], fixed: nums[1],
                                    right: nums[2], pre: nums[3], cross: nums[4]))
        }
        return try fixRightEdges(entries, directory: (path as NSString).deletingLastPathComponent)
    }

    /// 复刻 Python `oto_check`：第 4 字段为正时，用音频时长把它换成负数。
    /// 生成阶段写的是 `-right`，正常为负；为正说明数据异常，需要用 wav 时长兜底。
    static func fixRightEdges(_ entries: [OtoEntry], directory: String) throws -> [OtoEntry] {
        var out = entries
        for i in out.indices {
            guard out[i].right > 0 else { continue }
            let wavPath = (directory as NSString).appendingPathComponent(out[i].wav)
            guard let ms = WavDuration.milliseconds(path: wavPath) else {
                continue // 找不到音频时保留原值，与原实现一致
            }
            let v = Int(ms - Double(out[i].fixed) - Double(out[i].right)) * -1
            if v > 0 {
                continue // 原实现只打印错误，不改值
            }
            out[i].right = v
        }
        return out
    }

    // MARK: - 写

    /// 复刻 Python `oto_write`。返回实际写入路径。
    /// - cover: "y" 覆盖、"m" 追加、其它另存 `xxx_01.ini`
    public static func write(path: String, entries: [OtoEntry], pitch: String,
                             cover: String, style: OtoStyle,
                             encoding: String) throws -> String {
        let merge = cover == "m" || cover == "M"
        let overwrite = cover == "y" || cover == "Y"
        var target = path
        if !overwrite && !merge {
            target = uniquePath(path)
        }

        var merged = ""
        if merge, FileManager.default.fileExists(atPath: target) {
            merged = (try? decode(Data(contentsOf: URL(fileURLWithPath: target)))) ?? ""
            if !merged.isEmpty && !merged.hasSuffix("\n") { merged += "\n" }
        }

        var order: [String.Encoding]
        switch encoding.lowercased() {
        case "shift-jis", "shift_jis", "sjis":
            order = [.shiftJIS, .utf8]
        case "gbk", "gb18030":
            order = [gbk, .utf8]
        default:
            order = [.utf8, .shiftJIS, gbk]
        }

        let body = merged + entries.map { $0.line(pitch: pitch, style: style) }.joined()
        for enc in order {
            if let data = body.data(using: enc, allowLossyConversion: false) {
                try data.write(to: URL(fileURLWithPath: target), options: .atomic)
                return target
            }
        }
        throw OtoIOError.unencodable(target)
    }

    /// 复刻 Python `oto_path`：`x.ini` -> `x_01.ini` …（先查原路径，存在才加后缀）。
    static func uniquePath(_ path: String) -> String {
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) { return path }
        let base = (path as NSString).deletingPathExtension
        for i in 1..<100 {
            let candidate = String(format: "%@_%02d.ini", base, i)
            if !fm.fileExists(atPath: candidate) { return candidate }
        }
        return path
    }
}

// MARK: - 去重与补齐

public enum OtoDedup {
    /// 按（wav, 别名）去重，保留同文件内最先出现的一条。
    public static func dedup(_ lines: [String], keepLast: Bool = false) -> (lines: [String], dropped: Int) {
        var seen: [String: Int] = [:]
        var out: [String] = []
        var dropped = 0
        for line in lines {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { out.append(line); continue }
            let wav = String(parts[0])
            let alias = String(parts[1].split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            let key = wav + "\u{1}" + alias
            if let idx = seen[key] {
                dropped += 1
                if keepLast { out[idx] = line }
                continue
            }
            seen[key] = out.count
            out.append(line)
        }
        return (out, dropped)
    }

    /// 给「有裸条目、但没有 - 音节」的音节补一条句首条目。
    public static func fillInitialAliases(_ entries: [OtoEntry]) -> (entries: [OtoEntry], added: Int) {
        var have = Set<String>()
        for e in entries where e.alias.hasPrefix("- ") {
            have.insert(String(e.alias.dropFirst(2)))
        }
        var out: [OtoEntry] = []
        var added = 0
        for e in entries {
            out.append(e)
            let alias = e.alias
            if alias.hasPrefix("- ") || alias.hasPrefix("_") || alias.contains(" ") { continue }
            if have.contains(alias) { continue }
            var copy = e
            copy.alias = "- " + alias
            out.append(copy)
            have.insert(alias)
            added += 1
        }
        return (out, added)
    }
}
