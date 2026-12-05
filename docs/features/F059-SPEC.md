# F059 规格：把 8 个面板接到真实工程数据（编辑器里能看到东西）

## 背景（为什么需要这一条）

F053–F058 把 8 个面板做成"只渲染"的 `Control`，并规定 `plugin.gd` 只注册、不许有业务逻辑。
结果是：**真正的 Godot 编辑器里启用插件后，8 个面板全都停在 `Awaiting model data`**——
因为没有人调用 `dock.refresh(model)`。截图能看，是因为 `examples/editor_preview/main.gd`
在预览台里手工接了 8 条线；编辑器里没有这条线。

本 Feature 就是把这条线补上，且不破坏既定分层：
**面板层仍然只渲染**，接线逻辑放进一个新的模型层文件，headless 可断言。

## 分层

```
GmgfPanelFeed（addons/gmgf/editor/panel_feed.gd，RefCounted）
  ├─ 打开 Profile（复用 GmgfProfileEditorModel）
  ├─ 扫模块索引（复用 GmgfModuleCatalogModel）
  ├─ 算装配 / 依赖图（复用 GmgfAssemblyModel / GmgfDependencyGraphModel）
  ├─ 数据校验（复用 GmgfDataCheckModel）
  ├─ 事件 / 状态机（复用 GmgfEventFeedModel / GmgfFsmFeedModel）
  └─ push_to(docks: Array[Control])：按固定顺序把结果刷到 8 个面板上
plugin.gd（≤40 行）
  _enter_tree：造 feed → push_to(_docks) → 连 filesystem_changed 再 push
  _exit_tree：原样
```

- **模型层**：`RefCounted`，路径全部由调用方传入，**禁 `res://` 字面量、禁 `EditorPlugin` / `EditorInterface` / `get_tree()` / `SceneTree`**。
- **面板层**：除 F053–F058 已有规则外，**不许新增任何文件读取或计算**；`refresh()` 签名不变。
- **`plugin.gd`**：仍然只做注册与转接，**总行数 ≤40**（含空行，含 `_exit_tree`）。允许调用 `EditorInterface` / `ProjectSettings`：它是那层适配器。

## 允许 / 禁止

允许新增：
- `addons/gmgf/editor/panel_feed.gd`
- `tests/unit/editor/editor_wiring_suite.gd`
- `docs/**`

允许修改：
- `addons/gmgf/plugin.gd`（仅接线与 ≤40 行）
- `tests/run.gd`（只加 `editor_wiring` 一行注册）
- `docs/04-modules/MODULE_INDEX.md`（若需要登记新文件所属模块）

禁止：
- 修改任何 `*_dock.gd` 的 `refresh()` 签名与既有渲染行为（**允许**为了接线新增只读访问器，例如 `summary_text()` 供测试断言，禁止改渲染逻辑）
- 修改 `addons/gmgf/editor/*_model.gd` 的既有语义（只能调用）
- 修改 `examples/**`、`addons/gmgf/{core,gameplay,kits}/**`、守门文件、`tools/gate.sh`
- 引入第三方依赖、联网、`git commit`
- 伪造截图

## Profile 从哪来

优先级：
1. 工程设置 `gmgf/editor/profile`（`ProjectSettings.get_setting`，字符串路径）
2. 否则用 `examples/visual_demo/modules/default_profile.tres`
3. 两者都无效：**不崩**，模块浏览与数据校验照常工作，其余面板显示 `Profile: not loaded` 这类真实原因（不许留 `Awaiting model data` 占位）

数据校验的目录同理：工程设置 `gmgf/editor/data_dir`，默认 `examples/card_demo/data`。

## 验收（≥20 条，必须含正向对照）

1. `section()` 能给出 8 个键，且键集合恰好是 `catalog / install / assembly / config / graph / events / fsm / data`（多一个少一个都红）
2. `refresh()` 在临时造的 Profile 上跑通：装配的 `ordered` 与 `GmgfDependency.plan()` 的拓扑序逐项相同
3. Profile 路径不存在 → 不崩、返回 problems 非空，且 `catalog` 段仍然 `ok`
4. `push_to(docks)` 之后，**8 个面板的文字都不等于初始占位 `Awaiting model data`**（逐个数，不是只看第一个）
5. **数字对得上**：`push_to` 之后从面板文本里读出的 `Modules: N` 等于 `catalog["modules"].size()`（用正则从标签文字取数，再和模型比；不许硬编码 58）
6. 同一 feed 连续 `push_to` 两次，8 个面板文字完全相同（幂等）
7. `push_to` 传空数组 → 不崩、返回 0
8. `push_to` 传进来的 dock 少于 8 个 → 不崩、只刷前 N 个
9. 面板里出现的每个 `Numbers` 都来自模型：构造一个"假模型"（3 个模块、1 个问题）后，面板文字必须是 3 和 1
10. **正向对照**：故意给一个"面板层读文件"的反例（写个临时脚本字符串），源码扫描必须报得出来
11. **正向对照**：故意给一个 `res://` 字面量反例，模型层扫描必须报得出来
12. 源码扫描：`panel_feed.gd` 零 `res://`、零 `EditorPlugin`、零 `EditorInterface`、零 `get_tree`、零 `SceneTree`
13. 源码扫描：`plugin.gd` 零 `FileAccess`、零 `JSON`、零 `GmgfDependency`、零 `plan(`（不许把业务逻辑塞回去）
14. `plugin.gd` 行数 ≤40 且 `add_control_to_dock` 恰好 8 次
15. `plugin.gd` 引用了 `panel_feed.gd`（接线确实存在；断言 `"panel_feed"` 出现在源码里）
16. 8 个 dock 的 `refresh()` 仍只接收一个参数（签名未被破坏）
17. 数据校验段：临时目录里放一个坏 JSON → `problems` ≥1 且消息带行号；放一个合法 JSON → `problems` 为空（正反两向）
18. 幂等：`refresh()` 两次结果字典深相等
19. `suite editor_wiring` 至少 20 条断言
20. `all` 比 F058 基线（4037）至少多 20，且 `compat` 绿

## 报告要求

`SUMMARY` 里写：8 个面板在真编辑器启用插件后各自显示的内容（用预览台或逐 dock 打印的方式给出真实字符串），
以及"我确实没有接线到编辑器"这句如果在本次之前成立、现在怎么被断言钉住。
不许出现伪造的截图或"应该会显示"这类措辞。

## 交付契约

`GmgfPanelFeed` 接收工程根、Profile 路径、数据目录和可选的工程默认配置路径。相对路径从工程根解析。插件传入 `ProjectSettings` 中的 `gmgf/editor/profile`、`gmgf/editor/data_dir` 和 [GMGF 工程默认配置](../04-modules/editor_defaults.cfg)。配置的 Profile 无法打开时尝试默认 Profile。配置的数据目录不存在时尝试默认目录。JSON 内容校验失败时保留当前目录和实际诊断。

`refresh()` 重新读入当前工程数据，返回 `sections` 和 Profile 加载诊断 `problems`。`section()` 返回最近一次刷新的八段副本。装配与依赖图中的诊断包含 `code`、`message` 和 `subject`。数据段沿用文件和行号，语法错误的显示消息同时包含 `Line N`。`push_to(docks)` 按注册顺序刷新传入的前 N 个面板并返回数量。首次推送非空列表时自动读入数据。全部 Profile 候选失效时，安装、配置、装配和依赖图显示加载失败原因，目录与数据校验继续工作。

Godot 4.5 的编辑器占位资源会丢失非 `@tool` 清单中的 `PackedStringArray` 值。编辑器刷新时，feed 运行一个同版本的短生命周期 Godot 无头进程读取 Profile 声明并返回值，装配和依赖图继续使用现有模型。临时脚本由 feed 创建的临时目录持有，读取结束后随目录释放。常规无头测试直接加载资源。插件启用时注册面板并首次推送，`filesystem_changed` 时重新生成结果，停用时断开连接并释放面板。

编辑器中的事件与状态机监控使用初始空模型，显示未连接运行时的实际零值。数据目录按 F057 的默认行为执行 JSON 语法检查。
