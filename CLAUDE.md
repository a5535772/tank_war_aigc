# Claude Code Game Studios -- Game Studio Agent Architecture

Indie game development managed through 49 coordinated Claude Code subagents.
Each agent owns a specific domain, enforcing separation of concerns and quality.

## Technology Stack

- **Engine**: Godot 4.6
- **Language**: GDScript
- **Version Control**: Git with trunk-based development
- **Build System**: SCons (engine), Godot Export Templates
- **Asset Pipeline**: Godot Import System + custom resource pipeline

> **Note**: Engine-specialist agents exist for Godot, Unity, and Unreal with
> dedicated sub-specialists. This project uses the Godot set:
> `godot-specialist` (primary), `godot-gdscript-specialist`,
> `godot-shader-specialist`, `godot-gdextension-specialist`.

## Project Structure

@.claude/docs/directory-structure.md

## Engine Version Reference

@docs/engine-reference/godot/VERSION.md

### Local Godot executable (verified 2026-07-31)

- **Path**: `D:\work\godot\Godot_v4.6.3-stable_win64\Godot_v4.6.3-stable_win64_console.exe`
- **Headless invocation**:
  ```bash
  "D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" --headless --path <project_dir> [scene_or_script]
  ```
- Use the **console** binary for spikes/tests so stdout/stderr output is captured.
- The non-console `Godot_v4.6.3-stable_win64.exe` is for editor/play runs.
- For headless test scenes: create a temporary project under `D:/tmp/`, add a `main.tscn` with a root Node running the test script, and invoke the console binary with `--quit-after N` to auto-exit after N frames.
- This path is local to this machine; do NOT hardcode it in committed scripts. Use it for one-off spikes and local verification only.

## Technical Preferences

@.claude/docs/technical-preferences.md

## Coordination Rules

@.claude/docs/coordination-rules.md

## Collaboration Protocol

**User-driven collaboration, not autonomous execution.**
Every task follows: **Question -> Options -> Decision -> Draft -> Approval**

- Agents MUST ask "May I write this to [filepath]?" before using Write/Edit tools
- Agents MUST show drafts or summaries before requesting approval
- Multi-file changes require explicit approval for the full changeset
- No commits without user instruction

See `docs/COLLABORATIVE-DESIGN-PRINCIPLE.md` for full protocol and examples.

> **First session?** If the project has no engine configured and no game concept,
> run `/start` to begin the guided onboarding flow.

## Coding Standards

@.claude/docs/coding-standards.md

## Context Management

@.claude/docs/context-management.md

## VFX Delivery

@.claude/docs/vfx-delivery-workflow.md
