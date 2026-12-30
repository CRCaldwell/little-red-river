# Arkansas Tailwaters: generation, flows & trout fishing

The app is named **Arkansas Tailwaters** ("AR Tailwaters" on Apple Watch). The Xcode project and targets keep the short name `Tailwater`.

An iPhone app (SwiftUI) plus a small free data backend for **Greers Ferry Dam / Little Red River**. Bull Shoals (White River), Norfork and Beaver are next.

**What it does beyond SWPA's schedule:** shows live generation, units, turbine and spillway flow, lake and tailwater level; SWPA's schedule next to what actually ran; a 7-day generation forecast with its tested accuracy; lake-level and generation charts back to 2006; and hourly tables and raw JSON.

## Layout
| Path | What |
|---|---|
| `backend/swpa.py` | Parses SWPA's `energy.gov/swpa/<day>.htm` schedule pages |
| `backend/cwms.py` | USACE CWMS Data API client (lake, tailwater, generation, flows) |
| `backend/model.py` | Forecast model, and its replay over past years |
| `backend/plan.py` | Puts SWPA's posted schedule first in the forecast |
| `backend/demand.py` | Forecast temperatures for six cities (NOAA), standing in for power demand |
| `backend/scorecard.py` | Keeps each day's forecast and scores it afterwards |
| `backend/model_before.py` | Reads models saved before December 30, 2026. Delete once all four dams are retrained |
| `backend/train.py` | Pulls history since 2006, backtests, trains, writes `*_history.json` and `*_backtest.json` |
| `backend/collect.py` | Every 30 min: archives SWPA schedules, pulls the last 45 days, NWS rain, forecast, writes `docs/data/<dam>.json` |
| `backend/dams.json` | One entry per dam (enable more dams here) |
| `data/swpa-archive/` | Our copy of every SWPA schedule (SWPA keeps none) |
| `data/forecast-archive/` | Every day's forecast as it was given, and what happened |
| `data/demand-weather/` | Forecast temperatures by day of issue, since 2020 |
| `.github/workflows/collect.yml` | Runs the collector, retrains weekly, publishes `docs/` to GitHub Pages |
| `.github/workflows/feed-health.yml` | Opens an issue if the public feed is over 90 minutes old |
| `OPERATIONS.md` | What starts the collector, the alarms, and the one-time cron-job.org / Healthchecks.io setup |
| `ios/` | SwiftUI app (XcodeGen project) |

## Data sources (all public)
- SWPA generation schedules: https://www.energy.gov/swpa/generation-schedules. Hour-ending MW per project, Greers Ferry = `GFD`.
- USACE Little Rock District via the CWMS Data API: https://cwms-data.usace.army.mil/cwms-data/ (office `SWL`, e.g. `GreersFerry_Dam.Energy-Gen_Plant.Total.1Hour.1Hour.CCP-Comp`)
- NWS forecast grid: https://api.weather.gov
- Note: USGS has no discharge gauge below Greers Ferry (07076000 measures only temperature and dissolved oxygen).

## The generation forecast
A day with a posted SWPA schedule starts from that schedule; how far to trust it is counted from the schedules we have kept. Later days come
from `backend/model.py`, which blends a gradient-boosted model, a logistic model and the dam's recent habit, with weights learned per dam.
Inputs: recent generation, lake level, basin rain and inflow, season, weekday, and the temperatures forecast for six cities where the power
is used (they stand in for demand). Rain forecasts were tested and left out: they didn't make it better.

Replayed over 2022 to 2026, for one to seven days ahead, each year forecast by a model trained only on the years before it, without the
SWPA schedule. "Ran or not" right:

| Dam | Before | Now | "Same as yesterday" |
|---|---|---|---|
| Norfork | 78% | 95% | 92% |
| Beaver | 81% | 88% | 84% |
| Greers Ferry | 85% | 87% | 83% |
| Bull Shoals | 99% | 99% | 99% (it runs nearly every day, so this says little) |

It learns in three ways: it is trained again every week on everything up to then, the trust in SWPA's schedule is counted again, and every
day's forecast is kept in `data/forecast-archive/` and scored once the day is over. That running score is in the feed
(`forecast_meta.record`) and on the website (Generation outlook › How good is this?).

## Run the backend locally
```
pip install --require-hashes -r backend/requirements.txt
python backend/train.py      # ~5 min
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
