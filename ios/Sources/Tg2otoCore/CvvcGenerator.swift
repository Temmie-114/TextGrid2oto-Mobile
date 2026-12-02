import Foundation

/// 移植过程中需要保留「Python 里有时是 int、有时是 float」的差异，
/// 因为 f-string 会输出 "20" 和 "20.0" 两种不同结果。
enum PNum: Equatable {
    case f(Double)
    case i(Int)

    var str: String {
        switch self {
        case .f(let d): return Num.f(d)
        case .i(let n): return String(n)
        }
    }
    var dbl: Double {
        switch self {
        case .f(let d): return d
        case .i(let n): return Double(n)
        }
    }
    var isZero: Bool { dbl == 0 }
}

/// 一条音素的时间信息。
public struct Phone: Equatable {
    public var text: String
    public var xmin: Double
    public var middle: Double
    public var xmax: Double

    public init(text: String, xmin: Double, middle: Double, xmax: Double) {
        self.text = text
        self.xmin = xmin
        self.middle = middle
        self.xmax = xmax
    }
}

/// 一个 wav 的标注：按出现顺序的音素序列。
public struct WavPhones: Equatable {
    public var name: String
    public var phones: [Phone]
}

public enum CvvcError: Error, CustomStringConvertible {
    case badJSON(String)
    public var description: String {
        switch self {
        case .badJSON(let s): return "word_phone.json 结构异常：\(s)"
        }
    }
}

public struct CvvcGenerator {
    static let boundaries: Set<String> = ["R", "SP", "AP", "-", "sil"]

    public let table: PresampTable
    public let cvSum: [Double]
    public let vcSum: [Double]
    public let vvSum: [Double]
    public let ignore: Set<String>

    public init(table: PresampTable, cvSum: [Double], vcSum: [Double],
                vvSum: [Double], ignore: [String]) {
        self.table = table
        self.cvSum = cvSum
        self.vcSum = vcSum
        self.vvSum = vvSum
        self.ignore = Set(ignore)
    }

    // MARK: - 读取 word_phone.json

    /// 解析 word_phone.json。结构：`{ "xxx.wav": { "phones": { "0": {...} }, "long": [...] } }`
    public static func loadWordPhone(path: String) throws -> [WavPhones] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CvvcError.badJSON("顶层不是对象")
        }
        // JSONSerialization 不保序，但 Python dict 按文件里的插入顺序迭代，
        // 输出条目的先后依赖这个顺序。这里先扫一遍原文取出顶层 key 的出现顺序。
        let text = String(data: data, encoding: .utf8) ?? ""
        let order = topLevelKeys(text)
        let keys = order.filter { root[$0] != nil } + root.keys.filter { !order.contains($0) }.sorted()

        var out: [WavPhones] = []
        for key in keys {
            guard let item = root[key] as? [String: Any],
                  let phonesDict = item["phones"] as? [String: Any] else { continue }
            var indexed: [(Int, Phone)] = []
            for (k, v) in phonesDict {
                guard let p = v as? [String: Any] else { continue }
                // 注意：word_phone.json 里时间是**字符串**（"0.38"），不是数字。
                let phone = Phone(
                    text: (p["text"] as? String) ?? "",
                    xmin: number(p["xmin"]),
                    middle: number(p["middle"]),
                    xmax: number(p["xmax"])
                )
                indexed.append((Int(k) ?? 0, phone))
            }
            // 稳定排序：同序号保持原顺序。
            indexed.sort { $0.0 != $1.0 ? $0.0 < $1.0 : false }
            out.append(WavPhones(name: key, phones: indexed.map { $0.1 }))
        }
        return out
    }

    /// JSON 里的数值可能是数字或字符串（本项目实际是字符串）。
    static func number(_ any: Any?) -> Double {
        if let n = any as? NSNumber { return n.doubleValue }
        if let s = any as? String { return Double(s) ?? 0 }
        return 0
    }

    /// 扫描 JSON 原文，按出现顺序取出「深度 1 的对象 key」。
    /// 只处理字符串与括号深度，足够覆盖 word_phone.json 这种规整输入。
    static func topLevelKeys(_ text: String) -> [String] {
        var keys: [String] = []
        var depth = 0
        var inString = false
        var escaped = false
        var buffer = ""
        var pendingKey: String?

        for ch in text {
            if inString {
                if escaped { buffer.append(ch); escaped = false; continue }
                if ch == "\\" { escaped = true; continue }
                if ch == "\"" {
                    inString = false
                    if depth == 1 { pendingKey = buffer }
                    buffer = ""
                } else {
                    buffer.append(ch)
                }
                continue
            }
            switch ch {
            case "\"":
                inString = true
                buffer = ""
            case "{", "[":
                depth += 1
            case "}", "]":
                depth -= 1
            case ":":
                if depth == 1, let k = pendingKey {
                    keys.append(k)
                    pendingKey = nil
                }
            default:
                break
            }
        }
        return keys
    }

    // MARK: - 公共预处理

    /// 剔除夹在中间（非首非尾）的边界音素。
    func stripInnerBoundaries(_ phones: [Phone]) -> [Phone] {
        let n = phones.count
        var out: [Phone] = []
        out.reserveCapacity(n)
        for (i, p) in phones.enumerated() {
            if i >= 1 && i <= n - 2 && CvvcGenerator.boundaries.contains(p.text) { continue }
            out.append(p)
        }
        return out
    }

    func wavBase(_ name: String) -> String {
        name.lowercased().hasSuffix(".wav") ? String(name.dropLast(4)) : name
    }

    // MARK: - CV / 句首（json2cvoto）

    public func cvLines(_ data: [WavPhones]) -> [String] {
        var oto: [String] = []
        for wav in data {
            let base = wavBase(wav.name)
            guard !wav.phones.isEmpty else { continue }
            let phones = stripInnerBoundaries(wav.phones)
            var i = 0
            while i < phones.count {
                let cont = phones[i]

                if i + 1 < phones.count {
                    if ignore.contains(cont.text) && ignore.contains(phones[i + 1].text) {
                        i += 1
                        continue
                    }
                }

                if (CvvcGenerator.boundaries.contains(cont.text) || ignore.contains(cont.text))
                    && i < phones.count - 1 {
                    let cont2 = phones[i + 1]
                    let phoneName = "- " + cont2.text
                    var left = cont2.xmin * 1000 / cvSum[0]
                    var pre = (cont2.middle - cont2.xmin) * 1000
                    var preNum: PNum = .f(pre)
                    if cvSum[3] != 1 {
                        let pre2 = pre / cvSum[3]
                        left += pre - pre2
                        pre = pre2
                        preNum = .f(pre)
                    }
                    let right = (cont2.xmax - cont2.middle) * 1000 / cvSum[2] + pre
                    var fixed: PNum
                    if cvSum[1] == 0 {
                        fixed = preNum
                    } else {
                        fixed = .f((cont2.xmax - cont2.middle) * 1000 / cvSum[1] + pre)
                    }
                    var cross: PNum
                    if pre == 0 {
                        pre = 20
                        preNum = .i(20)
                        cross = .i(20)
                    } else {
                        cross = .f(pre / cvSum[4])
                    }
                    i += 2
                    oto.append("\(base).wav=\(phoneName),\(Num.f(left)),\(fixed.str),-\(Num.f(right)),\(preNum.str),\(cross.str)\n")

                    // 元音音节在句首只有「- あ」，补一条裸条目（参数相同，只换别名）。
                    let rest = i < phones.count ? Array(phones[i...]) : []
                    let dup = rest.contains { $0.text == cont2.text }
                    if table.consonantOfSyllable[cont2.text] == nil && !dup {
                        oto.append("\(base).wav=\(cont2.text),\(Num.f(left)),\(fixed.str),-\(Num.f(right)),\(preNum.str),\(cross.str)\n")
                    }
                    continue
                }

                if CvvcGenerator.boundaries.contains(cont.text) || ignore.contains(cont.text) {
                    i += 1
                    continue
                }

                let phoneName = cont.text
                var left = cont.xmin * 1000 / cvSum[0]
                var pre = (cont.middle - cont.xmin) * 1000
                var preNum: PNum = .f(pre)
                if cvSum[3] != 1 {
                    let pre2 = pre / cvSum[3]
                    left += pre - pre2
                    pre = pre2
                    preNum = .f(pre)
                }
                let right = (cont.xmax - cont.middle) * 1000 / cvSum[2] + pre
                var fixed: PNum
                if cvSum[1] == 0 {
                    fixed = preNum
                } else {
                    fixed = .f((cont.xmax - cont.middle) * 1000 / cvSum[1] + pre)
                }
                var cross: PNum
                if pre == 0 {
                    pre = 20
                    preNum = .i(20)
                    cross = .i(20)
                } else {
                    cross = .f(pre / cvSum[4])
                }
                i += 1
                oto.append("\(base).wav=\(phoneName),\(Num.f(left)),\(fixed.str),-\(Num.f(right)),\(preNum.str),\(cross.str)\n")
            }
        }
        return oto
    }

    // MARK: - VC / VV / 句末（json2vcoto）

    func sustainLine(_ wavBase: String, _ cont: Phone) -> String? {
        guard let v = table.vowelOfSyllable[cont.text], !v.isEmpty else { return nil }
        guard vvSum.allSatisfy({ $0 != 0 }) else { return nil }
        let left = cont.middle * 1000 + ((cont.xmax - cont.middle) * 1000 / vvSum[0])
        let right = (cont.xmax * 1000 - left) / vvSum[2]
        let pre = right / vvSum[3]
        let fixed = vvSum[1] != 0 ? (right - pre) / vvSum[1] + pre : pre
        let cross = right / vvSum[4]
        return "\(wavBase).wav=_\(v),\(Num.f(left)),\(Num.f(fixed)),-\(Num.f(right)),\(Num.f(pre)),\(Num.f(cross))\n"
    }

    public func vcLines(_ data: [WavPhones]) -> [String] {
        var oto: [String] = []
        for wav in data {
            let base = wavBase(wav.name)
            guard !wav.phones.isEmpty else { continue }
            let phones = stripInnerBoundaries(wav.phones)
            var i = 0
            while i < phones.count - 1 {
                let cont = phones[i]
                let cont1 = phones[i + 1]

                if cont.text == "R" || cont.text == "-" {
                    i += 1
                    continue
                }

                let cont1IsBoundary = CvvcGenerator.boundaries.contains(cont1.text) || ignore.contains(cont1.text)
                let contHasVowel = table.vowelOfSyllable[cont.text] != nil
                let cont1IsPureVowel = table.pureVowels.contains(cont1.text)
                let cont1HasConsonant = table.consonantOfSyllable[cont1.text] != nil

                if cont1IsBoundary && contHasVowel {
                    // 末尾/边界：别名一律写 R。
                    let phoneName = table.vowelOfSyllable[cont.text]! + " R"
                    let left = cont.middle * 1000 + ((cont.xmax - cont.middle) * 1000 / vcSum[0])
                    let pre = cont1.middle * 1000 - left / vcSum[3]
                    let right = (cont1.xmax - cont1.middle) * 1000 / vcSum[2] + pre
                    let fixed = vcSum[1] == 0 ? pre : pre + (cont1.xmax - cont1.middle) * 1000 / vcSum[1]
                    let cross = (cont.xmax * 1000 - left) / vcSum[4]
                    i += 1
                    oto.append("\(base).wav=\(phoneName),\(Num.f(left)),\(Num.f(fixed)),-\(Num.f(right)),\(Num.f(pre)),\(Num.f(cross))\n")
                } else if cont1IsPureVowel && contHasVowel {
                    let nextV = table.vowelOfSyllable[cont1.text] ?? cont1.text
                    let phoneName = table.vowelOfSyllable[cont.text]! + " " + nextV
                    let left = cont.middle * 1000 + ((cont.xmax - cont.middle) * 1000 / vvSum[0])
                    let pre = cont1.middle * 1000 - left / vvSum[3]
                    let right = (cont1.xmax - cont1.middle) * 1000 / vvSum[2] + pre
                    let fixed = vvSum[1] == 0 ? pre : pre + (cont1.xmax - cont1.middle) * 1000 / vvSum[1]
                    let cross = (cont.xmax * 1000 - left) / vvSum[4]
                    i += 1
                    oto.append("\(base).wav=\(phoneName),\(Num.f(left)),\(Num.f(fixed)),-\(Num.f(right)),\(Num.f(pre)),\(Num.f(cross))\n")
                    if let sus = sustainLine(base, cont) { oto.append(sus) }
                } else if cont1HasConsonant && contHasVowel {
                    let phoneName = table.vowelOfSyllable[cont.text]! + " " + table.consonantOfSyllable[cont1.text]!
                    let left = cont.middle * 1000 + ((cont.xmax - cont.middle) * 1000 / vcSum[0])
                    var pre = cont1.xmin * 1000 - left / vcSum[3]
                    var right = (cont1.middle - cont1.xmin) * 1000 / vcSum[2] + pre
                    if pre == right {
                        if pre <= 20 {
                            right += 20
                        } else {
                            pre -= 20
                        }
                    }
                    let fixed = vcSum[1] == 0 ? pre : pre + (cont1.middle - cont1.xmin) * 1000 / vcSum[1]
                    let cross = (cont.xmax * 1000 - left) / vcSum[4]
                    i += 1
                    oto.append("\(base).wav=\(phoneName),\(Num.f(left)),\(Num.f(fixed)),-\(Num.f(right)),\(Num.f(pre)),\(Num.f(cross))\n")
                    if let sus = sustainLine(base, cont) { oto.append(sus) }
                } else {
                    i += 1
                    continue
                }
            }
        }
        return oto
    }
}
