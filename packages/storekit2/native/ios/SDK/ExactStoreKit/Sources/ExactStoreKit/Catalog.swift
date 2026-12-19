import Foundation
import StoreKit

public typealias Period = StorePeriod
public typealias Eligibility = IntroEligibility

public enum CatalogError: Error, Equatable, Sendable {
    case invalidProductID(String)
    case unknownProduct(String)
}

extension CatalogError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidProductID(let id):
            return "Invalid product identifier: \(id.debugDescription)."
        case .unknownProduct(let id):
            return "Unknown product identifier: \(id.debugDescription)."
        }
    }
}

public enum Catalog {
    public static func products(_ ids: [String]) async throws -> [StoreProduct] {
        let requestedIDs = try identifiers(ids)
        guard !requestedIDs.isEmpty else { return [] }

        let foundProducts = try await Product.products(for: requestedIDs)
        return orderedProducts(requestedIDs, products: foundProducts)
    }

    public static func eligibility(_ id: String) async throws -> Eligibility {
        let storeProduct = try await product(id)

        guard let subscription = storeProduct.subscription,
              let introductoryOffer = subscription.introductoryOffer
        else {
            return introductoryEligibility(offerPaymentMode: nil, isStoreKitEligible: false)
        }

        let isStoreKitEligible = await subscription.isEligibleForIntroOffer
        return introductoryEligibility(
            offerPaymentMode: introductoryOffer.paymentMode,
            isStoreKitEligible: isStoreKitEligible
        )
    }

    static func product(_ id: String) async throws -> Product {
        let validID = try identifier(id)
        let found = try await Product.products(for: [validID])
        guard found.count == 1 else {
            throw CatalogError.unknownProduct(validID)
        }
        return found[0]
    }

    static func identifiers(_ ids: [String]) throws -> [String] {
        var seen = Set<String>()
        var uniqueIDs: [String] = []
        uniqueIDs.reserveCapacity(ids.count)

        for rawID in ids {
            let id = try identifier(rawID)
            if seen.insert(id).inserted {
                uniqueIDs.append(id)
            }
        }
        return uniqueIDs
    }

    static func identifier(_ id: String) throws -> String {
        let unpadded = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !unpadded.isEmpty, unpadded == id else {
            throw CatalogError.invalidProductID(id)
        }
        return id
    }

    static func orderedProducts(_ requestedIDs: [String], products: [Product]) -> [StoreProduct] {
        orderedByRequest(requestedIDs: requestedIDs, found: products) { $0.id }
            .map { product($0) }
    }

    static func orderedByRequest<Found>(
        requestedIDs: [String],
        found: [Found],
        id: (Found) -> String
    ) -> [Found] {
        var foundByID: [String: Found] = [:]
        foundByID.reserveCapacity(found.count)
        for item in found {
            let itemID = id(item)
            if foundByID[itemID] == nil {
                foundByID[itemID] = item
            }
        }
        return requestedIDs.compactMap { foundByID[$0] }
    }

    static func product(_ product: Product) -> StoreProduct {
        let subscription = product.subscription
        return StoreProduct(
            id: product.id,
            displayName: product.displayName,
            description: product.description,
            displayPrice: product.displayPrice,
            price: decimalString(product.price),
            currencyCode: product.priceFormatStyle.currencyCode,
            type: normalizedProductType(product.type),
            subscriptionPeriod: period(subscription?.subscriptionPeriod),
            introductoryOffer: subscription?.introductoryOffer.map {
                IntroOffer(
                    displayPrice: $0.displayPrice,
                    period: period($0.period),
                    periodCount: $0.periodCount,
                    paymentMode: paymentMode($0.paymentMode)
                )
            }
        )
    }

    static func period(_ period: Product.SubscriptionPeriod?) -> StorePeriod? {
        period.map { self.period($0) }
    }

    static func period(_ period: Product.SubscriptionPeriod) -> StorePeriod {
        StorePeriod(
            value: period.value,
            unit: normalizedPeriodUnit(period.unit)
        )
    }

    static func normalizedProductType(_ type: Product.ProductType) -> String {
        if type == .consumable { return "consumable" }
        if type == .nonConsumable { return "nonConsumable" }
        if type == .autoRenewable { return "autoRenewable" }
        if type == .nonRenewable { return "nonRenewable" }
        return "unknown"
    }

    static func normalizedPeriodUnit(_ unit: Product.SubscriptionPeriod.Unit) -> String {
        switch unit {
        case .day:
            return "day"
        case .week:
            return "week"
        case .month:
            return "month"
        case .year:
            return "year"
        @unknown default:
            return "unknown"
        }
    }

    static func paymentMode(_ mode: Product.SubscriptionOffer.PaymentMode) -> String {
        if mode == .freeTrial { return "freeTrial" }
        if mode == .payAsYouGo { return "payAsYouGo" }
        if mode == .payUpFront { return "payUpFront" }
        return "unknown"
    }

    static func introductoryEligibility(
        offerPaymentMode: Product.SubscriptionOffer.PaymentMode?,
        isStoreKitEligible: Bool
    ) -> Eligibility {
        guard let offerPaymentMode, isStoreKitEligible else {
            return Eligibility(eligibleForIntroOffer: false, eligibleForFreeTrial: false)
        }

        return Eligibility(
            eligibleForIntroOffer: true,
            eligibleForFreeTrial: paymentMode(offerPaymentMode) == "freeTrial"
        )
    }

    static func decimalString(_ decimal: Decimal) -> String {
        NSDecimalNumber(decimal: decimal).stringValue
    }
}
