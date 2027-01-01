import Foundation

/// 增量 SSE 事件切分器：按空行（`\n\n`、`\r\r`、`\r\n\r\n`）切出完整事件块。
///
/// 流式响应期间每个字节都会经过这里；旧实现为每个字节维护 `lastBytes` 数组并调用
/// 多次 `suffix(...).elementsEqual([...])`，每个字节产生多次堆数组分配。这里用四个
/// 标量寄存器保存最近字节窗口、只维护单一预分配字节缓冲，热路径不做逐字节堆分配。
struct SSEEventFramer {
    private var buffer: [UInt8] = []
    private var eventStart = 0
    private var b1: UInt8 = 0
    private var b2: UInt8 = 0
    private var b3: UInt8 = 0
    private var b4: UInt8 = 0

    init(initialCapacity: Int = 8192) {
        buffer.reserveCapacity(max(0, initialCapacity))
    }

    /// 喂入一个字节；若恰好凑齐事件结束空行且事件体非空，返回该事件（不含分隔空行）。
    mutating func process(byte: UInt8) -> Data? {
        b4 = b3
        b3 = b2
        b2 = b1
        b1 = byte
        buffer.append(byte)

        let hitCRLF = b4 == 0x0D && b3 == 0x0A && b2 == 0x0D && b1 == 0x0A
        let hitLF = b2 == 0x0A && b1 == 0x0A
        let hitCR = b2 == 0x0D && b1 == 0x0D
        guard hitCRLF || hitLF || hitCR else { return nil }

        let delimiterLength = hitCRLF ? 4 : 2
        let eventEnd = buffer.count - delimiterLength
        let start = eventStart
        eventStart = buffer.count
        b1 = 0
        b2 = 0
        b3 = 0
        b4 = 0

        let event = eventEnd > start ? Data(buffer[start..<eventEnd]) : nil
        compactIfNeeded()
        return event
    }

    /// 流结束时返回未以空行结尾的剩余内容（若有）。
    mutating func flushTail() -> Data? {
        guard buffer.count > eventStart else { return nil }
        let tail = Data(buffer[eventStart..<buffer.count])
        eventStart = buffer.count
        compactIfNeeded()
        return tail
    }

    private mutating func compactIfNeeded() {
        guard eventStart >= 16_384 else { return }
        buffer.removeFirst(eventStart)
        eventStart = 0
    }
}
