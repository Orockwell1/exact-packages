package dev.orockwell1.playbilling.sdk

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow

open class FakeBillingGateway(
    override val context: android.content.Context? = null,
) : BillingGateway {
    private val catalog = mutableMapOf<String, ProductDetails>()
    private val owned = mutableMapOf<String, StorePurchase>()
    private val updatesFlow = MutableSharedFlow<StorePurchase>(replay = 16, extraBufferCapacity = 16)
    private var disconnected = false

    fun addProduct(product: ProductDetails) {
        catalog[product.productId] = product
    }

    fun addPurchase(purchase: StorePurchase) {
        owned[purchase.purchaseToken] = purchase
    }

    fun emitPurchase(purchase: StorePurchase) {
        updatesFlow.tryEmit(purchase)
    }

    override fun launch(activity: android.app.Activity) = Unit
    override suspend fun connect(): BillingResult = BillingResult(BillingResult.BILLING_OK, "")
    override fun isReady(): Boolean = !disconnected

    override fun disconnect() {
        disconnected = true
    }

    override suspend fun productDetails(productType: String, productIds: List<String>): ProductDetailsResult {
        val found = productIds.mapNotNull { catalog[it] }.filter { it.productType == playType(productType) }
        return ProductDetailsResult(found, productIds.filter { id -> found.none { it.productId == id } })
    }

    override suspend fun purchases(productType: String): List<StorePurchase> =
        owned.values.filter { it.productIds.any { id -> catalog[id]?.productType == playType(productType) } }

    override suspend fun acknowledge(purchaseToken: String): BillingResult {
        val purchase = owned[purchaseToken] ?: return BillingResult(BillingResult.ITEM_NOT_OWNED, "Purchase not found")
        owned[purchaseToken] = purchase.copy(acknowledged = true)
        return BillingResult(BillingResult.BILLING_OK, "")
    }

    override suspend fun consume(purchaseToken: String): BillingResult {
        if (!owned.containsKey(purchaseToken)) return BillingResult(BillingResult.ITEM_NOT_OWNED, "Purchase not found")
        owned.remove(purchaseToken)
        return BillingResult(BillingResult.BILLING_OK, "")
    }

    override suspend fun launchFlow(activity: android.app.Activity, params: FlowParameters): PurchaseOutcome {
        val product = params.productDetails
        val token = "fake-${product.productId}-${System.nanoTime()}"
        val purchase = StorePurchase(
            purchaseToken = token,
            productIds = listOf(product.productId),
            orderId = "order-$token",
            packageName = "dev.example.app",
            obfuscatedAccountId = params.obfuscatedAccountId,
            purchaseState = "purchased",
            acknowledged = false,
            purchaseTimeMillis = System.currentTimeMillis(),
            quantity = 1,
            autoRenewing = product.productType == "subs",
        )
        owned[token] = purchase
        updatesFlow.emit(purchase)
        return PurchaseOutcome.success(purchase)
    }

    override fun updates(): Flow<StorePurchase> = updatesFlow.asSharedFlow()

    private fun playType(type: String): String = when (type) {
        "subscription" -> "subs"
        "inapp" -> "inapp"
        else -> type
    }
}
