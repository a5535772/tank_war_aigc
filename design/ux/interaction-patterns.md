# Interaction Pattern Library

> **Status**: In Design
> **Author**: User + ux-designer (`/ux-design patterns`)
> **Last Updated**: 2026-08-03
> **Template**: Interaction Pattern Library
> **Source of truth**: Input GDD (#25) + ADR-0002 (Input System Runtime Architecture)

---

## Overview

本库是《钢铁怒火：突击核心》交互模式的权威目录。所有 UX 规范引用此处定义的模式名，而非重新发明。模式的**权威来源**是 Input GDD (#25, Approved) 和 ADR-0002 (Input System Runtime Architecture, Accepted) - 本库将这些已锁定的交互契约形式化为可复用模式条目。新增模式需先在对应 GDD/ADR 中锁定契约，再录入本库。范围: MVP gameplay + UI 交互模式 (键鼠 + 手柄，主手柄; 无触摸)。

**输入方法** (per `technical-preferences.md`): 键盘/鼠标 + 手柄; 主输入手柄; 手柄支持 Full; 触摸 None; 平台 PC (Steam/Epic)。本地双人同屏需热插拔双手柄支持; UI 必须可由手柄和键鼠导航，无 hover-only 交互。

---

## Pattern Catalog

| # | 模式名 | 一句话描述 |
|---|---|---|
| 1 | Logical Action Input Frame | gameplay 消费 `PlayerInputFrame`，绝不直读 Godot `Input` |
| 2 | Vector Component Binding | move/aim/ui_nav 分解为方向分量 + 模拟量绑定 |
| 3 | Analog Trigger Threshold | 扳机作按钮: press/release 阈值 + 滞回 |
| 4 | Toggle Charge Virtual Hold | 无障碍充能模式: 按下启动/再按释放虚拟保持状态机 |
| 5 | Timing Assist Buffer | 仅 armor_counter/dash_ram 的可选边缘宽恕 (默认关) |
| 6 | Source Arbitration & Global Device Takeover | gameplay 按 last_meaningful_source_wins; 提示字形全局设备接管 |
| 7 | Co-op Join Gesture | 显式占槽: setup 按下 / 实时 hold-to-join |
| 8 | DeviceLost Recovery Overlay | any-device 导航; 重连/重分配/降级单人选项 |
| 9 | Emergency Reset Gesture | 单键 hold 3s (WCAG 2.5.1); 进度条 + 短释放容忍 |
| 10 | Safe-Escape Priority Stack | 模态退出消费顺序: Rebinding > Conflict > DeviceLost > Modal > Pause > Gameplay |
| 11 | Owner-Aware UI Router & Multi-Player Focus | Godot 4.6 双焦点; 每玩家 focused_control; 鼠标不擦除焦点环 |
| 12 | Transactional Remap Capture | arm->release->capture->validate->preview->commit/rollback |
| 13 | Binding Conflict Resolution | Replace/Swap/Clear/Cancel 四选项 |
| 14 | Scoped Reset | row/device/global 重置 + 确认 |
| 15 | Prompt Glyph Service | 每玩家/动作作用域; 本地化安全字形 + 文本兜底 |
| 16 | Locked Fallback Bindings | pause/ui_cancel/ui_accept/ui_nav 不可移除底层绑定 |
| 17 | Semantic Event Channel | 单一 typed `semantic_event` 信号供 UI/Audio 订阅 |

---

## Patterns

### 1. Logical Action Input Frame

- **Category**: Input
- **Used In**: 所有 gameplay 屏、HUD、Pause/Menu、Co-op setup (输入消费方)
- **Description**: Gameplay/UI 绝不直读 Godot `Input`/`InputMap`。InputReader (Autoload, ADR-0002) 在 `_input()` 采集原始事件，累积到每玩家环形缓冲 (16 事件)，每个固定物理 tick 开始时 (`process_physics_priority=-100`，早于 gameplay 的 0) 发布不可变 `PlayerInputFrame`。消费方调用 `InputReader.get_frame(player_slot)`。
- **Specification**: 12 逻辑动作 (move/aim/fire_primary/charge_weapon/armor_counter/dash_ram/pause/ui_accept/ui_cancel/ui_nav/join_player); 按钮边缘 just_pressed/just_released 恰好一 tick; frame_version 检测陈旧读; 对象池约束分配; 延迟 ≤1 tick (16.6ms@60FPS); MockInputProxy 测试 seam。
- **When to Use**: 任何需要玩家输入的 gameplay/UI 代码。
- **When NOT to Use**: 已批准的重映射捕获 UI 和调试工具 (allowlisted 可读原始 Input)。
- **Reference**: Input GDD #25 §1; ADR-0002 §Architecture Overview

### 2. Vector Component Binding

- **Category**: Input
- **Used In**: 移动、瞄准、UI 导航
- **Description**: 向量动作 (move/ui_nav/无障碍 aim) 绑定方向分量 (*_left/right/up/down) 和/或模拟向量绑定。Reader 聚合分量、消解对冲 (left+right=0)、归一化对角、仲裁源，再套用公式 (F-1/F-2/F-5)。
- **Specification**: 数字对冲 x=int(right)-int(left)，对角归一至 1.0; 模拟配对 X/Y 轴 + 可选反转/死区/merge_policy; 输出 magnitude 0.0-1.0; 独立 move_deadzone/aim_deadzone (磨损摇杆漂移不同); move_response_curve + move_sensitivity (输出 ≤1.0)。
- **When to Use**: 任何方向/模拟动作。
- **When NOT to Use**: 按钮动作 (用 ButtonState)。
- **Reference**: Input GDD #25 §2 规则 10-12; F-1/F-2/F-5

### 3. Analog Trigger Threshold

- **Category**: Input
- **Used In**: 扳机开火/充能，任何模拟作按钮
- **Description**: 扳机/轴绑定为按钮动作需 press_threshold (默认 0.55) 和 release_threshold (默认 0.45) 滞回，防抖动。存为 binding token 含 axis_direction 和阈值。
- **Specification**: 阈值在 binding token 上; 滞回防边界快速切换; 阈值 Config-defined (ControlsConfig) 可调。
- **When to Use**: 扳机/轴绑定为按钮。
- **When NOT to Use**: 模拟杆作向量 (用 Vector Component Binding)。
- **Reference**: Input GDD #25 §2 规则 11-12

### 4. Toggle Charge Virtual Hold

- **Category**: Input / Accessibility
- **Used In**: 充能武器控制
- **Description**: toggle_charge=true (无障碍选项，默认 false) 时，charge_weapon 按下启动虚拟保持; 物理释放不开火。后续 tick 再按开火; ui_cancel 或上下文丢失取消不开火。虚拟保持期间 HUD MUST 显示持续充能指示。
- **Specification**: 状态 Idle->VirtualHeld(按)->fire(后续按)|cancel(ui_cancel/上下文丢失); 同 tick press+release 进 VirtualHeld 不能当 tick 开火; 语义事件 input_charge_virtual_hold_started/armed/fired/cancelled; 设置菜单说明 "按一次启动，再按开火"。
- **When to Use**: 无法持续按住按钮的玩家 (运动无障碍)。
- **When NOT to Use**: 默认 hold-to-charge (toggle_charge=false)。
- **Reference**: Input GDD #25 §2 规则 14

### 5. Timing Assist Buffer

- **Category**: Input / Accessibility
- **Used In**: armor_counter (Duang)、dash_ram 仅
- **Description**: 可选无障碍功能 (timing_assist_enabled，默认 false)。仅对 armor_counter 和 dash_ram 按 input_buffer_ms (默认 80) 扩展边缘资格。fire_primary 和 charge_weapon 释放绝不缓冲 (严格即时响应)。上下文变更/DeviceLost/焦点丢失清缓冲。每消费方独立跟踪消费 (无全局竞态)。
- **Specification**: buffer_valid = timing_assist_enabled AND (now-pressed_at) ≤ input_buffer_ms/1000; buffer_valid_until_seconds 在 ButtonState; 每消费方 (ArmorCounter/DashRam) 维护已消费时间戳列表 (TOCTOU-free); 明确标注可选、默认关以保留 "坦克即时响应" 幻想。
- **When to Use**: 需要防御动作时机宽恕的玩家。
- **When NOT to Use**: fire_primary/charge_weapon (始终严格); 默认关除非玩家启用。
- **Reference**: Input GDD #25 §2 规则 15; F-6

### 6. Source Arbitration & Global Device Takeover

- **Category**: Input
- **Used In**: 混合输入单人、Co-op 提示字形
- **Description**: 同一逻辑动作内 last_meaningful_source_wins 拥有该 tick 的 gameplay 向量 (magnitude 超有意义阈值)。提示字形用全局设备接管: 新设备类 (键鼠<->手柄) 的有意义输入到达后，所有动作提示在 prompt_source_dwell_ms (默认 350) 后切换，防 HUD 字形 "拼贴"。混合输入 (手柄移动+鼠标瞄准) 显示小混合输入指示而非半/半字形。
- **Specification**: gameplay 仲裁 last_meaningful_source_wins 每动作每 tick; 等 tick 平局按显式优先级 (kb 数字瞄准 > 鼠标位置 > 手柄模拟; 模拟移动 > kb 移动); 提示切换全局设备接管经 dwell; runtime device id 仅同类平局; 混合输入指示; prompt_source_dwell_ms Config-defined。
- **When to Use**: 多输入源同时活跃 (单人混合、Co-op)。
- **When NOT to Use**: 纯单设备游玩。
- **Reference**: Input GDD #25 §2 规则 12; §3 规则 16

### 7. Co-op Join Gesture

- **Category**: Input / Navigation
- **Used In**: Co-op setup、实时 gameplay join 上下文
- **Description**: 设备仅通过 AwaitingJoin 或 Co-op setup 中的显式 join_player 占槽。可见 setup UI 中，聚焦 Join 按钮的正常按下/确认即可; 实时 gameplay/嘈杂恢复/非聚焦 join 提示中，同一动作用 hold-to-join。普通 UI 导航、鼠标移动、摇杆/扳机噪声、无关 gameplay 动作绝不占槽。
- **Specification**: MVP setup 默认 = 可见 Join 按钮 (Start/South-A/Enter 按设备类); MVP 实时默认 = hold-to-join (手柄 Start 或 South/A hold 配置时长; kb Enter hold)。同帧 join 平局: 低 runtime device id 胜 (临时，仅当前 session)。满员第三设备: 不偷槽; UI 显示 "2/2 槽满" 或重分配。
- **When to Use**: Co-op 占槽。
- **When NOT to Use**: 单人 (无需 join)。
- **Reference**: Input GDD #25 §3 规则 17-22

### 8. DeviceLost Recovery Overlay

- **Category**: Overlay / Modal
- **Used In**: DeviceLost 上下文 (已拥有手柄 gameplay 中断连)
- **Description**: 已拥有手柄 gameplay 中断连进入 DeviceLost。Input 发 input_device_lost_opened + pause_requested、抑制 gameplay 动作、锁存取消释放。Input 不实例化 UI 场景; Pause/Menu/Level Flow 拥有 overlay 场景 + 恢复握手。ANY 设备 (含未拥有/未分配) 可导航恢复 overlay - 紧急恢复不强制所有权 (强制可能让玩家卡死)。Overlay MUST 明确指示 gameplay 已完全暂停。
- **Specification**: 恢复选项: 重连匹配设备 / 确认重分配至替换设备 / 降级单人丢 P2 (允许时) / 安全 fallback 退菜单。恢复接受为可测 seam: UI 调 Input-owned device_recovery_accept(player_slot, device_id) / device_recovery_confirm_reassignment(player_slot, new_device_id)。所有权变更+帧恢复仅在恢复方法完成后。每情境可信导航者权威表 (P2 丢/P1 coop 丢/单人丢/Remapping 中丢/Setup 中丢)。
- **When to Use**: 已拥有手柄 run 中断连。
- **When NOT to Use**: 键鼠 (无可靠断连; 用焦点丢失处理)。
- **Reference**: Input GDD #25 §4 规则 23/27; §7 规则 47-49

### 9. Emergency Reset Gesture

- **Category**: Input / Accessibility / Safety
- **Used In**: ALL 上下文 (Gameplay/Menu/Rebinding/DeviceLost/AwaitingJoin)
- **Description**: 原始、不可重映射、始终可用的单键 hold (WCAG 2.5.1 合规，避免同时多键运动障碍)。高于正常重映射/上下文门/安全退出优先级。完成时恢复 session-only engine-safe 控制 + 保证 ui_nav/ui_accept/ui_cancel/pause 菜单可达。持久配置修复/磁盘写入归 Save #22/UI。
- **Specification**: 键鼠 = hold Esc emergency_reset_hold_ms_kb (默认 3000，可调 1000-5000); 手柄 = hold Menu/Start emergency_reset_hold_ms_gamepad (默认 3000，可调 1000-10000)。短释放 (<500ms) 不重置进度 (震颤容忍); 释放 >500ms 才重置。500ms 后可见进度条; 每 200ms 进度事件; UI 坏时仍有音频反馈 (升调/滴答)。手势优先级: 紧急阈值完成 > DeviceLost 恢复/返回 > Rebinding 取消 > Conflict 取消 > join hold > pause/menu on release。单次物理按下不能同时触发紧急重置和 pause/join。绝不暴露为可重映射绑定; 不占用户槽。
- **When to Use**: 绑定损坏/丢失菜单可达性 - 最后手段恢复路径。
- **When NOT to Use**: 永不禁用; 始终可用。
- **Reference**: Input GDD #25 §6 规则 44; AC-A11y-07

### 10. Safe-Escape Priority Stack

- **Category**: Navigation / Modal
- **Used In**: 所有模态 UI 状态 (Rebinding/Conflict 对话/DeviceLost/Modal 对话/Pause-Menu/Gameplay)
- **Description**: 固定安全退出优先级: Rebinding 取消 -> Conflict 对话取消 -> DeviceLost 恢复/返回 -> Modal 对话返回 -> Pause/Menu 返回 -> Gameplay 暂停。高优先处理者消费 fallback 事件 (accept_event/停传播) 使其不触发低优先 gameplay 动作。上下文在每个固定输入 tick 开始时 tick-latched。
- **Specification**: Pause/DeviceLost 边界: pause_requested/DeviceLost 在 tick 中到达时，该 tick 早先已采样的 gameplay 动作保留在当前帧; 请求立即阻止同 tick 后续原始事件新增 gameplay 动作，并为下一 tick 开始排队上下文变更。Reader 绝不追溯移除先于 pause 请求的动作 (AC-Context-03)。消费方不各自实现 pause/输入门 - 门控在 reader。
- **When to Use**: 任何需返回/退出路径的模态/可取消 UI 状态。
- **When NOT to Use**: gameplay 无安全退出 (最低优先级，成为 pause)。
- **Reference**: Input GDD #25 §4 规则 24; §1 规则 6 (AC-Context-03)

### 11. Owner-Aware UI Router & Multi-Player Focus

- **Category**: Navigation / Input
- **Used In**: 所有 UI 屏 (Pause/Menu/Remap/Co-op setup/DeviceLost overlay/HUD 提示)
- **Description**: UI 屏不依赖所有设备的无差别全局 ui_accept。UI Router (Pause/Menu/Level Flow #20 拥有) 将玩家/设备事件映射到当前屏 owner，并在 capture/conflict/reset/DeviceLost 后恢复焦点到 originating 行/按钮。Godot 4.6 双焦点: Control.grab_focus() 仅设键盘/手柄焦点; 鼠标焦点经 hover 单独跟踪。鼠标 hover/click 不擦除可见手柄/键盘焦点环。嵌套模态栈逐层恢复焦点。
- **Specification**: 每玩家槽 PER PLAYER SLOT focused_control 引用; 玩家 ui_nav/ui_accept/ui_cancel 仅导航/激活该玩家 focused_control。鼠标用默认 Godot hover/click 路径 (单光标 OS 鼠标); coop 仅 P1 拥有鼠标。Control 节点设 focus_mode=FOCUS_ALL 以可达所有输入法。禁用控件跳过; 滑块有定义的 kb/手柄步长。安全退出消费归 router。ui_nav_moved/ui_nav_blocked 经 ui_repeat_delay_ms 限速 (held 导航不能音频刷屏)。
- **When to Use**: 任何多控件 UI 屏，尤其 Co-op。
- **When NOT to Use**: 纯 gameplay (无 UI 焦点)。
- **Reference**: Input GDD #25 §4 规则 25-28; ADR-0002 §UI Router Boundary

### 12. Transactional Remap Capture

- **Category**: Input / Modal
- **Used In**: Controls/Remapping 屏
- **Description**: 重映射是事务性的 - 验证接受前无 live binding 变更提交。Cancel/timeout 恢复先前 binding 状态。捕获流: 选动作/槽 -> 进 arming -> 等 activating 按键释放 -> 捕获首个有效新输入 -> 验证 (类型/保留/冲突/槽限/必需动作) -> 显示冲突或提交预览 -> 提交或回滚。
- **Specification**: 捕获滤除无效噪声 (key echo/repeat、释放事件、鼠标移动、轴低于捕获阈值、瞬态轴短于 dwell、断连/非目标设备事件); 可超时 (保留先前 binding，焦点回源行+可读消息); 每动作每设备类最多 2 用户 binding 槽，locked fallback 不占用户槽; Remap 屏含非 gameplay 测试区 (live 逻辑动作反馈不进 gameplay，UI-owned，同 InputReader transform 路径); 每次提交记一个 undo 步; 屏暴露 undo/行重置/设备重置/全局重置为独立操作。
- **When to Use**: 玩家在 Controls 设置中发起重绑定。
- **When NOT to Use**: locked fallback 绑定 (不可用户重映射)。
- **Reference**: Input GDD #25 §5 规则 28-39

### 13. Binding Conflict Resolution

- **Category**: Modal / Decision
- **Used In**: Remapping 冲突对话框
- **Description**: 重绑定到已绑定他动作的 token 时，冲突对话框呈现固定语义选项。冲突对话框显示目标动作、冲突动作、主/备槽、locked fallback 条目、结果有效绑定的完整 before/after 预览。
- **Specification**: 选项表: Replace (目标取 token; 冲突失该精确槽; 目标可用 token 且冲突可移除时启用) / Swap (两精确槽交换 token; 均须可编辑; locked fallback 不可 swap) / Clear (冲突槽清; 目标取 token; 必需动作将失最后有效绑定时禁用) / Cancel (无变更; 焦点回 originating 行)。无障碍模式可允许经确认的重复，仅当上下文优先级/动作分组防玩家陷阱时。
- **When to Use**: 重绑定产生 token 碰撞。
- **When NOT to Use**: 无冲突 (直接提交)。
- **Reference**: Input GDD #25 §5 规则 36

### 14. Scoped Reset

- **Category**: Action / Safety
- **Used In**: Controls/Remapping 屏
- **Description**: 重置范围显式且经确认。行重置恢复一动作/设备类; 设备重置恢复一设备类所有动作; 全局重置恢复所有输入绑定 + 输入偏好至 Config 默认 (经确认)。
- **Specification**: 每范围确认前明确标注影响; 全局重置具破坏性 (所有绑定+偏好) -> 显式确认对话框; 行/设备重置仅影响命名范围，他设备类不变; 重置恢复至 Config (&"controls") 默认，非先前 session 状态。
- **When to Use**: 玩家想以任意粒度撤销重映射。
- **When NOT to Use**: 单绑定撤销 (用 undo 动作，非 reset)。
- **Reference**: Input GDD #25 §5 规则 37-38

### 15. Prompt Glyph Service

- **Category**: Data Display / Feedback
- **Used In**: HUD、所有含动作提示的 UI 屏
- **Description**: HUD 和菜单用玩家槽+动作向 Input/UI 提示服务查询提示标签。提示每玩家/动作作用域且本地化安全。未知字形 fallback 到本地化文本 (Button 0/Key D/Left Trigger) 而非空白图标。UI 代码不得硬编码可见提示/原因/设备/动作字符串。
- **Specification**: 提示服务返回 {glyph_id?, localization_key, args, fallback_localization_key}; 提示字形每玩家/动作作用域 (per active_source_by_action); 全局设备接管 (模式 6) 经 dwell 切换所有提示; 混合输入显示小指示; 连接/断连/冲突/捕获状态用非仅色+非仅音频反馈 (文本+图标/形状/状态)。
- **When to Use**: 任何屏上动作提示或绑定显示。
- **When NOT to Use**: 硬编码按钮图标 (用服务)。
- **Reference**: Input GDD #25 §4 规则 28; §8 规则 52-53

### 16. Locked Fallback Bindings

- **Category**: Input / Safety
- **Used In**: 所有上下文 (菜单可达性保证)
- **Description**: 关键导航动作有不可移除的 Config-defined fallback 条目，防玩家锁死菜单。MVP 强制 locked fallback: pause、ui_cancel、ui_accept、ui_nav (四方向)。UI 中可见为 locked，不可清/swap，在其安全退出优先级适用的上下文消费事件。用户可为这些动作加额外绑定，但 engine-safe fallback 始终在下层。
- **Specification**: Fallback 冲突策略驱动 (默认: 用户不可将 locked fallback token 绑到同上下文组他动作; 无障碍覆盖可允许重复，经显式警告+上下文优先级防双发); 必需动作不可失最后有效绑定; engine-safe fallback 仅紧急时用 (Config 早 boot/测试 harness 不可用时); 生产 gameplay 值须来自 Config。
- **When to Use**: 始终存在 (安全网)。
- **When NOT to Use**: 永不移除。
- **Reference**: Input GDD #25 §5 规则 33-35; §6 规则 42

### 17. Semantic Event Channel

- **Category**: Feedback / Integration
- **Used In**: 跨所有屏的 UI/Audio 订阅者
- **Description**: 所有语义输入/UI 事件经 InputReader 上单一 typed 信号 (semantic_event(event_name, payload)) 发射，避免 per-event 信号开销。Audio #23 映射事件到音效/混音; UI 映射到视觉反馈。Input 绝不直接调音频播放或手柄振动 API。
- **Specification**: Payload 公共字段: player_slot、device_class、context、action、reason_code (每事件族枚举)、severity (0=info/1=warn/2=error)、device_label (仅显示，非本地化键)、is_reconnect、timestamp。MVP 事件族: 设备生命周期 (connected/disconnected/hotplug-scan-completed/claimed/reassigned/recovery-candidate-found/lost-opened/recovered/recovery-cancelled)、充能虚拟保持 (started/armed/fired/cancelled)、紧急重置 (progress/completed)、重绑定 (capture-started/confirmed/rejected/conflict-opened/timeout/reset-confirmed/cancelled)、ui 导航 (moved/blocked/confirmed/cancelled)。reason code 是枚举非自由字符串。ui_nav_moved/ui_nav_blocked 经 ui_repeat_delay_ms 限速。
- **When to Use**: UI/Audio 订阅输入驱动反馈。
- **When NOT to Use**: gameplay 逻辑 (直读 PlayerInputFrame，模式 1)。
- **Reference**: Input GDD #25 §8 规则 50-53; ADR-0002 §Semantic Event Signal Shape

---

## Gaps & Patterns Needed

本库目前源自 Input GDD/ADR-0002 (输入为中心)。以下模式尚未入库，将在对应系统 UX 规范创作时补充:

| 待加模式 | 来源系统 | 触发时机 |
|---|---|---|
| Health/Damage Feedback Display | Damage Resolution #12 (CR-5 四级反馈 Tier A/B/C/D) + HUD #18 | HUD 规范创作时 |
| Energy/Resource Bar Display | Resources #13 (能量条/连击/充能等级 UI 需求) | HUD 规范创作时 |
| Cooldown/Charge Indicator Display | Tank Movement #1 (dash 冷却) + Charged Weapon #3 (充能等级) | HUD 规范创作时 |
| Upgrade Selection Modal | Upgrades #6 / Upgrade Selection UI #19 | 强化选择 UI 规范创作时 |
| Pause/Menu Flow | Pause/Menu/Level Flow #20 | 暂停菜单规范创作时 |
| Split-Screen Co-op Viewport | Camera #15 / Local Co-op #7 | 相机/双人规范创作时 |
| Save/Load UI Flow | Save #22 | 存档规范创作时 (Alpha) |
| Onboarding/Tutorial Overlay | game-concept.md onboarding curve | 教程规范创作时 |

**待整合**: Damage #12 的四级反馈体系 (Tier A/B/C/D) 映射到视觉/音频反馈显示模式，当前库无显示模式条目; HUD 规范创作时需补 "Feedback Tier Display" 模式。

---

## Open Questions

- **玩家旅程图未创建** (`design/player-journey.md` 缺失)。模板在 `.claude/docs/templates/player-journey.md`。建议跑一次 player journey session 建立各屏玩家上下文。
- **Art Bible 未创建** (`design/art/art-bible.md` 缺失)。UX 布局与美学承诺的对齐推迟到 art bible 存在。
- **无障碍层级未定义** (`design/accessibility-requirements.md` 缺失)。建议以 WCAG-AA 为基线。Input GDD 已编码大量无障碍规则 (AC-A11y-01~10、视觉无障碍偏好、紧急重置 WCAG 2.5.1)，应汇总进 accessibility-requirements.md。这是 pre-gate 检查清单剩余项之一。
- **本库为输入为中心**。随 HUD (#18)、Pause/Menu (#20)、Upgrade Selection UI (#19)、Co-op setup (#7) 规范创作，新的显示/导航模式将补入此处。
- **模式 15 (Prompt Glyph Service)** 依赖艺术资产族 (Xbox/PlayStation/通用/键盘字形变体) - Input GDD Q-3，pre-Production art bible 时解决。
- **首个 UX 文档**: 本库是项目首个 UX 规范; 无既有 spec 可交叉引用。其余屏规范创作时应反向引用本库模式名。
