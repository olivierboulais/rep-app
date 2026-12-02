# REP — iOS app (first build)

SwiftUI app for iOS 17+, built from the design canvas and PRD Milestone 1, plus the designed app shell.

> **Not yet compiled.** This project was written without access to Xcode. Expect a few small compile fixes on the first build; the structure and APIs are standard Apple frameworks only.

## Quick start (no XcodeGen needed)

1. Open `REP.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator (iOS 17+) and press Run (⌘R).
3. For a physical iPhone, set your Team under Signing & Capabilities.

`project.yml` is kept for anyone who prefers XcodeGen. Note that regenerating replaces this project file.

Fonts are included (SIL Open Font License, see `REP/Resources/Fonts/OFL.txt`). `ci/fetch_fonts.py` can rebuild them from Google Fonts.

## Build it

1. Install **Xcode 16 or later** (iOS 17 deployment target).
2. Install XcodeGen: `brew install xcodegen`
3. In this folder: `xcodegen generate`, then `open REP.xcodeproj`
4. In **Signing & Capabilities**, pick your team and change the bundle ID from `com.example.rep`.
5. Run on an iPhone. The simulator works for the UI, but export is slow there, so test video on a device.

Run the tests with **⌘U** (timer maths, coordinates, challenge links).

## What works

| Area | Status |
|---|---|
| Import a clip from Photos (copied into the app, stays on the phone) | ✅ |
| Play, pause, frame-accurate scrubbing | ✅ |
| Graphics as independent layers: tap, drag, pinch, rotate, centre snapping with haptic, duplicate, bring forward, lock, hide, delete, undo/redo | ✅ |
| Widgets: rep counter, countdown, stopwatch, weight, text, progress bar, challenge card | ✅ |
| **Mark rep at playhead**: the counter shows marks before the playhead, so preview, scrubbing and export match | ✅ |
| Collections: Editorial (Bebas Neue), Broadcast, Performance, Minimal, Challenge | ✅ (Data-driven needs saved history: later) |
| Compact inspector: Data · Style · Timing | ✅ |
| Safe-area guides for Reels/TikTok | ✅ |
| Export 1080×1920, 30 fps, H.264 MP4, original or muted audio, progress, cancel | ✅ |
| Free-plan watermark ("REP", bottom-right) | ✅ (on by default, no Pro toggle yet) |
| Quick Create: clip → template → numbers with live preview → preview → export or "Fine-tune in Studio" | ✅ |
| Home + first-time state, Challenges discovery and detail | ✅ |
| Challenge links: encode/validate payload, "Make it yours" remix inheriting the sender's design | ✅ (needs a domain, see below) |
| It's a wrap: video as hero, Challenge a friend / Share, Save to Photos, Save as template | ✅ |
| Local storage of projects, templates, attempts and personal records (JSON, versioned) | ✅ |

## Not in this build

- Recording inside the app (import only for now: PRD lists capture as a later milestone).
- Trim, crop, other aspect ratios (9:16 only).
- Universal Links: replace `ChallengeLinkCodec.host` (`rep.example.com`) with your domain, add the Associated Domains capability, and host an `apple-app-site-association` file plus the challenge landing page. Until then, `rep://c?p=…` links open the app for testing.
- A display name setting for challenge invites (links currently send no name).
- Pro subscription, analytics, templates browser, progress screen, achievements.
- Swift 6 strict concurrency (the project uses Swift 5 mode with minimal checking).

To try a received challenge without a second phone: in a Debug build, open **Challenges** and tap **Preview a received challenge (demo)**.

## How it's built

```
REP/
  App/            REPApp, RootView (floating tab pill), AppRouter
  Core/
    DesignSystem/ Theme tokens, Manrope UI type, buttons, chips, previews
    Models/       Project, WidgetLayer, Challenge (Codable, versioned)
    Persistence/  ProjectStore (JSON), MediaLibrary, Photos import
  Engine/
    WidgetEvaluator     what each widget shows at a timestamp (pure, tested)
    OverlayRenderer     Core Graphics drawing for every collection
    OverlayCompositor   custom AVVideoCompositing: video + graphics per frame
    ExportService       AVAssetExportSession with the compositor
    PlaybackController  AVPlayer timeline for the preview
    ChallengeLinkCodec  link payload encode/decode + validation
    Templates           Quick Create layouts
  Features/       Home, Create (Quick Create), Editor, Export, Challenges
  Resources/Fonts Bebas Neue, Barlow Condensed, Manrope, Space Grotesk, Archivo (SIL OFL)
REPTests/         evaluator, geometry and link tests
```

**One renderer for preview and export.** `OverlayRenderer` draws the graphics with Core Graphics. The editor calls it inside a SwiftUI `Canvas` at the player's current time. The exporter calls the same code for every frame inside `OverlayCompositor`, at the frame's composition time. Widgets never read a wall clock, so a paused, scrubbed or exported frame always shows the same thing.

**Normalized coordinates.** Layer positions are 0–1 on each axis, and sizes are designed on a 1080×1920 canvas, then scaled. The same project renders identically on any screen and in the export.

**Typography split.** The interface uses Manrope only (Light for large numbers and titles, Medium for labels, Regular for body). Graphics on the video use the collection's font. Neither appears in the other.

## Test on a physical iPhone

- Portrait and landscape clips from the Camera app come out upright and fill 9:16.
- The countdown, stopwatch and rep counter show the same value while playing, paused, scrubbing back, and in the exported file.
- A 3–5 minute clip exports without running out of memory; cancelling stops it.
- Audio stays in sync; turning off "Original audio" gives a silent file.
- Graphics land in the same place in the export as in the editor.
- Save to Photos asks for permission once and saves.
- Share a challenge, open the `rep://` link on a second device, and complete "Make it yours".

## Fonts

All fonts are under the SIL Open Font License (`REP/Resources/Fonts/OFL.txt`). The Manrope, Space Grotesk and Archivo files are static instances generated from the variable fonts in the Google Fonts repository.
