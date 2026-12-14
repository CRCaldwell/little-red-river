# App icon ("Breakout")

Leaping rainbow trout breaking out of the Arkansas flag diamond. Approved by Charles 2026-12-12.

- `final.py` draws every layer as SVG (it loads the fish shapes from `gen.py`). `renderfinal.js` / `render2x.js` render them to PNG with Playwright; `tint.js` builds the grayscale tinted layer.
- Outputs went into:
  - `ios/Tailwater/Icons/Assets.xcassets/AppIcon.appiconset` (iPhone/iPad: default, dark, tinted)
  - `ios/IconsMac/Assets.xcassets/AppIcon.appiconset` (Mac, classic rounded-square with shadow, 16-1024)
  - `ios/IconsWatch/Assets.xcassets/AppIcon.appiconset` (watchOS single size)
  - `ios/IconsTV/Assets.xcassets/App Icon & Top Shelf Image.brandassets` (tvOS 3-layer parallax stacks + top shelf)
- Android adaptive layers and the review boards are in the project files (`app-icon/final/`).
- `tools/make_app_icon.swift` drew the old placeholder icon and is no longer used.
