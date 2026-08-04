# Technical Preferences

<!-- Populated by /setup-engine. Updated as the user makes decisions throughout development. -->
<!-- All agents reference this file for project-specific standards and conventions. -->

## Engine & Language

- **Engine**: Godot 4.6
- **Language**: GDScript
- **Rendering**: Forward+ (default); 2D scenes use the CanvasItem pipeline
- **Physics**: Jolt (Godot 4.6 default for 3D; 2D uses Godot's built-in 2D physics server)

## Input & Platform

<!-- Written by /setup-engine. Read by /ux-design, /ux-review, /test-setup, /team-ui, and /dev-story -->
<!-- to scope interaction specs, test helpers, and implementation to the correct input methods. -->

- **Target Platforms**: PC (Steam / Epic)
- **Input Methods**: Keyboard/Mouse, Gamepad
- **Primary Input**: Gamepad
- **Gamepad Support**: Full
- **Touch Support**: None
- **Platform Notes**: Local same-screen co-op requires hot-pluggable dual gamepad
  support. UI must be navigable by both gamepad and keyboard/mouse without
  hover-only interactions. No touch input planned.

## Naming Conventions

<!-- Default GDScript conventions. See .claude/skills/setup-engine Appendix A for source. -->

- **Classes**: PascalCase (e.g., `PlayerController`)
- **Variables**: snake_case (e.g., `move_speed`)
- **Functions**: snake_case (e.g., `take_damage`)
- **Signals/Events**: snake_case past tense (e.g., `health_changed`)
- **Files**: snake_case matching class (e.g., `player_controller.gd`)
- **Scenes/Prefabs**: PascalCase matching root node (e.g., `PlayerController.tscn`)
- **Constants**: UPPER_SNAKE_CASE (e.g., `MAX_HEALTH`)

## Performance Budgets

- **Target Framerate**: 60 FPS
- **Frame Budget**: 16.6 ms
- **Draw Calls**: < 1500 (PC 2D project; revisit when target hardware is locked)
- **Memory Ceiling**: [TO BE CONFIGURED — set after MVP profiling on target hardware]

## Testing

- **Framework**: GUT (Godot Unit Test)
- **Minimum Coverage**: No hard threshold for MVP. Required tests: balance formulas,
  combat damage and resource math, armor-counter judgement window, charge weapon
  rules, and any deterministic gameplay logic.
- **Required Tests**: Balance formulas, gameplay systems, networking (if applicable)

## Forbidden Patterns

<!-- Add patterns that should never appear in this project's codebase -->
- [None configured yet — add as architectural decisions are made]

## Allowed Libraries / Addons

<!-- Add approved third-party dependencies here -->
- **GUT (Godot Unit Testing)** 9.6.1 — vendored at `res://addons/gut/`, committed to repo (not fetched at runtime). Framework decision locked in Test Infrastructure GDD #27 CR-1. Enabled in `project.godot`. Q-1 spike (TR-test-001) verified headless CLI/exit-code semantics 2026-08-03. CLI entry: `res://addons/gut/gut_cmdln.gd`.

## Architecture Decisions Log

<!-- Quick reference linking to full ADRs in docs/architecture/ -->
- [No ADRs yet — use /architecture-decision to create one]

## Engine Specialists

<!-- Written by /setup-engine when engine is configured. -->
<!-- Read by /code-review, /architecture-decision, /architecture-review, and team skills -->
<!-- to know which specialist to spawn for engine-specific validation. -->

- **Primary**: godot-specialist
- **Language/Code Specialist**: godot-gdscript-specialist (all .gd files)
- **Shader Specialist**: godot-shader-specialist (.gdshader files, VisualShader resources)
- **UI Specialist**: godot-specialist (no dedicated UI specialist — primary covers all UI)
- **Additional Specialists**: godot-gdextension-specialist (GDExtension / native C++ bindings only)
- **Routing Notes**: Invoke primary for architecture decisions, ADR validation, and
  cross-cutting code review. Invoke GDScript specialist for code quality, signal
  architecture, static typing enforcement, and GDScript idioms. Invoke shader
  specialist for material design and shader code. Invoke GDExtension specialist
  only when native extensions are involved.

### File Extension Routing

<!-- Skills use this table to select the right specialist per file type. -->
<!-- If a row says [TO BE CONFIGURED], fall back to Primary for that file type. -->

| File Extension / Type | Specialist to Spawn |
|-----------------------|---------------------|
| Game code (.gd files) | godot-gdscript-specialist |
| Shader / material files (.gdshader, VisualShader) | godot-shader-specialist |
| UI / screen files (Control nodes, CanvasLayer) | godot-specialist |
| Scene / prefab / level files (.tscn, .tres) | godot-specialist |
| Native extension / plugin files (.gdextension, C++) | godot-gdextension-specialist |
| General architecture review | godot-specialist |
