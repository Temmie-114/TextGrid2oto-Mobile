import SwiftUI
import UniformTypeIdentifiers

struct OtoView: View {
    @StateObject private var vm = OtoViewModel()
    @State private var pickingFolder = false
    @State private var logExpanded = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                sourceCard
                modeCard
                paramCard
                switchCard
                runCard
                if !vm.logLines.isEmpty { logCard }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 110)
        }
        .scrollDismissesKeyboard(.interactively)
        .fileImporter(isPresented: $pickingFolder,
                      allowedContentTypes: [.folder],
                      allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let first = urls.first {
                vm.pickDirectory(first)
            }
        }
    }

    // MARK: - 标题

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TextGrid → oto")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                Text("在设备上直接生成音源配置文件")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text("1.4.4")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(.white.opacity(0.09)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 音源目录

    private var sourceCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("音源目录", systemImage: "folder")
                    .font(.system(size: 14, weight: .semibold))

                Button {
                    pickingFolder = true
                } label: {
                    HStack {
                        Text(vm.wavDirName.isEmpty ? "选择包含 wav 与 json/ 的文件夹" : vm.wavDirName)
                            .font(.system(size: 13))
                            .foregroundStyle(vm.wavDirName.isEmpty ? .secondary : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.white.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(0.09), lineWidth: 0.5))
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 6) {
                    Text("presamp 表").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Picker("presamp", selection: $vm.presampName) {
                        ForEach(OtoViewModel.builtinPresamps, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(.cyan)
                }
            }
        }
    }

    // MARK: - 录音方案

    private var modeCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("录音方案", systemImage: "square.grid.2x2")
                    .font(.system(size: 14, weight: .semibold))
                GlassSegmented(items: OtoViewModel.OtoMode.allCases,
                               title: { $0.title },
                               selection: $vm.mode)
                Text("哈鲁鲁式中文 CVVC 请选 CVVC 并配对应的 presamp 表；选错表会让别名整体对不上。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 参数

    private var paramCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("参数", systemImage: "dial.medium")
                    .font(.system(size: 14, weight: .semibold))
                field("CV", $vm.cvParams, "左/固定/右/预发声/交叉")
                field("VC", $vm.vcParams, "左/固定/右/预发声/交叉")
                field("VV", $vm.vvParams, "左/固定/右/预发声/交叉")
                Divider().overlay(.white.opacity(0.08))
                field("忽略音素", $vm.ignore, "逗号分隔，如 R,SP,AP")
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>, _ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.system(size: 12, weight: .medium))
                Spacer()
                Text(hint).font(.system(size: 10)).foregroundStyle(.tertiary)
            }
            TextField("", text: text)
                .font(.system(size: 13, design: .monospaced))
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(0.09), lineWidth: 0.5))
        }
    }

    // MARK: - 开关

    private var switchCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 14) {
                Label("输出", systemImage: "arrow.down.doc")
                    .font(.system(size: 14, weight: .semibold))

                VStack(alignment: .leading, spacing: 6) {
                    Text("位序规范").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    GlassSegmented(items: OtoViewModel.SpecChoice.allCases,
                                   title: { $0.rawValue },
                                   selection: $vm.spec)
                    Text("决定第 3/5 位怎么写、cutoff 从哪起算。OpenUtau 用第一项即可。")
                        .font(.system(size: 11)).foregroundStyle(.tertiary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("句首衔接").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    GlassSegmented(items: OtoViewModel.JoinChoice.allCases,
                                   title: { $0.rawValue },
                                   selection: $vm.join)
                    if vm.join == .prefetch {
                        TextField("30", text: $vm.prefetchMs)
                            .keyboardType(.numberPad)
                            .font(.system(size: 13, design: .monospaced))
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(.white.opacity(0.06)))
                    }
                }

                GlassSwitchRow("同时生成 presamp.ini",
                               "OpenUtau 的中文 CVVC 音素器只认音源目录里的这张表，缺了就一条衔接都不生成，且不报错。",
                               isOn: $vm.writePresamp)
            }
        }
    }

    // MARK: - 运行

    private var runCard: some View {
        Button {
            vm.run()
        } label: {
            HStack(spacing: 8) {
                if vm.running {
                    ProgressView().tint(.black)
                } else {
                    Image(systemName: "play.fill").font(.system(size: 13, weight: .bold))
                }
                Text(vm.running ? "生成中…" : "生成 oto.ini")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(Capsule().fill(.white.opacity(0.92)))
        }
        .buttonStyle(.plain)
        .disabled(vm.running || vm.wavDirURL == nil)
        .opacity(vm.wavDirURL == nil ? 0.45 : 1)
    }

    // MARK: - 日志

    private var logCard: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { logExpanded.toggle() }
                } label: {
                    HStack {
                        Label(vm.summary ?? "日志", systemImage: "text.alignleft")
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Image(systemName: logExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)

                if logExpanded {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(vm.logLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
    }
}
