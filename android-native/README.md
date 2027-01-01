# Arkansas Tailwaters for Android (native)

Kotlin + Jetpack Compose + Material 3. Reads the same feed as the Apple apps and the web app
(`https://data.arkansastailwaters.com/data/`), caches every file on the phone for offline use.

- Package: `com.crcaldwell.tailwater`, the same id as the Play listing, so it replaces the web-app wrapper in `../android/`.
- `versionCode` = 1000 + CI run number (always above the wrapper's codes).
- Generation logic in `data/Gen.kt` is a line-for-line port of `docs/app/js/gen.js`; change both together.
- Screenshots: `./gradlew recordRoborazziDebug` renders real screens from `app/src/test/resources/feed/` into
  `app/build/outputs/roborazzi/`. Refresh those fixtures by copying from a local `backend/collect.py` run.
- CI: `.github/workflows/android-native.yml` builds a debug APK, the release AAB and the screenshots.
