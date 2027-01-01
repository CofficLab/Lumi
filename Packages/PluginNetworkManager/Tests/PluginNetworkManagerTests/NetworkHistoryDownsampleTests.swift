import Foundation
import Testing
@testable import PluginNetworkManager

/// 回归：切换到 30 天历史档位严重卡顿。
///
/// 30 天长期缓冲约有 2.7 万～4.3 万条分钟样本，原先把全部样本直接喂给 4 个
/// `MiniGraphArea` / `MiniGraphLine` Shape，单次软件光栅化实测超过 1.2 秒，
/// 切换档位、悬浮十字线/tooltip 重绘或 Popover 重排都会反复阻塞主线程。
@Suite("NetworkHistoryDownsample")
@MainActor
struct NetworkHistoryDownsampleTests {
    private func makePoints(count: Int, start: TimeInterval = 0, step: TimeInterval = 60) -> [NetworkDataPoint] {
        (0..<count).map { index in
            NetworkDataPoint(
                timestamp: start + Double(index) * step,
                downloadSpeed: 1000 + Double(index % 97),
                uploadSpeed: 500 + Double(index % 53)
            )
        }
    }

    @Test("短范围点数不超过上限时原样返回不降采样")
    func shortRangesAreNotDownsampled() {
        for count in [1, 60, 240, 912, 2400] {
            let points = makePoints(count: count)
            let result = NetworkHistoryGraphView.downsampledForRendering(points, maxCount: 2400)
            #expect(result.count == count)
            #expect(result.map(\.timestamp) == points.map(\.timestamp))
            #expect(result.map(\.downloadSpeed) == points.map(\.downloadSpeed))
            #expect(result.map(\.uploadSpeed) == points.map(\.uploadSpeed))
        }
    }

    @Test("长范围降采样后点数不得超过渲染上限且首尾点必须保留")
    func downsampleBoundsCountAndKeepsEndpoints() {
        let maxBufferPoints = 43_200
        let points = makePoints(count: maxBufferPoints)

        let result = NetworkHistoryGraphView.downsampledForRendering(points)
        #expect(result.count <= 2400)
        #expect(result.count >= 1000)
        #expect(result.first?.timestamp == points.first?.timestamp)
        #expect(result.last?.timestamp == points.last?.timestamp)
        #expect(result.first?.downloadSpeed == points.first?.downloadSpeed)
        #expect(result.last?.downloadSpeed == points.last?.downloadSpeed)
        for i in 1..<result.count {
            #expect(result[i].timestamp >= result[i - 1].timestamp)
        }

        let custom = NetworkHistoryGraphView.downsampledForRendering(points, maxCount: 800)
        #expect(custom.count <= 800)
        #expect(custom.count >= 300)
        #expect(custom.first?.timestamp == points.first?.timestamp)
        #expect(custom.last?.timestamp == points.last?.timestamp)

        let tinyBudget = NetworkHistoryGraphView.downsampledForRendering(points, maxCount: 1)
        #expect(tinyBudget.count >= 1)
        #expect(tinyBudget.count <= 4)
        #expect(tinyBudget.last?.timestamp == points.last?.timestamp)
    }

    @Test("极端尖峰与深谷在降采样后不得丢失且纵轴峰值不变")
    func downsamplePreservesGlobalExtremaAndIsolatedSpike() {
        var points = (0..<30_000).map { index in
            NetworkDataPoint(timestamp: Double(index) * 60, downloadSpeed: 100, uploadSpeed: 100)
        }
        points[12_345] = NetworkDataPoint(timestamp: Double(12_345) * 60, downloadSpeed: 999_999, uploadSpeed: 100)
        points[27_777] = NetworkDataPoint(timestamp: Double(27_777) * 60, downloadSpeed: 100, uploadSpeed: 888_888)
        points[5_432] = NetworkDataPoint(timestamp: Double(5_432) * 60, downloadSpeed: 0.5, uploadSpeed: 100)

        let downsampled = NetworkHistoryGraphView.downsampledForRendering(points)
        #expect(downsampled.map(\.downloadSpeed).contains(999_999))
        #expect(downsampled.map(\.uploadSpeed).contains(888_888))
        #expect(downsampled.map(\.downloadSpeed).min() == 0.5)
        #expect(downsampled.contains { $0.timestamp == Double(12_345) * 60 })
        #expect(downsampled.contains { $0.timestamp == Double(27_777) * 60 })

        let fullMax = ChartGeometry.maxValue(of: points)
        let geometry = ChartGeometry(points: downsampled, maxValue: fullMax)
        #expect(geometry.downloadValues.count == downsampled.count)
        #expect(geometry.uploadValues.count == downsampled.count)
        #expect(geometry.maxValue == fullMax)
        #expect(geometry.maxValue == ChartGeometry.maxValue(of: downsampled))
    }

    @Test("降采样后时间位置仍按真实时间戳映射且全量悬停命中不受影响")
    func downsampledPointsKeepTimeFractionsAndHoverAccuracy() {
        // 20 天数据 + 中间 5 天采样空档，共约 2.16 万个样本。
        var points = makePoints(count: 10_000, start: 0, step: 60)
        points += makePoints(count: 11_600, start: 10_000 * 60 + 5 * 86_400, step: 60)

        let downsampled = NetworkHistoryGraphView.downsampledForRendering(points)
        #expect(downsampled.count < points.count)

        let fractions = NetworkHistoryGraphView.timeFractions(for: downsampled)
        #expect(fractions?.count == downsampled.count)
        #expect(fractions?.first == 0)
        #expect(fractions?.last == 1)
        if let fractions {
            for i in 1..<fractions.count {
                #expect(fractions[i] >= fractions[i - 1])
            }
        }

        // 悬停提示仍在全量 dataPoints 上二分查找，能命中降采样后可能略去的原始样本。
        let targetTimestamp = points[5_001].timestamp
        let firstTimestamp = points[0].timestamp
        let lastTimestamp = points[points.count - 1].timestamp
        let fraction = (targetTimestamp - firstTimestamp) / (lastTimestamp - firstTimestamp)
        let index = NetworkHistoryGraphView.nearestIndex(forXFraction: fraction, in: points)
        #expect(index != nil)
        if let index {
            #expect(abs(points[index].timestamp - targetTimestamp) <= 1)
        }
    }
}
