# Hop Rob - first playable design pass

## Core fantasy

A circular character falls through an endless tower of horizontal platform bands. Each band has a gap. Passing through a gap flips gravity so the player immediately starts playing on the opposite side of the level. The challenge is to survive spikes, collect coins, grab boosts, and keep chaining platform passes.

## Design goals

- Fast runs
- Hard but learnable
- Tight arcade feel
- Clear readability on a phone screen
- Strong "one more try" loop

## Core mechanics

### Movement
- The player is always under gravity.
- The player can move horizontally by holding left or right.
- The player bounces off the side walls.
- Hitting a solid platform surface bounces the player back.
- Passing through a platform gap flips gravity and increases score.

### Hazards
- Spikes can appear on both sides of a platform.
- Contact with spikes kills instantly unless shield charges remain.

### Coins
- Coins are moderately frequent.
- Place coins over platforms and inside gaps.
- Coins feed into skin unlock progression.

### Boosts
- Shield: absorbs a few spike hits.
- Magnet: pulls nearby coins in.
- Weight: negative boost; slower control and lower bounce.

## Difficulty curve

Use a slow ramp:
- early: wide gaps, fewer spikes, lower scroll speed
- mid: slightly narrower gaps, more spike coverage, more precise movement
- late: faster pace and denser hazards, but never impossible

## Art direction

- Simple low-detail 2D shapes
- High-contrast hazards and pickups
- Soft glow on character and effects
- Dark background with neon accents

## Monetization

- Rewarded ads for coins in the main menu
- Optional interstitial later only after retention testing
- Skins are cosmetic only

## Future additions

- Combo bonuses for multiple clean passes
- Daily missions
- Skin rarity tiers
- Trails and background themes
- Revive token / rewarded continue
