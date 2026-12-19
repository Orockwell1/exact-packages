// Exact Android adapter for @orockwell1/exact-play-billing.
// Contract-generated functions call these names in the package derived from the package ID.
package exact.local.play_billing

import android.app.Activity
import dev.orockwell1.playbilling.sdk.BillingException
import dev.orockwell1.playbilling.sdk.BillingGateway
import dev.orockwell1.playbilling.sdk.BillingClientGateway
import dev.orockwell1.playbilling.sdk.BillingResult as SdkResult
import dev.orockwell1.playbilling.sdk.FlowParameters
import dev.orockwell1.playbilling.sdk.ProductDetails as SdkProductDetails
import dev.orockwell1.playbilling.sdk.StorePurchase as SdkPurchase
import exact.android.ExactModuleContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext

// Exact gives each invocation its own context. A live updates stream keeps the
// app's client connected across shorter operations, including restore.
private var sharedGateway: BillingGateway? = null

private val activeContexts = mutableSetOf<ExactModuleContext>()

private fun gateway(context: ExactModuleContext): BillingGateway = synchronized(activeContexts) {
    val android = context.androidContext
        ?: throw IllegalStateException("ExactModuleContext has no active Android Context")
    val billing = sharedGateway ?: BillingClientGateway(android.applicationContext).also { sharedGateway = it }
    if (activeContexts.add(context)) {
        context.onStop {
            synchronized(activeContexts) {
                if (activeContexts.remove(context) && activeContexts.isEmpty()) {
                    sharedGateway = null
                    billing.disconnect()
                }
            }
        }
    }
    billing
}

suspend fun products(
    context: ExactModuleContext,
    ids: List<String>,
    productType: String,
): List<StoreProduct> {
    validateProductType(productType)
    if (ids.isEmpty()) return emptyList()
    val result = gateway(context).productDetails(productType, ids)
    return result.productDetails.map(::contractProduct)
}

suspend fun purchases(
    context: ExactModuleContext,
    productType: String,
): List<PlayPurchase> {
    validateProductType(productType)
    return gateway(context).purchases(productType).map(::contractPurchase)
}

suspend fun restore(context: ExactModuleContext): List<PlayPurchase> =
    purchases(context, "subscription") + purchases(context, "inapp")

suspend fun acknowledge(context: ExactModuleContext, purchaseToken: String): Boolean {
    requireToken(purchaseToken)
    return gateway(context).acknowledge(purchaseToken).isSuccess
}

suspend fun consume(context: ExactModuleContext, purchaseToken: String): Boolean {
    requireToken(purchaseToken)
    return gateway(context).consume(purchaseToken).isSuccess
}

suspend fun purchase(
    context: ExactModuleContext,
    productId: String,
    productType: String,
    basePlanId: String?,
    offerToken: String?,
    obfuscatedAccountId: String?,
): Purchase {
    validateProductType(productType)
    require(productId.isNotBlank()) { "productId must not be blank" }
    val activity = context.androidContext as? Activity
        ?: throw PlayBillingError("UNAVAILABLE", "Google Play purchases require a foreground Android activity")
    val catalog = gateway(context).productDetails(productType, listOf(productId))
    val product = catalog.productDetails.firstOrNull { it.productId == productId }
        ?: throw PlayBillingError("ITEM_UNAVAILABLE", "Product is unavailable")
    val outcome = try {
        gateway(context).launchFlow(
            activity,
            FlowParameters(
                productDetails = product,
                basePlanId = basePlanId,
                offerToken = offerToken,
                obfuscatedAccountId = obfuscatedAccountId,
            ),
        )
    } catch (error: BillingException) {
        throw error.toContract()
    }
    return when (outcome) {
        dev.orockwell1.playbilling.sdk.PurchaseOutcome.Purchased -> {
            val found = gateway(context).purchases(productType)
                .firstOrNull { it.purchaseToken.isNotBlank() && it.productIds.contains(productId) }
                ?: throw PlayBillingError("VERIFICATION_FAILED", "Purchase completed without a token")
            Purchase("success", contractPurchase(found))
        }
        dev.orockwell1.playbilling.sdk.PurchaseOutcome.Pending -> Purchase("pending", null)
        dev.orockwell1.playbilling.sdk.PurchaseOutcome.AlreadyOwned -> Purchase("already_owned", null)
        dev.orockwell1.playbilling.sdk.PurchaseOutcome.Cancelled -> Purchase("cancelled", null)
    }
}

suspend fun updates(
    context: ExactModuleContext,
    emit: suspend (PlayPurchase) -> Unit,
): PlayPurchase {
    try {
        gateway(context).updates().collect { purchase ->
            withContext(NonCancellable) { emit(contractPurchase(purchase)) }
        }
    } catch (error: CancellationException) {
        throw error
    }
    throw CancellationException("Play Billing updates stream ended")
}

private fun validateProductType(productType: String) {
    require(productType == "subscription" || productType == "inapp") { "productType must be subscription or inapp" }
}

private fun requireToken(token: String) {
    require(token.isNotBlank()) { "purchaseToken must not be blank" }
}

private fun contractProduct(product: SdkProductDetails): StoreProduct = StoreProduct(
    id = product.productId,
    displayName = product.title,
    description = product.description,
    type = if (product.productType == "subs") "subscription" else "inapp",
    subscriptionOffers = product.subscriptionOffers.map { offer ->
        `SubscriptionOffer`(
            basePlanId = offer.basePlanId,
            offerId = offer.offerId,
            offerToken = offer.offerToken,
            pricingPhases = offer.pricingPhases.map { phase ->
                `PricingPhase`(
                    displayPrice = phase.displayPrice,
                    priceAmountMicros = phase.priceAmountMicros,
                    currencyCode = phase.currencyCode,
                    billingPeriod = phase.billingPeriod,
                    billingCycleCount = phase.billingCycleCount.toLong(),
                    recurrenceMode = phase.recurrenceMode.toLong(),
                )
            },
        )
    },
    oneTimeOffers = product.oneTimeOffers.map { offer ->
        `OneTimeOffer`(
            displayPrice = offer.displayPrice,
            priceAmountMicros = offer.priceAmountMicros,
            currencyCode = offer.currencyCode,
            offerId = offer.offerId,
            offerToken = offer.offerToken,
        )
    },
)

private fun contractPurchase(purchase: SdkPurchase): PlayPurchase = PlayPurchase(
    purchaseToken = purchase.purchaseToken,
    productIds = purchase.productIds,
    orderId = purchase.orderId,
    packageName = purchase.packageName,
    obfuscatedAccountId = purchase.obfuscatedAccountId,
    purchaseState = purchase.purchaseState,
    acknowledged = purchase.acknowledged,
    purchaseTime = purchase.purchaseTimeMillis,
    quantity = purchase.quantity.toLong(),
    autoRenewing = purchase.autoRenewing,
)

private fun BillingException.toContract(): PlayBillingError =
    PlayBillingError(codeName(billingResult.code), billingResult.message)

private fun codeName(code: Int): String = when (code) {
    SdkResult.SERVICE_TIMEOUT -> "SERVICE_UNAVAILABLE"
    SdkResult.FEATURE_NOT_SUPPORTED -> "FEATURE_NOT_SUPPORTED"
    SdkResult.SERVICE_DISCONNECTED -> "SERVICE_DISCONNECTED"
    SdkResult.USER_CANCELED -> "USER_CANCELLED"
    SdkResult.BILLING_UNAVAILABLE -> "UNAVAILABLE"
    SdkResult.ITEM_UNAVAILABLE -> "ITEM_UNAVAILABLE"
    SdkResult.DEVELOPER_ERROR -> "DEVELOPER_ERROR"
    SdkResult.ITEM_ALREADY_OWNED -> "ALREADY_OWNED"
    SdkResult.ITEM_NOT_OWNED -> "ITEM_NOT_OWNED"
    SdkResult.NETWORK_ERROR -> "NETWORK"
    else -> "UNKNOWN"
}

class PlayBillingError(val code: String, message: String) : RuntimeException(message)
