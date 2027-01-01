# App Store listing

The listing for the Set Daily iOS app, and the script that copies it to App Store Connect through the public API.

- `metadata.json`: names, URLs, categories, age rating answers, price, availability and screenshot sets
- `description.txt` and `review-notes.txt`
- `screenshots/`: uploaded in file name order. `APP_IPHONE_61` is the 1206×2622 iPhone size and `APP_IPAD_PRO_3GEN_129` the 13-inch iPad size.

`ios/scripts/capture_screenshots.py` captures a fresh set from a simulator; see `ios/README.md`.

## Running it

Run the **App Store Connect** workflow from the Actions tab, or:

```bash
gh workflow run app-store-connect.yml -f mode=fill
gh workflow run app-store-connect.yml -f mode=submit
```

| Input | Meaning |
| --- | --- |
| `mode` | `fill` updates the listing. `submit` attaches the build and sends the version to App Review. `fill-and-submit` does both and stops before submitting if a step failed. |
| `build_number` | Optional. Empty picks the newest processed build. |
| `wait_minutes` | Optional. How long to wait for a build to finish processing. The default is 0. |

Every mode is safe to run again. `fill` writes only what differs and carries on when no build is ready. Builds before `minimumBuild` in `metadata.json` are never attached. The run summary shows what changed, the age rating Apple calculated and any reason Apple refused the submission.

## Secrets

`ASC_API_KEY_ID`, `ASC_API_ISSUER_ID` and `ASC_API_KEY_P8_BASE64` for API access. `ASC_REVIEW_EMAIL`, `ASC_REVIEW_PHONE` (with country code), `ASC_DEMO_EMAIL` and `ASC_DEMO_CODE` for the review details. This repository is public, so keep those values out of these files.

## Done on the website

The public API can't set the [App Privacy answers](https://appstoreconnect.apple.com/apps/6853543057/appPrivacy), the EU trader status (under Business) or App Compliance forms.

## Checking changes

```bash
python3 app-store/test_asc.py
```
