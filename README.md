# REFLEX

REFLEX is a shopping app for a Mongolian fashion store. This repository includes the web, Android and iOS storefronts, the iOS staff app and their TypeScript backend.

This edition uses demo Firebase settings and placeholder URLs. It contains no live catalog, signing credentials or store accounts. You can build and test the code without connecting to the store. For a working deployment, supply your own services and app identifiers.

## Backend

Use Node.js 22 and npm. Run these commands at the repository root.

```sh
npm ci
npm run build
npm run lint
npm test
```

The API lives in [backend/functions](backend/functions). The [shared contracts](shared/contracts) define the request and response formats. See the [environment template](backend/functions/.env.example) for optional integrations. Keep credentials out of Git.

## Web

Run `npm ci` and `npm run web` at the repository root. The [web storefront](clients/web/README.md) uses a local catalog and simulated sign-in and payment unless configured to connect to a store. No domain or cloud account is needed.

## Android

Install JDK 17 and Android SDK 36. From the repository root, use the demo settings in a fresh checkout.

```sh
cp -n .github/fixtures/google-services.ci.json clients/android/app/google-services.json
cd clients/android
./gradlew testDebugUnitTest checkReleaseLocal -PREFLEX_LOCAL_VALIDATION=true
```

## iOS

Use Xcode 26 with an iOS simulator. From the repository root, copy the demo settings for both apps.

```sh
for target in REFLEX REFLEXAdmin; do
  cp -n ".github/fixtures/$target.plist" "clients/ios/$target/GoogleService-Info.plist"
done
open clients/ios/REFLEX.xcodeproj
```

Choose the REFLEX or REFLEXAdmin scheme. The [iOS checks](.github/actions/ios-checks/action.yml) run the core and staff app tests and build the storefront for the simulator.

## Contributing

Open a pull request with a short description and the checks you ran. GitHub Actions runs the relevant checks on hosted Linux and macOS runners. Use [private reporting](SECURITY.md) for security issues.

The included fonts ship with [their license notices](clients/android/core/designsystem/licenses). Third-party names and marks belong to their respective owners.
