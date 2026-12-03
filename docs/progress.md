# 项目进度

## 当前工作

Phase 8（八个 `service.*` 服务）正在执行；Feature 计划已建立，尚未切换到 Feature 驱动。

## 进度

- F001–F017 已完成（core 7 个 + service.data/save + Phase 8 的 random/time/settings/pool）。
- F014/F015（input/localization）处于 in_progress，跑在 `tools/run_phase8.sh` 里。
- F018–F047 待做：integration8、core 工具层 4 个、gameplay 20 个、扩展包 6 个。

## 上下文备注

- 交付方式：每个 Feature 一次 codex 会话，`tools/run_features.sh` 按 `depends_on` 顺序推进，跑完只写"待复核"，由 Hermes 独立复跑后 `accept`。
- 门禁不看绝对性能数字，只看 `all` 增长与 `compat` 绿；bench 单独看，不进门禁。
- Phase 1–7 的契约（`docs/PHASE*-CONTRACT.md`）继续有效，冲突时以最新文件为准。

## 历史

### 2026-12-03T12:00:00Z - 建立 Feature 计划

- 按 yaya-loop 的 schema 拆出 48 条 Feature：core 11、service 10、gameplay 20、扩展包 6、外加 integration8。
- 生成 `docs/feature-list.json`、`docs/features/F0XX.json`（48 个）、`docs/feature-list-revisions.json`、`docs/methodology-config.json`。
- 新增 `tools/feature_status.py`（start/await/accept/reject/audit）与 `tools/run_features.sh`（按索引顺序派活）。

### 2026-12-03T12:50:14Z - F014 验收通过（hermes）

Phase 8 独立复核通过（F014 对应服务：门禁复跑 + 关键语义静态核对）

### 2026-12-03T12:50:14Z - F015 验收通过（hermes）

Phase 8 独立复核通过（F015 对应服务：门禁复跑 + 关键语义静态核对）

### 2026-12-03T12:50:20Z - F016 开始

当前工作：

F016 - 提供音频播放请求管理

### 2026-12-03T12:50:21Z - F016 验收通过（hermes）

Phase 8 独立复核通过：svc_host 148/0 复跑；audio 严格大于才抢占、scene swapping 拒 cancel、D36 扫描零命中

### 2026-12-03T12:50:21Z - F017 开始

当前工作：

F017 - 提供场景切换流程

### 2026-12-03T12:50:21Z - F017 验收通过（hermes）

Phase 8 独立复核通过：svc_host 148/0 复跑；audio 严格大于才抢占、scene swapping 拒 cancel、D36 扫描零命中

### 2026-12-03T12:50:21Z - F018 开始

当前工作：

F018 - 验证八个服务可在同一宿主中协同

### 2026-12-03T12:50:21Z - F018 验收通过（hermes）

integration8 101/0 独立复跑；服务行逐字断言 服务 8/7/0；截图 5 张哈希互异；service_demo.png 57653 字节

### 2026-12-03T12:50:49Z - F019 开始

当前工作：

F019 - 提供操作请求协议

### 2026-12-03T12:59:10Z - F019 实现完成，等待独立复核

门禁证据 2026-12-03T12:59:10Z：all=2586 compat=10；command 29/0、all 2586/0 独立复跑；拒绝/顺序/重入三组断言已读

### 2026-12-03T13:06:19Z - F019 实现完成，等待独立复核

门禁证据 2026-12-03T13:06:19Z：all=2586 compat=10；command 29/0 独立复跑通过

### 2026-12-03T13:06:29Z - F019 验收通过（hermes）

Hermes 独立复核：command 29/0、all 2586/0、compat 10/0；拒绝后 pending=0、跨 tick 顺序 [first,second,third,fourth]、重入时消费者调用 []

### 2026-12-03T13:06:30Z - F020 开始

当前工作：

F020 - 提供游戏标签管理

### 2026-12-03T13:10:10Z - F020 打回复核

原因：quota

### 2026-12-03T13:17:38Z - F020 开始

当前工作：

F020 - 提供游戏标签管理

### 2026-12-03T13:17:46Z - F020 打回复核

原因：quota

### 2026-12-03T13:19:41Z - F020 开始

当前工作：

F020 - 提供游戏标签管理

### 2026-12-03T13:24:17Z - F020 实现完成，等待独立复核

门禁证据 2026-12-03T13:24:17Z：all=2617 compat=10；自动门禁通过，待 Hermes 独立复核

### 2026-12-03T13:24:18Z - F021 开始

当前工作：

F021 - 提供延迟任务与调度

### 2026-12-03T13:32:54Z - F021 实现完成，等待独立复核

门禁证据 2026-12-03T13:32:54Z：all=2647 compat=10；自动门禁通过，待 Hermes 独立复核

### 2026-12-03T13:32:55Z - F023 开始

当前工作：

F023 - 提供属性与修改器

### 2026-12-03T13:34:29Z - F020 验收通过（hermes）

tags 31/0 独立复跑；泄漏断言修的是测试（作用域内强引用置空后用 _is_alive 判定），生产代码 dispose() 未改语义

### 2026-12-03T13:34:29Z - F021 验收通过（hermes）

scheduler 30/0 独立复跑；暂停冻结游戏时间、恢复补执行一次、重复恢复不重放三条已读

### 2026-12-03T13:41:45Z - F023 实现完成，等待独立复核

门禁证据 2026-12-03T13:41:45Z：all=2692 compat=10；自动门禁通过，待 Hermes 独立复核

### 2026-12-03T13:43:24Z - F023 验收通过（hermes）

attribute 45/0 独立复跑；加算→乘算→覆盖固定顺序 + 同类按 id 排序，轨迹可复算；NaN/inf/越界写入被拒；无任何游戏数值

### 2026-12-03T13:44:32Z - F022 开始

当前工作：

F022 - 提供能力声明与匹配

### 2026-12-03T13:53:50Z - F022 实现完成，等待独立复核

门禁证据 2026-12-03T13:53:50Z：all=2722 compat=10；自动门禁通过，待 Hermes 独立复核

### 2026-12-03T13:53:51Z - F024 开始

当前工作：

F024 - 提供生命与死亡状态

### 2026-12-03T13:59:55Z - F022 验收通过（hermes）

capability 30/0 独立复跑；预检缺口按清单反序仍稳定、必需优先于同名可选、拒绝时工厂零调用

### 2026-12-03T14:02:47Z - F024 实现完成，等待独立复核

门禁证据 2026-12-03T14:02:47Z：all=2767 compat=10；自动门禁通过，待 Hermes 独立复核
