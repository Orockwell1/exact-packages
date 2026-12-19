# exact-packages

Reusable packages and native integrations for [Expo Exact](https://github.com/expo/exact) apps. Independent project, licensed under [MIT](LICENSE).

## Packages

| Package | Target | What it does |
| --- | --- | --- |
| [@orockwell1/exact-storekit2](packages/storekit2) | iOS 17+ | Load products, check introductory offers, purchase, restore and deliver Apple-signed transactions for server verification. |

Google Play Billing and Apple Reminders are planned, not available.

## Development

Use Bun 1.4.5. The Apple checks require macOS, Xcode with an iOS SDK, and Swift 6.

```sh
bun install --frozen-lockfile
bun run typecheck
bun test packages/
bun run test:swift
bun run build:ios
bun run build:provider
```

Each workspace under `packages/` owns its public entry point, tests, version and installation instructions. Native providers target Exact's app-owned `module.contract` format. Installing TypeScript alone does **not** link native code. See the [StoreKit 2 guide](packages/storekit2/README.md) for installation and Exact host checks.
