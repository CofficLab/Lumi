import LumiUI
import SwiftUI

/// 加载页品牌标记：亮黄圆盘 + 白色闪电，与 App Icon 的造型一致。
///
/// 用矢量绘制而不是位图：任意尺寸都清晰，也不依赖启动阶段资源目录是否就绪。
/// 经 `HostManifest.makeLoadingBrandOverlay` 交给 LumiFactory，渲染在通用进度环之内。
struct LumiLoadingBrandMark: View {
    @Environment(\.colorScheme) private var colorScheme

    private static let diameter: CGFloat = 104

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "FFD84D"), Color(hex: "FFA51F")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(
                    color: Color(hex: "FFB020").opacity(colorScheme == .dark ? 0.45 : 0.30),
                    radius: 16,
                    y: 6
                )

            Image(systemName: "bolt.fill")
                .font(.system(size: 46, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: Color(hex: "C56A00").opacity(0.25), radius: 2, y: 1)
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .accessibilityHidden(true)
    }
}

#Preview("Light") {
    LumiLoadingBrandMark()
        .padding(48)
        .background(Color.white)
}

#Preview("Dark") {
    LumiLoadingBrandMark()
        .padding(48)
        .background(Color(hex: "1C1C1A"))
}
