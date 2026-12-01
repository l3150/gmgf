# 已批准决定 D01–D08（Phase 1 开工令）

批准人：项目负责人（用户），批准日期 2026-12-02，经 Hermes 代记。
本文件生效后，Phase 1 的 D01–D07 不再是"待确认"，而是约束；D08 为本次新增的范围修订。

| ID | 决定 | 落地约束 |
|---|---|---|
| D01 | 引擎锁定 **Godot 4.5.stable.official.876b29033**（Windows x64 console 版），路径 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` | 所有门禁命令用此二进制；升级需新 ADR |
| D02 | 装配方式：**显式安装清单 + Profile + 硬依赖稳定排序 + 类型化显式注入**，同时提供 **ServiceRegistry** 作为装配期的登记与解析面（模块仍只从注入参数取服务，registry 不向模块内部暴露全局解析） | `core.service_registry` 属 Phase 1 交付，不再是"候选" |
| D03 | 生命周期：同步启动、真实回滚（失败实例也纳入逆序清理）、主场景拥有装配根、重复停止安全、重入拒绝 | 不允许 Autoload 承载装配根 |
| D04 | 通知与流程：**直接 API 推进流程 + EventBus 领域事件（提交后发布）+ 局部 enum 状态机**；通用 HFSM 仍为候选 | `core.event_bus` 属 Phase 1 交付 |
| D05 | MVP 验收范围：两个宿主模块的计分 Demo + 独立空宿主冒烟；异类型玩法复用的实证仍留给 Phase 6 | 不把 Demo 当成"跨项目复用已验证" |
| D06 | 数据/配置/开关所有权：类型化 Resource 定义 + 隔离实例状态；Profile 覆盖在启动期生效；`show_completion` 为唯一演示开关 | 禁止把实例状态写回共享 Resource |
| D07 | 测试与版本：原生无头离线 runner（`tests/run.gd` + `SUMMARY` 一行协议）+ 单一 addon 版本 `0.1.0` | 门禁必须离线可复现 |
| D08 | **范围修订（用户 2026-12-02 追加 B）**：ServiceRegistry 与 EventBus 进 Phase 1，与原文档 Phase 1/2 的能力边界对齐 | Phase 1 = 6 个任务包 P1-01…P1-06 |

## 由此产生的阶段边界

Phase 1 交付：引擎探针、清单/Profile/依赖预检、生命周期 + ServiceRegistry、EventBus（域事件 + 有界 EventTrace）、计分 Demo（含 FeatureConfig 开关）、独立宿主兼容。

仍在 Phase 1 之外（不因 D08 提前）：通用 HFSM、DataLoader/SchemaValidator、战斗与属性、存档与迁移、编辑器插件、联网、CI。

## 授权记录

- 用户原话：「规划安排，拆解任务，派给codex完成」+「B也做了」。
- 解释：批准 D01–D07 推荐值（A），并把 ServiceRegistry/EventBus 塞回 Phase 1（B）。两件事同时生效。
- 执行者：Codex CLI（`gpt-6.2-sol`，reasoning high，`--dangerously-bypass-approvals-and-sandbox`），按 `tasks/P1-0X.md` 逐包执行；Hermes 逐包独立复核门禁。
