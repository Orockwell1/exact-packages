import { describe, expect, test } from "bun:test";
import {
  entitlementPayload,
  purchaseVerificationPayload,
  type PlayPurchase,
  type StoreProduct,
} from "../index";
import { PlayBillingMockProvider } from "./mock";

const subscription: StoreProduct = {
  id: "premium.monthly",
  displayName: "Premium Monthly",
  description: "Monthly premium",
  type: "subscription",
  subscriptionOffers: [
    {
      basePlanId: "monthly",
      offerId: "intro",
      offerToken: "offer-token",
      pricingPhases: [
        {
          displayPrice: "$0.00",
          priceAmountMicros: 0,
          currencyCode: "USD",
          billingPeriod: "P1M",
          billingCycleCount: 1,
          recurrenceMode: 2,
        },
        {
          displayPrice: "$9.99",
          priceAmountMicros: 9_990_000,
          currencyCode: "USD",
          billingPeriod: "P1M",
          billingCycleCount: 0,
          recurrenceMode: 1,
        },
      ],
    },
  ],
  oneTimeOffers: [],
};

const purchase: PlayPurchase = {
  purchaseToken: "token-123",
  productIds: ["premium.monthly"],
  orderId: "order-123",
  packageName: "dev.example.app",
  obfuscatedAccountId: "account-1",
  purchaseState: "purchased",
  acknowledged: false,
  purchaseTime: 1_700_000_000_000,
  quantity: 1,
  autoRenewing: true,
};

describe("purchase verification payload", () => {
  test("preserves purchase token and product identifiers for server verification", () => {
    expect(purchaseVerificationPayload(purchase)).toEqual({
      purchaseToken: "token-123",
      productId: "premium.monthly",
      productIds: ["premium.monthly"],
      orderId: "order-123",
      packageName: "dev.example.app",
      obfuscatedAccountId: "account-1",
      purchaseState: "purchased",
      acknowledged: false,
      purchaseTime: 1_700_000_000_000,
      quantity: 1,
      autoRenewing: true,
    });
  });

  test("rejects missing or blank purchase tokens", () => {
    for (const value of ["", " ", null, undefined]) {
      expect(() => purchaseVerificationPayload({ ...purchase, purchaseToken: value as unknown as string })).toThrow();
    }
  });

  test("supports explicit product selection and rejects unknown product", () => {
    expect(purchaseVerificationPayload(purchase, "premium.monthly").productId).toBe("premium.monthly");
    expect(() => purchaseVerificationPayload(purchase, "unknown.product")).toThrow();
  });

  test("alias works for server payloads", () => {
    expect(entitlementPayload(purchase).purchaseToken).toBe("token-123");
  });
});

describe("mock provider", () => {
  test("catalog, purchase, acknowledge, restore and updates work", async () => {
    const provider = new PlayBillingMockProvider();
    provider.addProduct(subscription);

    const products = await provider.queryProducts(["premium.monthly"], "subscription");
    expect(products).toHaveLength(1);
    expect(products[0]?.subscriptionOffers[0]?.offerToken).toBe("offer-token");

    const result = await provider.purchase("premium.monthly", "subscription", "monthly", "offer-token", "account-1");
    expect(result.state).toBe("success");
    const token = result.transaction?.purchaseToken;
    expect(token).toBeTruthy();

    const updates = provider.updates();
    const reader = updates.getReader();
    const pending = reader.read();
    provider.emitPurchase(result.transaction!);
    const update = await pending;
    expect(update.value?.purchaseToken).toBe(token);
    reader.releaseLock();

    const purchases = await provider.queryPurchases("subscription");
    expect(purchases).toHaveLength(1);

    expect(await provider.acknowledge(token!)).toBe(true);
    expect((await provider.queryPurchases("subscription"))[0]?.acknowledged).toBe(true);

    const restored = await provider.restore();
    expect(restored).toHaveLength(1);

    expect(await provider.consume(token!)).toBe(true);
    expect(await provider.queryPurchases("subscription")).toHaveLength(0);
  });

  test("updates stream cancellation clears controller", async () => {
    const provider = new PlayBillingMockProvider();
    const stream = provider.updates();
    const reader = stream.getReader();
    await reader.cancel();
    const next = provider.updates();
    expect(next).not.toBe(stream);
    await next.cancel();
  });
});
