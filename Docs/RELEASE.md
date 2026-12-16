# Release: iPhone and TestFlight

The iPhone build runs on GitHub Actions, so no Mac or Xcode is needed. The workflow starts by
hand only, and only once its file is on `main`.

| `iOS TestFlight` ([ios-testflight.yml](../.github/workflows/ios-testflight.yml)) | Makes | Needs |
|---|---|---|
| Dry run **on** (default) | An unsigned iPhone build, then throws it away: checks that the whole chain works | Nothing |
| Dry run **off** | A signed build in TestFlight | The setup below |

Godot's version and checksums are in [setup-godot/action.yml](../.github/actions/setup-godot/action.yml).

## Running it

GitHub → Actions → **iOS TestFlight** → **Run workflow** → branch `main` → set or clear "Dry run" → **Run workflow**.

- Run `tools/lint.sh` and `tools/run_tests.sh` first: the workflow builds, it does not test.
- The build number is the run number of the workflow, so it goes up with every new run. To try
  again after an upload, start a new run; "Re-run jobs" keeps the old number, which Apple rejects
  if that build already arrived.
- The version testers see is `config/version` in `project.godot`.
- If a run fails, its page has an artifact with the logs (7 days).
- "The job was not acquired by Runner": GitHub had no free Mac for 15 minutes. Start a new run and
  pick `macos-26-intel` under "Mac to build on": same Xcode, its own queue.

## One-time setup for TestFlight

1. Join the [Apple Developer Program](https://developer.apple.com/programs/enroll/) (99 USD a year).
2. [Register the bundle id](https://developer.apple.com/help/account/identifiers/register-an-app-id/):
   developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → **+** → App IDs →
   Explicit App ID `com.maxroth.betterhunt`. No extra capabilities.
3. [Create the app record](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/):
   App Store Connect → Apps → **+** → New App → iOS, name, language, the bundle id from step 2, an
   SKU of your choice. The name must be free in the whole App Store; under the icon on the phone
   stands `config/name.ios` of `project.godot`, whatever the record is called.
4. [Create an API key](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api):
   App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys, role
   **Admin** (developers report that lower roles fail with "Cloud signing permission error";
   individual keys can't do provisioning). One team key works for every app of the team. The `.p8`
   file can be downloaded only once.
5. Add four repository secrets: GitHub → Settings → Secrets and variables → Actions → **New repository secret**.

| Secret | Value |
|---|---|
| `APPLE_TEAM_ID` | The 10-character Team ID of your developer.apple.com account |
| `ASC_KEY_ID` | Key ID, next to the key |
| `ASC_ISSUER_ID` | Issuer ID, on the same page |
| `ASC_KEY_P8_BASE64` | The `.p8` file as Base64, or its plain text |

The run checks the key before it builds anything. An Admin key can change everything in the Apple
account: keep the `.p8` out of the repository and revoke the key on the same page if it leaks.

**This repository is public.** Secrets stay secret: GitHub never shows them, and the workflow
starts only by hand, by somebody with write access, never from a fork or a pull request. Keep it
that way: no `pull_request` trigger in this file. Everybody can read the runs' logs, so nothing
private is printed there and Apple's own distribution logs are not kept.

## Testers

App Store Connect → the app → TestFlight. Builds can be tested for 90 days.

- **Internal** (up to 100): people who are users in your App Store Connect account. Internal
  Testing → **+** → name the group, turn on automatic distribution → Invite Testers. No review.
- **External** (up to 10,000): anyone, by email or public link. Needs an internal group first, a
  feedback address and contact details. Apple reviews the first build of a version before testing starts.

## Cost

Nothing: [GitHub's runners](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
are free for public repositories, macOS included. Were the repository private, a macOS minute would
cost 0.062 USD (December 2026). A dry run takes 5 minutes and an upload 7, both on `macos-26-intel`,
plus the wait for a free Mac. A job is cut off after 30 minutes.

## What the iPhone needs from the game

Pinned by `test/test_ios_build.gd`, `test/test_safe_area.gd` and `test/test_settings_and_back.gd`.

- **Orientation is a number.** `window/handheld/orientation=1` is portrait. Godot 4 reads the old
  text `"portrait"` as 0, which is landscape.
- **Edges.** The screens keep inside the safe area (`SafeArea`), what lies behind them runs on to
  the edges (`SafeBleed`): README "Menu Root and Lobby".
- **Leaving the app** saves and opens the pause menu over a running match (README "Match HUD").
- **Thumbs.** The 60 px round buttons take a press up to 12 px above and below them (`RoundButton`).
- **Name.** `config/name.ios` is what stands under the icon. `config/name` stays `EvolveMobile`:
  it names the folder of the save on a PC.
- **Texture format.** `import_etc2_astc` is on because Godot's iOS export requires it. Without it
  the export stops with "configuration errors" and an empty list, except on an ARM Mac.
- **App icon:** `tools/art/app_icon.gd` makes `Assets/AppIcon/ios_icon_1024.png` from
  `Assets/Icon.jpg`: no transparency, no rounded corners, iOS cuts them itself.
- **Launch image:** `tools/preview/Splash.tscn` renders `Assets/AppIcon/splash.png`.

To look at every screen at any phone's size on the desk, use `tools/preview/PhoneShots.tscn`; its
script's header has the sizes and the insets of the iPhones.

## Choices and limits

- **iPhone only.** iPads run it as an iPhone app. A native iPad version has to cope with resizable
  windows and every orientation. It can be added later, while developers report that it can't be
  removed once published.
- **Xcode 26, not 27.** Apple requires Xcode 26 or later. Apps built with the iOS 27 SDK are resized
  by the system even with `UIRequiresFullScreen`. Test the layout for that before switching
  the runner to `xcode-27`. **This has a deadline:** App Store Connect warns that from April 2027 it
  only takes apps built with the iOS 27 SDK (Xcode 27 or later).
- **iPhone XS / XR or newer.** Godot's Mobile renderer makes Apple's A12 chip a requirement. Minimum iOS is 15.
- **60 frames a second**, also on 120 Hz iPhones (`allow_high_refresh_rate=false`), for battery and heat.
- **Signing** happens only at upload, with a certificate Apple keeps. The build before it is always
  unsigned, so the dry run tests everything except signing and upload.
- **Privacy:** the manifest declares file timestamps, boot time and disk space, which the engine
  uses, and no data collection: the usage statistics stay on the device (`AnalyticsSink`). The
  texts for camera, microphone and photos are there because Godot always lists these keys and Apple
  wants no empty ones.
- **Exporting from the editor** gives an Xcode project, not an IPA (`export_project_only`), and
  needs the Team ID typed into the preset. Don't commit it.
- **Script errors:** Godot exports a project with broken scripts without complaint. The workflow
  looks for them in the log and stops, but a script that nothing loads during the export can slip
  through. `tools/lint.sh` is what catches those.
- **Android** is not set up.
