# Keeping the data feed running

Every app (iPhone, iPad, Mac, Apple TV, Watch, the web display) reads one public feed:
`https://data.arkansastailwaters.com/data/`. It is rebuilt about every 30 minutes by the
**Collect data and publish** workflow in GitHub Actions and served by GitHub Pages. No computer of ours is
in that path. This page is how it stays up.

## What feeds what

| What users see | Where it comes from | Needs our server? |
|---|---|---|
| Current generation, units, release, lake, tailwater | Feed (Corps CWMS). The Apple apps can read the Corps directly when the feed itself is out of date or can't be reached; the Android app, the web app and the web TV page can't: they show the last copy with its age | Apple: no. Android and web: yes |
| SWPA schedules (all 7 days) | Feed (`swpa.json`, every page we hold). The Apple apps read energy.gov themselves only when that copy is stale | Apple: no. Android and web: yes |
| Past schedules vs actual, generation outlook, Corps release forecast, rain outlook | Feed | Yes, shows the last saved copy with its age |
| River reports, hot fly (hidden when no report is under 14 days old), "See it" fly-shop links (data/flies/shops.json), flies, hatches, regulations, research, guides, maps | Feed, from files in this repo (reports are looked for once a day, at the first run after 4 AM Central; a source that can't be read keeps its last report and is asked again every 2 h) | Yes, but changes slowly; apps keep the last copy |
| Weather (current, hourly, 7-day) | Feed (`weather/<river>.json`, fetched from NWS once per run). The Apple apps fall back to api.weather.gov | Apple: no. Android and web: yes |
| Weather alerts | api.weather.gov, straight from the device, on purpose (a warning shouldn't wait for the next run) | No |
| Radar | NOAA's radar pictures (opengeo.ncep.noaa.gov), straight from the device | No |
| River gauges: flow, stage, water temperature, lake levels | Feed (`gauges/<site>.json`, 7 days, from the USGS API at api.waterdata.usgs.gov using repo secret `USGS_API_KEY`). The Apple apps' own fallback still asks the old waterservices.usgs.gov, which shuts down in early 2027; after that they show the last copy with its age | Yes |

When the Apple apps ask an agency themselves, they wait 10 minutes before asking again, longer each time it brings nothing, at most about an
hour (`ios/Tailwater/Model/DirectAsk.swift`, in the next Apple build).

Every app keeps the last feed it got. How old a reading may be is judged by the clock on the device, not by when it was downloaded:

- **After 3 hours** a dam's reading is labelled "Data delayed" with its age. The Corps normally posts 1 h 45 to 2 h 35 late, so
  a shorter limit would flag nearly every reading. Schedules, forecasts, gauges and weather are marked after 3 hours too.
- **After 24 hours** lake levels, weather and forecasts are hidden.
- A file that lost a part on the way (`parts`, counted by `backend/seal.py`) or is older than the saved one is refused.

## What starts the collector

Any one is enough. The workflow's first job checks the live feed and skips the run if it was rebuilt
in the last 20 minutes, so extra triggers cost nothing.

1. **cron-job.org** (primary). Calls GitHub's API at :11 and :41 every hour.
2. **GitHub's own schedule** (every 10 min). Free, but GitHub often delays or drops scheduled runs.
3. **The home Mac mini's launchd timer** (optional). Nothing depends on it. It fires in the same minute as cron-job.org,
   so runs come in pairs. They never overlap: the second waits, then skips itself if the first one published, or
   does the work if it didn't. Leave it as a backup or remove it.

### What a run does
`collect.yml` has one job per kind of right, so that the part that installs packages and reads outside sites can change nothing:

1. **gate**: skips the run if the feed is fresh.
2. **collect** (may only read): trains the forecast once a week, reads the sources and hands its files on.
3. **publish**: puts them online, with up to three tries.
4. **alerts** and **archive**: the river-readings issue, and the commit of new schedules, reports, temperatures, Corps forecasts and our own. A refused
   archive push can't hold back fresh readings. The next run archives whatever the sources still show; a full day of refused
   pushes would lose that day's Corps forecast and the record of our own.
5. **alarm**: tells Healthchecks.io when collect or publish did not succeed.

### When a source is slow or down
Each source has its own time limit (Corps 4 min, gauges and weather 2 min each, SWPA 90 s), and a run goes on without it:

- A Corps series that can't be read keeps the readings we published last, each with its own hour.
- A gauge, weather or river file that can't be made goes out again as it was last published, unchanged, for up to a day.
- There is no generation forecast when recent generation or the lake level is not known. Only the last four hours before midnight may be
  missing, the Corps' normal delay. Recent basin rain and inflow may be missing, which is common on holidays: the model is trained to do
  without them, and never takes missing rain for a dry week or an old inflow for a new one.
- The forecast temperatures (NOAA, once a day) may be missing: up to three days' older ones are used, then the normal for the season.
- A day whose SWPA schedule hasn't been seen on their site for 24 hours is forecast by the model instead.
- A day is left out of the rain outlook, and the apps say so, when the Weather Service has no figure for some of its hours.
- An answer from the Corps that names another series, office or unit is refused.
- If training fails or takes over 16 minutes, the last model stays in use, also after a change to the model's code, and the next run
  tries again with the history that was already read. No model is trained on a history with a hole in it.

## Alarms

- **Healthchecks.io**: each successful run pings it. If no ping arrives for 90 minutes it emails you.
  This works even if GitHub Actions itself is down. It also emails at once ("DOWN") when a run fails before or while publishing,
  or when one of those jobs runs out of time, and again ("UP") at the next good run. A failed gate check sends nothing; the
  90-minute limit catches that.
- **GitHub "Run failed" email**: sent for any failed run. If only the *archive* job failed, the
  feed itself is fine.
- **GitHub issue**: the *Feed health check* workflow opens a "Data feed is stale" issue (GitHub emails you)
  when the feed is over 90 minutes old. The next good collector run closes it.
- **River readings**: after publishing, each collector run checks every river (`backend/data_health.py`). While any river's
  readings are missing or more than 3 hours old it keeps one `river-data` issue open, and closes it when they return.
  It usually means the Corps is late, not that anything here is broken.
- **cron-job.org** can email you when its call fails (for example an expired token).
- **Weekly link check** (`link-check.yml`, Mondays): checks every shop, guide, lodge, dock and source link and
  keeps one open `link-check` issue listing anything dead, parked or moved. It edits nothing; removals are
  reviewed changes (every listed business must be verified open).
- **Regulation watch** (`regulation-watch.yml`, daily, separate from the dam-data job): compares AGFC's official
  sources with the versions a person reviewed (`data/watch-approved.json`). It covers the guidebook PDF
  and the AGFC pages listed in `data/regulations` and `data/research`. Anything changed, never reviewed or unreadable goes
  in one open `regulation-watch` issue and stays there until it is dealt with. Rules are never edited automatically.
  - **To clear it:** compare each source with the rule files, correct them by hand, fill in the review
    dates in `data/watch-approved.json` on the `regulation-watch/…` branch the issue names, and merge that branch. A
    missing, invalid or future date counts as not reviewed. The watch never changes a branch it has already made.
  - **AGFC's online Code is checked by hand, every 30 days.** It sits behind a CAPTCHA, so the watch can't read it. The
    same issue asks for the check when it is due, with links to N1.03, 26.17 and the emergency orders (chapter 38):
    compare them with the rule files, then update `reviewed` and `in_effect` in `data/watch-approved.json`.
  - **Not covered:** other Code chapters, and an emergency order issued between hand checks. Do a full read of the guidebook and Code before each July 1.
  - If the *Regulation watch* workflow shows no run for a week, start it by hand from the Actions tab.

## One-time setup (about 10 minutes)

### 1. GitHub token for cron-job.org
1. github.com > your photo > **Settings** > **Developer settings** > **Personal access tokens** >
   **Fine-grained tokens** > **Generate new token**.
2. Name: `cron-job.org collector`. Expiration: the longest offered. Put a reminder on your calendar a week before.
3. Repository access: **Only select repositories** > `little-red-river`.
4. Permissions > Repository permissions > **Actions: Read and write**. Nothing else.
5. **Generate token** and copy it (starts with `github_pat_`).

### 2. cron-job.org job
1. Sign up free at https://cron-job.org and click **Create cronjob**.
2. Title: `Arkansas Tailwaters collector`.
   URL: `https://api.github.com/repos/CRCaldwell/little-red-river/actions/workflows/collect.yml/dispatches`
3. Execution schedule: **Custom** > Minutes `11,41`, every hour, every day. Time zone doesn't matter.
4. **Advanced** tab:
   - Request method: **POST**
   - Headers (add three):
     `Accept` = `application/vnd.github+json`
     `Authorization` = `Bearer github_pat_…` (your token)
     `X-GitHub-Api-Version` = `2022-11-28`
   - Request body: `{"ref":"main"}`
5. **Notifications** tab: tick "execution of the cronjob fails" (and "is disabled due to too many failures").
6. Save, then **Test run**. A good response is `204 No Content`, and a new run appears in the repo's
   Actions tab. `401` = bad or expired token. `404` = token can't see the repo, or a typo in the URL.

### 3. Healthchecks.io alarm
1. Sign up free at https://healthchecks.io (use the email you want alerts at).
2. **Add Check**. Name: `Arkansas Tailwaters feed`. Schedule: **Period 30 minutes, Grace 1 hour**.
3. Copy the ping URL (`https://hc-ping.com/…`).
4. GitHub repo > **Settings** > **Secrets and variables** > **Actions** > **New repository secret**.
   Name `HEALTHCHECK_PING_URL`, value = the ping URL.

## When the token expires
cron-job.org starts getting `401` and emails you, GitHub's schedule keeps limping along, and Healthchecks
emails you if the feed falls 90 minutes behind. Make a new token (step 1) and paste it into the cron-job.org
job's `Authorization` header.

## Refresh by hand
Actions > **Collect data and publish** > **Run workflow** > tick **force** > Run.

## Which code each app is built from
| Platform | Branch | How it reaches people |
|---|---|---|
| Collector, web app, home page, web TV page | `main` | Live within minutes of a merge |
| iPhone, iPad, Mac, Apple TV, Apple Watch | `ios-build-fixes` | A TestFlight build made on the home Mac. A merge alone changes nothing for testers |
| Android (native) | `claude/project-thread-plynxr` (pull request 41 to `main`) | An app bundle uploaded to Google Play. A merge alone changes nothing for testers |

As of December 26, 2026: TestFlight build 25 was made from `5cc4526`; `ios-build-fixes` has moved on since. The rules for judging readings
must agree on all of them: `tests/parity/` on the two app branches holds the shared cases. A change to the feed's format has to work with every build people still use.

## Keeping the pinned versions current
Every GitHub action is fixed to one commit and every Python package to one file hash, so that nothing new runs here without a
reviewed change. Dependabot opens one pull request a month for the actions. For Python, edit `backend/requirements.in` and
run the command in its first line.
