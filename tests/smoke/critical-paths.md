# Smoke Test: Critical Paths

**Purpose**: Run these 10-15 checks in under 15 minutes before any QA hand-off.
**Run via**: `/smoke-check` (which reads this file)
**Update**: Add new entries when new core systems are implemented.

## Core Stability (always run)

1. Game launches to main menu without crash
2. New game / session can be started from the main menu
3. Main menu responds to all inputs (keyboard + gamepad) without freezing

## Core Mechanic (update per sprint)

<!-- Add the primary mechanic for each sprint here as it is implemented. -->
<!-- Project core loop (per game-concept.md MVP): high-speed tank movement +
     primary/charged weapons + Duang armor counter + chain explosions + local co-op. -->
<!-- Example entries to add as systems land: -->
<!-- 4. Tank moves with gamepad + keyboard; drift and dash feel responsive (Tank Movement #1) -->
<!-- 5. Primary weapon fires and hits enemies with damage feedback (Primary Weapon #2) -->
<!-- 6. Duang parry reflects projectiles and awards energy (Armor Counter #4, Resources #13) -->
<!-- 7. Chain explosions trigger correctly with feedback (Explosions #5) -->
4. [Primary mechanic - update when first core system is implemented]

## Data Integrity

5. Config catalog boots under 500ms CI safety budget (T-1a structural gate, Config #26)
6. Save game completes without error (once Save #22 is implemented)
7. Load game restores correct state (once Save #22 is implemented)

## Performance

8. No visible frame rate drops on target hardware (60fps / 16.6ms budget, technical-preferences.md)
9. No memory growth over 5 minutes of play (once core loop is implemented)
10. Config boot budget regression check (T-1b advisory; nightly reference runner)
