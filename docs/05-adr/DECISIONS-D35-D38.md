# 已批准决定 D35–D38（Phase 8：service.* 八个服务）

批准人：项目负责人（用户），2026-12-03，原话「2」。
依据：设计文档 §04 模块表 41 个模块，`core` 层已完成 7/11，缺的 32 个里 `service.*` 占 8 个，且是"框架层"而非"游戏玩法层"——不需要玩法设计决策就能做完。

| ID | 决定 | 理由 / 边界 |
|---|---|---|
| D35 | 每个服务分两层：`<name>_service.gd`（`RefCounted`，纯逻辑，可 headless 断言）+ `<name>_module.gd`（`GmgfModuleInstance` 壳，只做注册/释放）。引擎耦合的服务再加 `<name>_sink.gd` 接口，由宿主实现 | 与 D25 动画桥、D34 Inspector 同一条原则：能测的与要人眼看的必须分开。音频、场景、输入一旦直接调 Godot 单例就不可测，且会把宿主假设焊进框架 |
| D36 | `addons/gmgf/core/service/**` 内**禁止**出现 `get_tree`、`AudioServer`、`Input.`、`ResourceLoader`、`SceneTree`、`res://` 字面量。静态扫描进断言 | 一旦破例，addon 就绑死在宿主上，`compat` 也会破。适配层一律放 `examples/` 或 `addons/gmgf/debug/` |
| D37 | 确定性与可注入是硬要求：`random` 必须可播种、可快照恢复、序列可重放；`time` 必须能注入时钟并区分游戏时间/真实时间；`input` 的死区与阈值计算必须纯函数 | 不可测的随机和时间是所有"偶发 bug"的温床。这三个服务被其它模块依赖，先坏在这里就全坏 |
| D38 | 每个服务必须有 `dispose()`，释放后不持有任何引用；`pool` 必须能报告未归还对象数（泄漏检测） | 服务是长生命周期对象，泄漏一次就跟着进程走到退出 |

## 服务清单（8 个，按文档 ID）

| 模块 ID | 文档职责 | 本阶段做什么 | 不做什么 |
|---|---|---|---|
| `service.random` | 可控随机数与随机种子 | 可播种 RNG、整数/浮点/区间/加权选择、快照与恢复、序列重放 | 密码学随机、全局 `randi` 替换 |
| `service.time` | 游戏时间与计时 | 可注入时钟、暂停/恢复/倍速、一次性与重复计时器、游戏时间 vs 真实时间 | 物理帧同步、引擎 `Timer` 节点 |
| `service.settings` | 用户设置 | 键值 + 类型校验 + 默认值 + 脏标记 + 变更事件 + 存档快照 | 系统级配置文件、配置文件格式协商 |
| `service.pool` | 对象池 | 工厂注入、acquire/release/reset、容量上限、预热、泄漏计数 | 引擎节点池化、场景复用 |
| `service.input` | 输入映射与绑定 | 动作→按键表、冲突检测、重绑定、死区/阈值/组合键判定（纯函数） | 真实设备读取、手柄布局数据库 |
| `service.localization` | 多语言 | 键→文本、语言回退链、缺键诊断、`{placeholder}` 替换 | 复数规则引擎、字体/RTL |
| `service.audio` | 音频播放与管理 | 声道预算、优先级抢占、总线音量、一次性音效队列、fade 计划 | 混音算法、3D 衰减、真实播放 |
| `service.scene` | 场景切换与加载 | 加载计划 + 过渡状态机（load→fade out→swap→fade in）、取消、失败回退 | 真实加载、预加载策略、内存管理 |

## 不做

`core.command`/`core.tags`/`core.scheduler`/`core.capability`、全部 `gameplay.*`、扩展包、真实设备与真实播放。本阶段只做机制，不做策略。
