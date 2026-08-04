# Accessibility Requirements

> **Status**: Draft
> **Author**: User + ux-designer
> **Last Updated**: 2026-08-03
> **Tier Commitment**: WCAG 2.1 AA baseline + 游戏特定无障碍 (motor/visual/vestibular)
> **Source of truth**: Input GDD (#25 §6 规则 43-47, AC-A11y-01~10) + Config GDD (#26 UserPreferences 无障碍层, Rule 24) + technical-preferences.md

## 1. Accessibility Commitment

《钢铁怒火：突击核心》服务 Pillar 5 (易上手，可精通)。无障碍不是附加，而是 MVP 阻塞门槛: 键盘-only 和手柄-only 路径是 BLOCKING MVP gate (Input GDD 规则 45)。本文件汇总分散在 GDD/ADR 中的无障碍契约为单一层级文档，作为 UX 规范和 gate-check 的输入。

**基线**: WCAG 2.1 AA (适用部分) + 游戏特定扩展 (运动/视觉/前庭/认知)。所有玩家面向设置经 Config UserPreferences 层运行时可调，Rule 24 保证玩家无障碍意图是玩家面向值的最终决定 (如震屏 Set(0) 必产生 effective=0，非 null)。

## 2. Motor Accessibility (运动)

- **单键操作**: 无需同时多键按下即可完成所有必需动作 (navigate/accept/cancel/pause/fire/charge/Duang/dash) - AC-A11y-10。紧急重置手势为单键 hold (WCAG 2.5.1 合规)，非同时多键 - 规则 44。
- **紧急重置手势**: 始终可用、不可重映射、所有上下文 (Gameplay/Menu/Rebinding/DeviceLost/AwaitingJoin)。键鼠 hold Esc，手柄 hold Menu/Start，默认 3000ms (可调 1000-5000/10000)。短释放 <500ms 不重置 (震颤容忍)。500ms 后进度条，每 200ms 进度事件，UI 坏时仍有音频反馈 - AC-A11y-07。
- **Toggle Charge 模式**: toggle_charge (默认 false) 允许按下启动/再按释放，免持续按住 - 规则 14。
- **Timing Assist**: timing_assist_enabled (默认 false) 仅对 armor_counter/dash_ram 提供边缘宽恕 (input_buffer_ms 默认 80); fire/charge 始终严格 - 规则 15, F-6。
- **可调死区/曲线/灵敏度**: 独立 move_deadzone/aim_deadzone (磨损摇杆漂移不同)，move_response_curve，move_sensitivity (输出 ≤1.0) - F-1/F-2。
- **反转轴**: move_invert_x/y, aim_stick_invert_x/y (鼠标位置瞄准不受影响) - F-5。
- **高级无障碍模式**: accessibility_profile (standard/motor/visual) 启用 widened timing/binding 策略: 重复绑定 (经确认+上下文优先级防双发)，rebind_capture_timeout_ms=0 (无超时)，widened hold 范围，relaxed slot caps - 规则 45。
- **可调 hold 时长**: join_hold_ms, emergency_reset_hold_ms_kb/gamepad, dash_hold_threshold_ms (100-300) 可调。
- **UI 重复延迟**: ui_repeat_delay_ms (250-500ms) held 导航舒适。

## 3. Visual Accessibility (视觉)

- **文字缩放**: ui_text_scale 0.8-1.5; 设置/控制屏在所有缩放/色盲/高对比下可达可操作，无文字裁剪 - AC-A11y-08。
- **色盲模式**: color_blind_mode (normal/protanopia/deuteranopia/tritanopia) - 规则 44b。
- **高对比模式**: high_contrast_mode (bool) - 规则 44b。
- **可见焦点环 + 文本标签**: 所有交互元素有可见焦点环和字形旁文本标签; 锁定 fallback 绑定在重映射 UI 中可见且标注 locked - AC-A11y-05。
- **非仅色反馈**: 冲突/拒绝/DeviceLost/捕获/连接状态用文本+图标/形状/状态，非仅色或仅音频 - AC-A11y-03, 规则 53。
- **提示字形兜底**: 未知字形 fallback 到本地化文本 (Button 0/Key D/Left Trigger)，非空白 - 规则 28。
- **瞄准辅助**: aim_assist_amount (未来 weapon/UX 契约，Input 提供钩子) - 规则 44b。
- **动效模糊**: motion_blur 可调 (per-controller UserPreferences) - F-3。

## 4. Auditory Accessibility (听觉)

- **音量**: master_volume/music_volume/sfx_volume (per-session UserPreferences) 运行时可调。
- **非仅音频反馈**: 所有状态反馈有视觉/文本冗余，非仅音频 - AC-A11y-03。
- **触觉反馈**: haptic_feedback_enabled (默认 true); false 时无手柄振动输出 - AC-A11y-09, 规则 44b。
- **音频静音时**: 视觉/文本仍传达错误和恢复 - 规则 53。
- **UI 导航限速**: ui_nav_moved/blocked 经 ui_repeat_delay_ms 限速防音频刷屏。

## 5. Vestibular / Motion Accessibility (前庭/动效)

- **震屏可禁用**: screen_shake 经 UserPreferences Mul/Set; Rule 24 保证玩家 Set(shake,0) 必产生 effective=0 (前庭敏感完整关闭路径) - Config AC-Pref-04。
- **震屏幅度可调**: shake_scale per-controller (0.0-1.0) - F-3。
- **平台/profile 震屏缩减**: platform_modifiers 层可按平台 (Steam Deck 手持) 默认降低震屏 - Config F-3。
- **减少动效**: 转场/动画若有运动病风险，需 reduced-motion 替代 (UX 规范逐屏定义; 当前 motion_blur 可调)。

## 6. Cognitive / Onboarding Accessibility (认知/上手)

- **新手曲线**: 前 10 分钟只教移动/主炮/爆炸物/一次装甲反冲，先爽再逐步引入充能/强化 - game-concept onboarding。
- **反馈清晰**: 击中/破甲/反冲成功/充能完成/隐藏发现都有明确视觉+音效+UI 反馈 - game-concept。
- **失败恢复**: 关卡短、重试快; 失败提示是机动/反冲/资源/强化哪环出问题 - game-concept。
- **紧急重置文档化**: 控制设置页脚提示、暂停菜单底部、首次上手均说明紧急重置 - 规则 44。

## 7. Input Accessibility (输入路径)

- **键盘-only/无鼠标路径**: 经配置数字瞄准 + lock/last-facing 瞄准 fallback; 必需逻辑动作无鼠标 token 可达 - AC-A11y-01a; UI 集成故事需手动走查脚本证明 - AC-A11y-01b。
- **手柄-only 路径**: 摇杆瞄准 + UI 导航; 启动后无键鼠即可全程操作 - AC-A11y-02a/02b。
- **混合输入**: 单人手柄移动+鼠标瞄准合法; 混合输入指示; 全局设备接管提示字形 - 规则 16。
- **双焦点**: 鼠标 hover/click 不擦除手柄/键盘焦点环; Control 设 focus_mode=FOCUS_ALL - ADR-0002。
- **热插拔**: 手柄热插拔恢复; 键鼠软心跳; DeviceLost any-device 导航 - 规则 47-49。
- **锁定 fallback**: pause/ui_cancel/ui_accept/ui_nav 不可移除，防锁死菜单 - 规则 33。

## 8. Feedback Accessibility (多通道反馈)

所有关键状态用 ≥2 通道 (视觉+音频, 或视觉+触觉) 传达，非仅色或仅音频:
- 冲突/拒绝/DeviceLost/捕获/连接: 文本+图标/形状/状态 (AC-A11y-03)
- Tier C 反馈差异化: Dash 蓝色流光+whoosh; 受击 i-frame 橙闪+闷响; Duang 金环+clang; 友军钢银波+thump (Damage #12 CR-5)
- 紧急重置: 进度条 (视觉) + 升调/滴答 (音频)，UI 坏时音频仍可用 (规则 44)

## 9. Implementation Ownership Map

| 需求 | 所有者 | 锚点 |
|---|---|---|
| 紧急重置手势 | Input #25 | 规则 44, AC-A11y-07 |
| Toggle Charge / Timing Assist | Input #25 | 规则 14/15, F-6 |
| 死区/曲线/灵敏度/反转 | Input #25 + Config #26 | F-1/F-2/F-5, UserPreferences |
| 震屏/触觉/色盲/文字缩放/高对比 | Config #26 UserPreferences | Rule 24, F-3, AC-Pref-04 |
| 键盘-only/手柄-only 路径 | Input #25 | AC-A11y-01/02 |
| 锁定 fallback | Input #25 | 规则 33 |
| 双焦点/多玩家焦点 | ADR-0002 | §UI Router Boundary |
| 多通道反馈 | Damage #12 + Input #25 | CR-5 Tier C, 规则 53 |
| 高级无障碍模式 | Input #25 | 规则 45, accessibility_profile |
| 运行时设置应用 | Config #26 | UserPreferences 层, layer_changed 信号 |

## 10. Acceptance Criteria Index

阻塞 (BLOCKING, 实现故事):
- AC-A11y-01a/01b (键盘-only), AC-A11y-02a/02b (手柄-only), AC-A11y-03 (非仅色/音频), AC-A11y-05 (锁定 fallback 可见), AC-A11y-07 (紧急重置), AC-A11y-09 (触觉尊重), AC-A11y-10 (无同时多键)

建议 (ADVISORY, UI/集成故事):
- AC-A11y-04 (高级模式无超时), AC-A11y-08 (文字缩放/色盲/高对比可达), AC-Pref-04 (震屏完整关闭)

## 11. Open Questions

- **WCAG 2.1 AA 完整对标审计** 未做: 本文件列出适用部分，但未逐条对标 WCAG 2.1 AA 全部准则。建议在 Pre-Production gate 前做一次正式审计。
- **减少动效 (reduced-motion) 全局开关** 未定义: 当前仅 motion_blur 可调; 转场/动画的 reduced-motion 替代需在各 UX 屏规范逐一定义。
- **字幕/对话无障碍**: 游戏弱叙事 (game-concept Anti-Pillar)，但若有任何语音/对话需字幕 - 待叙事系统设计时定义。
- **aim_assist 具体行为**: Input 提供钩子/偏好，具体瞄准辅助由 weapon/UX 契约定义 (Input Q-4, Vertical Slice playtest)。
- **配色对比度审计**: 高对比模式存在，但具体 UI 配色对比度未量化审计 - 待 art bible + HUD 规范后做。
