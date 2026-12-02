import Foundation
import Tg2otoCore

// 对拍用命令行：跑一遍 Swift 版 CVVC 生成，输出统计。
// 用法：tg2oto-cli <presamp.ini> <word_phone.json> <wav目录> [out目录]

let args = CommandLine.arguments
guard args.count >= 4 else {
    print("用法: tg2oto-cli <presamp.ini> <word_phone.json> <wav目录> [out目录]")
    exit(2)
}

let presampPath = args[1]
let wordPhonePath = args[2]
let wavDir = args[3]
let outDir = args.count > 4 ? args[4] : wavDir

do {
    var opts = OtoOptions()
    opts.ignore = ["R", "SP", "AP"]
    opts.cvSum = [1, 3, 1.5, 1, 2]
    opts.vcSum = [3, 0, 2, 1, 2]
    opts.vvSum = [3, 3, 1.5, 1, 3]
    let result = try OtoPipeline.run(presampPath: presampPath,
                                     wordPhonePath: wordPhonePath,
                                     wavDir: outDir,
                                     options: opts)
    print("cv_oto 行数: \(result.cvLines.count)  去重丢弃: \(result.droppedCV)")
    print("vc_oto 行数: \(result.vcLines.count)  去重丢弃: \(result.droppedVC)")
    print("补句首条目: +\(result.addedInitial)")
    print("auto_oto 条目: \(result.autoOto.count)")
    print("oto.ini: \(result.otoPath)")
    if let p = result.presampPath { print("presamp.ini: \(p)") }
    for l in result.log { print(l) }
} catch {
    print("错误: \(error)")
    exit(1)
}

