# Ava

Mean-but-caring virtual pet on Apple Watch. She reads your real data (HealthKit, GitHub, Notion, calorie tracker) and uses her stats + tsundere voice to push you toward your self-improvement goals. Works on cellular via a relay on mattssoftware.

See [PLAN.md](PLAN.md) for the full product plan.

## Layout

```
Ava/
├── Ava Watch App/          # watchOS SwiftUI app
│   ├── AvaApp.swift        # entry point
│   ├── ContentView.swift   # main screen + refresh loops
│   ├── AvaState.swift      # @Observable: the 4 stats + streak
│   ├── AvaAnimation.swift  # enum of 23 pre-rendered loops
│   ├── AvaAnimator.swift   # crossfades between animations
│   ├── AvaView.swift       # TimelineView frame player
│   ├── AvaStateMachine.swift  # stats → idle animation
│   ├── AvaDialog.swift     # sass lines keyed by stat + streak warmth
│   ├── StatsHUD.swift      # top gauges
│   ├── DetailedStatsView.swift  # swipe-up stats page
│   ├── ConversationView.swift   # single-line sass overlay
│   ├── ConversationManager.swift
│   ├── HealthKitProvider.swift  # steps, active cal, sleep
│   └── Resources/Animations/    # 23 mood loops × 240 frames
├── relay/                  # Rust/axum backend (runs on mattssoftware)
│   ├── src/
│   ├── migrations/
│   └── README.md
├── tools/
│   └── live2d-renderer/    # Node/Puppeteer pipeline for rendering frames
│       ├── render.js       # captures 23 mood loops from the Live2D model
│       ├── bake.js         # downscales + packs frames for the app bundle
│       └── render.html     # PixiJS + pixi-live2d-display stage
├── project.yml             # XcodeGen spec
└── PLAN.md                 # product vision, architecture, build order
```

## Build

```bash
# Generate the Xcode project
xcodegen generate

# Build for simulator
xcodebuild -scheme "Ava Watch App" -destination 'generic/platform=watchOS Simulator' build

# Or open and hit ⌘R
open Ava.xcodeproj
```

## Regenerating animation frames

The Live2D source model is not in this repo (licensed asset). The baked
`Resources/Animations/*.png` are committed.

If you have the model source at `tools/live2d-renderer/model/`:

```bash
cd tools/live2d-renderer
npm install
node render.js      # renders 23 loops to out/
node bake.js        # downscales to 480x480 and copies into the app bundle
```

## Relay

```bash
cd relay
cp relay.example.toml relay.toml
cargo run
```

See `relay/README.md` for endpoints.
