# Releasing

How a change gets from a branch to someone's phone.

## TestFlight

[Codemagic](https://codemagic.io) builds Pulse on a Mac in the cloud, so you can release from any computer. `codemagic.yaml` holds the workflows:

| Workflow | What it does |
|---|---|
| `ios-compile-check` | Compiles every target, unsigned |
| `ios-screenshots` | Opens the app in a simulator. `ONLY` picks which part, see the [developer guide](DEVELOPMENT.md#simulator-runs) |
| `ios-testflight` | Builds, signs and uploads to TestFlight |
| `ios-testflight-status` | Says whether Apple has finished with a build |
| `ios-crash-reports` | Collects crash reports from TestFlight |

`ios-testflight` creates the certificate and profiles itself and picks the next build number. Start it with **Start new build** in Codemagic. Once Codemagic is connected to GitHub, every push to `main` starts it too.

**The order that works**

1. All the checks in [CONTRIBUTING.md](../CONTRIBUTING.md) pass.
2. `ios-screenshots` with `ONLY=hunt` finds no crashes, and the changed screens look right.
3. Start `ios-testflight`, and merge once the upload succeeds.
4. Move **Next build** in the changelog under the new build's number.
5. Apple takes 10 to 20 minutes. `ios-testflight-status` shows `IN_BETA_TESTING` when internal testers can install it. External testers also need Apple's beta review.

**When a build fails,** the step's name says where to look: "Fetch signing files" is an API key, bundle ID or certificate problem, "Build IPA" is a compile or signing problem, and "Publishing" means App Store Connect refused it.

**Apple refuses a build** unless every app in it has an icon (the watch app too), `Info.plist` explains every protected feature the app uses, and `Pulse/PrivacyInfo.xcprivacy` lists every required-reason API.

## The relay

```bash
cd server/pulse-relay && npm test && npx wrangler deploy
```

Then check that `/health` answers. Its secrets are set in Cloudflare and never in the repo: see [its README](../server/pulse-relay/README.md).

## The website

Vercel deploys `website/` to [pulseswipe.online](https://www.pulseswipe.online) whenever the main branch changes.

## From your own Mac

```bash
xcodebuild -project Pulse.xcodeproj -scheme Pulse -configuration Release -destination 'generic/platform=iOS' -archivePath build/Pulse.xcarchive archive
```

Set your team as `DEVELOPMENT_TEAM` in `Config.xcconfig`. The bundle identifier is `APP_BUNDLE_ID` in `Supporting/generate_project.py`.
