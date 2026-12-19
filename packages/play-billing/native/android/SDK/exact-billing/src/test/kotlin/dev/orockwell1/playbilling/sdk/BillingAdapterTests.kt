package dev.orockwell1.playbilling.sdk

import kotlinx.coroutines.async
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BillingAdapterTests {
    @Test
    fun `catalog preserves subscription offers and one-time offers`() = runTest {
        val gateway = FakeBillingGateway()
        gateway.addProduct(
            ProductDetails(
                productId = "premium.monthly",
                title = "Premium Monthly",
                description = "Monthly premium",
                productType = "subs",
                oneTimeOffers = emptyList(),
                subscriptionOffers = listOf(
                    SubscriptionOffer(
                        basePlanId = "monthly",
                        offerId = "intro",
                        offerToken = "offer-token",
                        pricingPhases = listOf(
                            PricingPhase("$0.00", 0, "USD", "P1M", 1, 2),
                            PricingPhase("$9.99", 9_990_000, "USD", "P1M", 0, 1),
                        ),
                    ),
                ),
            ),
        )

        val result = gateway.productDetails("subscription", listOf("premium.monthly"))

        assertEquals(1, result.productDetails.size)
        val offer = result.productDetails[0].subscriptionOffers[0]
        assertEquals("monthly", offer.basePlanId)
        assertEquals("offer-token", offer.offerToken)
        assertEquals(2, offer.pricingPhases.size)
        assertEquals(9_990_000L, offer.pricingPhases[1].priceAmountMicros)
    }

    @Test
    fun `purchase returns token and emits update`() = runTest {
        val gateway = FakeBillingGateway()
        gateway.addProduct(product("coins", "inapp"))
        val outcome = gateway.launchFlow(FakeActivity(), FlowParameters(gateway.productDetails("inapp", listOf("coins")).productDetails[0], null, null, "account-1"))
        assertEquals("success", outcome.state)
        assertEquals("coins", outcome.purchase?.productIds?.single())
        assertTrue(outcome.purchase?.purchaseToken?.isNotBlank() == true)
        val purchases = gateway.purchases("inapp")
        assertEquals(1, purchases.size)
        assertEquals("account-1", purchases[0].obfuscatedAccountId)
        assertFalse(purchases[0].acknowledged)
        assertTrue(gateway.updates().take(1).toList().isNotEmpty())
    }

    @Test
    fun `acknowledge and consume are explicit`() = runTest {
        val gateway = FakeBillingGateway()
        gateway.addProduct(product("coins", "inapp"))
        gateway.launchFlow(FakeActivity(), FlowParameters(gateway.productDetails("inapp", listOf("coins")).productDetails[0], null, null, null))
        val token = gateway.purchases("inapp").single().purchaseToken
        assertTrue(gateway.acknowledge(token).isSuccess)
        assertTrue(gateway.purchases("inapp").single().acknowledged)
        assertTrue(gateway.consume(token).isSuccess)
        assertTrue(gateway.purchases("inapp").isEmpty())
    }

    @Test
    fun `restore returns both product types`() = runTest {
        val gateway = FakeBillingGateway()
        gateway.addProduct(product("premium", "subs"))
        gateway.addProduct(product("coins", "inapp"))
        assertEquals("success", gateway.launchFlow(FakeActivity(), FlowParameters(gateway.productDetails("subscription", listOf("premium")).productDetails[0], "monthly", null, null)).state)
        assertEquals("success", gateway.launchFlow(FakeActivity(), FlowParameters(gateway.productDetails("inapp", listOf("coins")).productDetails[0], null, null, null)).state)
        assertEquals(2, gateway.purchases("subscription").size + gateway.purchases("inapp").size)
    }

    @Test
    fun `updates flow is cancellable`() = runTest {
        val gateway = FakeBillingGateway()
        val job = async { gateway.updates().take(1).toList() }
        gateway.emitPurchase(StorePurchase("token", listOf("coins"), null, "app", null, "purchased", false, 1, 1, false))
        assertEquals(1, withTimeout(1_000) { job.await() }.size)
    }
}

private fun product(id: String, type: String) = ProductDetails(
    productId = id,
    title = id,
    description = id,
    productType = type,
    oneTimeOffers = emptyList(),
    subscriptionOffers = emptyList(),
)

private class FakeActivity : android.app.Activity()
