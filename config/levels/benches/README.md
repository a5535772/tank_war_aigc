# Test Benches（测试关 / 练习场）

正式的、长期可复用的验证设施。每个 bench 复用真实的 Arena 场景（相机、HUD、
F1/F2 调参面板、Feel 手感层全部照常），但**不跑战役波次、不判胜负、不掉落**，
场上只放一个木桩（`DummyTarget`），用于反复验证打击手感与战斗调参。

入口：调试构建的主菜单右下角「测试场」一栏，每个 bench 一个按钮（文字为
`display_name`）。正式导出版不显示。

练习场内操作：WASD 移动、鼠标瞄准、LMB 开火、F3 打开 bench 面板、
R 重置练习场（仍在 bench 模式）、Esc 返回主菜单。

## 新增一个 bench（三步，无需改代码）

1. 在本目录新建一个 `.tres`，脚本选 `res://src/gameplay/levels/test_bench_definition.gd`
   （可直接复制 `bench_dummy.tres` 再改字段）。
2. 在 `bench_manifest.tres` 的 `entries` 里加一个 `BenchEntry`：
   `key` = 新 bench 的 `bench_id`，`path` = 新 `.tres` 的 res:// 路径。
3. 运行调试构建，主菜单会自动出现对应按钮。

`tests/unit/levels/test_bench_definition_test.gd` 会加载 manifest 里的每一项并调用
`validate()`，字段填错会在 GUT 里直接报出来。

## 字段说明（`TestBenchDefinition`）

| 字段 | 含义 |
|---|---|
| `bench_id` | 唯一 ID，非空；与 manifest entry 的 `key` 保持一致 |
| `display_name` | 主菜单按钮文字 + 进场横幅标题，非空 |
| `subtitle` | 进场横幅副标题（写操作提示） |
| `dummy_position` | 木桩出生位置，相对竞技场中心（地面以原点为中心） |
| `dummy_health` | 普通模式下的木桩血量，>= 1 |
| `start_immortal` | 进场时是否为无敌模式（照常受击反馈但永不死亡） |

无敌 / 普通模式可在场内用 F3 面板随时切换；普通模式下木桩被打死后约 0.6s 重生。

## 与 `src/scenes/dev/` 的关系

`src/scenes/dev/` 下的 `*_spike.tscn` 是早期为单次验证临时搭的 spike 场景，各自
复制了一套简化的场景逻辑，不随正式 Arena 演进。今后需要验证场景时一律在这里加
bench 数据文件，不要再在 `src/scenes/dev/` 新建同类 spike。
