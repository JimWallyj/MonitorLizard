# Monitor Lizard — Version 2 Hand-off

*Written 2026-12-29 at the end of the version 1 project. Read this first. The full history of version 1 is in `Monitor_Lizard_Dev_Plan.md` (upload it alongside this file).*

## 1. What the app is

**Monitor Lizard** is a macOS 27 app: a small, realistic 3D Asian water monitor (*Varanus salvator*, juvenile colouring: glossy black, cream spots, banded tail) that lives on the desktop **behind** the user's windows. It walks the wallpaper, walks along window tops and the Dock, climbs window sides and over corners, sometimes crawls "inside the glass" (belly view), falls when its window goes away, rests, basks, looks around, rears up, scratches, lashes its tail, flicks its tongue and sleeps. Clicks always pass through it (except Click to wake on a resting lizard).

- **Developer:** Jim Walejko (Cave Creek, AZ; America/Phoenix). Builds, tests and commits; makes the taste calls.
- **Claude:** architecture, all Swift code, behaviour design, rig driving, scripts, test plans, debugging from reports, docs.

## 2. Status at hand-off

- **Version 1.0 (build 1)** submitted to the Mac App Store **2026-12-27**, status *Waiting for Review*, set to release automatically on approval.
- **Store name:** *Roaming Monitor Lizard* ("Monitor Lizard" was already reserved). The app itself is still called **Monitor Lizard** (Finder, Dock, menus, About box).
- **Price:** free. **Availability:** 147 countries — China mainland excluded (security assessment / AIGC declaration), the 27 EU countries excluded (developer is a trader but does not distribute in the EU; DSA set to "not a trader / not distributing in the EU").
- **Not yet done:** if Apple asks questions or rejects 1.0, that is handled first. Once live: add a "Download on the Mac App Store" link to the website and the manual, and mark v1 complete in the old dev plan.

## 3. Where everything lives

| What | Where |
|---|---|
| Xcode project | `~/Desktop/MonitorLizard` (Xcode 27, synchronized folders; project file `MonitorLizard.xcodeproj/project.xcproj` is JSON) |
| GitHub | `https://github.com/JimWallyj/MonitorLizard` (public); commit after every working step. Tag **`v1.0`** = the build submitted to Apple (on `main`). **All v2 work happens on branch `v2`**; `main` stays at 1.0 for any App Review fix (switch to `main`, fix, upload, commit, switch back) |
| Website (GitHub Pages, repo `jimwallyj.github.io`) | home https://jimwallyj.github.io/ · support/manual https://jimwallyj.github.io/monitor-lizard/ · privacy https://jimwallyj.github.io/monitor-lizard/privacy.html |
| Website copies in the project | `Website/monitor-lizard/` (`index.html` = manual, `privacy.html`) |
| Contact email | jimwallyapps@icloud.com |
| App Store Connect | app "Roaming Monitor Lizard", bundle ID `com.jimwalejko.MonitorLizard`, SKU `MONITORLIZARD1`, team `QRX7D8367M` |
| QA checklist (38 checks, all pass for v1) | Claude Sheet "Monitor Lizard QA checklist": https://claude.ai/artifact/EqVxAcxfefkqC1M2pE4TL2 |
| Store screenshots (2560×1600) | `ArtSource/AppStore/Screenshots/` |
| App icon | `MonitorLizard/AppIcon.icon` (Icon Composer); layer art in `ArtSource/AppIcon/` |
| User manual source | `ArtSource/Help/template.html` + `img/` (images embedded as base64 at build); bundled as `MonitorLizard/Resources/Help/MonitorLizardHelp.html` |
| 3D model | `MonitorLizard/Resources/MonitorLizard.usdz` (5.0 MB); rig sources in `ArtSource/MonitorLizardRig/`; rigging script `Tools/rig_monitor_lizard.py` (Blender 5.3) |

## 4. How we work (keep this)

1. **Claude edits the code directly on the Mac** through the Claude desktop app with the `MonitorLizard` folder connected (device shell: `$HOME/mnt/MonitorLizard`; device paths `/Users/jimwalejko/Desktop/MonitorLizard/...`). The chat must be linked to the Mac (desktop app open, Mac awake). Claude never rebuilds a file from memory; it edits in place.
2. **Jim builds and tests:** ⌘U (tests, currently **89, all pass**) and ⌘R; reports results, console lines and screenshots/recordings.
3. **One small step at a time**, each ending with Jim's check, a commit, and a commit message Claude provides.
4. **Claude keeps a v2 dev plan doc in the Project** up to date after each step (decisions, numbers, what was tried and dropped).
5. **Test controls:** hidden at launch; **⌥⇧⌘L** in the control window shows them (View, Rests, Performance, Lighting, Shadow, "Fast choices", "Always cross displays", etc.). Console diagnostics (CPU %, frame rates, timings) print only while they're shown. Hiding them resets every test setting.
6. Jim prefers plain-English explanations, clear numbered steps for anything he does in Xcode/App Store Connect, and options laid out when there's a taste call.

## 5. Technical summary

- **Stack:** Swift 6, default actor isolation MainActor (pure types marked `nonisolated`); test target Swift 5 with explicit imports. App Sandbox + Hardened Runtime on; deployment target macOS 27.0; built for Apple silicon.
- **App shell:** menu bar app (`LSUIElement`), optional Dock icon ("Show in Dock"), SwiftUI control window (Lizard / Behaviour / App groups, Help and About links), menu bar menu, Help menu (⌘?), About box (credits the AI-generated model), Launch at login (`SMAppService`), state restored at launch (`lizardLastState`).
- **Habitat:** non-activating, click-through `NSPanel` covering the display the lizard is on; `CADisplayLink` clock in `Habitat/LizardAnimator.swift` (the big file: moves, surfaces, corners, falls, crossings, frame rates).
- **Rendering:** RealityKit `RealityRenderer` driven manually into a transparent `CAMetalLayer` (280 pt view) with a contact-shadow layer; skinned USDZ (29,472 triangles, 37 bones) posed procedurally each frame by `RealLizardRig` (spine/tail follow the path, two-bone leg IK, corner fold, side/belly views, head look, tongue, breathing).
- **Simulation (nonisolated, unit-tested):** `WanderSimulation` (walk, spine, routes), `LizardGait` (diagonal trot, planted feet), `Ledges`/`LedgeFinder` (window tops, sides, corners, Dock top), `BehaviourBrain` (where to go next), `RestBehaviour` (bask, look, rear up, stretch, scratch, tail lash, sleep), `Energy`, `AutoPause`, `DisplayLayout`, `HeadLook`, `TongueFlick`, `Breathing`.
- **Window awareness:** `CGWindowListCopyWindowInfo` — positions and sizes only, no Screen Recording permission. This is stated in the privacy policy and the App Review notes; keep it that way or update both.
- **Size:** the lizard lives in its own units; screen geometry is divided by the size setting (50–150%).
- **Performance (v1 targets met):** walking drawn at 10 fps, tongue 15, quick moments 20, asleep 5. App ≈ 9–10% of a core averaged over normal use, ≈ 3% asleep, ≈ 0.3% paused; WindowServer adds about the same while the lizard moves. Cost follows frame rate, not lighting or resolution.
- **Shortcuts:** App Intents Start / Resume / Pause / Stop (+ `AppShortcutsProvider`). Siri on macOS 27 ignores the built-in phrases but runs a *personal* shortcut by name (e.g. "Lizard Out"); the manual explains this.
- **App Store set-up already in the project:** `PrivacyInfo.xcprivacy` (UserDefaults reason CA92.1; no tracking; no data collected), `ITSAppUsesNonExemptEncryption = NO`, category Entertainment.
- **Settings keys (UserDefaults):** `lizardEnergy`, `lizardSize`, `lizardClickToWake`, `lizardDisplays` ("all"/"main"), `lizardShowInDock`, `lizardLastState`, plus test keys.

## 6. Version 1 feature list (what users have now)

Natural walk; ledges (window tops, Dock top); climbing window sides and over corners; glass (belly) view; falling when the surface goes; window riding when dragged; choosing where to go; bask, look around, rear up, stretch, ground scratch, tail lash, tongue flicks, breathing, sleep; click to wake (startle / look); Energy slider (Calm ↔ Lively, strong effect); Size 50–150%; multiple displays (crosses only where displays touch, ~1 in 5 decisions); auto-pause (lock, screen saver, display sleep, Low Power Mode, full-screen app; Reduce Motion → sleeps); Shortcuts/Spotlight actions; Help manual; light and dark mode.

**Settled decisions worth not reopening without reason:** belly view always behind windows; no blinking (eye too small); no belly-up or curled sleep; no head bob / neck scratch / dig; glass via the nearest screen edge; no wrap-around between displays; walk at half the designed speed.

## 7. Version 2 — ideas on the table (to be decided with Jim)

Nothing here is agreed yet; start v2 by choosing and ordering these.

- **Paid feature (Jim's intention).** A one-time in-app purchase (non-consumable) unlocking the new feature; the base app stays free. Needs: the Paid Apps Agreement (already active), an IAP product in App Store Connect, StoreKit 2 code (purchase, restore, entitlement check), a "Restore Purchases" control, updated review notes/description, and a tested sandbox purchase. No server needed. EU and China mainland stay excluded unless that decision changes.
- Feature candidates Jim may want to pick from (Claude's suggestions, not commitments): more species or colour morphs; a second lizard / companion; new behaviours (hunting a pointer "bug", drinking, shedding); seasonal touches; reacting to typing or music; a "lizard cam" screenshot; a sleep schedule tied to time of day.
- Smaller follow-ups from v1: Store screenshots with close-ups and captions; a Spotlight screenshot for the manual (after deleting old test shortcuts); an App Store link on the website and in the manual.

## 8. Version 2 release mechanics (for later)

- In Xcode: `MARKETING_VERSION` 2.0 (or 1.1 for a small update) and a higher `CURRENT_PROJECT_VERSION` for every upload.
- In App Store Connect: **+ Version** on the app page, new "What's New" text, new build, then Add for Review.
- Re-run the QA checklist (duplicate the sheet for v2) before submitting.

## 9. Suggested first message in the new Project

> "Please read the Monitor Lizard v2 hand-off and the v1 dev plan in this Project. Then check you can reach `~/Desktop/MonitorLizard` on my Mac, confirm the build state (tests, git status — I should be on branch `v2`), and help me choose and plan the version 2 features."
