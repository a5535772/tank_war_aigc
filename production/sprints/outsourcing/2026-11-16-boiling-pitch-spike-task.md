# 外包任务书：烧水音高 spike（FEEL-02 随机音高 A/B 对照）

> 交给外部 AI 执行的任务说明。所有路径与结构已对照当前代码核对过。
> 任务编号：FEEL-SPIKE-01　｜　提出：2026-11-16　｜　状态：待执行

---

## 0. 背景与目标

项目：`D:/work/godot/tank_war_aigc`，Godot 4.6.3，GDScript，当前分支 `wip/sprint-01-feel`
（**不要切换分支、不要新建分支**）。

现状：命中「叮」声的音高由 `Feel.vary_pitch()` 决定——每发独立随机 ±10%，无记忆、无趋势，
只能消除复读感，给不了「连续命中越来越烫」的累积反馈。

目标：实现一个**热量升温模型**，与现有随机模型**在同一构建里共存**，可在木桩练习场用 F3 面板
一键 A/B 切换，由真人判停二选一。**这是 spike，不是定稿**：判停赢了才固化为正式功能，
输了直接保留随机模型、删掉烧水分支。

设计依据（先读）：`production/leo/inspiration/feel/01-boiling-pitch.md`

## 1. 硬性约束（违反即返工）

1. **不要做任何 git commit / push / 合并**。改完留在工作区。
2. **不许改动 `vary_pitch()` 的行为**——它是 A/B 的对照基线，实现必须保持原样。
3. 纯呈现层：不碰 `PowerupDirector.get_star_multiplier()`、不碰伤害 / 射速 / 弹药等任何玩法数值。
4. 新数值必须进 `FeelConfig`（数据驱动），不得硬编码在 `Feel` 或调用点。
5. public 函数要有英文 doc comment；UI 文字用中文。
6. 不新增 autoload；不修改 `config/levels/**`、`config/levels/waves/**`、`campaign_ch1.tres`。

## 2. 已知坑

- **懒衰减必须用 `Feel` 注入时钟 `_now()`**（内部走 `_clock`），不得直连 `Time.get_ticks_msec()`，
  否则测试无法确定性推进时间。测试用 `Feel._set_clock(...)` 注入（已存在，`feel.gd:556`）。
- `hit_pitch()` 每调用一次就计一次「命中加热」。**只在 `Arena._play_hit_sfx()` 里调用**；
  面板读数必须用只读接口，否则开一次面板就自己加热。
- 类型化字典不要用已释放 Node 作键（本项目已踩过）。
- 新增 `@export` 字段后，F1 面板需重启游戏才会注册新字段（已知行为，写进判停表「怎么跑」）。
- Godot 会为新 `.gd` 生成 `.uid`，保留即可。

## 3. 文件清单

**修改 5 个**

1. `src/core/feel_config.gd`
2. `src/core/feel.gd`
3. `src/scenes/arena/arena.gd`
4. `src/tools/bench_panel.gd`
5. `src/tools/feel_tuner_model.gd`

**测试追加 1 个**

6. `tests/unit/core/feel_test.gd`

**新建 1 个**

7. `production/qa/playtests/playtest-2026-11-16-boiling-pitch.md`

---

## 4. 逐步实现

### 步骤 1：`FeelConfig` 新字段

在 `# --- SFX variance (ADR-0022 §4) ---` 分组里追加（保留现有 `sfx_pitch_min/max` 原语义）：

```gdscript
# --- Boiling pitch spike (FEEL-SPIKE-01) ---
## Heat added per solid hit while the boiling model is active (0.16 ≈ 7 hits to boil).
@export_range(0.02, 0.5, 0.01) var sfx_heat_per_hit: float = 0.16
## Heat units cooled per second once hits stop (1.0 -> 0 in ~2.9 s at 0.35).
@export_range(0.0, 2.0, 0.01) var sfx_heat_decay_per_sec: float = 0.35
## Pitch multiplier at full heat. Above ~1.3 the clang starts to shrill.
@export_range(1.0, 1.5, 0.01) var sfx_pitch_ceiling: float = 1.25
## Random wobble added on top of the heat-mapped pitch (trend must stay readable).
@export_range(0.0, 0.1, 0.005) var sfx_heat_jitter: float = 0.02
## Which pitch model the game starts with: false = random jitter, true = boiling heat.
@export var sfx_boiling_default: bool = false
```

`validate()` 追加：

```gdscript
	if sfx_heat_per_hit < 0.0 or sfx_heat_decay_per_sec < 0.0:
		errors.append("sfx heat values must be >= 0")
	if sfx_pitch_ceiling < 1.0:
		errors.append("sfx_pitch_ceiling must be >= 1")
	if sfx_heat_jitter < 0.0:
		errors.append("sfx_heat_jitter must be >= 0")
```

### 步骤 2：`Feel` 状态与 API

状态字段（放在 `_rng` 附近）：

```gdscript
# Boiling-pitch spike state. Heat decays lazily against the injected clock, so
# there is no per-frame cost and tests can advance time deterministically.
# _heat_last_ms uses -1 as "never stamped": a 0 sentinel would read as "already
# stamped at t=0" and a fake clock starting at 0 would never decay.
var _heat: float = 0.0
var _heat_last_ms: int = -1
var _boiling: bool = false
var _last_pitch: float = 1.0
```

`_ready()` 末尾读到配置后设置：`_boiling = _config.sfx_boiling_default`

公开 API（**完整 doc comment**）：

```gdscript
## Playback pitch for a hit sound — the A/B entry point (FEEL-SPIKE-01).
##
## Random model (unchanged, the control): an independent draw inside
## sfx_pitch_min/max every call. Boiling model: each call counts as one solid
## hit, adds sfx_heat_per_hit, decays the pool against the injected clock first,
## and maps heat onto lerp(1.0, sfx_pitch_ceiling) plus a small jitter.
##
## Call this ONLY where a hit actually plays; reading the panel must use
## get_hit_heat() / peek_pitch(), which never add heat.
func hit_pitch() -> float


## Read-only view of the hit pitch, WITHOUT counting a hit or consuming the RNG.
## Random mode returns _last_pitch (the last value hit_pitch() produced; 1.0
## before any hit); boiling mode returns the jitter-free heat-mapped pitch so the
## panel readout stays stable instead of flickering every frame.
func peek_pitch() -> float


## Current heat after applying lazy decay (0..1). Read-only.
func get_hit_heat() -> float


func set_boiling_enabled(enabled: bool) -> void
func is_boiling_enabled() -> bool
## Drop the heat pool to 0 (panel switches / scene resets).
func reset_hit_heat() -> void
```

内部实现要点：

```gdscript
func hit_pitch() -> float:
	if not _boiling:
		return vary_pitch()
	var heat := _current_heat() + _config.sfx_heat_per_hit
	_heat = minf(heat, 1.0)
	_heat_last_ms = _now()
	return _heat_mapped_pitch(_heat)


func peek_pitch() -> float:
	if not _boiling:
		return _last_pitch          # last played value, no RNG consumed
	return lerpf(1.0, _config.sfx_pitch_ceiling, _current_heat())


## Apply lazy decay and return the pool; does NOT add heat.
func _current_heat() -> float:
	var now := _now()
	if _heat_last_ms >= 0 and now > _heat_last_ms:
		var elapsed := float(now - _heat_last_ms) / 1000.0
		_heat = maxf(_heat - _config.sfx_heat_decay_per_sec * elapsed, 0.0)
	_heat_last_ms = now
	return _heat


func _heat_mapped_pitch(heat: float) -> float:
	var base := lerpf(1.0, _config.sfx_pitch_ceiling, heat)
	return base + _rng.randf_range(-_config.sfx_heat_jitter, _config.sfx_heat_jitter)
```

**注意实现顺序**：`hit_pitch()` 必须先 `_current_heat()`（结算冷却）**再加** `heat_per_hit`，
否则停火后第一次命中会把「冷却」和「加热」算反。

`_test_reset()` 追加：

```gdscript
	_heat = 0.0
	_heat_last_ms = -1
	_boiling = false
	_last_pitch = 1.0
```

### 步骤 3：`Arena` 调用点

`src/scenes/arena/arena.gd` 第 ~1016 行，`_play_hit_sfx()` 内：

```gdscript
	_hit_sfx.pitch_scale = Feel.hit_pitch()
```

更新该函数上方注释，说明音高来自 `Feel.hit_pitch()`（随机 / 烧水两模型）。

### 步骤 4：F3 面板（A/B 切换 + 读数）

`src/tools/bench_panel.gd`，把第 115 行 `# TODO: boiling-heat readout (FEEL-09 spike)`
及其下的 `reserved` 占位控件，替换为：

- 一个 `Button`：文字随状态变化 `"音高模型：随机"` ⇄ `"音高模型：烧水"`
  - 点击调 `Feel.set_boiling_enabled(not Feel.is_boiling_enabled())`
  - 切换后调 `Feel.reset_hit_heat()`
- 两行只读读数（复用现有 `_make_readout()`）：
  - `"热度 %d%%" % int(round(Feel.get_hit_heat() * 100.0))`
  - `"音高 %.2f" % Feel.peek_pitch()`（**必须用 peek，不能用 hit_pitch**）
- 在 `_refresh()` 里每帧更新（面板只在练习场生成，开销可忽略）

### 步骤 5：F1 字段标签

`src/tools/feel_tuner_model.gd` 的 `FIELD_LABELS` 追加：

```gdscript
	"sfx_heat_per_hit": "每发热量",
	"sfx_heat_decay_per_sec": "热量冷却速率",
	"sfx_pitch_ceiling": "音高天花板",
	"sfx_heat_jitter": "热度抖动",
	"sfx_boiling_default": "默认烧水音高",
```

不追加会让现有单测 `test_every_knob_has_a_chinese_label` 变红。

### 步骤 6：判停表

新建 `production/qa/playtests/playtest-2026-11-16-boiling-pitch.md`，格式参照
`production/qa/playtests/playtest-2026-11-07-feel-02-t1.md`，至少包含：

- Session Info（日期 / 构建 / 测试人 / 平台 / 输入 / 时长）
- 怎么跑：重启游戏（新字段 F1 才注册）→ 调试构建主菜单右下角「测试场」→ 木桩练习场 →
  按 F3 打开面板 → 用「音高模型」按钮来回切 → 每次连打 10 发以上对比
- 判停表（七项，每项两列「随机 / 烧水」）：

| 检查项 | 随机 | 烧水 | 备注 |
|---|---|---|---|
| 连续命中能听出「越来越烫」 | | | 烧水版应明确能听出 |
| 满热时不刺耳 | | | |
| 停火后回落自然（不是断崖） | | | 关注冷却速率 |
| 抖动没有盖过趋势 | | | |
| 单发点射时两版差别 | | | 烧水单发应 ≈ 原音高 |
| 弱点 / 击毁时不会突刺 | | | |
| 整体比上一版更爽 | | | |

- 结论栏：`保留哪一版：____`；若选烧水，填最终四个数值
  （每发热量 / 冷却速率 / 天花板 / 抖动）
- 底部注明：判停后由主会话固化数值或整体回退，提交仍等用户指令

## 5. 测试要求（TDD，先红后绿）

在 `tests/unit/core/feel_test.gd` 追加（沿用该文件现有 `_set_clock` / `_set_rng_seed` 模式）：

1. `test_random_mode_hit_pitch_matches_vary_pitch` — 随机模式、同 seed 下 `hit_pitch()` 序列与
   `vary_pitch()` 完全一致（证明基线未被改动）
2. `test_boiling_single_hit_raises_heat` — 烧水模式一次 `hit_pitch()` 后
   `get_hit_heat()` ≈ `sfx_heat_per_hit`，音高 ≈ `lerp(1.0, ceiling, heat)` ± jitter
3. `test_boiling_heat_caps_at_one` — 连调 20 次 `hit_pitch()` 后 heat 恰为 1.0，不越界
4. `test_boiling_heat_decays_to_zero_over_time` — 固定 heat 后把时钟推进 5 秒，
   `get_hit_heat()` == 0.0
5. `test_boiling_decay_is_linear_in_elapsed_time` — 推进 1.0 秒，
   heat == `initial - decay_per_sec × 1.0`（用 `assert_almost_eq`，容差 0.02）
6. `test_hit_pitch_decays_before_adding_heat` — 满热后推进 2 秒再打一发，
   结果 heat == 冷却后值 + `heat_per_hit`（钉住步骤 2 的实现顺序）
7. `test_peek_pitch_does_not_add_heat` — 连调 10 次 `peek_pitch()` 后 heat 不变；
   随机模式下再断言 `peek_pitch()` 不消耗 RNG（之后 `vary_pitch()` 序列与未调用时一致）
8. `test_reset_hit_heat_zeroes_the_pool`
9. `test_boiling_pitch_never_exceeds_ceiling_plus_jitter` — heat=1 采样 30 次断言上界
10. `test_test_reset_clears_boiling_state` — `_test_reset()` 后 heat=0、`is_boiling_enabled()` 为 false

**测试写法提醒**：`Feel._set_clock(func() -> int: return fake_ms)`，测试内维护 `fake_ms` 变量；
在 `after_each` 里 `Feel._set_clock(Callable())`（现有测试已有此模式，照抄）。

## 6. 验证命令

```bash
# 全量（必须 0 失败；开工基线 378 通过）
"D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" --headless --path "D:/work/godot/tank_war_aigc" -s res://addons/gut/gut_cmdln.gd

# 只跑手感测试（快速迭代）。注意：只给 -gtest 而不给 -gconfig 会照样跑全量，
# 必须三个一起给。
"D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" --headless --path "D:/work/godot/tank_war_aigc" -s res://addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json -gtest=res://tests/unit/core/feel_test.gd -gdir=res://tests/unit/core

# 主菜单 smoke（不得出现 SCRIPT / Parse Error）
"D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" --headless --path "D:/work/godot/tank_war_aigc" res://src/scenes/main_menu/main_menu.tscn --quit-after 60
```

另外做一次 bench 冒烟（临时场景，验证完**连 `.uid` 一起删除**）：

```gdscript
extends Node2D
const ARENA := preload("res://src/scenes/arena/arena.tscn")
const BENCH := preload("res://config/levels/benches/bench_dummy.tres")
func _ready() -> void:
	GameDirector.select_bench(BENCH)
	add_child(ARENA.instantiate())
	await get_tree().create_timer(1.5).timeout
	Feel.set_boiling_enabled(true)
	for i in 8:
		Feel.hit_pitch()
	print("SPIKE_PROBE heat=", Feel.get_hit_heat(),
		" pitch=", Feel.peek_pitch(),
		" boiling=", Feel.is_boiling_enabled())
	get_tree().quit(0)
```

期望：`heat` 接近 1.0、`pitch` 接近 1.25、无脚本错误。

## 7. 验收清单（交给 Leo 实机确认）

- [ ] 木桩练习场 F3 面板出现「音高模型」按钮，能在随机/烧水之间切换
- [ ] 面板显示热度百分比与当前音高，且**不会因为开面板自己加热**
- [ ] 随机模式下连续命中仍是原来的 ±10% 乱序
- [ ] 烧水模式下连打约 7 发明显升调，封顶后不再继续升
- [ ] 停火约 3 秒后音高回落到原音高
- [ ] F1 面板出现 5 个新旋钮（中英双行），拧了实时生效
- [ ] 全量 GUT 绿
- [ ] 判停表已创建，可供 Leo 填写

## 修订记录

- 2026-11-17（执行后回填）：
  - `_heat_last_ms` 初值改为 `-1` 哨兵、守卫条件 `>= 0`：原方案用 `0` 表示「已记录」，假时钟从 0 开始时永不衰减。
  - `peek_pitch()` 重新定义：随机模式返回 `_last_pitch`（不再每帧消耗随机数），烧水模式返回无抖动的映射值。
  - 单测任务命令补 `-gconfig=` 与 `-gdir=`：只给 `-gtest=` 会照样跑全量。
  - 以上三处均已由实际执行验证（全量 392/392）。

## 8. 交付报告格式

1. 新建/修改文件列表（含 `.uid`）
2. 全量 GUT 尾部输出（Tests / Passing / Failing / Asserts）
3. 三条验证命令 + bench 冒烟的实际输出
4. 与任务书的偏差（如有，写明原因）
5. 未完成 / 待确认项
