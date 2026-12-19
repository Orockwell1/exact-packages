package exact.local.play_billing

import android.app.Activity
import android.content.Context
import dev.orockwell1.playbilling.sdk.BillingGateway
import dev.orockwell1.playbilling.sdk.BillingResult
import dev.orockwell1.playbilling.sdk.FlowParameters
import dev.orockwell1.playbilling.sdk.ProductDetails
import dev.orockwell1.playbilling.sdk.ProductDetailsResult
import dev.orockwell1.playbilling.sdk.PurchaseOutcome
import dev.orockwell1.playbilling.sdk.StorePurchase
import exact.android.ExactModuleContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

private class CheckoutActivity : Activity() {
    override fun onCreate(savedInstanceState: android.os.Bundle?) = Unit
}

private class CheckoutGateway : BillingGateway {
    private val product = ProductDetails(
        productId = "coins",
        title = "Coins",
        description = "Coins",
        productType = "inapp",
        oneTimeOffers = emptyList(),
        subscriptionOffers = emptyList(),
    )

    private val updatesFlow = MutableSharedFlow<StorePurchase>(extraBufferCapacity = 16)

    var checkoutPurchase: StorePurchase? = null
        private set

    var checkoutStarted = false
        private set

    override val context: Context? = null

    override fun launch(activity: Activity) = Unit

    override fun disconnect() = Unit

    override suspend fun connect() = BillingResult(BillingResult.BILLING_OK, "")

    override fun isReady() = true

    override suspend fun productDetails(productType: String, productIds: List<String>) =
        ProductDetailsResult(listOf(product), emptyList())

    override suspend fun purchases(productType: String): List<StorePurchase> =
        checkoutPurchase?.let(::listOf).orEmpty()

    override suspend fun acknowledge(purchaseToken: String) =
        BillingResult(BillingResult.BILLING_OK, "")

    override suspend fun consume(purchaseToken: String): BillingResult {
        if (checkoutPurchase?.purchaseToken == purchaseToken) {
            checkoutPurchase = null
        }
        return BillingResult(BillingResult.BILLING_OK, "")
    }

    override suspend fun launchFlow(activity: Activity, params: FlowParameters): PurchaseOutcome {
        checkoutStarted = true
        val purchase = StorePurchase(
            purchaseToken = "checkout-token",
            productIds = listOf("coins"),
            orderId = "order-1",
            packageName = "dev.example.app",
            obfuscatedAccountId = null,
            purchaseState = "purchased",
            acknowledged = false,
            purchaseTimeMillis = 1,
            quantity = 1,
            autoRenewing = false,
        )
        checkoutPurchase = purchase
        updatesFlow.emit(purchase)
        return PurchaseOutcome.success(purchase)
    }

    override fun updates(): Flow<StorePurchase> = updatesFlow.asSharedFlow()
}

class PlayBillingCheckoutTests {
    @Test
    fun `checkout keeps transaction when updates consumes it before return`() = runBlocking {
        val gateway = CheckoutGateway()
        sharedGateway = gateway
        val context = ExactModuleContext().apply { androidContext = CheckoutActivity() }
        var updatesJob: Deferred<PlayPurchase>? = null
        var purchaseJob: Deferred<Purchase>? = null
        try {
            updatesJob = async {
                updates(context) { playPurchase ->
                    consume(context, playPurchase.purchaseToken)
                }
            }
            purchaseJob = async { purchase(context, "coins", "inapp", null, null, null) }
            val result = purchaseJob.await()
            assertTrue(gateway.checkoutStarted)
            assertEquals("success", result.state)
            assertEquals("checkout-token", result.transaction?.purchaseToken)
            assertNull(gateway.checkoutPurchase)
        } finally {
            purchaseJob?.cancel(CancellationException("test cleanup"))
            updatesJob?.cancel(CancellationException("test cleanup"))
            sharedGateway = null
            context.onStop {}
        }
    }
}
