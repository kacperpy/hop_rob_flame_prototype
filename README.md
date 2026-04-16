# Hop Rob prototype

A playable first-pass mobile prototype for your 2D infinite gravity-flip platformer, built with **Flutter + Flame**.

## What's included

- Core loop: move left/right, bounce on platforms, pass through gaps to flip gravity
- Endless procedural platform bands
- Random spikes, coins, and three boosts
- Score = number of platforms passed
- Main menu, skins menu, settings, HUD, and game-over screen
- Rewarded ad hook using **Google test AdMob units**
- Local save data for coins, best score, skin unlocks, and settings
- Four visual-only skins:
  - Classic (sparkles)
  - Ember Core (fire)
  - Mist Orb (smoke)
  - Abyss Eye (tentacles)
- Placeholder generated WAV sound effects

## Run it

1. Install Flutter.
2. Create a new Flutter project folder or use this folder directly.
3. Copy `pubspec.yaml` and `lib/main.dart` into the project.
4. Run:

```bash
flutter pub get
flutter run
```

On iPhone testing, use a Mac with Xcode configured for Flutter iOS builds.

## Controls

- Hold **left** and **right** buttons at the bottom of the screen.
- Align with platform gaps.
- Passing through a gap flips gravity and adds 1 score.
- Hitting spikes kills you unless shield charges remain.

## Ads

The prototype uses **Google test rewarded ad unit IDs** for development.
Replace them before release.

- Android rewarded test unit: `ca-app-pub-3940256099942544/5224354917`
- iOS rewarded test unit: `ca-app-pub-3940256099942544/1712485313`

Before release, also add:

- your real AdMob app IDs / unit IDs
- privacy disclosures for App Store + Play Store
- ATT / consent flow where needed
- production test devices / UMP consent if you target regions that require it

## Current prototype notes

This version intentionally uses **code-drawn graphics** so the gameplay loop can be tuned first.
That is the fastest path to a fun build. Final sprite art, particles, sound layering, haptics, and monetization polish should be added next.

## Suggested next build steps

1. Tune feel: bounce curves, forgiveness, scroll pacing, difficulty ramp.
2. Replace placeholder graphics with cohesive sprite sheets.
3. Add Flame audio integration and wire the placeholder sounds.
4. Add haptics and screen-shake.
5. Add onboarding and a revive flow.
6. Replace test ads with production ad units.
7. Prepare store icons, screenshots, privacy text, and app metadata.

## Files

- `lib/main.dart` — first playable prototype in a single file for speed
- `assets/sfx/` — placeholder WAV effects
- `docs/game_design.md` — gameplay and content plan
- `assets/prompts/ai_asset_prompts.md` — prompts for sprite and sound generation
