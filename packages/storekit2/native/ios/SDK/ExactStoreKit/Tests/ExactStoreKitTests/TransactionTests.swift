import Foundation
import StoreKit
import Testing

@testable import ExactStoreKit

@Suite("Transactions")
struct TransactionTests {
    @Test("Verified mapping preserves the original JWS and transaction fields")
    func verifiedMappingPreservesJWS() throws {
        let fields = makeTransactionFields(
            transactionId: 123456789,
            originalTransactionId: 123456000,
            productId: "com.exact.pro.monthly",
            signedTransactionInfo: "eyJhbGciOiJFUzI1NiJ9.eyJ0eXAiOiJKV1MifQ.c2lnbmF0dXJl",
            revoked: true,
            upgraded: true
        )

        let signedTransaction = try #require(
            Transactions.signedTransaction(from: .verified(fields))
        )

        #expect(signedTransaction.transactionId == "123456789")
        #expect(signedTransaction.originalTransactionId == "123456000")
        #expect(signedTransaction.productId == "com.exact.pro.monthly")
        #expect(signedTransaction.signedTransactionInfo == "eyJhbGciOiJFUzI1NiJ9.eyJ0eXAiOiJKV1MifQ.c2lnbmF0dXJl")
        #expect(signedTransaction.revoked)
        #expect(signedTransaction.upgraded)
    }

    @Test("Recovery accumulation keeps verified order and excludes unverified transactions")
    func recoveryAccumulationExcludesUnverifiedTransactions() {
        var recovered: [SignedTransaction] = []
        let verifications: [TransactionVerification] = [
            .verified(makeTransactionFields(transactionId: 1, signedTransactionInfo: "jws.one")),
            .unverified,
            .verified(makeTransactionFields(transactionId: 3, signedTransactionInfo: "jws.three")),
        ]

        for verification in verifications {
            Transactions.appendSignedTransaction(from: verification, to: &recovered)
        }

        #expect(recovered.map(\.transactionId) == ["1", "3"])
        #expect(recovered.map(\.signedTransactionInfo) == ["jws.one", "jws.three"])
    }

    @Test("Purchase options contain a valid app account token and reject malformed tokens")
    func purchaseOptionsValidateAppAccountToken() throws {
        #expect(try Transactions.purchaseOptions(appAccountToken: nil).isEmpty)

        let token = UUID()
        let options = try Transactions.purchaseOptions(appAccountToken: token.uuidString)
        #expect(options == [.appAccountToken(token)])

        #expect(throws: TransactionError.invalidAppAccountToken) {
            try Transactions.purchaseOptions(appAccountToken: "not-a-uuid")
        }
    }

    @Test("Purchase branching maps success, pending, and cancellation")
    func purchaseBranching() throws {
        let fields = makeTransactionFields(transactionId: 42, signedTransactionInfo: "jws.purchase")
        let expectedTransaction = try #require(
            Transactions.signedTransaction(from: .verified(fields))
        )

        let success = try Transactions.purchaseOutcome(branch: .success(.verified(fields)))
        let pending = try Transactions.purchaseOutcome(branch: .pending)
        let cancelled = try Transactions.purchaseOutcome(branch: .cancelled)

        #expect(success == .success(expectedTransaction))
        #expect(pending == .pending)
        #expect(cancelled == .cancelled)
    }

    @Test("Unverified purchase success is rejected")
    func unverifiedPurchaseSuccessThrows() {
        #expect(throws: TransactionError.unverifiedTransaction) {
            try Transactions.purchaseOutcome(branch: .success(.unverified))
        }
    }

    @Test("StoreKit purchase pending and cancellation results map without verification")
    func storeKitPurchaseResultBranching() throws {
        let pending = try Transactions.purchaseOutcome(from: .pending)
        let cancelled = try Transactions.purchaseOutcome(from: .userCancelled)

        #expect(pending == .pending)
        #expect(cancelled == .cancelled)
    }

    @Test("Finish selection requires a verified exact transaction identifier")
    func finishSelectionRequiresVerifiedExactIdentifier() {
        let fields = makeTransactionFields(transactionId: 42)

        #expect(Transactions.shouldFinish(.verified(fields), transactionId: "42"))
        #expect(!Transactions.shouldFinish(.verified(fields), transactionId: "43"))
        #expect(!Transactions.shouldFinish(.verified(fields), transactionId: "not-a-transaction"))
        #expect(!Transactions.shouldFinish(.unverified, transactionId: "42"))
    }

    @Test("Demand-driven stream preserves order and drops only filtered inputs")
    func demandDrivenStreamFiltersLosslessly() async {
        let source = IntegerSource([1, 2, 3, 4])
        let stream = Transactions.demandDrivenStream(
            next: { await source.next() },
            transform: { value -> Int? in
                value.isMultiple(of: 2) ? nil : value * 10
            }
        )

        var received: [Int] = []
        for await value in stream {
            received.append(value)
        }

        let pullCount = await source.pullCount
        #expect(received == [10, 30])
        #expect(pullCount == 5)
    }

    @Test("Demand-driven stream does not pull before consumption")
    func demandDrivenStreamWaitsForDemand() async {
        let source = IntegerSource([7])
        let stream = Transactions.demandDrivenStream(
            next: { await source.next() },
            transform: { value -> Int? in value }
        )

        let initialPullCount = await source.pullCount
        #expect(initialPullCount == 0)

        var iterator = stream.makeAsyncIterator()
        let first = await iterator.next()
        let finalPullCount = await source.pullCount

        #expect(first == 7)
        #expect(finalPullCount == 1)
    }

    @Test("Cancelling stream consumption reaches the suspended pull")
    func streamCancellationReachesSuspendedPull() async {
        let probe = CancellationProbe()
        let stream: AsyncStream<Int> = Transactions.demandDrivenStream(
            next: { () -> Int? in
                await probe.markEntered()
                while !Task.isCancelled {
                    await Task.yield()
                }
                return nil
            },
            transform: { value -> Int? in value }
        )

        let consumer = Task {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        }

        await probe.waitUntilEntered()
        consumer.cancel()
        let result = await consumer.value

        #expect(result == nil)
    }
}

private func makeTransactionFields(
    transactionId: UInt64,
    originalTransactionId: UInt64 = 100,
    productId: String = "com.exact.product",
    signedTransactionInfo: String = "jws",
    revoked: Bool = false,
    upgraded: Bool = false
) -> SignedTransactionFields {
    SignedTransactionFields(
        transactionId: transactionId,
        originalTransactionId: originalTransactionId,
        productId: productId,
        signedTransactionInfo: signedTransactionInfo,
        revoked: revoked,
        upgraded: upgraded
    )
}

private actor IntegerSource {
    private var values: [Int]
    private var pulls = 0

    var pullCount: Int {
        pulls
    }

    init(_ values: [Int]) {
        self.values = values
    }

    func next() -> Int? {
        pulls += 1
        guard !values.isEmpty else {
            return nil
        }
        return values.removeFirst()
    }
}

private actor CancellationProbe {
    private var entered = false

    func markEntered() {
        entered = true
    }

    func waitUntilEntered() async {
        while !entered {
            await Task.yield()
        }
    }
}
