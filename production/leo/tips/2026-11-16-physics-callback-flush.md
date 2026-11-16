# 物理回调里改物理状态：flushing queries 错误

- 日期：2026-11-16
- 来源：修 `buglist/done/combat/01` 与掉落生成崩溃时的实测结论

## 现象

在碰撞回调链里改名物理节点的状态（启停 Area2D、加/移除带碰撞形状的节点、改 `monitoring`），运行时报：

```
Can't change this state while flushing queries.
Use call_deferred() or set_deferred() to change monitoring state instead.
    at: area_set_shape_disabled (godot_physics_server_2d.cpp)
```

游戏照常跑，但编辑器/控制台每触发一次刷一条。

## 什么时候会踩

**只要代码在物理查询刷新窗口内执行**就不安全。本项目实际踩到的那条链（很典型）：

```
PhysicsServer 在 body_entered 里回调
  → bullet.gd:_on_body_entered
    → _try_hit() → _apply_damage()
      → DamageableComponent2D.take_damage()
        → enemy.on_death()
          → Arena 计数 → WaveManager.notify_enemy_killed()
            → wave_completed → PowerupDirector.on_wave_cleared()
              → pickup_spawn_requested → Arena.add_child(Pickup Area2D)  ← 炸
```

结论：**敌人死亡回调里「顺手生成一个带 Area2D 的东西」几乎必踩**——掉落、拾取提示、地面标记、光环特效都算。

## 为什么换哥德式修法没用

- `set_deferred` 只能救**已存在节点**的属性修改（`monitoring`、`disabled` 等）。
- 新增节点属于「形状注册进物理空间」，没有对应的 deferred 属性可设 → 必须 `call_deferred` 推迟整个挂载。
- 只在 `_process` 里操作并不代表安全：`_process` 和物理步在同一帧内可能交错，判断标准是「是不是处在物理回调栈里」。

## 写法

```gdscript
# 反例（在物理回调里直接挂）
func _on_kill(...) -> void:
    var area := AREA_SCENE.instantiate()
    add_child(area)          # ← flushing 期间注册碰撞形状 → 报错

# 正例：延后到当前物理步结束
func _on_kill(...) -> void:
    _mount_later.call_deferred(spawn_pos)

func _mount_later(pos: Vector2) -> void:
    var area := AREA_SCENE.instantiate()
    add_child(area)
    area.global_position = pos
```

```gdscript
// 只改已有节点属性时
collision_shape.set_deferred("disabled", true)
area.set_deferred("monitoring", false)
```

## 怎么验证修好了

别只看「不报错」。**先写复现探针再修**：一个 `Area2D.body_entered` 回调里重新 `add_child` 第二个 Area2D。

- 立即挂载 → 稳定复现该错误（对照基线）
- `call_deferred` 挂载 → 零错误

有了这个对照，修法才算被证明有效，而不是「改了以后没看到错误所以大概好了」。

## 判断口诀

> 这段代码是不是从 `_body_entered` / `_area_entered` / 任何 `take_damage` 回调里跑出来的？
> 是 → 所有物理状态改动一律 deferred。
