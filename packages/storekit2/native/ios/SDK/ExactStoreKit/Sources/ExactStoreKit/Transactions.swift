import Foundation
import StoreKit

#if os(iOS)
import UIKit
#endif

public enum Purchase: Sendable, Equatable {
    case success(SignedTransaction)
    case pending
    case cancelled
}

public struct SignedTransaction: Sendable, Equatable {
    public let transactionId: String
    public let originalTransactionId: String
    public let productId: String
    public let signedTransactionInfo: String
    public let revoked: Bool
    public let upgraded: Bool
}

public enum TransactionError: Error, Sendable, Equatable {
    case invalidAppAccountToken
    case unverifiedTransaction
    case unsupportedPurchaseResult
}

extension TransactionError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidAppAccountToken:
            return "appAccountToken must be a valid UUID."
        case .unverifiedTransaction:
            return "StoreKit did not verify the transaction signature."
        case .unsupportedPurchaseResult:
            return "StoreKit returned an unsupported purchase result."
        }
    }
}

struct SignedTransactionFields: Sendable {
    let transactionId: UInt64
    let originalTransactionId: UInt64
    let productId: String
    let signedTransactionInfo: String
    let revoked: Bool
    let upgraded: Bool
}

enum TransactionVerification: Sendable {
    case verified(SignedTransactionFields)
    case unverified
}

enum PurchaseBranch: Sendable {
    case success(TransactionVerification)
    case pending
    case cancelled
}

public enum Transactions {
#if os(iOS)
    @MainActor
    public static func purchase(
        productId: String,
        appAccountToken: String?,
        in scene: UIWindowScene
    ) async throws -> Purchase {
        let options = try purchaseOptions(appAccountToken: appAccountToken)
        let product = try await Catalog.product(productId)
        try Task.checkCancellation()

        let result: Product.PurchaseResult
        if #available(iOS 17.0, macCatalyst 17.0, *) {
            result = try await product.purchase(confirmIn: scene, options: options)
        } else {
            result = try await product.purchase(options: options)
        }
        return try purchaseOutcome(from: result)
    }

    @MainActor
    public static func purchase(productId: String, appAccountToken: String?) async throws -> Purchase {
        let options = try purchaseOptions(appAccountToken: appAccountToken)
        let product = try await Catalog.product(productId)
        try Task.checkCancellation()
        let result = try await product.purchase(options: options)
        return try purchaseOutcome(from: result)
    }
#endif

    public static func restore() async throws -> [SignedTransaction] {
        try await AppStore.sync()
        return await verifiedTransactions(in: Transaction.currentEntitlements)
    }

    public static func unfinished() async throws -> [SignedTransaction] {
        await verifiedTransactions(in: Transaction.unfinished)
    }

    public static func finish(_ transactionId: String) async throws -> Bool {
        for await result in Transaction.unfinished {
            try Task.checkCancellation()
            let transactionVerification = verification(from: result)
            guard shouldFinish(transactionVerification, transactionId: transactionId),
                  case .verified(let transaction) = result else {
                continue
            }
            await transaction.finish()
            return true
        }
        return false
    }

    public static func updates<T: Sendable>(
        _ transform: @escaping @Sendable (SignedTransaction) -> T
    ) -> AsyncStream<T> {
        let updates = TransactionUpdatesIterator()
        return demandDrivenStream(
            next: { await updates.next() },
            transform: { verification -> T? in
                guard let signedTransaction = signedTransaction(from: verification) else {
                    return nil
                }
                return transform(signedTransaction)
            }
        )
    }

    static func purchaseOptions(appAccountToken: String?) throws -> Set<Product.PurchaseOption> {
        guard let appAccountToken else {
            return []
        }
        guard let token = UUID(uuidString: appAccountToken) else {
            throw TransactionError.invalidAppAccountToken
        }
        return [.appAccountToken(token)]
    }

    static func purchaseOutcome(from result: Product.PurchaseResult) throws -> Purchase {
        switch result {
        case .success(let verificationResult):
            return try purchaseOutcome(branch: .success(verification(from: verificationResult)))
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            throw TransactionError.unsupportedPurchaseResult
        }
    }

    static func purchaseOutcome(branch: PurchaseBranch) throws -> Purchase {
        switch branch {
        case .success(let verification):
            guard let signedTransaction = signedTransaction(from: verification) else {
                throw TransactionError.unverifiedTransaction
            }
            return .success(signedTransaction)
        case .pending:
            return .pending
        case .cancelled:
            return .cancelled
        }
    }

    static func verification(from result: VerificationResult<Transaction>) -> TransactionVerification {
        switch result {
        case .verified(let transaction):
            return .verified(
                SignedTransactionFields(
                    transactionId: transaction.id,
                    originalTransactionId: transaction.originalID,
                    productId: transaction.productID,
                    signedTransactionInfo: result.jwsRepresentation,
                    revoked: transaction.revocationDate != nil,
                    upgraded: transaction.isUpgraded
                )
            )
        case .unverified:
            return .unverified
        }
    }

    static func signedTransaction(from result: VerificationResult<Transaction>) -> SignedTransaction? {
        signedTransaction(from: verification(from: result))
    }

    static func signedTransaction(from verification: TransactionVerification) -> SignedTransaction? {
        guard case .verified(let fields) = verification else {
            return nil
        }
        return SignedTransaction(
            transactionId: String(fields.transactionId),
            originalTransactionId: String(fields.originalTransactionId),
            productId: fields.productId,
            signedTransactionInfo: fields.signedTransactionInfo,
            revoked: fields.revoked,
            upgraded: fields.upgraded
        )
    }

    static func appendSignedTransaction(
        from verification: TransactionVerification,
        to transactions: inout [SignedTransaction]
    ) {
        guard let signedTransaction = signedTransaction(from: verification) else {
            return
        }
        transactions.append(signedTransaction)
    }

    static func shouldFinish(
        _ verification: TransactionVerification,
        transactionId: String
    ) -> Bool {
        guard case .verified(let fields) = verification else {
            return false
        }
        return String(fields.transactionId) == transactionId
    }

    static func demandDrivenStream<Input: Sendable, Output: Sendable>(
        next: @escaping @Sendable () async -> Input?,
        transform: @escaping @Sendable (Input) -> Output?
    ) -> AsyncStream<Output> {
        AsyncStream(unfolding: {
            while !Task.isCancelled {
                guard let input = await next() else {
                    return nil
                }
                if let output = transform(input) {
                    return output
                }
            }
            return nil
        })
    }

    private static func verifiedTransactions(
        in results: Transaction.Transactions
    ) async -> [SignedTransaction] {
        var transactions: [SignedTransaction] = []
        for await result in results {
            appendSignedTransaction(from: verification(from: result), to: &transactions)
        }
        return transactions
    }
}

private actor TransactionUpdatesIterator {
    private var iterator: Transaction.Transactions.AsyncIterator

    init() {
        iterator = Transaction.updates.makeAsyncIterator()
    }

    func next() async -> TransactionVerification? {
        guard !Task.isCancelled else {
            return nil
        }
        var iterator = self.iterator
        let result = await iterator.next()
        self.iterator = iterator
        guard !Task.isCancelled, let result else {
            return nil
        }
        return Transactions.verification(from: result)
    }
}
