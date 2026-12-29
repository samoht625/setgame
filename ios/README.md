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

### Pointing at a Local Rails Server

The app defaults to `https://setdaily.app`. To test against a local Rails server in the simulator:

1. Edit Scheme → **Run** → **Arguments** → **Environment Variables**.
2. Add `SETDAILY_API_BASE_URL` = `http://127.0.0.1:3000`.

## Archiving for TestFlight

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
