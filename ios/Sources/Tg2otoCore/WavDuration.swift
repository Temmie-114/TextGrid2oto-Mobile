import Foundation

/// 读 WAV 头拿时长，复刻 Python `wave.getnframes() / getframerate() * 1000`。
/// 只解析头部，不读采样数据，所以几十 MB 的录音也是常数时间。
public enum WavDuration {
    public static func milliseconds(path: String) -> Double? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }

        guard let header = try? handle.read(upToCount: 12), header.count == 12 else { return nil }
        let bytes = [UInt8](header)
        guard bytes[0..<4].elementsEqual("RIFF".utf8), bytes[8..<12].elementsEqual("WAVE".utf8) else {
            return nil
        }

        var sampleRate: UInt32 = 0
        var blockAlign: UInt16 = 0
        var dataBytes: UInt32 = 0
        var foundFmt = false
        var foundData = false

        while true {
            guard let chunk = try? handle.read(upToCount: 8), chunk.count == 8 else { break }
            let cb = [UInt8](chunk)
            let id = String(bytes: cb[0..<4], encoding: .ascii) ?? ""
            let size = UInt32(cb[4]) | (UInt32(cb[5]) << 8) | (UInt32(cb[6]) << 16) | (UInt32(cb[7]) << 24)

            if id == "fmt " {
                guard let body = try? handle.read(upToCount: Int(size)), body.count >= 16 else { break }
                let b = [UInt8](body)
                sampleRate = UInt32(b[4]) | (UInt32(b[5]) << 8) | (UInt32(b[6]) << 16) | (UInt32(b[7]) << 24)
                blockAlign = UInt16(b[12]) | (UInt16(b[13]) << 8)
                foundFmt = true
                if size % 2 == 1 { _ = try? handle.read(upToCount: 1) }
            } else if id == "data" {
                dataBytes = size
                foundData = true
                break
            } else {
                // 跳过未知块（含奇数长度补位）
                let skip = Int(size) + (size % 2 == 1 ? 1 : 0)
                if skip > 0 { try? handle.seek(toOffset: handle.offsetInFile + UInt64(skip)) }
            }
        }

        guard foundFmt, foundData, sampleRate > 0, blockAlign > 0 else { return nil }
        // Python wave 的 nframes = data 长度 / blockAlign
        let frames = Double(dataBytes) / Double(blockAlign)
        return frames / Double(sampleRate) * 1000
    }
}
