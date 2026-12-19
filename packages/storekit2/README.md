# @orockwell1/exact-storekit2

StoreKit 2 product catalog, purchases, restore, unfinished-transaction recovery and Apple-signed transaction delivery for an Exact iOS app.

This package uses StoreKit 2 and requires iOS 17 or later. It returns Apple's `jwsRepresentation` as `signedTransactionInfo` only for transactions whose signature StoreKit has verified. Unverified transactions are rejected instead of being passed to the app.

## Contract surface

`native/module.contract` is the source of truth for the native bridge:

```text
module:
  async products(ids: string[]) -> StoreProduct[]
  async introductoryEligibility(productId: string) -> IntroEligibility
  present purchase(productId: string, appAccountToken: option<string>) -> Purchase
  async restore() -> SignedTransaction[]
  async unfinished() -> SignedTransaction[]
  async finish(transactionId: string) -> bool
  stream updates: SignedTransaction lossless(16)
```

The provider is app-owned under `native/ios/`, with `SDK/ExactStoreKit` for the StoreKit adapter and `swift test` coverage. Exact compiles the Contract declaration and provider into the app's iOS build; this package does not bundle a StoreKit entitlement by itself.

## TypeScript helpers

`index.ts` exports the corresponding DTO types and `entitlementPayload`, which builds the JSON shape a server can send to Apple's signed-transaction verifier. It does not verify the JWS on-device.

```ts
import type { SignedTransaction } from "@orockwell1/exact-storekit2";
import { entitlementPayload } from "@orockwell1/exact-storekit2";

export function serverPayload(transaction: SignedTransaction) {
  return entitlementPayload(transaction);
}
```

## Exact app integration

Add the package as a dependency and link the Contract module in the app's `app.json`:

```json
{
  "packages": ["@orockwell1/exact-storekit2"],
  "host": {
    "ios": {
      "minimumOS": "17.0"
    }
  }
}
```

Import the operations from Contract:

```text
use products, purchase, restore, updates from "@orockwell1/exact-storekit2"
```

Use a foreground user action for `purchase`; it returns `state` values `success`, `pending` or `cancelled`. For `success`, send `transaction.signedTransactionInfo` to your own backend before granting access, then call `finish(transaction.transactionId)` only after the backend has recorded the verified transaction. Do not call `finish` on pending or cancelled results.

`restore` syncs with the App Store and returns current verified entitlements. `unfinished` returns verified transactions still in StoreKit's unfinished queue. `updates` emits future verified transactions; preserve the stream until the app session ends and retain `signedTransactionInfo` before finishing.

## Server verification

The device cannot prove an entitlement to a hostile client. Verify `signedTransactionInfo` with Apple's App Store Server Library or the JWS verification endpoint on your backend, checking the bundle ID, product ID, original transaction ID and revocation state. Store the backend result and only then call the explicit `finish` operation.

## Sandbox and release testing

Create subscription products and introductory offers in App Store Connect, then test with sandbox accounts in a development build. StoreKit behavior differs between Xcode sandbox, TestFlight and production; use Apple's sandbox tester workflow for introductory-offer eligibility and purchase-flow checks.

## License

MIT. See [LICENSE](LICENSE).
