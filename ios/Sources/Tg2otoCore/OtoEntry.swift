import Foundation

/// Python 里 `f"{x}"` 对 float 的格式化：最短 round-trip 表示。
/// Swift 的 `String(describing:)` 对 Double 同样走最短表示，但整数性浮点
/// 在两边都输出 `100.0`；这里显式处理，避免平台差异。
enum Num {
    /// 复刻 Python repr(float)。
    static func f(_ v: Double) -> String {
        if v.isNaN { return "nan" }
        if v.isInfinite { return v > 0 ? "inf" : "-inf" }
        // Python: 0.0 -> "0.0"，-0.0 -> "-0.0"
        if v == 0 { return v.sign == .minus ? "-0.0" : "0.0" }
        // 整数性浮点必须带 .0
        if v == v.rounded(), abs(v) < 1e16 {
            return String(format: "%.1f", v)
        }
        return "\(v)"
    }

    /// 复刻 Python `int(round(x))` —— round 是银行家舍入（half-to-even）。
    static func roundToInt(_ v: Double) -> Int {
        if v.isNaN { return 0 }
        return Int(v.rounded(.toNearestOrEven))
    }
}

/// 一行 oto 条目：wav 名、别名、左边界、固定、右边界（负）、预发声、交叉。
/// 对应 Python 里的 `[wav, alias, left, fixed, right, pre, cross]`。
public struct OtoEntry: Equatable {
    public var wav: String
    public var alias: String
    public var left: Int
    public var fixed: Int
    public var right: Int
    public var pre: Int
    public var cross: Int

    public init(wav: String, alias: String, left: Int, fixed: Int,
                right: Int, pre: Int, cross: Int) {
        self.wav = wav
        self.alias = alias
        self.left = left
        self.fixed = fixed
        self.right = right
        self.pre = pre
        self.cross = cross
    }

    /// 按 oto_fmt 风格序列化。`utau` 时第 3、5 位互换。
    public func line(pitch: String, style: OtoStyle) -> String {
        var f4 = right
        var f6 = cross
        if style == .utau {
            f4 = cross
            f6 = right
        }
        return "\(wav)=\(alias)\(pitch),\(left),\(fixed),\(f4),\(pre),\(f6)\n"
    }
}

public enum OtoStyle: String {
    /// OpenUtau 默认：第 3 位负右边界、第 5 位正交叉。
    case ou
    /// 原版 UTAU：第 3 位正 overlap、第 5 位负 cutoff。
    case utau

    public init(name: String) {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        self = ["utau", "classic", "utau标准"].contains(n) ? .utau : .ou
    }
}
