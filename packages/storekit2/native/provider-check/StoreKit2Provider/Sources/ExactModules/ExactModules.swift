public enum CallOrigin: String, Sendable, Equatable, Hashable {
    case app
    case userGesture
    case systemWake
    case `internal`
}

public struct LeaseId: Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }
}

public struct CallContext: Sendable, Equatable {
    public let sessionId: UInt64
    public let generation: UInt64
    public let owner: UInt64
    public let requestId: UInt64
    public let origin: CallOrigin
    public let userActivation: Bool
    public let foreground: Bool
    public let parentLease: LeaseId?
    public let presentationId: UInt64?

    public init(
        sessionId: UInt64,
        generation: UInt64,
        owner: UInt64,
        requestId: UInt64,
        origin: CallOrigin,
        userActivation: Bool,
        foreground: Bool,
        parentLease: LeaseId? = nil,
        presentationId: UInt64? = nil
    ) {
        self.sessionId = sessionId
        self.generation = generation
        self.owner = owner
        self.requestId = requestId
        self.origin = origin
        self.userActivation = userActivation
        self.foreground = foreground
        self.parentLease = parentLease
        self.presentationId = presentationId
    }
}

public struct CallbackAuthority: Sendable, Equatable, Hashable {
    public let sessionId: UInt64
    public let generation: UInt64
    public let owner: UInt64
    public let requestId: UInt64
    public let leaseId: LeaseId?

    public init(
        sessionId: UInt64,
        generation: UInt64,
        owner: UInt64,
        requestId: UInt64,
        leaseId: LeaseId?
    ) {
        self.sessionId = sessionId
        self.generation = generation
        self.owner = owner
        self.requestId = requestId
        self.leaseId = leaseId
    }
}
