import Foundation
import SwiftUI
import Tg2otoCore

@MainActor
final class OtoViewModel: ObservableObject {
    @Published var wavDirName = ""
    @Published var wavDirURL: URL?
    @Published var presampName = "Hr.J式中文CVVC(哈鲁鲁式)"
    @Published var mode: OtoMode = .cvvc
    @Published var cvParams = "1,3,1.5,1,2"
    @Published var vcParams = "3,0,2,1,2"
    @Published var vvParams = "3,3,1.5,1,3"
    @Published var ignore = "R,SP,AP"
    @Published var spec: SpecChoice = .openutau
    @Published var join: JoinChoice = .official
    @Published var prefetchMs = "30"
    @Published var writePresamp = true
    @Published var cover = "y"
    @Published var encoding = "UTF-8"

    @Published var running = false
    @Published var logLines: [String] = []
    @Published var summary: String?

    enum OtoMode: String, CaseIterable, Hashable {
        case cv = "CV", cvvc = "CVVC", vcv = "VCV", cvv = "CVV", arpasing = "ARPASING", phone = "C+H"
        var title: String { rawValue }
    }

    enum SpecChoice: String, CaseIterable, Hashable {
        case openutau = "OpenUtau"
        case utau = "原版 UTAU"
        case openutauEnd = "OpenUtau + 倒算"
    }

    enum JoinChoice: String, CaseIterable, Hashable {
        case official = "官方公式"
        case extend = "拉长 cutoff"
        case prefetch = "音头前移"
    }

    /// 内置 presamp 表：放进 App bundle 的 Resources/presamp/ 下。
    static let builtinPresamps: [String] = [
        "Hr.J式中文CVVC(哈鲁鲁式)",
        "risku式中文CVVC",
        "樗儿式中文VCV",
        "中文CV",
        "ja",
        "en-arpasing",
    ]

    func pickDirectory(_ url: URL) {
        wavDirURL = url
        wavDirName = url.lastPathComponent
    }

    func append(_ s: String) { logLines.append(s) }

    func run() {
        guard let dir = wavDirURL else { return }
        running = true
        logLines.removeAll()
        summary = nil

        let opts = makeOptions()
        let presampFile = resolvePresamp()
        let wordPhone = dir.appendingPathComponent("json/word_phone.json")

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let scoped = dir.startAccessingSecurityScopedResource()
            defer { if scoped { dir.stopAccessingSecurityScopedResource() } }

            do {
                guard let presampFile else {
                    throw NSError(domain: "tg2oto", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "找不到 presamp 表"])
                }
                var local = opts
                local.cover = await self.cover
                local.encoding = await self.encoding
                local.pitch = ""
                let result = try OtoPipeline.run(
                    presampPath: presampFile.path,
                    wordPhonePath: wordPhone.path,
                    wavDir: dir.path,
                    options: local
                )
                await MainActor.run {
                    self.logLines = [
                        "cv_oto：\(result.cvLines.count) 条（去重丢 \(result.droppedCV)）",
                        "vc_oto：\(result.vcLines.count) 条（去重丢 \(result.droppedVC)）",
                        "补句首：+\(result.addedInitial)",
                        "auto_oto：\(result.autoOto.count) 条",
                        "oto.ini：\(result.otoPath)",
                    ] + result.log
                    self.summary = "完成"
                    self.running = false
                }
            } catch {
                await MainActor.run {
                    self.logLines.append("失败：\(error.localizedDescription)")
                    self.summary = "失败"
                    self.running = false
                }
            }
        }
    }

    private func makeOptions() -> OtoOptions {
        var o = OtoOptions()
        o.cvSum = parse(cvParams, [1, 3, 1.5, 1, 2])
        o.vcSum = parse(vcParams, [3, 0, 2, 1, 2])
        o.vvSum = parse(vvParams, [3, 3, 1.5, 1, 3])
        o.ignore = ignore.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
        o.style = (spec == .utau) ? .utau : .ou
        o.writePresamp = writePresamp
        return o
    }

    private func parse(_ text: String, _ fallback: [Double]) -> [Double] {
        let nums = text.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return nums.isEmpty ? fallback : nums
    }

    private func resolvePresamp() -> URL? {
        let name: String
        switch presampName {
        case "Hr.J式中文CVVC(哈鲁鲁式)": name = "more/Hr.J式中文CVVC(哈鲁鲁式)-presamp"
        case "risku式中文CVVC": name = "risku式中文CVVCpresamp"
        case "樗儿式中文VCV": name = "樗儿式中文VCV-presamp"
        case "中文CV": name = "中文CV-presamp"
        case "ja": name = "ja-presamp"
        case "en-arpasing": name = "en-arpasing-presamp"
        default: name = presampName
        }
        // Resources/presamp 是以 folder reference 打进 bundle 的，bundle 里会保留
        // presamp/ 与其子目录 more/。用路径拼再判断存在，比 url(forResource:) 稳。
        let base = Bundle.main.resourceURL ?? Bundle.main.bundleURL
        let candidates = [
            base.appendingPathComponent("presamp/\(name).ini"),
            base.appendingPathComponent("\(name).ini"),
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
