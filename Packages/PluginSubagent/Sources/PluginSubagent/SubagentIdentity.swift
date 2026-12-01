import Foundation

/// 子代理名字解析失败的原因（#1328 Task 1）。
public enum SubagentNameError: Error, Equatable {
    /// 不满足命名规则，附带去空白后的原始输入。
    case invalid(String)
    /// 同一父会话下已被占用，附带名字。
    case duplicate(String)
}

/// 树内名字规则：3-32 位，小写字母开头，其余为小写字母、数字或连字符。
///
/// 根会话固定叫 `lead`，子代理不得占用该名字。名字只在父会话的
/// 子代理范围内要求唯一，不同父会话的名字空间互不影响。
public enum SubagentNamePolicy {
    /// 根会话的固定可寻址名。
    public static let rootName = "lead"

    public static let minLength = 3
    public static let maxLength = 32
    static let defaultPrefix = "agent-"

    /// 去首尾空白后校验；`lead` 作为根保留名一律不可分配给子代理。
    public static func isValid(_ raw: String) -> Bool {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (minLength...maxLength).contains(name.count) else { return false }
        guard name != rootName else { return false }
        var isFirstScalar = true
        for scalar in name.unicodeScalars {
            let value = scalar.value
            let isLowercaseLetter = (97...122).contains(value)
            if isFirstScalar {
                guard isLowercaseLetter else { return false }
                isFirstScalar = false
                continue
            }
            let isDigit = (48...57).contains(value)
            let isHyphen = value == 45
            guard isLowercaseLetter || isDigit || isHyphen else { return false }
        }
        return true
    }

    /// 默认名 `agent-1`、`agent-2`……取第一个未占用的序号。
    public static func defaultName(avoiding used: Set<String>) -> String {
        var index = 1
        while used.contains(defaultPrefix + String(index)) {
            index += 1
        }
        return defaultPrefix + String(index)
    }
}

/// 在父会话内分配并占用子代理名字。
///
/// 已持久化载荷覆盖重启前的历史委托；内存占用覆盖同一回合并发派发、
/// 载荷尚未落库的在途委托。分配是同步的主线程操作，两次并发调用之间
/// 不存在可交错的等待点，因此默认名不会撞车。
@MainActor
public final class SubagentNameAllocator {
    private var reserved: [UUID: Set<String>] = [:]

    public init() {}

    /// 解析显式名字或分配默认名，并在父会话内占用。
    ///
    /// - Parameters:
    ///   - requested: 模型给的名字（已去空白），缺省表示使用默认名。
    ///   - parentConversationID: 名字空间的所属父会话。
    ///   - persistedNames: 已落库的委托载荷里的名字。
    /// - Throws: `SubagentNameError.invalid` / `.duplicate`。
    public func allocate(
        requested: String?,
        parentConversationID: UUID,
        persistedNames: Set<String>
    ) throws -> String {
        var used = persistedNames
        used.formUnion(reserved[parentConversationID] ?? [])

        let name: String
        if let requested {
            let trimmed = requested.trimmingCharacters(in: .whitespacesAndNewlines)
            guard SubagentNamePolicy.isValid(trimmed) else {
                throw SubagentNameError.invalid(trimmed)
            }
            guard !used.contains(trimmed) else {
                throw SubagentNameError.duplicate(trimmed)
            }
            name = trimmed
        } else {
            name = SubagentNamePolicy.defaultName(avoiding: used)
        }

        reserved[parentConversationID, default: []].insert(name)
        return name
    }

    /// 子会话创建失败时退回占用，避免名字被永久占住。
    public func release(_ name: String, parentConversationID: UUID) {
        reserved[parentConversationID]?.remove(name)
    }
}
