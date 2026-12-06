# Phase 8 契约（在 Phase 1–7 之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


前七个契约继续有效。本文件追加 `service.*` 八个服务的约束。

## 不能破的

1. **`--suite=all` 的 1901 条一条不许少**，期望值不许改。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、模块名、业务状态名。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tests/run.gd` 的协议段。

## Phase 8 专属铁律

4. **引擎耦合禁令（D36）**：`addons/gmgf/core/service/**` 内不许出现 `get_tree`、`AudioServer`、`Input.`、`ResourceLoader`、`SceneTree`、`res://`。适配层放 `examples/` 或 `addons/gmgf/debug/`。扫描进断言，不是口头约定。
5. **确定性（D37）**：`random` 必须可播种、可快照、可重放；`time` 必须可注入时钟；`input` 的阈值计算必须是纯函数。禁止在任何服务里调用全局 `randi()`/`randf()`/`OS.get_ticks_usec()` 作为唯一时间源。
6. **释放即干净（D38）**：每个服务 `dispose()` 后不持有引用；`pool` 报告未归还数；断言释放前后引用计数/持有关系可验证。
7. **服务只是机制，不是规则**：不许出现具体游戏数值（伤害公式、血量上限、卡牌规则）——那些属于 `gameplay.*`，本阶段不做。服务里出现的数字只能是容量、阈值、超时这类机制参数，且必须是可配置字段而非硬编码。
8. **服务之间不直接持有引用**：需要协作时通过注入接口或事件总线，不许 A 服务 `new()` B 服务。
9. **每个服务都要能被模块宿主装载**：`<name>_module.gd` extends `GmgfModuleInstance`，`provides` 声明服务名，`activate/deactivate/dispose` 齐全，且宿主 `start()` 后能从注册表解析到它。
10. 不做真实播放、真实加载、真实设备读取（D35）。

## 新增 suite 与判据

| suite | 负责包 | 内容 | 判据 |
|---|---|---|---|
| `svc_core` | P8-01 | `service.random` + `service.time` | `pass>=60` `fail=0` |
| `svc_state` | P8-02 | `service.settings` + `service.pool` | `pass>=60` `fail=0` |
| `svc_io` | P8-03 | `service.input` + `service.localization` | `pass>=70` `fail=0` |
| `svc_host` | P8-04 | `service.audio` + `service.scene` | `pass>=70` `fail=0` |
| `integration8` | P8-05 | 八服务同宿主装配 + Inspector 可见 + 静态扫描 | `pass>=40` `fail=0` |

## 服务最小接口形状（不强制签名，但语义必须齐）

- `random`：`seed_with()` / `next_int()` / `next_float()` / `pick_weighted()` / `snapshot()` / `restore()` / `replay_log()`
- `time`：`set_clock(callable)` / `advance(delta)` / `pause()` / `resume()` / `scale(x)` / `game_time()` / `real_time()` / `after(sec, cb)` / `every(sec, cb)` / `cancel(handle)`
- `settings`：`declare(key, type, default)` / `get(key)` / `set(key, value)` / `is_dirty()` / `snapshot()` / `apply(snapshot)` / `changed` 信号或回调
- `pool`：`configure(factory, capacity, warmup)` / `acquire()` / `release(obj)` / `reset(obj)` / `outstanding()` / `stats()`
- `input`：`bind(action, keys)` / `unbind()` / `conflicts()` / `rebind(action, key)` / `axis(action, raw_value)`（纯函数）/ `is_pressed(action, pressed_set)`
- `localization`：`set_language(lang)` / `fallback_chain()` / `t(key)` / `missing_keys()` / `translate(text, args)`
- `audio`：`budget(n)` / `play_oneshot(id, priority)` / `set_bus_volume(bus, v)` / `fade(bus, to, sec)` / `active_voices()` / `preemptions()`
- `scene`：`plan(target)` / `begin()` / `tick(delta)` / `state()` / `cancel()` / `result()`；过渡状态 → 调用 sink
