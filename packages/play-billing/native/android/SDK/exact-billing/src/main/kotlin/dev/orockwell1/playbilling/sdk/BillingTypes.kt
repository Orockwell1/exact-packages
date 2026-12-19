// Shared adapter interfaces for Google Play Billing 8.3. Only billing-ktx is pinned here.
package dev.orockwell1.playbilling.sdk

import android.app.Activity
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails as GoogleProductDetails
import kotlinx.coroutines.flow.Flow

interface BillingGateway {
    val context: android.content.Context?
    fun launch(activity: Activity)
    fun disconnect()
    suspend fun connect(): BillingResult
    fun isReady(): Boolean
    suspend fun productDetails(productType: String, productIds: List<String>): ProductDetailsResult
    suspend fun purchases(productType: String): List<StorePurchase>
    suspend fun acknowledge(purchaseToken: String): BillingResult
    suspend fun consume(purchaseToken: String): BillingResult
    suspend fun launchFlow(activity: Activity, params: FlowParameters): PurchaseOutcome
    fun updates(): Flow<StorePurchase>
}

data class FlowParameters(
    val productDetails: ProductDetails,
    val basePlanId: String?,
    val offerToken: String?,
    val obfuscatedAccountId: String?,
)

data class ProductDetails(
    val productId: String,
    val title: String,
    val description: String,
    val productType: String,
    val oneTimeOffers: List<OneTimeOffer>,
    val subscriptionOffers: List<SubscriptionOffer>,
    val googleDetails: GoogleProductDetails? = null,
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

data class PricingPhase(
    val displayPrice: String,
    val priceAmountMicros: Long,
    val currencyCode: String,
    val billingPeriod: String,
    val billingCycleCount: Int,
    val recurrenceMode: Int,
)

data class StorePurchase(
    val purchaseToken: String,
    val productIds: List<String>,
    val orderId: String?,
    val packageName: String,
    val obfuscatedAccountId: String?,
    val purchaseState: String,
    val acknowledged: Boolean,
    val purchaseTimeMillis: Long,
    val quantity: Int,
    val autoRenewing: Boolean,
)

data class PurchaseOutcome(
    val state: String,
    val purchase: StorePurchase? = null,
) {
    companion object {
        fun success(purchase: StorePurchase) = PurchaseOutcome("success", purchase)
        fun pending() = PurchaseOutcome("pending")
        fun cancelled() = PurchaseOutcome("cancelled")
        fun alreadyOwned() = PurchaseOutcome("already_owned")
    }
}

data class BillingResult(
    val code: Int,
    val message: String,
) {
    val isSuccess: Boolean get() = code == BILLING_OK

    companion object {
        const val BILLING_OK = 0
        const val SERVICE_TIMEOUT = -3
        const val FEATURE_NOT_SUPPORTED = -2
        const val SERVICE_DISCONNECTED = -1
        const val USER_CANCELED = 1
        const val BILLING_UNAVAILABLE = 3
        const val ITEM_UNAVAILABLE = 4
        const val DEVELOPER_ERROR = 5
        const val ERROR = 6
        const val ITEM_ALREADY_OWNED = 7
        const val ITEM_NOT_OWNED = 8
        const val NETWORK_ERROR = 12
    }
}

data class ProductDetailsResult(
    val productDetails: List<ProductDetails>,
    val unfetchedProductIds: List<String>,
)

fun pendingPurchasesParams(): PendingPurchasesParams =
    PendingPurchasesParams.newBuilder()
        .enableOneTimeProducts()
        .enablePrepaidPlans()
        .build()
