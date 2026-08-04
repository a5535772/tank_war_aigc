# Phase Gate Check: Technical Setup -> Pre-Production

> **Date**: 2026-08-03
> **Checked by**: gate-check skill (lean review mode, default)
> **Target phase**: Pre-Production
> **Verdict**: **CONCERNS** (conditional — see Conditions below)
> **Director Panel**: 2/4 confirmed (TD, PR returned CONCERNS); 2/4 pending (CD, AD still running at time of finalization; independent domain analysis substituted)

---

## Director Panel Assessment

| Director | Verdict | Key Feedback |
|----------|---------|--------------|
| **Technical Director** (TD-PHASE-GATE) | **CONCERNS** | Architecture sound and implementation-ready. 10/10 ADRs Accepted, zero cycles, zero Foundation gaps, 3 engine spikes executed on 4.6.3-stable. Three early-Pre-Production tasks (GUT functional, lightweight architecture synthesis doc, ADR-0010 prose drift) are **not blockers to entering** the phase. Noted: GUT-functional is a Pre-Production task per GDD #27, not a prerequisite. |
| **Producer** (PR-PHASE-GATE) | **CONCERNS** | **No hard blocker to entering**, but the vertical slice will stall without re-sequencing. Combat-identity systems (Primary Weapon #2, Charged #3, Duang #4, Explosions #5, Enemy AI #11) and their feel prerequisites (VFX #24, Audio #23) are all undesigned. The gate's "vertical slice FIRST" sequence assumes MVP GDDs complete — not the case here. Root cause: project entered Technical Setup with incomplete Systems-Design output. Recommended 5-sprint re-sequencing. Also flagged: no milestone/timeline, undefined slice scope. |
| **Creative Director** (CD-PHASE-GATE) | ⏳ PENDING | *Independent analysis (director subagent did not return):* Only 6/27 GDDs designed. The systems that carry the core fantasy (weapons, Duang, explosions) are undesigned, so a slice built now cannot validate core-loop fun — only movement/damage/resources feel. Likely CONCERNS, not a hard blocker to entering. |
| **Art Director** (AD-PHASE-GATE) | ⏳ PENDING | *Independent analysis (director subagent did not return):* Art bible entirely absent (gate-required artifact). However, a strong Visual Identity Anchor exists at concept level ("高清像素重装烟火": one-line visual rule + 4 supporting principles + color philosophy). §1–4 can be produced quickly from this anchor. **This is the verdict's swing factor** — if AD would judge the missing art bible a slice blocker (NOT READY), overall verdict escalates to FAIL. Based on the existing anchor, CONCERNS is the more likely AD verdict. |

**Escalation rule applied**: No confirmed director returned NOT READY → floor is CONCERNS. Both confirmed directors explicitly stated the gaps do not block *entering* Pre-Production.

---

## Required Artifacts: 10/13 present

| # | Artifact | Status | Evidence |
|---|----------|--------|----------|
| 1 | Engine chosen (CLAUDE.md Technology Stack) | ✅ | Godot 4.6 pinned 2026-02-12; spike-verified 4.6.3-stable |
| 2 | Technical preferences configured | ✅ | `.claude/docs/technical-preferences.md` — naming conventions, perf budgets (60FPS/16.6ms/<1500 draw calls), Jolt, Forward+ |
| 3 | **Art bible** `design/art/art-bible.md` (§1–4 Visual Identity Foundation) | ❌ **MISSING** | `design/art/` directory does not exist. Visual Identity Anchor exists in `game-concept.md` but not formalized into a bible. |
| 4 | ≥3 ADRs covering Foundation-layer systems | ✅ | 10 ADRs (adr-0001..0010), all Accepted. Foundation (0001/0003/0005/0006/0007) + Core (0002/0004/0008/0009/0010) complete. |
| 5 | Engine reference docs `docs/engine-reference/[engine]/` | ✅ | `docs/engine-reference/godot/VERSION.md` + post-cutoff risk table + deprecated-apis |
| 6 | `tests/unit/` + `tests/integration/` directories | ✅ | Directories exist (contain only `.gdignore_placeholder` files) |
| 7 | CI/CD workflow `.github/workflows/tests.yml` | ✅ | GUT, ubuntu-latest, Godot 4.6.3, 600s timeout |
| 8 | **≥1 example test file** (framework functional) | ❌ **MISSING** | GUT NOT vendored (no `addons/` dir); zero `.gd` test files; zero `.gd` source files in `src/`. CI invokes `res://addons/gut/gut_cmd.gd` which does not exist — CI is currently non-functional on push to main. |
| 9 | Master architecture doc `docs/architecture/architecture.md` | ❌ MISSING (deliberate) | Architecture review states intentional: "no orphaned architecture; fully carried by 10 ADRs + traceability-index + systems-index." TD judged workable for a solo/small team entering prototyping; recommended lightweight synthesis doc early in Pre-Production. |
| 10 | Traceability index `docs/architecture/requirements-traceability.md` | ✅ (name variance) | Exists as `traceability-index.md`. 50 TRs, 49 covered, 1 partial (TR-test-001, non-architecture), **0 Foundation gaps**. Functionally equivalent to the gate-expected filename. |
| 11 | `/architecture-review` run | ✅ | Latest: `architecture-review-2026-08-03.md` (verdict CONCERNS — documentation drift) |
| 12 | `design/accessibility-requirements.md` (tier committed) | ✅ | WCAG 2.1 AA baseline + game-specific motor/visual/vestibular/cognitive extensions. 11 sections, ownership map, AC index. Self-flags: full WCAG audit + reduced-motion global toggle pending. |
| 13 | `design/ux/interaction-patterns.md` (pattern library) | ✅ | 17 patterns fully specified, sourced from Input GDD #25 + ADR-0002. Project's first UX spec. |

---

## Quality Checks: 11/12 passing

| # | Check | Status | Notes |
|---|-------|--------|-------|
| 1 | Architecture decisions cover core systems | ✅ | Input (ADR-0002), state management (ADR-0009 movement SM, ADR-0008 damage), config (ADR-0001), event bus (ADR-0004), physics ordering (ADR-0007) |
| 2 | Technical preferences: naming + perf budgets | ✅ | Naming conventions set; 60FPS/16.6ms/<1500 draw calls set; memory ceiling TBD (acceptable — needs running build to profile) |
| 3 | Accessibility tier defined | ✅ | WCAG 2.1 AA + extensions, committed |
| 4 | ≥1 screen's UX spec started | ⚠️ BORDERLINE | Only the interaction-pattern library exists; no screen-level UX spec (main menu/HUD/pause). Library is the project's first UX spec. |
| 5 | All ADRs have Engine Compatibility section (version stamped) | ✅ | 10/10 (verified by reading ADR-0009 + architecture review) |
| 6 | All ADRs have GDD Requirements Addressed section | ✅ | 9/10 ADRs have explicit TR-ID linkage (grep-verified); ADR-0003 is a verification spike (links via ADR-0001) |
| 7 | No ADR references deprecated APIs | ✅ | Architecture review confirms none; deprecated-apis.md consulted |
| 8 | All HIGH RISK engine domains addressed | ✅ | 3 spikes executed on 4.6.3-stable with source inspection (@abstract, engine_safe_default, duplicate_deep, process_physics_priority, Signal.connect 2-arg) |
| 9 | Traceability matrix: zero Foundation gaps | ✅ | 49/50 covered, 1 partial (non-architecture), 0 gaps |
| 10 | ADR Circular Dependency Check | ✅ | Topologically sorted, no cycles (Foundation → Core → Feature) |
| 11 | Engine Validation (version consistency, post-cutoff flags) | ✅ | All 10 ADRs target Godot 4.6, consistent; post-cutoff APIs spike-verified |
| 12 | Architecture open questions (Foundation/Core) | ✅ | None unresolved in Foundation/Core; only TR-test-001 (non-architecture spike) partial |

**Documentation drift status (from architecture review CONCERNS):**
- 🔴 **RESOLVED in source**: The review's highest-priority drift (GDD `physics_frame` text in `resources.md:147`, `tank-movement.md:665/684`) is **already fixed** in the live GDD files — they now correctly reference `process_physics_priority`. The review document quoted stale text. *(Chain-of-verification direct file read confirmed.)*
- ⚠️ **Residual (non-blocking)**: Stale "Proposed" labels in `tr-registry.yaml` notes; stale cross-references in ADR-0008/0009/0010 bodies; ADR-0010 internal diagram prose still mentions `physics_frame`; stale ADR numbers in GDDs. Cosmetic — ADR code is correct.

---

## Blockers & Key Risks

1. **Art bible entirely absent** (gate-required artifact). Mitigation: strong Visual Identity Anchor exists in `game-concept.md` ("高清像素重装烟火" — one-line visual rule + 4 principles + color philosophy); §1–4 can be produced quickly. **Swing factor**: if AD judges this a slice blocker → FAIL.
2. **Test framework non-functional** (gate-required artifact). GUT not vendored, zero tests, CI red. TD: making it functional is a Pre-Production task per GDD #27, not a prerequisite.
3. **Design backlog insufficient for vertical slice**. Only 6/27 GDDs; combat-identity systems + feel prerequisites (VFX/Audio) undesigned. The slice — Pre-Production's core activity — cannot meaningfully validate core-loop fun without them. Root cause: project advanced to Technical Setup before completing Systems Design (systems-index lists "gate-check systems-design when all MVP GDDs complete" as an unmet Next Step).
4. **No master `architecture.md`** (deliberate). TD: workable, but recommend lightweight synthesis doc.
5. **No milestone/timeline; slice scope undefined** (Producer CONCERN 3/4).

---

## Minimal Path to PASS (3 things)

1. **Create `design/art/art-bible.md` §1–4** from the existing Visual Identity Anchor + AD sign-off (`/art-bible`).
2. **Make the test framework functional**: vendor GUT → execute Q-1 spike (TR-test-001) → land one passing example test confirming the harness works end-to-end.
3. **Resolve the slice design backlog**: author the combat-identity GDDs (VFX #24, Audio #23, Camera #15 → Primary Weapon #2, Explosions #5, Charged #3, Duang #4, Enemy AI #11), OR hard-scope the first slice to movement+damage+resources (validates feel, not full combat identity) and accept that risk explicitly.

Recommended Pre-Production re-sequencing (per Producer):
- Sprint 1: `/create-control-manifest` + Core feel GDDs (VFX, Audio, Camera) + Primary Weapon GDD
- Sprint 2: Explosions, Charged, Duang, Enemy AI GDDs + slice scaffolding
- Sprint 3: Hard-scoped minimal vertical slice (single-player, one enemy archetype, one level, no boss, no upgrade UI)
- Sprint 4: Playtest (≥1 session) + `/playtest-report` + iterate + `/ux-design` key screens
- Sprint 5: `/create-epics` + `/create-stories` (Foundation+Core) + `/sprint-plan` into Production
- Define milestone target date before Sprint 1 planning.

---

## Chain-of-Verification

5 challenge questions generated for a CONCERNS draft. At least 2 answered via tool action (direct file read / grep), not reflection.

1. **Could any listed CONCERN be elevated to a blocker?** → The art bible is the prime candidate. *[Pending AD — independent analysis suggests CONCERNS, not blocker, given the existing Visual Identity Anchor.]* If AD returns NOT READY, escalate to FAIL.
2. **Is each CONCERN resolvable within the next phase, or does it compound?** → Art bible + GUT-functional are resolvable in early Pre-Production (fast, well-scoped, foundations exist). The GDD backlog **compounds** if unaddressed (slice stalls) — but Producer's 5-sprint re-sequencing resolves this.
3. **Did I soften a FAIL condition into a CONCERN?** → *[TOOL ACTION]* Re-checked gate definition: "required artifacts missing = FAIL." Art bible and functional test example are genuinely missing required artifacts. The softening to CONCERNS rests on both confirmed directors explicitly judging them "not a blocker to entering" + GDD #27 making GUT-functional a Pre-Production task. Defensible, but a strict letter-of-gate reading is FAIL. **Disclosed transparently — user decides.**
4. **Are there unchecked artifacts that could reveal additional blockers?** → *[TOOL ACTION]* Verified all 13 required artifacts; read ADR-0009 sections; grep-verified ADR GDD linkage; confirmed GDD `physics_frame` fix in source; globbed `production/` (no milestone/sprints/epics — consistent with phase start). No additional blockers found.
5. **Do the CONCERNS together create a blocking problem?** → The combination (no art bible + non-functional tests + insufficient GDDs for slice + no milestone) does prevent a *clean* slice start, but it is re-sequencable, not a hard block. Not blocking *entry* to Pre-Production; blocks the slice specifically until addressed.

**Chain-of-Verification: 5 questions checked — verdict unchanged (CONCERNS). Will revise to FAIL if Art Director returns NOT READY.**

---

## Final Verdict: **CONCERNS**

**Rationale**: The architecture — the most expensive component to correct — is fully ready (TD confirmed, no architectural blockers, zero Foundation gaps). Both confirmed directors judged the gaps as addressable within Pre-Production, not blockers to entering it. The two missing required artifacts (art bible §1–4, functional test example) are fast, well-scoped tasks with existing foundations (Visual Identity Anchor; documented GUT vendor step). The larger design-backlog risk is a re-sequencing problem the Producer resolved with a concrete 5-sprint plan.

**Conditions / caveats**:
- A strict letter-of-gate reading yields **FAIL** (2 required artifacts absent). This verdict adopts the directors' pragmatic "can you start Pre-Production" framing. The user accepts the risk by advancing.
- **Art Director's verdict is the swing factor.** This report finalizes without AD's returned verdict (subagent did not complete). If AD would return NOT READY (art bible = slice blocker), the verdict should be **FAIL**. Based on the existing strong Visual Identity Anchor, CONCERNS is the expected AD verdict.
- **`production/stage.txt` is NOT updated** — gate rule: only PASS updates stage. The user decides whether to accept CONCERNS and advance despite the flagged risks.

**Stage update**: NOT performed (verdict is CONCERNS, not PASS). User decision required to advance to Pre-Production.

---

## Follow-Up Actions (skills to run)

- **No art bible?** → `/art-bible` (build §1–4 from the existing Visual Identity Anchor)
- **Test framework not functional?** → vendor GUT manually (see `tests/README.md`), then `/test-setup` continuation: Q-1 spike + first passing test
- **Combat GDDs missing?** → `/design-system` or delegate to `game-designer`/`systems-designer` for #2/#3/#4/#5/#11/#23/#24/#15
- **No master architecture doc?** → `/create-architecture` (or author lightweight synthesis index)
- **No milestone/timeline?** → define in `production/` before Sprint 1 planning
- **Slice scope undefined?** → one-page slice scope (systems in/out, success criteria) before building

---

## Addendum (2026-08-03, same session)

Two of the three originally-flagged blockers have since been resolved:

| Original blocker | Status | Evidence |
|---|---|---|
| **Art bible missing** (required artifact #3) | ✅ **RESOLVED** | `design/art/art-bible.md` §1–4 complete (Visual Identity Statement, Mood & Atmosphere, Shape Language, Color System). AD-ART-BIBLE sign-off deferred (lean mode + §5–9 deferred). |
| **No example test / test framework not functional** (required artifact #8) | ✅ **RESOLVED** | GUT 9.6.1 vendored at `addons/gut/`, plugin enabled in `project.godot`, `.gutconfig.json` corrected (suffix `_test.gd`, include_subdirs, should_exit). First passing test `tests/unit/framework_smoke_test.gd` (3/3 pass, exit 0) run on Godot 4.6.3-stable. Q-1 spike (TR-test-001) executed: CLI entry is `gut_cmdln.gd` (not `gut_cmd.gd`); exit 0 on pass/empty, 1 on fail; class_names require a prior `--import`. CI workflow (`tests.yml`), `tests/README.md`, and `coding-standards.md` updated to the verified command. GUT added to technical-preferences Allowed Addons. |
| **No `project.godot`** (discovered during remediation — repo was not a real Godot project) | ✅ **RESOLVED** | `project.godot` authored (Forward+, Jolt default, 2D CanvasItem, per ADR-0001/0002/0007/0009/0010); `godot --headless --import` passes exit 0. `.godot/` import cache gitignored. |
| **Master `architecture.md` missing** (required artifact #9) | ⏸️ STILL OPEN (deliberate) | Architecture carried by 10 Accepted ADRs + traceability-index; TD judged workable. Lightweight synthesis doc remains an early-Pre-Production task, not a hard blocker. |
| **Combat-identity GDDs missing / slice design backlog** | ⏸️ STILL OPEN | 21/27 systems undesigned (weapons, Duang, explosions, enemy AI, VFX, Audio, Camera). Producer's 5-sprint re-sequencing stands. This is the principal remaining concern before a meaningful vertical slice can be built. |
| **Documentation drift** (stale "Proposed" labels, ADR-0010 prose) | ⏸️ MINOR | GDD `physics_frame` text already fixed in source (verified); residual ADR-0010 prose / tr-registry labels non-blocking. |

**Revised assessment**: The two hard required-artifact gaps (art bible §1–4, functional test example) are now closed, and the deeper root issue (no Godot project) is fixed. If the gate were re-run strictly on required artifacts, 12/13 would be present (only `architecture.md` deliberately absent). The remaining CONCERNS are production-readiness/design-backlog items (combat GDDs, architecture synthesis doc, milestone/timeline, scope definition), which the directors classified as addressable within Pre-Production rather than blockers to entering it. **Stage not advanced** (`production/stage.txt` not written) pending an explicit user decision to advance despite the open design-backlog concern.
