# Set Daily for iOS

Native SwiftUI iOS 17+ client for [Set Daily](https://setdaily.app), sharing verified daily leaderboards, bit-identical Mulberry32 deals (`SoloRng`), difficulty ratings, archive play, push reminders, and account sync with the Rails backend.

## Requirements

- macOS with **Xcode 16+** (iOS 17.0+ SDK)
- An Apple Developer account (free personal team works for running on your own iPhone; paid Apple Developer Program membership is required for Push Notifications, Associated Domains, and TestFlight)
- Optional: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) if you edit `ios/project.yml` and want to regenerate `SetDaily.xcodeproj`

## Opening in Xcode

1. Open `ios/SetDaily.xcodeproj` directly in Xcode:
   ```bash
   open ios/SetDaily.xcodeproj
   ```
2. Select the **SetDaily** scheme in the top toolbar.

## Selecting Your Signing Team

1. Click the **SetDaily** project in the Project Navigator.
2. Select the **SetDaily** target → **Signing & Capabilities**.
3. Check **Automatically manage signing** and pick your Apple Developer **Team**.
4. Confirm the bundle identifier is `app.setdaily.ios` (or temporarily change it to a unique ID if testing with a free personal team that cannot claim Push Notifications / Associated Domains).
5. Verify capabilities are enabled on your App ID in Apple Developer Portal:
   - **Push Notifications** (`aps-environment`)
   - **Associated Domains** (`applinks:setdaily.app`)

## Running on Simulator or Device

- **iOS Simulator**: Choose any iOS 17+ simulator (e.g. **iPhone 16 Pro** or **iPad Air**) and press **⌘R**.
- **Physical iPhone / iPad**: Connect your device, unlock it, select it as the run destination, and press **⌘R**.
- **Unit Tests**: Press **⌘U** (or run via CLI):
  ```bash
  xcodebuild \
    -project ios/SetDaily.xcodeproj \
    -scheme SetDaily \
    -destination 'platform=iOS Simulator,name=iPhone 16' \
    CODE_SIGNING_ALLOWED=NO \
    test
  ```

### Text Sizes

`SetDaily/Views/TypeScale.swift` holds the type-sizing rules. A window whose two sides are both at least 600 pt (the unfolded iPhone Duo and iPad) is a *roomy* canvas: every tab screen and sheet draws its text two Dynamic Type steps above the player's setting (body 17 → 21 pt at the default), and the fixed sizes (result time, HUD, result grid, wordmark, primary button) are larger. Every regular iPhone, in either orientation, is *compact* and keeps the player's setting.

- A new sheet needs `.scalesTextToCanvas()` on its root view: a sheet does not inherit the text size of the screen that opened it.
- A new segmented picker uses `.segmentedForCanvas()` in place of `.pickerStyle(.segmented)`.
- The system tab bar's labels go up one step where the window is at least 740 pt wide (unfolded Duo in landscape, iPad). On the unfolded Duo in portrait (669 pt) the top bar is already full, so the labels keep the player's size there. The navigation bar buttons beside the tab bar always keep the player's size.

### Pointing at a Local Rails Server

The app defaults to `https://setdaily.app`. To test against a local Rails server in the simulator:

1. Edit Scheme → **Run** → **Arguments** → **Environment Variables**.
2. Add `SETDAILY_API_BASE_URL` = `http://127.0.0.1:3000`.

## Archiving for TestFlight

### Automated CI Pipeline (GitHub Actions)

`.github/workflows/ios-testflight.yml` builds, tests, and uploads `SetDaily` to TestFlight on the `xcode-27` runner with Xcode 27.2 using **Apple Cloud Signing** (no `.p12` certificates stored in CI and no Apple Development certificates minted per run):

- **Why Xcode 27**: iPhone Duo first appears in the iOS 27.1 SDK. Archives built with Xcode 26.6 (iOS 26.5 SDK) ran letterboxed in iPhone compatibility mode on the unfolded Duo, even though the target has been Universal since the first build (`TARGETED_DEVICE_FAMILY = "1,2"`, iPad orientations, `UILaunchScreen`, `UIRequiresFullScreen = false`). Building against the SDK that knows the device is the remaining fix; confirm it on a Duo with the next TestFlight build. `.github/workflows/ios.yml` keeps building and testing on `macos-26` with Xcode 26.6, so the code stays compatible with both.
- **Triggers**:
  - `pull_request` (when `ios/**` or `.github/workflows/ios-testflight.yml` changes): runs iOS Simulator unit tests, builds the Release archive, and verifies embedded entitlements — **never** uploads to TestFlight.
  - `push` to `main` (same paths): runs tests, builds the Release archive with an auto-incremented build number, and uploads directly to TestFlight.
  - `workflow_dispatch`: manual run from the GitHub Actions tab with an `upload_to_testflight` boolean input (defaults to `true`; set to `false` for a dry-run archive check).
- **Required repository secrets** (App Store Connect API key with **Admin** role, required for Apple Cloud Signing):
  - `ASC_API_KEY_ID` — App Store Connect API Key ID
  - `ASC_API_ISSUER_ID` — App Store Connect Issuer ID
  - `ASC_API_KEY_P8_BASE64` — single-line base64-encoded `.p8` private key (decoded to `$RUNNER_TEMP` with `chmod 600` and deleted in an `if: always()` step)
- **Build numbering**: before archiving for TestFlight, the workflow signs a short-lived ES256 JWT with the `.p8` key and queries App Store Connect (`GET /v1/builds?filter[app]=6853543057`) to pick `max(existing_builds) + 1` (minimum `2`, never colliding with Build 1). If the API query fails, it falls back to `10 + github.run_number`.
- **Signing & entitlements**: the archive is ad-hoc signed (`CODE_SIGN_STYLE=Manual`, `CODE_SIGN_IDENTITY="-"`, `AD_HOC_CODE_SIGNING_ALLOWED=YES`, `PROVISIONING_PROFILE_SPECIFIER=""`) so Xcode processes `SetDaily/SetDaily.entitlements` and embeds both `aps-environment` and `com.apple.developer.associated-domains` (`applinks:setdaily.app`) in the `.xcarchive` without minting development certificates. `xcodebuild -exportArchive` then re-signs and uploads using `ios/ExportOptions.plist` (`method: app-store-connect`, `destination: upload`, `signingStyle: automatic`, `teamID: 9LTM5ZDPNS`), promoting `aps-environment` to `production` per the App Store distribution profile.

### Manual Archive in Xcode

1. Select **Any iOS Device (arm64)** as the run destination.
2. Update **Marketing Version** (`MARKETING_VERSION`) and increment **Build** (`CURRENT_PROJECT_VERSION`) as needed.
3. Choose **Product → Archive** in Xcode.
4. When the Organizer window opens, click **Distribute App → TestFlight & App Store → Upload**.
5. Xcode automatically switches `aps-environment` to `production` for App Store / TestFlight distribution archives.

## Regenerating the Project (Optional)

`ios/project.yml` mirrors `ios/SetDaily.xcodeproj`. If you add or remove files and prefer XcodeGen:

```bash
cd ios && xcodegen generate
```
