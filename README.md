# Arkansas Tailwaters: generation, flows & trout fishing

The app is named **Arkansas Tailwaters** ("AR Tailwaters" on Apple Watch). The Xcode project and targets keep the short name `Tailwater`.

An iPhone app (SwiftUI) plus a small free data backend for **Greers Ferry Dam / Little Red River**. Bull Shoals (White River), Norfork and Beaver are next.

**What it does beyond SWPA's schedule:** shows live generation, units, turbine and spillway flow, lake and tailwater level; SWPA's schedule next to what actually ran; a 7-day generation forecast with its tested accuracy; lake-level and generation charts back to 2006; and hourly tables and raw JSON.

## Layout
| Path | What |
|---|---|
| `backend/swpa.py` | Parses SWPA's `energy.gov/swpa/<day>.htm` schedule pages |
| `backend/cwms.py` | USACE CWMS Data API client (lake, tailwater, generation, flows) |
| `backend/model.py` | Forecast model: gradient boosting plus isotonic calibration; `backtest()` |
| `backend/train.py` | Pulls history since 2006, backtests, trains, writes `*_history.json` and `*_backtest.json` |
| `backend/collect.py` | Every 30 min: archives SWPA schedules, pulls the last 45 days, NWS rain, forecast, writes `docs/data/<dam>.json` |
| `backend/dams.json` | One entry per dam (enable more dams here) |
| `data/swpa-archive/` | Our copy of every SWPA schedule (SWPA keeps none) |
| `.github/workflows/collect.yml` | Runs the collector, retrains weekly, publishes `docs/` to GitHub Pages |
| `.github/workflows/feed-health.yml` | Opens an issue if the public feed is over 90 minutes old |
| `OPERATIONS.md` | What starts the collector, the alarms, and the one-time cron-job.org / Healthchecks.io setup |
| `ios/` | SwiftUI app (XcodeGen project) |

## Data sources (all public)
- SWPA generation schedules: https://www.energy.gov/swpa/generation-schedules. Hour-ending MW per project, Greers Ferry = `GFD`.
- USACE Little Rock District via the CWMS Data API: https://cwms-data.usace.army.mil/cwms-data/ (office `SWL`, e.g. `GreersFerry_Dam.Energy-Gen_Plant.Total.1Hour.1Hour.CCP-Comp`)
- NWS forecast grid: https://api.weather.gov
- Note: USGS has no discharge gauge below Greers Ferry (07076000 measures only temperature and dissolved oxygen).

## Forecast accuracy (Greers Ferry, trained 2006–2021, tested 2022–Dec 2026)
- Generation-or-not each day: 85.6% correct, vs. 78.8% for always guessing "yes"
- Hourly ranking: AUC 0.92 (0.88 for "same as last week")
- Daily MWh: off by about 200 MWh on average (mean 488), so treat amounts as rough
- Full numbers are in `docs/data/greers_ferry_backtest.json` and in the app (Forecast › How good is this?)

## Run the backend locally
```
pip install --require-hashes -r backend/requirements.txt
python backend/train.py      # ~1–2 min
python backend/collect.py
pytest backend/tests
```

## Publish the feed (one-time)
The app reads `https://data.arkansastailwaters.com/data/` (GitHub Pages with a custom domain: a GoDaddy CNAME `data` → `crcaldwell.github.io`, and Pages › Custom domain set to `data.arkansastailwaters.com` with HTTPS enforced; the old github.io address redirects there). To move hosts later, repoint the CNAME; `Config.feedBase` in `ios/Tailwater/Data/FeedStore.swift` is the only address in the app. GitHub Pages needs either a **public** repo or a paid GitHub plan:
1. Settings › General › Danger zone › Change visibility › Public (everything here is public government data), **or** keep it private on GitHub Pro.
2. Settings › Pages › Source: **GitHub Actions**.
3. Actions › "Collect data and publish" › Run workflow.

## Build the iPhone app
Requires a Mac with Xcode 15+ and iOS 17+.
```
brew install xcodegen
cd ios && xcodegen generate && open Tailwater.xcodeproj
```
In Xcode: Tailwater target › Signing & Capabilities › choose your Team, change the bundle ID if you like, then run on the simulator or your phone. Run the unit tests with ⌘U.

## Before App Store submission
- App name/icon of your own (don't reuse "CFS"); privacy label "Data Not Collected"
- Keep the About screen's "not an official SWPA/Corps product" and safety note
- Consider asking fly shops before featuring their reports (phase 2)
