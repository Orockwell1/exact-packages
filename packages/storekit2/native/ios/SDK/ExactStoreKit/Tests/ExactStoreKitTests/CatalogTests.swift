import StoreKit
import Testing
@testable import ExactStoreKit

struct CatalogTests {
    @Test(arguments: [
        "",
        " ",
        "\t",
        "\n",
        " leading",
        "trailing ",
        "\tleading",
        "trailing\n",
        " \t "
    ])
    func rejectsMalformedProductIDs(_ id: String) {
        #expect(throws: CatalogError.invalidProductID(id)) {
            try Catalog.identifier(id)
        }
    }

    @Test
    func validationAcceptsUnpaddedNonblankProductID() throws {
        let id = "com.example.plus.monthly"
        let validated = try Catalog.identifier(id)
        #expect(validated == id)
    }

    @Test
    func bulkIdentifiersRejectMalformedInput() {
        #expect(throws: CatalogError.invalidProductID(" bad")) {
            try Catalog.identifiers(["good", " bad"])
        }
    }

    @Test
    func bulkIdentifiersDeduplicateInFirstRequestOrder() throws {
        let ids = try Catalog.identifiers([
            "com.example.year",
            "com.example.month",
            "com.example.year",
            "com.example.consumable",
            "com.example.month"
        ])

        #expect(ids == [
            "com.example.year",
            "com.example.month",
            "com.example.consumable"
        ])
    }


    @Test
    func bulkIdentifiersAcceptEmptyInput() throws {
        let ids = try Catalog.identifiers([])
        #expect(ids.isEmpty)
    }

    @Test
    func orderingUsesFirstRequestOrderAndOmitsMissingProducts() {
        struct FoundProduct {
            let id: String
        }

        let ordered = Catalog.orderedByRequest(
            requestedIDs: ["first", "missing", "second", "third"],
            found: [
                FoundProduct(id: "third"),
                FoundProduct(id: "first"),
                FoundProduct(id: "second")
            ]
        ) { $0.id }

        #expect(ordered.map(\.id) == ["first", "second", "third"])
    }

    @Test
    func productTypeNormalizationUsesSupportedNames() {
        #expect(Catalog.normalizedProductType(.consumable) == "consumable")
        #expect(Catalog.normalizedProductType(.nonConsumable) == "nonConsumable")
        #expect(Catalog.normalizedProductType(.autoRenewable) == "autoRenewable")
        #expect(Catalog.normalizedProductType(.nonRenewable) == "nonRenewable")
        #expect(Catalog.normalizedProductType(Product.ProductType(rawValue: "futureType")) == "unknown")
    }

    @Test
    func periodUnitNormalizationUsesSupportedNames() {
        #expect(Catalog.normalizedPeriodUnit(.day) == "day")
        #expect(Catalog.normalizedPeriodUnit(.week) == "week")
        #expect(Catalog.normalizedPeriodUnit(.month) == "month")
        #expect(Catalog.normalizedPeriodUnit(.year) == "year")
    }

    @Test
    func paymentModeNormalizationUsesSupportedNames() {
        #expect(Catalog.paymentMode(.freeTrial) == "freeTrial")
        #expect(Catalog.paymentMode(.payAsYouGo) == "payAsYouGo")
        #expect(Catalog.paymentMode(.payUpFront) == "payUpFront")
        #expect(Catalog.paymentMode(Product.SubscriptionOffer.PaymentMode(rawValue: "futureMode")) == "unknown")
    }

    @Test
    func introductoryEligibilityRequiresAnActualOffer() {
        let eligibility = Catalog.introductoryEligibility(
            offerPaymentMode: nil,
            isStoreKitEligible: true
        )

        #expect(!eligibility.eligibleForIntroOffer)
        #expect(!eligibility.eligibleForFreeTrial)
    }

    @Test
    func introductoryEligibilityRequiresStoreKitEligibility() {
        let paymentModes: [Product.SubscriptionOffer.PaymentMode] = [
            .freeTrial,
            .payAsYouGo,
            .payUpFront
        ]

        for paymentMode in paymentModes {
            let eligibility = Catalog.introductoryEligibility(
                offerPaymentMode: paymentMode,
                isStoreKitEligible: false
            )

            #expect(!eligibility.eligibleForIntroOffer)
            #expect(!eligibility.eligibleForFreeTrial)
        }
    }

    @Test
    func freeTrialEligibilityRequiresAFreeTrialOffer() {
        let freeTrial = Catalog.introductoryEligibility(
            offerPaymentMode: .freeTrial,
            isStoreKitEligible: true
        )
        #expect(freeTrial.eligibleForIntroOffer)
        #expect(freeTrial.eligibleForFreeTrial)

        let paymentModes: [Product.SubscriptionOffer.PaymentMode] = [
            .payAsYouGo,
            .payUpFront,
            Product.SubscriptionOffer.PaymentMode(rawValue: "futureMode")
        ]

        for paymentMode in paymentModes {
            let eligibility = Catalog.introductoryEligibility(
                offerPaymentMode: paymentMode,
                isStoreKitEligible: true
            )

            #expect(eligibility.eligibleForIntroOffer)
            #expect(!eligibility.eligibleForFreeTrial)
        }
    }
}
