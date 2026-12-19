struct LocalStorekit2_ProductsArgs: Sendable, Equatable {
    let ids: [String]
    init(ids: [String]) { self.ids = ids }
    func validate() throws {}
}

struct LocalStorekit2_IntroductoryEligibilityArgs: Sendable, Equatable {
    let productId: String
    init(productId: String) { self.productId = productId }
    func validate() throws {}
}

struct LocalStorekit2_PurchaseArgs: Sendable, Equatable {
    let productId: String
    let appAccountToken: String?
    init(productId: String, appAccountToken: String?) {
        self.productId = productId
        self.appAccountToken = appAccountToken
    }
    func validate() throws {}
}

struct LocalStorekit2_RestoreArgs: Sendable, Equatable {
    init() {}
    func validate() throws {}
}

struct LocalStorekit2_UnfinishedArgs: Sendable, Equatable {
    init() {}
    func validate() throws {}
}

struct LocalStorekit2_FinishArgs: Sendable, Equatable {
    let transactionId: String
    init(transactionId: String) { self.transactionId = transactionId }
    func validate() throws {}
}

struct StorePeriod: Sendable, Equatable {
    let value: Int64
    let unit: String
}

struct IntroOffer: Sendable, Equatable {
    let displayPrice: String
    let period: StorePeriod
    let periodCount: Int64
    let paymentMode: String
}

struct StoreProduct: Sendable, Equatable {
    let id: String
    let displayName: String
    let description: String
    let displayPrice: String
    let price: String
    let currencyCode: String
    let type: String
    let subscriptionPeriod: StorePeriod?
    let introductoryOffer: IntroOffer?
}

struct IntroEligibility: Sendable, Equatable {
    let eligibleForIntroOffer: Bool
    let eligibleForFreeTrial: Bool
}

struct SignedTransaction: Sendable, Equatable {
    let transactionId: String
    let originalTransactionId: String
    let productId: String
    let signedTransactionInfo: String
    let revoked: Bool
    let upgraded: Bool
}

struct Purchase: Sendable, Equatable {
    let state: String
    let transaction: SignedTransaction?
}

extension StorePeriod: Codable {}
extension IntroOffer: Codable {}
extension StoreProduct: Codable {}
extension IntroEligibility: Codable {}
extension SignedTransaction: Codable {}
extension Purchase: Codable {}
