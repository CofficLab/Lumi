import Foundation
import JSONRPC
import LanguageServerProtocol

public enum ManagedLSPConnectionError: Error, LocalizedError, Sendable {
    case initializationTimedOut
    case requestTimedOut(method: String)
    case alreadyShutdown
    case initializationCancelled

    public var errorDescription: String? {
        switch self {
        case .initializationTimedOut:
            return "LSP initialize request timed out"
        case .requestTimedOut(let method):
            return "LSP request timed out: \(method)"
        case .alreadyShutdown:
            return "LSP connection has been shut down"
        case .initializationCancelled:
            return "LSP initialization was superseded or cancelled"
        }
    }
}

public final class ServerCapabilitiesBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: ServerCapabilities

    public init(_ initial: ServerCapabilities = ServerCapabilities()) {
        self.value = initial
    }

    public func get() -> ServerCapabilities {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    public func update(_ body: (inout ServerCapabilities) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        body(&value)
    }
}

public final class LSPProcessHandle: @unchecked Sendable {
    public let process: Process

    public init(process: Process) {
        self.process = process
    }

    public var pid: pid_t { process.processIdentifier }

    public func terminateIfRunning() {
        if process.isRunning {
            process.terminate()
        }
    }
}

private final class TimeoutRaceState<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false
    private var workTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?

    func setTasks(work: Task<Void, Never>, timeout: Task<Void, Never>) {
        lock.lock()
        let alreadyCompleted = completed
        if !alreadyCompleted {
            workTask = work
            timeoutTask = timeout
        }
        lock.unlock()
        if alreadyCompleted {
            work.cancel()
            timeout.cancel()
        }
    }

    func complete(_ body: () -> Void) {
        lock.lock()
        guard !completed else {
            lock.unlock()
            return
        }
        completed = true
        let work = workTask
        let timeout = timeoutTask
        workTask = nil
        timeoutTask = nil
        lock.unlock()

        work?.cancel()
        timeout?.cancel()
        body()
    }
}

private struct SendableChannelBox: @unchecked Sendable {
    let channel: any ServerConnection
}

private final class PumpTaskBox: @unchecked Sendable {
    var task: Task<Void, Never>?
}

/// 替代 `InitializingServer` 的稳健 LSP 客户端连接。
///
/// 修复上游 `InitializingServer` 的三类问题：
/// - 初始化期间收到 `client/registerCapability` 触发 `fatalError`；未处理的 server request 被静默丢弃导致服务器挂死。
/// - 事件泵串行 `await` 每个 server request，阻塞后续请求与响应。
/// - `shutdown` / `exit` 在异常状态下触发 `fatalError`。
public actor ManagedLSPConnection: ServerConnection {
    private let channelBox: SendableChannelBox
    private let initializeParamsProvider: @Sendable () async throws -> InitializeParams
    public nonisolated let eventSequence: AsyncStream<ServerEvent>
    private let eventContinuation: AsyncStream<ServerEvent>.Continuation
    public nonisolated let capabilitiesBox: ServerCapabilitiesBox

    private var workspaceFoldersProvider: @Sendable () -> [WorkspaceFolder]
    private let pumpTaskBox = PumpTaskBox()
    private var initializationTask: Task<InitializationResponse, Error>?
    private var initializationAttempt: UInt64 = 0
    private var isInitialized = false
    private var initializedResponse: InitializationResponse?
    private var didShutdown = false

    public var initializationTimeoutNanoseconds: UInt64 = 60_000_000_000
    public var shutdownTimeoutNanoseconds: UInt64 = 3_000_000_000

    // 测试用：模拟首次初始化卡住、旧初始化迟到完成等时序。
    var initializeOverrideForTesting: (@Sendable () async throws -> InitializationResponse)?

    public init(
        channel: any ServerConnection,
        initializeParamsProvider: @escaping @Sendable () async throws -> InitializeParams,
        workspaceFolders: [WorkspaceFolder] = [],
        workspaceFoldersProvider: (@Sendable () -> [WorkspaceFolder])? = nil,
        capabilities: ServerCapabilities = ServerCapabilities()
    ) {
        self.channelBox = SendableChannelBox(channel: channel)
        self.initializeParamsProvider = initializeParamsProvider
        self.workspaceFoldersProvider = workspaceFoldersProvider ?? { workspaceFolders }
        self.capabilitiesBox = ServerCapabilitiesBox(capabilities)
        let stream = AsyncStream<ServerEvent>.makeStream(bufferingPolicy: .unbounded)
        self.eventSequence = stream.stream
        self.eventContinuation = stream.continuation
        pumpTaskBox.task = Task { [weak self] in
            await self?.pumpEvents()
        }
    }

    public nonisolated var capabilities: ServerCapabilities {
        capabilitiesBox.get()
    }

    public var isInitializedForTesting: Bool { isInitialized }

    // MARK: - ServerConnection

    public func sendNotification(_ notif: ClientNotification) async throws {
        if case .exit = notif {
            didShutdown = true
        }
        try await channelBox.channel.sendNotification(notif)
    }

    public func sendRequest<Response: Decodable & Sendable>(_ request: ClientRequest) async throws -> Response {
        guard !didShutdown else { throw ManagedLSPConnectionError.alreadyShutdown }
        return try await channelBox.channel.sendRequest(request)
    }

    // MARK: - Lifecycle

    @discardableResult
    public func initializeIfNeeded() async throws -> InitializationResponse {
        if didShutdown { throw ManagedLSPConnectionError.alreadyShutdown }
        if isInitialized, let initializedResponse { return initializedResponse }
        if let initializationTask {
            return try await initializationTask.value
        }

        initializationAttempt &+= 1
        let attempt = initializationAttempt
        let task = Task<InitializationResponse, Error> { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.performInitialization(attempt: attempt)
        }
        initializationTask = task
        return try await task.value
    }

    private func performInitialization(attempt: UInt64) async throws -> InitializationResponse {
        do {
            let response: InitializationResponse
            if let initializeOverrideForTesting {
                response = try await initializeOverrideForTesting()
            } else {
                let params = try await initializeParamsProvider()
                let timeoutNs = initializationTimeoutNanoseconds
                let channelBox = self.channelBox
                response = try await Self.withTimeout(
                    nanoseconds: timeoutNs,
                    onTimeout: { ManagedLSPConnectionError.initializationTimedOut }
                ) {
                    try await channelBox.channel.initialize(params)
                }
            }

            guard !Task.isCancelled, !didShutdown, initializationAttempt == attempt else {
                throw ManagedLSPConnectionError.initializationCancelled
            }

            capabilitiesBox.update { caps in
                caps = response.capabilities
            }
            try await channelBox.channel.initialized(InitializedParams())

            guard !Task.isCancelled, !didShutdown, initializationAttempt == attempt else {
                throw ManagedLSPConnectionError.initializationCancelled
            }

            isInitialized = true
            initializedResponse = response
            initializationTask = nil
            return response
        } catch {
            if initializationAttempt == attempt {
                initializationTask = nil
            }
            throw error
        }
    }

    /// 中止当前进行中的初始化，使下一次 `initializeIfNeeded` 重新发起握手（用于传输层重置或测试门闩场景）。
    func resetInitializationForRetry() {
        initializationAttempt &+= 1
        initializationTask?.cancel()
        initializationTask = nil
        isInitialized = false
        initializedResponse = nil
    }

    public func shutdownAndExit() async throws {
        if didShutdown { return }
        didShutdown = true
        initializationAttempt &+= 1
        initializationTask?.cancel()
        initializationTask = nil
        isInitialized = false
        initializedResponse = nil
        pumpTaskBox.task?.cancel()
        pumpTaskBox.task = nil
        defer { eventContinuation.finish() }

        let channelBox = self.channelBox
        let timeoutNs = shutdownTimeoutNanoseconds
        do {
            try await Self.withTimeout(
                nanoseconds: timeoutNs,
                onTimeout: { ManagedLSPConnectionError.requestTimedOut(method: "shutdown") }
            ) {
                try await channelBox.channel.shutdown()
            }
        } catch {
            // 服务器无响应或已退出时仍继续发送 exit。
        }
        try? await channelBox.channel.exit()
    }

    // MARK: - Timeout

    static func withTimeout<T: Sendable>(
        nanoseconds: UInt64,
        onTimeout: @escaping @Sendable () -> Error,
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        let state = TimeoutRaceState<T>()
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let work = Task {
                do {
                    let value = try await operation()
                    state.complete {
                        continuation.resume(returning: value)
                    }
                } catch {
                    state.complete {
                        continuation.resume(throwing: error)
                    }
                }
            }
            let timeout = Task {
                do {
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    return
                }
                state.complete {
                    continuation.resume(throwing: onTimeout())
                }
            }
            state.setTasks(work: work, timeout: timeout)
        }
    }

    // MARK: - Event Pump & Server Requests

    private func pumpEvents() async {
        let stream = channelBox.channel.eventSequence
        for await event in stream {
            if Task.isCancelled { break }
            switch event {
            case let .request(_, request):
                // 每个请求独立任务处理：慢请求（如 showMessageRequest）不会阻塞后续响应和请求。
                Task { [weak self] in
                    await self?.handleServerRequest(request)
                }
            case .notification, .error:
                eventContinuation.yield(event)
            }
        }
        eventContinuation.finish()
    }

    private func handleServerRequest(_ request: ServerRequest) async {
        switch request {
        case let .workspaceConfiguration(params, handler):
            await handler(.success(params.items.map { _ in LSPAny.hash([:]) }))
        case let .workspaceFolders(handler):
            let folders = workspaceFoldersProvider()
            let response: WorkspaceFoldersResponse = folders.isEmpty ? nil : folders
            await handler(.success(response))
        case let .workspaceApplyEdit(_, handler):
            await handler(.success(ApplyWorkspaceEditResult(applied: false)))
        case let .clientRegisterCapability(params, handler):
            capabilitiesBox.update { caps in
                for registration in params.registrations {
                    _ = try? caps.applyRegistration(registration)
                }
            }
            await handler(nil)
        case let .clientUnregisterCapability(params, handler):
            capabilitiesBox.update { caps in
                for unregistration in params.unregistrations {
                    _ = try? caps.applyUnregistration(unregistration)
                }
            }
            await handler(nil)
        case let .workspaceCodeLensRefresh(handler),
             let .workspaceSemanticTokenRefresh(handler),
             let .windowWorkDoneProgressCreate(_, handler):
            await handler(nil)
        case let .windowShowMessageRequest(_, handler):
            let response: ShowMessageRequestResponse = nil
            await handler(.success(response))
        case let .windowShowDocument(_, handler):
            await handler(.success(ShowDocumentResult(success: false)))
        case let .custom(_, _, handler):
            await handler(.success(LSPAny.null))
        }
    }
}
