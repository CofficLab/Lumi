import SwiftUI

/// 读 / 写两条折线的迷你历史图（最近 60 个采样点）。
struct DiskIOSparkline: View {
    let read: [Double]
    let write: [Double]
    let readColor: Color
    let writeColor: Color

    var body: some View {
        GeometryReader { geometry in
            let maxValue = max(read.max() ?? 0, write.max() ?? 0, 1)

            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(readColor.opacity(0.05))

                path(for: read, size: geometry.size, maxValue: maxValue)
                    .stroke(readColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                path(for: write, size: geometry.size, maxValue: maxValue)
                    .stroke(writeColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func path(for values: [Double], size: CGSize, maxValue: Double) -> Path {
        var path = Path()
        guard values.count > 1, size.width > 0, size.height > 0 else { return path }

        let stepX = size.width / CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let clamped = min(max(value, 0), maxValue)
            let x = stepX * CGFloat(index)
            let y = size.height - (size.height - 2) * CGFloat(clamped / maxValue) - 1
            let point = CGPoint(x: x, y: y)
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}
