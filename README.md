# Steady

A personal, iPhone-only push-up and sit-up tracker built with SwiftUI (iOS 17+).

## Run locally

From this directory:

```sh
make run    # Build, boot an available iPhone simulator, install, and launch
make test   # Run core tests
make build  # Build without launching
make check  # Build and test
```

Requires Xcode with an iOS simulator runtime and Python 3. `make run` prefers the newest installed iOS runtime, then an already booted iPhone on that runtime. It opens Device Hub with Xcode 27 or Simulator with earlier Xcode versions. Choose a particular device with `make run SIMULATOR_ID=<UDID>`; `make simulators` lists IDs. `make open` opens Xcode, and `make generate` regenerates the project (requires XcodeGen). Run `make` for all targets.

Open `Steady.xcodeproj`, select the Steady scheme and an iPhone simulator, and run. No Google setup is needed for local logging. To install on an iPhone, select your Apple development team under Signing & Capabilities and use a unique bundle identifier if needed.

The checked-in project is generated from `project.yml` with XcodeGen. If you regenerate it, preserve your signing and Google configuration in that YAML first. Google Sign-In is a Swift Package dependency; the resolved versions are recorded under the Xcode project workspace.

## Connect your personal Google Sheet

Configured on 2026-10-13 for `ianbaldy@gmail.com` using the existing **Personal** project (`model-union-490914-h0`). The Sheets API is enabled and the account is an OAuth test user. The iOS client is named **Steady iOS**; the project's shared consent-screen name is **iab**. The existing desktop client and branding were preserved.

The Google client ID and reversed callback scheme are saved in `project.yml` and the generated Xcode project. Open Settings → Connect Google Sheets → Sign in to authorize the app on each device. CLI sign-in does not sign the iPhone app in.

A separate CLI configuration is available:

```sh
gcloud --configuration=steady-personal projects describe model-union-490914-h0
```

The work CLI configuration remains active by default; use `--configuration=steady-personal` for this project. Application Default Credentials were not changed.

To recreate the setup with a different personal project:

1. In Google Cloud Console, enable the **Google Sheets API** and configure the OAuth consent screen. If the app is in testing, add your own Google account as a test user.
2. Create an **iOS OAuth client** with bundle ID `com.ianbaldwin.Steady` (or the exact bundle ID you chose in Xcode).
3. Run `make configure-google` and paste the iOS client ID when prompted (or `make configure-google CLIENT_ID=123456-abc.apps.googleusercontent.com`). This saves both the client ID and its reversed callback URL scheme in `project.yml` and regenerates the Xcode project. No client secret is needed.
4. Run the app, open Settings, and use **Sign in with Google**. Leave the optional spreadsheet ID empty to create a private workbook called **Steady · Workout journal**.
5. Use **Open workout spreadsheet** to inspect the data. Keep that link; to restore after reinstalling, enter the ID between `/d/` and `/edit` before connecting. Restore requires the same Google account and OAuth app.

The app uses Google's official Sign-In SDK and the `drive.file` scope to access files created through this app. It does not need a client secret, service-account key, or public backend. An arbitrary existing spreadsheet is not supported unless previously authorized to the same OAuth app. A workbook created by a separate CLI would not automatically have that authorization.

Official integration references:
- https://developers.google.com/identity/sign-in/ios/start-integrating
- https://developers.google.com/identity/sign-in/ios/sign-in
- https://developers.google.com/workspace/sheets/api/scopes

## Daily use

Choose Push-ups or Sit-ups. Each variation starts at an editable placeholder of five reps. Tap the Today target circle to set your current baseline (for example, 20). Adjust the actual rep counter and tap **Log reps** for each single set. Zero is allowed for a failed attempt. Undo from the card or swipe a set in History.

The card shows today's fixed target, tomorrow's live preview, and your best single set toward the goal of 100. No session-completion action is needed. At local midnight, each variation's best single set determines its next target:

- Meet or exceed the target: add 10%, rounded up, with a minimum increase of 2.
- Miss by less than 10%: repeat the target.
- Miss by 10% or more: reduce by 10%, rounded down, with a minimum target of 1.
- No sets that day: keep the target. Increases stop at 100.

Only one adjustment is made per variation per local day. Sets never add together for progression. A later successful set replaces an earlier miss in tomorrow's preview. The app refreshes at midnight and when returning to the foreground. Logged local dates remain attached to the original workouts when traveling.

Manual target edits start a new baseline, excluding earlier sets from subsequent progression. Undo recomputes derived targets from the remaining history. Existing pre-adaptive logs establish the baseline from each day’s best single set, unless a manual target was set. A latest completed legacy day of 35 yields a target of 39. New logs carry the `adaptive-v1` reference marker and follow daily percentage progression. This is an app rule, not a personalized training prescription.

The default variations are standard, knee, incline, and decline push-ups, plus standard and butterfly sit-ups. Each variation progresses independently.

## Storage and sync

Workouts are written atomically to Application Support on the iPhone before the UI confirms success. Failed writes show an error. Corrupt local files are preserved rather than overwritten.

The private workbook's `Events` tab is an append-only audit table:

| Column | Meaning |
| --- | --- |
| event_id | Unique event ID, used to avoid re-uploading events |
| timestamp_utc | Event time in UTC |
| local_day | Local date when logged |
| event | `exercise`, `target`, `set`, `undo`, or `rename` |
| exercise_id | Stable variation identifier |
| variation | Human-readable name |
| family | Push-ups or Sit-ups |
| reps | Logged reps or target reps |
| undo_event_id | For `undo`: removed set UUID. For new `set` rows: `adaptive-v1` policy marker. Otherwise empty. |

To analyze active sets, include only `set` rows whose `event_id` does not appear in the `undo_event_id` column. Target and exercise rows are metadata, not completed reps. Add your own analysis tabs freely.

Sync reads remote events, merges unknown IDs locally, and uploads missing events in batches. A retry re-reads remote IDs first, covering a lost response after an append. Local changes made during a request are included in subsequent batches. Launching, returning to the foreground, or recording a change triggers sync; Settings also has **Sync now**. There is no background sync while the app is suspended.

This first version is designed for one person on one active iPhone. Simultaneous writes from multiple devices are not transactionally deduplicated. Editing or deleting existing rows in Sheets does not edit/delete already imported local data; use app undo and target controls. Header/row validation stops sync if the Events schema is damaged. Reinstalling requires the saved sheet ID to restore history. The first implementation reads the whole event table on sync; incremental sync is a future optimization for large histories.

The app builds with the configured OAuth client and opens the Google authentication browser. Completing in-app Google authorization and verifying live Sheets read/write remain pending. The app has been installed on the personal iPhone 18 Pro over Wi-Fi. It is not distributed through TestFlight.

## Checks

```sh
swift test --disable-sandbox --scratch-path .build-core --cache-path .swift-cache
xcodebuild -project Steady.xcodeproj -scheme Steady \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath .build-ios -clonedSourcePackagesDirPath .packages \
  CODE_SIGNING_ALLOWED=NO build
```

The core tests cover midnight rollover (including DST), daily best versus total, single daily adjustment, percentage thresholds and rounding, the 100-rep cap, rest days, manual baselines, undo, legacy logs, independent variations, and Sheets round trips.

The personal Standard sit-up variation is corrected to Crunches with an append-only `rename` event. The app applies the latest rename to all displayed sets and the variation without changing event IDs, dates, reps, or the progression baseline. Original event rows remain intact for audit; new logs use the corrected name.
