import SwiftUI

/// 液态玻璃（Liquid Glass）外观。
///
/// iOS 26 起系统提供原生 `glassEffect`：真实折射、随内容流动变形、
/// 与背后色块实时混合。这里优先用它；低版本回落到
/// 「超薄材质 + 顶缘高光 + 细描边」的近似实现，观感接近但不是真折射。
///
/// 注意：这套源码未在 Xcode 中编译过（本机是 Linux，没有 iOS SDK），
/// 若 `glassEffect` 的签名与你的 SDK 有出入，改 `nativeGlass` 一处即可。
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = 26
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlass(cornerRadius: cornerRadius)
    }
}

extension View {
    /// 统一入口：系统能原生就原生，否则近似。
    ///
    /// `#available` 挡不住「SDK 里没有这个符号」——`glassEffect` 是 iOS 26 SDK
    /// 才引入的，用 Xcode 16（iOS 18 SDK）编译会直接报 no member。所以先用
    /// `compiler(>=6.2)`（Xcode 26 起）把整块裁掉，老工具链只会看到近似实现。
    @ViewBuilder
    func liquidGlass(cornerRadius: CGFloat = 26) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.approximateGlass(shape)
        }
        #else
        self.approximateGlass(shape)
        #endif
    }

    /// 没有原生 API 时的近似：超薄材质 + 顶缘高光 + 细描边。
    /// 观感接近，但没有真折射，也不随内容流动变形。
    @ViewBuilder
    fileprivate func approximateGlass(_ shape: RoundedRectangle) -> some View {
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.18)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .blendMode(.plusLighter)
            }
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
    }
}

/// 背景：几团缓慢漂移的色雾，玻璃才有东西可折射。
/// 静止纯色背景下液态玻璃会退化成半透明灰块，这是这类设计最常翻车的地方。
struct AuroraBackground: View {
    @State private var phase: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.07, blue: 0.11)
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                ZStack {
                    blob(.init(red: 0.35, green: 0.42, blue: 0.95), size: w * 0.9)
                        .offset(x: -w * 0.22 + sin(phase) * w * 0.08,
                                y: -h * 0.26 + cos(phase * 0.8) * h * 0.05)
                    blob(.init(red: 0.95, green: 0.35, blue: 0.55), size: w * 0.75)
                        .offset(x: w * 0.30 + cos(phase * 0.7) * w * 0.07,
                                y: h * 0.10 + sin(phase * 1.1) * h * 0.06)
                    blob(.init(red: 0.20, green: 0.85, blue: 0.75), size: w * 0.65)
                        .offset(x: -w * 0.10 + sin(phase * 1.3) * w * 0.09,
                                y: h * 0.42 + cos(phase * 0.9) * h * 0.04)
                }
                .blur(radius: 70)
                .opacity(0.55)
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 26).repeatForever(autoreverses: true)) {
                phase = .pi
            }
        }
    }

    private func blob(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

/// 分段控件（液态玻璃胶囊）
struct GlassSegmented<T: Hashable>: View {
    let items: [T]
    let title: (T) -> String
    @Binding var selection: T

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { item in
                let selected = item == selection
                Button {
                    withAnimation(.snappy(duration: 0.22)) { selection = item }
                } label: {
                    Text(title(item))
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.55))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if selected {
                                Capsule().fill(.white.opacity(0.22))
                                    .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.5))
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(.white.opacity(0.07)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.5))
    }
}

/// 开关行
struct GlassSwitchRow: View {
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool

    init(_ title: String, _ subtitle: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        self._isOn = isOn
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(title, isOn: $isOn)
                .tint(.cyan)
                .font(.system(size: 14, weight: .medium))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
