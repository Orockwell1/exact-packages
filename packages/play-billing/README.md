# @orockwell1/exact-play-billing

Google Play Billing product catalog, purchases, restore, acknowledgment/consumption and purchase-update delivery for an Exact Android app.

This package uses the Play Billing Library 8.x and requires Android API 23+. It returns Play `Purchase` data for your backend to verify through the Google Play Developer API. Device-side purchase state is not proof of entitlement.

## Contract surface

`native/module.contract` is the source of truth for the native bridge:

```text
module:
  async products(ids: string[], productType: string) -> StoreProduct[]
  present purchase(productId: string, productType: string, basePlanId: option<string>, offerToken: option<string>, obfuscatedAccountId: option<string>) -> Purchase
  async purchases(productType: string) -> PlayPurchase[]
  async restore() -> PlayPurchase[]
  async acknowledge(purchaseToken: string) -> bool
  async consume(purchaseToken: string) -> bool
  stream updates: PlayPurchase lossless(16)
```

`productType` is `"subscription"` or `"inapp"`. Subscription products expose `subscriptionOffers` with `basePlanId`, `offerId` and `offerToken`; one-time products expose `oneTimeOffers` with optional offer tokens.

The provider is app-owned under `native/android/`, with `SDK/` for the BillingClient adapter and JVM unit tests. Exact compiles the Contract declaration and provider into the app's Android build; this package does not bundle the Play Billing manifest merge by itself.

## TypeScript helpers

`index.ts` exports the corresponding DTO types and `purchaseVerificationPayload`/`entitlementPayload`, which builds the JSON shape a server can send to the Google Play Developer API verifier. It does not verify purchases on-device.

```ts
import type { PlayPurchase } from "@orockwell1/exact-play-billing";
import { purchaseVerificationPayload } from "@orockwell1/exact-play-billing";

export function serverPayload(purchase: PlayPurchase) {
  return purchaseVerificationPayload(purchase);
}
```

## Exact app integration

Add the package as a dependency and link the Contract module in the app's `app.json`:

```json
{
  "packages": ["@orockwell1/exact-play-billing"],
  "host": {
    "android": {
      "minSdk": 23
    }
  }
}
```

Import the operations from Contract:

```text
use products, purchase, purchases, restore, acknowledge, consume, updates from "@orockwell1/exact-play-billing"
```

Use a foreground user action for `purchase`; it returns `state` values `success`, `pending` or `cancelled`. For `success`, send `transaction` to your own backend before granting access, then call `acknowledge(purchaseToken)` only after the backend has recorded the verified purchase. For consumables, call `consume(purchaseToken)` after the backend confirms the spend. Do not call either on pending or cancelled results.

`purchases` queries active purchases for one product type. `restore` queries both subscription and one-time purchases. `updates` emits future purchase updates; preserve the stream until the app session ends.

## Android host note

Google Play Billing requires the Play Billing manifest components (`ProxyBillingActivity` and related receivers). Exact's stock Android builder currently rejects non-trivial manifest fragments. Until Exact supports manifest merging for packages, integrate this provider through an Exact app-owned module directory and merge the Play Billing AAR manifest into the host `AndroidManifest.xml` manually, or use the isolated Gradle SDK build documented below.

For an app-owned integration, the host module's Gradle dependencies must also supply the Android Main dispatcher used by the SDK (`Dispatchers.Main`); `kotlinx-coroutines-core` alone throws "Module with the Main dispatcher is missing" at runtime. Declare matching versions:

```gradle
implementation 'com.android.billingclient:billing-ktx:8.3.0'
implementation 'org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2'
implementation 'org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2'
```

## Server verification

The device cannot prove an entitlement to a hostile client. Verify `purchaseToken` with the Google Play Developer API on your backend:

- Subscriptions: `purchases.subscriptionsv2.get` with `packageName` and `purchaseToken`.
- One-time products: `purchases.products.get` with `packageName`, `productId`, `purchaseToken`.

Check `purchaseState`, `acknowledgementState`, `obfuscatedExternalAccountId`, linked purchase tokens and expiry before granting access. Store the backend result before calling `acknowledge` or `consume`.

## License and sandbox testing

Create subscription products and one-time products in Google Play Console, then test with license testers in a development build. Use the Play Billing test card flow for purchase, pending and cancellation paths.

## Development

```sh
bun install --frozen-lockfile
bun run typecheck
bun test packages/
bun run --cwd packages/play-billing build
```

For Android checks, use JDK 17 and the Android SDK:

```sh
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
export ANDROID_HOME="$HOME/Library/Android/sdk"
cd packages/play-billing/native/android/SDK
./gradlew :exact-billing:testDebugUnitTest :exact-billing:assembleDebug :provider-check:assembleDebug
```

`:provider-check:assembleDebug` compiles `native/android/PlayBilling.kt` against local stubs for `ExactModuleContext` and the generated contract types, so provider API drift is caught without an Exact app build.

## License

MIT. See [LICENSE](LICENSE).
