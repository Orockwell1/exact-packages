import type {
  PlayPurchase,
  Purchase,
  StoreProduct,
} from "../index";

export type MockBillingProduct = StoreProduct;
export type MockPurchase = PlayPurchase;

export class PlayBillingMockProvider {
  private catalog = new Map<string, MockBillingProduct>();
  private owned = new Map<string, MockPurchase>();
  private updatesController: ReadableStreamDefaultController<MockPurchase> | null = null;

  addProduct(product: MockBillingProduct) {
    this.catalog.set(product.id, product);
  }

  addPurchase(purchase: MockPurchase) {
    this.owned.set(purchase.purchaseToken, purchase);
  }

  async queryProducts(ids: string[], productType: "subscription" | "inapp"): Promise<StoreProduct[]> {
    return ids.map((id) => this.catalog.get(id)).filter((p): p is StoreProduct => !!p && p.type === productType);
  }

  async purchase(
    productId: string,
    productType: "subscription" | "inapp",
    _basePlanId?: string,
    _offerToken?: string,
    obfuscatedAccountId?: string,
  ): Promise<Purchase> {
    const product = this.catalog.get(productId);
    if (!product || product.type !== productType) return { state: "cancelled", transaction: null };
    const token = `mock-${productId}-${Date.now()}`;
    const purchase: MockPurchase = {
      purchaseToken: token,
      productIds: [productId],
      orderId: `order-${token}`,
      packageName: "dev.example.app",
      obfuscatedAccountId: obfuscatedAccountId ?? null,
      purchaseState: "purchased",
      acknowledged: false,
      purchaseTime: Date.now(),
      quantity: 1,
      autoRenewing: productType === "subscription",
    };
    this.owned.set(token, purchase);
    return { state: "success", transaction: purchase };
  }

  async queryPurchases(productType: "subscription" | "inapp"): Promise<MockPurchase[]> {
    return [...this.owned.values()].filter((p) => p.productIds.some((id) => this.catalog.get(id)?.type === productType));
  }

  async restore(): Promise<MockPurchase[]> {
    return [...this.owned.values()];
  }

  async acknowledge(purchaseToken: string): Promise<boolean> {
    const purchase = this.owned.get(purchaseToken);
    if (!purchase) return false;
    purchase.acknowledged = true;
    return true;
  }

  async consume(purchaseToken: string): Promise<boolean> {
    return this.owned.delete(purchaseToken);
  }

  updates(): ReadableStream<MockPurchase> {
    return new ReadableStream<MockPurchase>({
      start: (controller) => {
        this.updatesController = controller;
      },
      cancel: () => {
        this.updatesController = null;
      },
    });
  }

  emitPurchase(purchase: MockPurchase) {
    this.updatesController?.enqueue(purchase);
  }
}
