import Foundation

// MARK: - 事件

@MainActor
public enum ProjectRAGEvent: Sendable, Equatable {
    case initialized
    case projectChanged(String?)
    case indexingStarted(String)
    case indexingFinished(String)
}

// MARK: - 观察者句柄

@MainActor
public protocol ProjectRAGObserverHandle: AnyObject {
    func cancel()
}

@MainActor
public final class NoopProjectRAGObserverHandle: ProjectRAGObserverHandle {
    public init() {}
    public func cancel() {}
}
