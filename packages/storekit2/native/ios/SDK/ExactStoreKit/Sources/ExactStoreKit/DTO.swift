import Foundation

public struct StorePeriod: Sendable, Equatable { public let value: Int; public let unit: String }
public struct IntroOffer: Sendable, Equatable {
    public let displayPrice: String; public let period: StorePeriod
    public let periodCount: Int; public let paymentMode: String
}
public struct StoreProduct: Sendable, Equatable {
    public let id: String; public let displayName: String; public let description: String
    public let displayPrice: String; public let price: String; public let currencyCode: String
    public let type: String; public let subscriptionPeriod: StorePeriod?
    public let introductoryOffer: IntroOffer?
}
public struct IntroEligibility: Sendable, Equatable {
    public let eligibleForIntroOffer: Bool; public let eligibleForFreeTrial: Bool
}
