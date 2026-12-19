import ExactAppModules
import ExactStoreKit
import Foundation
import UIKit

import struct ExactModules.CallContext

final class Storekit2Module: ExactModule {
    private var updatesTask: Task<Void, Never>?

    func products(context: CallContext, args: LocalStorekit2_ProductsArgs) async throws -> [StoreProduct] {
        let products = try await ExactStoreKit.Catalog.products(args.ids)
        return products.map(contractProduct)
    }

    func introductoryEligibility(context: CallContext, args: LocalStorekit2_IntroductoryEligibilityArgs) async throws -> IntroEligibility {
        let value = try await ExactStoreKit.Catalog.eligibility(args.productId)
        return IntroEligibility(
            eligibleForIntroOffer: value.eligibleForIntroOffer,
            eligibleForFreeTrial: value.eligibleForFreeTrial
        )
    }

    @MainActor
    func purchase(context: CallContext, args: LocalStorekit2_PurchaseArgs) async throws -> Purchase {
        guard context.userActivation, context.foreground else {
            throw StoreKitServiceError.purchaseRequiresUserAction
        }
        let result = try await ExactStoreKit.Transactions.purchase(
            productId: args.productId, appAccountToken: args.appAccountToken
        )
        try Task.checkCancellation()
        switch result {
        case .success(let transaction):
            return Purchase(state: "success", transaction: contractTransaction(transaction))
        case .pending:
            return Purchase(state: "pending", transaction: nil)
        case .cancelled:
            return Purchase(state: "cancelled", transaction: nil)
        }
    }

    func restore(context: CallContext, args: LocalStorekit2_RestoreArgs) async throws -> [SignedTransaction] {
        try await ExactStoreKit.Transactions.restore().map(contractTransaction)
    }

    func unfinished(context: CallContext, args: LocalStorekit2_UnfinishedArgs) async throws -> [SignedTransaction] {
        try await ExactStoreKit.Transactions.unfinished().map(contractTransaction)
    }

    func finish(context: CallContext, args: LocalStorekit2_FinishArgs) async throws -> Bool {
        try await ExactStoreKit.Transactions.finish(args.transactionId)
    }

    @MainActor
    func updates(context: CallContext) -> AsyncStream<SignedTransaction> {
        updatesTask?.cancel()
        let (stream, continuation) = AsyncStream<SignedTransaction>.makeStream(bufferingPolicy: .bufferingNewest(1))
        updatesTask = Task {
            defer { continuation.finish() }
            let source = ExactStoreKit.Transactions.updates { contractTransaction($0) }
            for await transaction in source {
                try? Task.checkCancellation()
                guard !Task.isCancelled else { break }
                continuation.yield(transaction)
            }
        }
        return stream
    }

    override func destroy() {
        updatesTask?.cancel()
        updatesTask = nil
    }

    private func contractProduct(_ product: ExactStoreKit.StoreProduct) -> StoreProduct {
        StoreProduct(
            id: product.id,
            displayName: product.displayName,
            description: product.description,
            displayPrice: product.displayPrice,
            price: product.price,
            currencyCode: product.currencyCode,
            type: product.type,
            subscriptionPeriod: product.subscriptionPeriod.map(contractPeriod),
            introductoryOffer: product.introductoryOffer.map(contractIntroOffer)
        )
    }

    private func contractPeriod(_ period: ExactStoreKit.StorePeriod) -> StorePeriod {
        StorePeriod(value: Int64(period.value), unit: period.unit)
    }

    private func contractIntroOffer(_ offer: ExactStoreKit.IntroOffer) -> IntroOffer {
        IntroOffer(
            displayPrice: offer.displayPrice,
            period: contractPeriod(offer.period),
            periodCount: Int64(offer.periodCount),
            paymentMode: offer.paymentMode
        )
    }

    private func contractTransaction(_ transaction: ExactStoreKit.SignedTransaction) -> SignedTransaction {
        SignedTransaction(
            transactionId: transaction.transactionId,
            originalTransactionId: transaction.originalTransactionId,
            productId: transaction.productId,
            signedTransactionInfo: transaction.signedTransactionInfo,
            revoked: transaction.revoked,
            upgraded: transaction.upgraded
        )
    }
}

enum StoreKitServiceError: LocalizedError {
    case purchaseRequiresUserAction
    var errorDescription: String? {
        switch self {
        case .purchaseRequiresUserAction: return "StoreKit purchases require a foreground user action"
        }
    }
}
