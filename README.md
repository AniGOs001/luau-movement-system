# luau-movement-system
Modular R6 movement and parkour engine built in Luau for Roblox.

# Luau R6 Movement & Parkour Engine

Modular Roblox (Luau) movement and parkour system designed for fast-paced multiplayer combat games.

## Architecture
- **Shared (`MovementConfig`, `ParkourConfig`, `MovementStates`, `MovementCombatAPI`):** Single source of truth for stats, cooldowns, deterministic state transitions, and combat-facing hooks.
- **Client (`MovementClient`, `MovementController`, `MovementCameraAndFX`):** Heartbeat physics/state engine, camera FOV/tilt, procedural R6 torso/head look, smooth sprint blending, and preloaded SFX/VFX.
- **Server (`MovementServer`):** Authoritative stamina tracking, cooldown validation, rate limiting, horizontal speed checks, and VFX replication.

## Highlights
- Core: Sprint ramp/blend, slope-aware Slide, Slide-Jump with delayed end-lag, Fast-Fall momentum transfer, Tech-Roll, Soft B-Hop.
- Parkour: Wall-Run (chaining), Wall-Cling, Wall-Climb, Wall-Kick, Vault, Enemy Step, Air-Dash.
- Integration: Decoupled hook API (`RestoreStamina`, `CancelDashIntoDodge`, `StartAirHang`, `StartSkillLunge`, etc.) with safe fallbacks for standalone testing.
