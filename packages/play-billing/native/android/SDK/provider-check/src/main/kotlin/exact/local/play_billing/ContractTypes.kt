package exact.local.play_billing

/** Compile-time stand-ins for types generated from native/module.contract. */
data class PricingPhase(
    val displayPrice: String,
    val priceAmountMicros: Long,
    val currencyCode: String,
    val billingPeriod: String,
    val billingCycleCount: Long,
    val recurrenceMode: Long,
)

data class SubscriptionOffer(
    val basePlanId: String,
    val offerId: String?,
    val offerToken: String,
    val pricingPhases: List<PricingPhase>,
)

data class OneTimeOffer(
    val displayPrice: String,
    val priceAmountMicros: Long,
    val currencyCode: String,
    val offerId: String?,
    val offerToken: String?,
)

data class StoreProduct(
    val id: String,
    val displayName: String,
    val description: String,
    val type: String,
    val subscriptionOffers: List<SubscriptionOffer>,
    val oneTimeOffers: List<OneTimeOffer>,
)

data class PlayPurchase(
    val purchaseToken: String,
    val productIds: List<String>,
    val orderId: String?,
    val packageName: String,
    val obfuscatedAccountId: String?,
    val purchaseState: String,
    val acknowledged: Boolean,
    val purchaseTime: Long,
    val quantity: Long,
    val autoRenewing: Boolean,
)

data class Purchase(
    val state: String,
    val transaction: PlayPurchase?,
)
