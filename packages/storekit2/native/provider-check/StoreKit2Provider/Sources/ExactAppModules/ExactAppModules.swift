import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum ExactNativeAction {
    case activate, controlchange, hoverenter, hoverleave, focus, blur, key, submit, load, message
}

public final class ExactTicket: @unchecked Sendable {
    private let lock = NSLock()
    private var onStop: (@Sendable () -> Void)?

    public init(_ onStop: @escaping @Sendable () -> Void) {
        self.onStop = onStop
    }

    public func stop() {
        let cancel = lock.withLock {
            defer { onStop = nil }
            return onStop
        }
        cancel?()
    }

    deinit {
        stop()
    }
}

public struct ExactFrameTick {
    public let now: Double
    public let dt: Double
}

@MainActor
public final class ExactModuleContext {
    public init() {}

    public func frames(_ body: @escaping (ExactFrameTick) -> Void) -> ExactTicket {
        ExactTicket {}
    }

    public func after(_ ms: Double, _ body: @escaping @MainActor @Sendable () -> Void) -> ExactTicket {
        ExactTicket {}
    }

    public func close() {}
}

public final class ExactReply {
    private let completion: (Result<[String: Any], Error>) -> Void

    public init(_ completion: @escaping (Result<[String: Any], Error>) -> Void) {
        self.completion = completion
    }

    public func send(_ value: [String: Any]) {
        completion(.success(value))
    }

    public func fail(_ message: String) {
        completion(.failure(NSError(domain: "ExactModule", code: 1, userInfo: [NSLocalizedDescriptionKey: message])))
    }
}

@MainActor
public final class ExactNativeEvents {
    public init(emit: @escaping (ExactNativeAction, String) -> Void, onIntrinsicSize: @escaping (CGSize) -> Void) {}

    public func press() {}
    public func change(_ value: String) {}
    public func hover(_ over: Bool) {}
    public func focus() {}
    public func blur() {}
    public func key(_ chord: String) {}
    public func submit() {}
    public func load() {}
    public func message(_ text: String) {}

    public func event(_ name: String, _ args: [Any] = []) throws {}
    public func event(_ name: String, encoded payload: Data) throws {}
    public func intrinsicSize(_ size: CGSize) {}
}

#if canImport(UIKit)
public typealias ExactNativeView = UIView
#elseif canImport(AppKit)
public typealias ExactNativeView = NSView
#else
public typealias ExactNativeView = AnyObject
#endif

@MainActor
open class ExactNativeInstance {
    public let events: ExactNativeEvents

    public init(events: ExactNativeEvents) {
        self.events = events
    }

    open var view: ExactNativeView {
        fatalError("ExactNativeInstance subclasses must override var view")
    }

    public static func encodeProps(_ props: [String: String], structured: Set<String>) throws -> Data {
        try JSONSerialization.data(withJSONObject: props)
    }

    open func setProps(_ props: [String: String]) throws {}
    open func command(_ name: String, args: [String: Any]) throws {}
    open func destroy() {}
}

@MainActor
public final class ExactNativeFactory {
    public let firstFrame: Bool

    public init<M: ExactModule>(for _: M.Type, firstFrame: Bool = false, _ make: @escaping (M, [String: String], ExactNativeEvents) throws -> ExactNativeInstance) {
        self.firstFrame = firstFrame
    }

    public func create(module: ExactModule, props: [String: String], events: ExactNativeEvents) throws -> ExactNativeInstance {
        fatalError("ExactNativeFactory is unavailable in the compile check")
    }
}

@MainActor
open class ExactModule {
    public let context: ExactModuleContext

    public required init(context: ExactModuleContext) {
        self.context = context
    }

    open class var views: [String: ExactNativeFactory] { [:] }

    open func call(_ request: [String: Any]) throws -> [String: Any] {
        [:]
    }

    open func later(_ request: [String: Any], reply: ExactReply) {
        do {
            reply.send(try call(request))
        } catch {
            reply.fail(error.localizedDescription)
        }
    }

    open func destroy() {}
}
