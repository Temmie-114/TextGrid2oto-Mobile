import SwiftUI
import Tg2otoCore

@main
struct Tg2otoMobileApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark) // 液态玻璃在深色背景上折射更明显
        }
    }
}

struct RootView: View {
    @State private var tab: Tab = .oto

    enum Tab: Hashable, CaseIterable {
        case oto, frq, dataset, settings
        var title: String {
            switch self {
            case .oto: return "OTO"
            case .frq: return "FRQ"
            case .dataset: return "数据集"
            case .settings: return "设置"
            }
        }
        var icon: String {
            switch self {
            case .oto: return "waveform"
            case .frq: return "tuningfork"
            case .dataset: return "square.stack.3d.up"
            case .settings: return "slider.horizontal.3"
            }
        }
    }

    var body: some View {
        ZStack {
            AuroraBackground()
            VStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                tabBar
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .oto: OtoView()
        case .frq: PlaceholderView(title: "FRQ", note: "RMVPE 推理尚未移植：需要 onnxruntime-objc 与模型转换。")
        case .dataset: PlaceholderView(title: "数据集", note: "DiffSinger 数据集构建尚未移植。")
        case .settings: PlaceholderView(title: "设置", note: "此处将放编码、线程数、默认参数。")
        }
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { item in
                let active = item == tab
                Button {
                    withAnimation(.snappy(duration: 0.25)) { tab = item }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 17, weight: active ? .semibold : .regular))
                        Text(item.title).font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(active ? Color.cyan : Color.primary.opacity(0.5))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 2)
        .liquidGlass(cornerRadius: 30)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

struct PlaceholderView: View {
    let title: String
    let note: String
    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 22, weight: .semibold))
            Text(note)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }
}
