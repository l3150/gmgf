# F060 规格：面板刷新别再每次拉起一个引擎进程

## 背景

F059 把 8 个面板接到了真实数据，做法已验证可用。但 `panel_feed.gd` 有一个代价：

- `plugin.gd` 把 `filesystem_changed` 直接连到 `_refresh_panels`，**每保存一个文件就刷新一次**；
- `_planning_profile()` 在编辑器模式下走 `_read_in_runtime()`——它用 `OS.execute()` **启动一个 headless 引擎子进程**去读 Profile 的声明；
- 那个函数还会 `DirAccess.create_temp("gmgf-profile")` 建临时目录，**用完不删**。

结果：在真编辑器里，每次保存文件都会拉起一次引擎（1–3 秒），临时目录持续堆积。
这是真实可用性问题，不是理论问题。

## 目标

1. **Profile 读取结果按文件指纹缓存**：路径未变、文件未变 → 不重复读取，不重复拉起子进程。
2. **临时读取目录用完即删**（成功与失败路径都要删）。
3. **读取器可注入**：headless 测试能用一个假读取器替换真子进程，从而断言「读了几次」。
   这是本 Feature 能被无头门禁覆盖的前提——没有这个缝，这段代码只能靠人在编辑器里数。

## 允许 / 禁止

允许修改：
- `addons/gmgf/editor/panel_feed.gd`
- 新增 `tests/unit/editor/editor_cache_suite.gd`
- `tests/run.gd`（只加 `editor_cache` 一行）
- `addons/gmgf/plugin.gd`（仅当必须）
- `docs/**`

禁止：改 `*_dock.gd`、改既有 `*_model.gd`、改 `examples/**`、`core/gameplay/kits/**`、守门文件；不联网、不加依赖、不 commit。

## 接口要求

```gdscript
# 注入点：为空表示走真子进程（编辑器模式的默认行为）
var runtime_reader: Callable = Callable()   # (profile_path: String) -> Dictionary
```

- 指代「读一次 Profile 声明」这件事；返回 `{}` 表示读取失败。
- 缓存键必须同时包含 **路径 + 修改时间 + 文件大小**（秒级 mtime 在快速写盘时会撞车，加大小可以立刻区分）。
- 提供只读访问器 `read_count() -> int`：本次 feed 实例真实读取（含缓存命中不算）的次数，供断言使用。

## 验收（≥18 条，必须含正向对照）

1. 连续两次 `refresh()`（Profile 未改）→ `read_count() == 1`，注入的假读取器只被调用 1 次
2. **正向对照**：把测试 Profile 重写成不同大小/内容后第三次 `refresh()` → `read_count() == 2`（证明不是永久缓存）
3. 换一个 Profile 路径 → 重新读取，且两个 Profile 的模块数各自正确（缓存不串味）
4. 交替在两个 Profile 之间 refresh 三次（A,B,A）→ 读取次数为 3（每换一次读一次，命中不读）
5. 注入读取器返回 `{}` → 不崩；`problems` 非空；`catalog` 段仍 `ok`
6. 注入读取器返回的模块数与真 Profile 一致时，装配段数字与真读取一致（证明注入路径走的还是同一条下游）
7. 临时目录不泄漏：连续 20 次真路径读取（无注入）前后，`OS.get_user_data_dir()` 下 `gmgf-profile*` 目录数不增加
8. 失败路径也清理：注入一个抛错/返回空的读取器后，临时目录数同样不增加
9. `refresh()` 两次返回值深相等（确定性，缓存不改变输出）
10. `push_to(docks)` 之后 8 个面板仍逐个不是 `Awaiting model data`，且 `Modules: N` 与索引行数一致（F059 回归，不许退化）
11. `panel_feed.gd` 仍零 `res://` 字面量、零 `EditorPlugin`、零 `EditorInterface`、零 `get_tree`、零 `SceneTree`
12. `panel_feed.gd` 里 `OS.execute` 至多出现 1 处（不许把子进程散到多处）
13. `plugin.gd` 仍 ≤40 行、仍连 `filesystem_changed`
14. 源码扫描（带违规样本正向对照）：`*_dock.gd` 仍零文件读取
15. `suite editor_cache` 全绿且断言数 ≥18
16. `all` ≥ 4111 + 20；`compat` 绿

## 报告要求

SUMMARY 里写：缓存前后「一次保存触发的读取次数」对比（1 vs 1、改文件后 1 vs 2 的真实数字），
以及临时目录前后计数的真实数字。不许写「应该更快」这类话。
