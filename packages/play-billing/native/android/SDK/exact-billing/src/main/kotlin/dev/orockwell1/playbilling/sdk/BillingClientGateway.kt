package dev.orockwell1.playbilling.sdk

import android.app.Activity
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult as GoogleBillingResult
import com.android.billingclient.api.ConsumeParams
import com.android.billingclient.api.ProductDetails as GoogleProductDetails
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.onSubscription
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume

/** Billing library adapter. Main-thread callbacks are bridged to worker-safe values. */
class BillingClientGateway(
    private val appContext: android.content.Context,
) : BillingGateway {
    private class Checkout(val productId: String) {
        val terminal = CompletableDeferred<Pair<GoogleBillingResult, com.android.billingclient.api.Purchase?>>()
    }

    private var checkout: Checkout? = null
    private val purchaseUpdates = MutableSharedFlow<List<com.android.billingclient.api.Purchase>>(extraBufferCapacity = 16)
    private val client: BillingClient = BillingClient.newBuilder(appContext)
        .setListener { result, purchases ->
            val success = result.responseCode == BillingClient.BillingResponseCode.OK
            val purchaseList = purchases.orEmpty().toList()
            checkout?.let { pending ->
                val match = purchaseList.firstOrNull { pending.productId in it.products }
                if (!success || match != null) pending.terminal.complete(result to match)
            }
            if (success) purchaseUpdates.tryEmit(purchaseList)
        }
        .enablePendingPurchases(pendingPurchasesParams())
        .enableAutoServiceReconnection()
        .build()

    private var connected: CompletableDeferred<BillingResult>? = null

    override val context: android.content.Context get() = appContext
    override fun isReady(): Boolean = client.isReady

    override fun launch(activity: Activity) = Unit
    override fun disconnect() {
        client.endConnection()
    }

    override suspend fun connect(): BillingResult = connectInternal()

    private suspend fun connectInternal(): BillingResult = withContext(Dispatchers.Main) {
        if (client.isReady) return@withContext BillingResult(BillingResult.BILLING_OK, "")
        val pending = connected
        if (pending != null) return@withContext pending.await()
        val deferred = CompletableDeferred<BillingResult>()
        connected = deferred
        deferred.invokeOnCompletion { if (connected === deferred) connected = null }
        try {
            client.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: GoogleBillingResult) {
                    deferred.complete(mapResult(result))
                }

                override fun onBillingServiceDisconnected() {
                    deferred.complete(BillingResult(BillingResult.SERVICE_DISCONNECTED, "Billing service disconnected"))
                }
            })
        } catch (error: Throwable) {
            deferred.complete(BillingResult(BillingResult.ERROR, error.message ?: "Connection failed"))
        }
        deferred.await()
    }

    override suspend fun productDetails(productType: String, productIds: List<String>): ProductDetailsResult =
        withContext(Dispatchers.IO) {
            ensureConnected()
            val requested = productIds.distinct()
            val query = QueryProductDetailsParams.newBuilder()
                .setProductList(requested.map { id ->
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(id)
                        .setProductType(playProductType(productType))
                        .build()
                })
                .build()
            suspendCancellableCoroutine { continuation ->
                client.queryProductDetailsAsync(query) { billingResult, detailsResult ->
                    val found = detailsResult.productDetailsList.map(::mapProductDetails)
                    if (billingResult.responseCode != BillingClient.BillingResponseCode.OK) {
                        continuation.resume(ProductDetailsResult(emptyList(), requested))
                    } else {
                        continuation.resume(ProductDetailsResult(found, unfetchedIds(requested, found)))
                    }
                }
            }
        }

    override suspend fun purchases(productType: String): List<StorePurchase> =
        withContext(Dispatchers.IO) {
            ensureConnected()
            val query = QueryPurchasesParams.newBuilder()
                .setProductType(playProductType(productType))
                .build()
            val result = suspendCancellableCoroutine<Pair<BillingResult, List<StorePurchase>>> { continuation ->
                client.queryPurchasesAsync(query) { billingResult, purchases ->
                    continuation.resume(mapResult(billingResult) to purchases.map(::mapPurchase))
                }
            }
            if (result.first.code != BillingResult.BILLING_OK) throw BillingException(result.first)
            result.second
        }

    override suspend fun acknowledge(purchaseToken: String): BillingResult =
        withContext(Dispatchers.IO) {
            ensureConnected()
            suspendCancellableCoroutine { continuation ->
            client.acknowledgePurchase(
                AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchaseToken).build(),
            ) { result -> continuation.resume(mapResult(result)) }
            }
        }

    override suspend fun consume(purchaseToken: String): BillingResult =
        withContext(Dispatchers.IO) {
            ensureConnected()
            suspendCancellableCoroutine { continuation ->
                client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(purchaseToken).build()) { result, _ ->
                    continuation.resume(mapResult(result))
                }
            }
        }

    override suspend fun launchFlow(activity: Activity, params: FlowParameters): PurchaseOutcome =
        withContext(Dispatchers.Main) {
            ensureConnected()
            val details = params.productDetails.googleDetails
                ?: throw BillingException(BillingResult(BillingResult.ITEM_UNAVAILABLE, "Product details unavailable"))
            val productParams = BillingFlowParams.ProductDetailsParams.newBuilder()
                .setProductDetails(details)
            if (params.productDetails.subscriptionOffers.isNotEmpty()) {
                productParams.setOfferToken(requiredOfferToken(params))
            } else {
                val token = params.offerToken ?: params.productDetails.oneTimeOffers.firstNotNullOfOrNull { it.offerToken }
                token?.let(productParams::setOfferToken)
            }
            val flowParams = BillingFlowParams.newBuilder()
                .setProductDetailsParamsList(listOf(productParams.build()))
            params.obfuscatedAccountId?.takeIf { it.isNotBlank() }?.let(flowParams::setObfuscatedAccountId)
            val flow = flowParams.build()
            if (checkout != null) {
                throw BillingException(BillingResult(BillingResult.DEVELOPER_ERROR, "Checkout already in progress"))
            }
            val pending = Checkout(params.productDetails.productId)
            checkout = pending
            try {
                val launchResult = client.launchBillingFlow(activity, flow)
                if (launchResult.responseCode != BillingClient.BillingResponseCode.OK) {
                    return@withContext launchOutcome(mapResult(launchResult))
                }
                val (result, purchase) = pending.terminal.await()
                if (result.responseCode != BillingClient.BillingResponseCode.OK) {
                    return@withContext launchOutcome(mapResult(result))
                }
                if (purchase == null || purchase.purchaseToken.isBlank()) {
                    return@withContext PurchaseOutcome.cancelled()
                }
                val storePurchase = mapPurchase(purchase)
                when (purchase.purchaseState) {
                    com.android.billingclient.api.Purchase.PurchaseState.PURCHASED -> PurchaseOutcome.success(storePurchase)
                    com.android.billingclient.api.Purchase.PurchaseState.PENDING -> PurchaseOutcome.pending()
                    else -> PurchaseOutcome.cancelled()
                }
            } finally {
                if (checkout === pending) checkout = null
                if (pending.terminal.isActive) pending.terminal.cancel()
            }
        }

    override fun updates(): Flow<StorePurchase> = flow {
        purchaseUpdates.onSubscription { ensureConnected() }.collect { purchases ->
            purchases.forEach { emit(mapPurchase(it)) }
        }
    }

    private fun launchOutcome(result: BillingResult): PurchaseOutcome = when (result.code) {
        BillingResult.USER_CANCELED -> PurchaseOutcome.cancelled()
        BillingResult.ITEM_ALREADY_OWNED -> PurchaseOutcome.alreadyOwned()
        else -> throw BillingException(result)
    }

    private suspend fun ensureConnected() {
        val result = connect()
        if (result.code != BillingResult.BILLING_OK) throw BillingException(result)
    }

    private fun requiredOfferToken(params: FlowParameters): String =
        params.offerToken ?: params.basePlanId?.let { base ->
            params.productDetails.subscriptionOffers.firstOrNull { it.basePlanId == base }?.offerToken
        } ?: throw BillingException(BillingResult(BillingResult.DEVELOPER_ERROR, "Subscription offer token required"))
}

private fun playProductType(type: String): String = when (type) {
    "subscription" -> BillingClient.ProductType.SUBS
    "inapp" -> BillingClient.ProductType.INAPP
    else -> throw BillingException(BillingResult(BillingResult.FEATURE_NOT_SUPPORTED, "Unsupported product type"))
}

private fun mapProductDetails(details: GoogleProductDetails): ProductDetails = ProductDetails(
    productId = details.productId,
    title = details.title,
    description = details.description,
    productType = details.productType,
    oneTimeOffers = details.oneTimePurchaseOfferDetailsList.orEmpty().map { offer ->
        OneTimeOffer(
            displayPrice = offer.formattedPrice,
            priceAmountMicros = offer.priceAmountMicros,
            currencyCode = offer.priceCurrencyCode,
            offerId = offer.offerId,
            offerToken = offer.offerToken,
        )
    },
    googleDetails = details,
    subscriptionOffers = details.subscriptionOfferDetails.orEmpty().map { offer ->
        SubscriptionOffer(
            basePlanId = offer.basePlanId,
            offerId = offer.offerId,
            offerToken = offer.offerToken,
            pricingPhases = offer.pricingPhases.pricingPhaseList.map { phase ->
                PricingPhase(
                    displayPrice = phase.formattedPrice,
                    priceAmountMicros = phase.priceAmountMicros,
                    currencyCode = phase.priceCurrencyCode,
                    billingPeriod = phase.billingPeriod,
                    billingCycleCount = phase.billingCycleCount,
                    recurrenceMode = phase.recurrenceMode,
                )
            },
        )
    },
)

private fun mapPurchase(purchase: com.android.billingclient.api.Purchase): StorePurchase = StorePurchase(
    purchaseToken = purchase.purchaseToken,
    productIds = purchase.products,
    orderId = purchase.orderId,
    packageName = purchase.packageName,
    obfuscatedAccountId = purchase.accountIdentifiers?.obfuscatedAccountId,
    purchaseState = when (purchase.purchaseState) {
        com.android.billingclient.api.Purchase.PurchaseState.PURCHASED -> "purchased"
        com.android.billingclient.api.Purchase.PurchaseState.PENDING -> "pending"
        else -> "unspecified"
    },
    acknowledged = purchase.isAcknowledged,
    purchaseTimeMillis = purchase.purchaseTime,
    quantity = purchase.quantity,
    autoRenewing = purchase.isAutoRenewing,
)

private fun mapResult(result: GoogleBillingResult): BillingResult = BillingResult(
    code = result.responseCode,
    message = result.debugMessage,
)

private fun unfetchedIds(requested: List<String>, found: List<ProductDetails>): List<String> {
    val foundIds = found.mapTo(HashSet()) { it.productId }
    return requested.filterNot(foundIds::contains)
}

class BillingException(result: BillingResult) : RuntimeException(result.message) {
    val billingResult: BillingResult = result
}
