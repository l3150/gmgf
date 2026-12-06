# GMGF 项目状态

> **这是一份逐条实现日志（新 → 旧），不是概览。**
> 当前框架状态、门禁数字与上手方式见仓根 `README.md`；版本里程碑见 `CHANGELOG.md`。
> **历史节点（HISTORICAL，2026-12-04）：** 当时为 49 条 Feature、`all 3633/0`、`compat 10/0`。
> 数字保留原样，**不代表当前门槛或当前状态**；当前请看下方「当前状态」与仓根 `README.md`。

## 当前状态

更新日期为 2026-12-06。**F061 分层依赖扫描已实现，待独立复核**。纯文本扫描器输出带行号的依赖边、分层判定和未解析项，无头入口负责读盘和生成 JSON。磁盘上的 146 个 addon GDScript 全部纳入扫描，产生 779 条边、0 条违规。三个现有动态资源加载位置均有白名单理由，两次扫描结果深相等。仓内 addon、运行时 API、配置与第三方依赖沿用现有版本。[源码扫描契约](01-architecture/DEPENDENCY_MANAGEMENT.md#f061-源码依赖扫描) · [断言](../tests/unit/governance/dependency_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 实测 `dependency` 为 49/0/0、`all` 为 4198/0/0、`compat` 为 10/0/0，依次为通过、失败、跳过，三个进程均退出 0。全量较 4149 基线增加 49 条，日志包含 P1-03 和 P1-04 预期的夹具诊断。同一引擎执行 `-s res://tools/analysis/scan_repo.gd` 退出 0，单次耗时 2,582,219 µs，仅作诊断。日志见 `%TEMP%\gmgf-f061-{dependency,all,compat,scan,gate-assertions}.log`。资源二跳由合成 `.tres` 验证，其他平台未运行。独立复核入口为 `dependency`、`all` 和 `compat`。

更新日期为 2026-12-05。**F060 编辑器面板刷新缓存已实现，待独立复核**。插件启用后复用 feed，按生效 Profile 路径、修改时间和大小缓存最近的成功声明读取。新增 `runtime_reader`、`read_count()`、`set_paths()`，沿用既有工程设置，未引入依赖。声明读取失败后可重试，目录与数据检查继续刷新。保存同尺寸内容且修改时间相同，或只修改外部清单时，当前 Profile 指纹不会变化。 [F060 交付契约](features/F060-SPEC.md#交付契约) · [断言](../tests/unit/editor/editor_cache_suite.gd)

Windows 11 x64 build 26300，Godot `4.5.stable.official.876b29033`。用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 运行 `editor_cache`、`all`、`compat`，结果依次为 `38/0/0`、`4149/0/0`、`10/0/0`，三次退出 0。`F060-A15-editor-cache-gate` 验证 38 ≥ 18，`F060-A16-all-compat-gate` 验证全量较 4111 增加 38 且兼容失败为 0。20 次真实子进程读取全部成功，成功、注入失败以及真实读取失败三条路径在系统临时目录和用户数据目录中的 `gmgf-profile*` 计数均为 `0 → 0`。日志见 `%TEMP%\gmgf-f060-{editor_cache,all,compat,gate-assertions}.log`。

同一引擎以 `--headless --path <隔离工程> --editor --quit-after 1800` 验证真实编辑器文件系统刷新。初始启用、保存数据文件、改写 Profile 后，累计声明读取旧版 `1 → 2 → 3`（在隔离副本加入口计数），新版 `1 → 1 → 2`。保存数据时数据面板读到 1 个文件，改写 Profile 后装配面板显示 9 个模块，停用后 feed 已释放。两次退出 0，日志见 `%TEMP%\gmgf-f060-editor-{baseline,smoke}.log`。图形窗口交互和其他平台未验证。独立复核从 `editor_cache`、`all`、`compat` 入手。

更新日期为 2026-12-05。**F059 编辑器八面板接线已实现，待独立复核**。`GmgfPanelFeed` 提供确定性报告及 `push_to(docks)`。启用插件和文件系统变更时刷新八个面板，停用时释放面板。新增工程设置 `gmgf/editor/profile`、`gmgf/editor/data_dir`，缺省值来自工程侧配置。Profile 加载失败时，目录和数据校验仍可使用。装配和依赖图通过同版本无头 Godot 读取完整清单字段，适配 Godot 4.5 编辑器占位资源。沿用当前运行时契约与存档格式，依赖为仓内模型及 Godot 原生 API。 [F059 交付契约](features/F059-SPEC.md#交付契约) · [断言](../tests/unit/editor/editor_wiring_suite.gd)

Windows 11 x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`。`editor_wiring` 为 `74/0/0`，`all` 为 `4111/0/0`，`compat` 为 `10/0/0`，依次为通过、失败、跳过，三次退出 0。`F059-A19-editor-wiring-gate` 验证 74 ≥ 20。`F059-A20-all-compat-gate` 验证全量较 4037 增加 74 且兼容失败数为 0。全量包含 P1-03 和 P1-04 预期的故障夹具诊断。

同一引擎以 `--headless --path <隔离工程> --editor --quit-after 1200` 启动真实编辑器。首次启用八个 Summary 均已填充，模块浏览显示 58，装配显示 3 个有序模块和 3 个服务，数据校验显示 5 个文件及零问题。停用后有 0 个面板，切换卡牌 Profile 并重新启用后显示 9 个已安装模块及 7 条依赖边。写入坏 JSON 后重新扫描文件系统，面板显示 2 个文件、1 个问题及 `Line 2`。`F059-A15-unwired-control` 用原插件入口复现 `Awaiting model data`，观察程序按预期退出 1。日志见 `%TEMP%\gmgf-f059-*.log`。独立复核从 `editor_wiring`、全量门禁及隔离编辑器启停入手。远程运行时事件和状态机接入、图形窗口像素和其他平台未经验证。

更新日期为 2026-12-05。**F058 八个编辑器面板已实现，待独立复核**。面板通过 `refresh(model)` 展示传入的报告或模型，启用插件时注册八个控件，停用时释放控件。输入路径、Profile 写入、事件注入和状态机轮询由调用方负责。预览场景用真实模型驱动三种状态。在隔离工程的编辑器模式中验证启用、停用、重新启用分别有 8、0、8 个面板。无新增外部依赖和运行时协议变更。 [面板契约](features/F053-SPEC.md#f058-面板接线) · [F058 断言](../tests/unit/editor/editor_dock_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 执行 `--headless --path C:/dsh/gmgf --editor --import`，退出 0，命中的 `SCRIPT ERROR` 行为 `[]`。用同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`editor_dock` 为 `64/0/0`，`all` 为 `4037/0/0`，`compat` 为 `10/0/0`，依次为通过、失败、跳过，退出码均为 0。外部断言 `F058-A13-editor-dock-gate` 验证 64 ≥ 24，`F058-A14-all-compat-gate` 验证全量较 3973 增加 64，兼容失败数为 0。日志见 `%TEMP%\gmgf-f058-*.log`。

`bash tools/capture_editor.sh` 使用 Windows OpenGL 窗口生成三张 1280×720 截图，退出 0，画面均非纯色且哈希互异。逐张查看确认八个标题均可读。截图进程启动时有 Windows 输入后端的 JoyButton 越界诊断，绘制和截图完成。全量日志另含 P1-03 和 P1-04 两个既有故障夹具的预期脚本诊断。其他平台未验证。独立复核入口为 `editor_dock`、隔离编辑器启停和截图复跑。 [真实窗口截图与看图记录](evidence/editor/README.md)

更新日期为 2026-12-05。**F057 数据验证已实现，待独立复核**。`GmgfDataCheckModel.check_file()` 每次读取最新 JSON，并按调用方提供的文件名与 Schema 映射校验。真实语法错误定位到第 2 行，缺字段和类型错误分别报告 `count` 与 `int` / `String`，嵌套诊断定位到 `a.b[2].c`。`check_dir()` 按文件名排序汇总，卡牌样例实测 5 个文件、0 个问题。空目录返回成功，路径不存在时返回诊断。模型通过调用启用，新增依赖限于现有核心 Schema，已有宿主和存档沿用原契约。 [模型契约](features/F053-SPEC.md#f057-数据验证) · [F057 断言](../tests/unit/editor/editor_data_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 执行 `--headless --path C:/dsh/gmgf --editor --import`，退出 0。用同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`。`editor_data` 为 `42/0/0`，`all` 为 `3973/0/0`，`compat` 为 `10/0/0`，依次为通过、失败、跳过，退出码均为 0。`F057-A13-gates` 校验全量较 3800 基线多 173 条，较 F056 记录多 42 条。日志位于 `%TEMP%\gmgf-f057-*.log`，全量包含 P1-03 与 P1-04 的预期子进程诊断。独立复核入口为 `editor_data`。图形编辑器和其他平台未运行，卡牌样例字符串数组元素类型与跨文件引用仍由宿主校验。

更新日期为 2026-12-05。**F056 事件监控与状态机监控已实现，待独立复核**。事件监控复用 Inspector 缓冲，容量 5 写入 7 条后保留 5 条并累计覆盖 2 条。过滤在暂停前生效，主题统计仍覆盖所有观测，速率由调用方时间戳驱动。状态机监控通过弱引用轮询两台真实状态机，读取成功转换、活动路径与帧诊断。直接返回的错误由调用方通过 `observe_result()` 传入。原机历史窗口为 32 条，覆盖和重复快照限制可恢复的转换范围。两个模型使用现有公开 API，需要调用方驱动，无新增外部依赖、宿主开关或存档变更。 [模型契约](features/F053-SPEC.md#f056-事件与状态机监控) · [F056 断言](../tests/unit/editor/editor_feed_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 执行 `--headless --path C:/dsh/gmgf --editor --import`，退出 0。接着执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`。`editor_feed` 实测 `52/0/0`，`all` 实测 `3931/0/0`，`compat` 实测 `10/0/0`，依次为通过、失败、跳过，退出码均为 0。`F056-A18-gates` 实测全量较 3800 增加 131 条，较 F055 记录增加 52 条。日志位于 `%TEMP%\gmgf-f056-*.log`。守卫拒绝夹具产生预期告警。独立复核入口为 `editor_feed`，图形编辑器与其他平台未验证。

更新日期为 2026-12-05。**F055 项目装配与依赖图已实现，待独立复核**。`GmgfAssemblyModel.assemble(profile)` 返回原生预检顺序与诊断，并汇总启用服务提供者、重复服务、未满足依赖及必需能力缺口。`GmgfDependencyGraphModel.build(profile)` 返回节点、从提供者到消费者的边、层级、环路径与预检错误。真实卡牌 Profile 的 9 个启用模块形成 7 条边和 2 层，双节点环、自依赖、禁用覆盖和无效 Profile 均有夹具断言。模型使用既有 Profile 启用覆盖与公开清单，沿用当前资源格式和运行时 API。 [模型契约](features/F053-SPEC.md#f055-项目装配与依赖图) · [F055 断言](../tests/unit/editor/editor_graph_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 执行 `--headless --path C:/dsh/gmgf --editor --import`，退出 0。用同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`editor_graph` 为 `43/0/0`，`all` 为 `3879/0/0`，`compat` 为 `10/0/0`，依次为通过、失败、跳过，三次退出码均为 0。`F055-A17-gates` 对实际输出校验通过，全量较指定基线 3800 多 79 条。日志位于 `%TEMP%\gmgf-f055-*.log`。全量日志包含 P1-03 与 P1-04 预期的子进程断言诊断。测试覆盖 Windows 无头模型和独立宿主，图形编辑器和其他平台未验证。独立复核入口为 `editor_graph`。

更新日期为 2026-12-05。**F054 Profile 读写已实现，待独立复核**。`GmgfProfileEditorModel` 提供 Profile 打开和保存、清单安装和卸载、启用覆盖编辑以及未知键查询。卡牌 Profile 只读打开后得到 9 个模块，首项为 `service.random.module`。加入测试清单后，真实依赖预检在禁用和清除覆盖时分别排入 9 和 10 个模块。往返保留 10 个模块的声明顺序、服务声明和覆盖项，71 个示例文件的哈希与修改时间一致。Profile 沿用已有资源格式，模块、宿主开关和外部依赖均沿用原有契约。 [编辑契约](features/F053-SPEC.md#f054-profile-编辑行为) · [F054 断言](../tests/unit/editor/editor_profile_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 运行 `--headless --path C:/dsh/gmgf --editor --import`，退出 0。用同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`editor_profile` 为 `36/0/0`，`all` 为 `3836/0/0`，`compat` 为 `10/0/0`，数字依次为通过、失败、跳过。三个套件均退出 0，`F054-A16-gates` 实测全量较 3800 基线多 36 条。坏文件夹具触发 Godot 预期的资源解析诊断，模型保留已加载内容。日志见 `%TEMP%\gmgf-f054-*.log`。验证覆盖 Windows 无头模型和独立宿主，图形编辑器与其他平台未验证。独立复核入口为 `editor_profile`。

更新日期为 2026-12-05。**F053 模块目录浏览已实现，全量验收受 F052 范围断言阻塞**。`GmgfModuleCatalogModel` 提供 `scan(project_root)`、`module_ids()` 和 `module_count()`。真实仓库从 54 条索引行读出 54 条记录，`doc_only=[]`，`dir_only` 在 `addons/gmgf/core/` 下发现 `ai`、`dependency`、`lifecycle` 和 `result`。扫描沿用 Godot 的原生文件与目录 API，由调用方触发，模型在每次扫描前清理旧 ID。已有宿主装配与存档可继续使用原有入口。 [目录比对契约](04-modules/MODULE_INDEX.md#f053-模块目录比对) · [F053 断言](../tests/unit/editor/editor_catalog_suite.gd)

Windows x64 build 26300，Godot `4.5.stable.official.876b29033`。使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe` 运行 `--headless --path C:/dsh/gmgf --editor --import`，退出 0。用同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`。`editor_catalog` 为 `pass=32 fail=0`，`compat` 为 `pass=10 fail=0`，两者退出 0。`all` 为 `pass=3798 fail=1`，较实测基线 `3767/0` 多通过 31 条，退出 1。各套件 `skip=0`。日志见 `%TEMP%\gmgf-f053-*.log`。验证覆盖无头模型、导入和独立宿主，其他平台未经验证。

唯一失败是 `F052-A12-addon-scope`。其 `git status` 检查将 Health 之外的所有 addon 工作区改动判红，包括 F053 的模型和 UID。下一次复核从 `editor_catalog` 开始。全量门禁需要项目负责人授权修正 F052 的历史改动范围检查，可参照 F050 校验对应交付差异的方式。 [F052 范围断言](../tests/unit/health/health_heal_suite.gd#L163)

更新日期为 2026-12-04。**F052 已实现治疗 API 与卡牌 Demo 接线，完整验收待处理**。`GmgfHealthComponent.heal(amount, source_id)` 在存活时按已提交上限裁剪，沿用 `HEALTH_CHANGED` 载荷和同步通知。卡牌 Demo 在原组件结算治疗，实测生命 `20 → 24`，已注册的订阅恰好收到一次带 `player` 来源的通知。本次 addon 改动限 `gameplay/health/`。现有 `carddemo` 仍调用旧的组件重建入口，并断言治疗应销毁原组件及本次工作区无 addon 改动。这三处与 F052 验收冲突，涉及任务单允许范围之外的测试文件。 [生命契约](../addons/gmgf/gameplay/health/README.md) · [F052 断言](../tests/unit/health/health_heal_suite.gd)

Windows x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`。`health_heal` 实测 `pass=30 fail=0`，`compat` 实测 `pass=10 fail=0`，均退出 0。`all` 实测 `pass=3764 fail=3`，通过数量较 3737 多 27。`carddemo` 实测 `pass=72 fail=3`。两者均退出 1，失败来自上述三处冲突。各套件 `skip=0`。验证覆盖 Windows 无头运行，图形窗口与其他平台未执行。

更新日期为 2026-12-04。**F050 卡牌 Demo 已实现，待独立复核**。Demo 通过 Profile 装配 CardKit 和生命、属性组件，开局由 `draw_for()` 为双方发牌。规则数值来自 JSON，窗口状态来自真实组件。同种子复跑的 13 条战报逐条相同，实测打击使敌方生命从 30 降至 24，治疗使己方生命从 28 恢复到上限 30。窗口截图覆盖开局、第 2 回合和第 3 回合胜利，视口鼠标事件验证置灰出牌与重开。Windows 11 build 26300、Godot `4.5.stable.official.876b29033` 实测 `carddemo 75/0`、`all 3737/0`、`compat 10/0`，三个套件均为 `skip=0`，退出 0。全量较 3662 增加 75，`addons/` 差异检查为空。复核入口为 `carddemo` 套件及窗口截图。 [F050 验收证据](evidence/carddemo/README.md)

更新日期为 2026-12-04。**F048 StrategyKit 已实现，全量与兼容门禁通过**。宿主通过 Profile 装载 `kit.strategykit.module` 并解析 `kit.strategykit`。会话复用 F028 回合管理与 Godot 四向寻路，由宿主提供单位、地形和每步费用。F039 场景生成与 F042 决策通过宿主组合验证。行动点验收实测余额 5 时拒绝费用 6 的移动，费用 4 的移动提交后余额为 1，恰好支付时余额为 0。阻挡验收实测绕墙 7 步，封住唯一缺口后预览为空且移动返回 `no_path`，解除后恢复原路径。单位占用也阻挡路径，移开后重新连通。Profile 可禁用，停机撤销服务并释放会话状态。既有 API、通知及存档协议兼容。 [StrategyKit 契约](../addons/gmgf/kits/strategykit/README.md) · [复核断言](../tests/integration/strategykit/strategy_kit_suite.gd)

Windows 11 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。`--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 为 `pass=3633`，较指定参照 3536 增加 97 条，较改动前实测 3596 增加 37 条。`compat` 为 `pass=10`，`strategykit` 为 `pass=37`。三套件均为 `fail=0 skip=0`，退出 0。全量日志与改动前的五条探针及守卫诊断一致。本次验证覆盖 Windows 无头运行与独立兼容宿主，真实图形窗口、其他平台与宿主持久化未验证。独立复核入口为 `strategykit`。

更新日期为 2026-12-04。**F047 CultivationKit 已实现，全量与兼容门禁通过**。宿主通过 Profile 装载 `kit.cultivationkit.module`，解析 `kit.cultivationkit`，并提供 `service.time` 与 `service.random`。`F047-A1-breakthrough-success` 实测累计 10 点修为后进入下一境界，修为归零。`F047-A1-breakthrough-failure` 实测失败后境界停留在原处，修为从 20 降到 13，补足 7 点后重试成功。`F047-A2-modifier-sources` 实测基础属性 10.0，灵根提供 +3.0，功法提供 +4.0，派生值为 17.0。停机撤销服务并释放会话持有的依赖引用。Profile 可禁用，既有 API、通知与存档协议兼容。会话使用一个灵根和一门功法，宿主管理配置与持久化。 [CultivationKit 契约](../addons/gmgf/kits/cultivationkit/README.md) · [复核断言](../tests/integration/cultivationkit/cultivation_kit_suite.gd)

Windows 11 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。`--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 为 `pass=3596`，较指定参照 3536 增加 60 条，较改动前实测 3561 增加 35 条。`compat` 为 `pass=10`，`cultivationkit` 为 `pass=35`。三套件均为 `fail=0 skip=0`，退出 0。全量日志复现基线的五条探针及守卫诊断。验证覆盖 Windows 无头运行与独立兼容宿主，真实游戏场景、宿主持久化与其他平台未执行。独立复核入口为 `cultivationkit`。

更新日期为 2026-12-04。**F045 RoguelikeKit 已实现，全量与兼容门禁通过，待独立复核**。宿主通过 Profile 装载 `kit.roguelikekit.module` 并解析 `kit.roguelikekit`。会话复用随机服务、F033 掉落表及宿主的 F034 钱包。`F045-A1-full-run` 实测依次进入 `vault`、`archive`、`gallery`，选择数量为 `[4, 2, 3]` 的三份奖励后完成结算。`F045-A2-growth-conversion` 实测成长点为 `[8, 12, 18]`，按每 4 点兑换一份得到 4 份局外资源，钱包余额由 7 增至 11。钱包拒绝时保留本局成长，允许重试。停机撤销服务，清空会话并释放随机服务引用。Profile 可禁用，既有组件 API、通知及存档协议兼容。 [RoguelikeKit 契约](../addons/gmgf/kits/roguelikekit/README.md) · [复核断言](../tests/integration/roguelikekit/roguelike_kit_suite.gd)

Windows 11 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。`--headless --path C:/dsh/gmgf --editor --import` 退出 0。使用 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 实测 `all` 为 `pass=3561`，较指定基线 3536 增加 25 条，`compat` 为 `pass=10`，`roguelikekit` 为 `pass=25`。三套件均为 `fail=0 skip=0` 且退出 0。全量日志包含已有的五条探针及守卫诊断。验证覆盖 Windows 无头运行和独立兼容宿主，真实房间场景、跨平台及宿主持久化未执行。独立复核入口为 `roguelikekit`。

更新日期为 2026-12-04。**F046 SurvivalKit 已实现，全量与兼容门禁通过**。宿主通过 Profile 装载 `kit.survivalkit.module`，解析 `kit.survivalkit`，并显式推进 `service.time`。`F046-A1-hunger-consequence` 实测饱食度为 `[8.0, 6.0, 1.0, 0.0]`，归零时建造返回 `starving` 且原材料保留，进食后恢复建造。`F046-A2-gather-craft` 实测从 F039 资源点采集后，同一背包中的纤维和建造物品由 `[3, 0]` 变为 `[1, 2]`。建造进一步消耗一件产物。宿主提供采集产出、天气和物品判定，并管理资源点及场景。停机撤销服务，清空旧会话并释放时钟引用。Profile 可禁用，既有组件 API、通知和存档协议兼容。 [SurvivalKit 契约](../addons/gmgf/kits/survivalkit/README.md) · [复核断言](../tests/integration/survivalkit/survival_kit_suite.gd)

Windows 11 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。`--headless --path C:/dsh/gmgf --editor --import` 退出 0。使用 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 实测 `all` 为 `pass=3536`，较指定参照 3441 多 95 条，较改动前实测 3505 多 31 条。`compat` 为 `pass=10`，`survivalkit` 为 `pass=31`。三套件均为 `fail=0 skip=0` 且退出 0。全量日志复现改动前的五条探针及守卫诊断。验证覆盖 Windows 无头运行及独立兼容宿主，未运行真实游戏场景或其他平台。独立复核入口为 `survivalkit`。

更新日期为 2026-12-04。**F044 已实现，全量与兼容门禁通过**。宿主通过 Profile 装载 `kit.rpgkit.module` 并解析 `kit.rpgkit`。单角色会话组合装备、成长、技能和任务，复用共享属性集和宿主的 `service.time`。实测 `F044-A1-chain` 穿戴 `sabre` 后属性为 `14.0`，升级至 2 级后为 `17.0`，技能施放成功，目标进度为 `[1, 1]`，任务已交付。`F044-A2-unload` 实测停机诊断为 0，RPGKit 与时间服务均解析不到，时间服务登记表为空。旧会话拒绝写入，已释放的会话及时钟弱引用均失效。技能以等级作门槛，任务事实与奖励由宿主管理。现有组件 API、通知及存档协议兼容。 [RPGKit 契约](../addons/gmgf/kits/rpgkit/README.md) · [复核断言](../tests/integration/rpgkit/rpg_kit_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。`--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 为 `pass=3505`，比指定参照 3441 多 64 条，比 F043 记录多 30 条。`compat` 为 `pass=10`，`rpgkit` 为 `pass=30`。三套件均为 `fail=0 skip=0` 且退出 0。全量日志复现已有的五条探针及守卫诊断。验证覆盖 Windows 无头运行与独立兼容宿主，图形界面和其他平台未执行。独立复核入口为 `rpgkit`。

更新日期为 2026-12-04。**F043 已实现，全量与兼容门禁通过**。宿主通过 Profile 装载 `kit.cardkit.module`，从启动入口解析 `kit.cardkit`。CardKit 使用现有随机和时间服务，组合 F029 牌堆、F028 回合、F027 技能和 F026 效果。`F043-A1` 实测抽到 `strike`，出牌后手牌为 0、弃牌为 1、余额为 1、技能冷却为 1 秒。结算后目标有 1 层效果，双方结束回合后进入第 2 轮。`F043-A2` 实测省略或禁用 CardKit 时构造次数均为 0。省略、禁用和启用三种装配的随机抽样均为 28，游戏时间均推进至 0.75 秒。关闭时取消自有计时器并释放会话引用。现有 API、事件和存档协议兼容。 [CardKit 契约](../addons/gmgf/kits/cardkit/README.md) · [复核断言](../tests/integration/cardkit/card_kit_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。`--headless --path C:/dsh/gmgf --editor --import` 退出 0。`--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 的 `all` 为 `pass=3475`，比 3441 多 34 条。`compat` 为 `pass=10`，`cardkit` 为 `pass=34`。三个套件均为 `fail=0 skip=0` 且退出 0。全量日志复现了基线的五条探针及守卫诊断。验证覆盖 Windows 无头运行与独立兼容宿主。图形界面和其他平台未执行，复核入口为 `cardkit`。

更新日期为 2026-12-04。**F042 已实现，全量与兼容门禁通过**。宿主按需创建 `GmgfAiDecision`，装配既有行为树并传入感知数据和整数微秒时间。`F042-A1` 实测宿主目标改为 `second` 后，运行中的分支两次读取的目标均为 `first`。`F042-A2` 实测到期前 1 微秒返回空值，叶子调用记录保持 `[1]`。`F042-A3` 实测在 `100`、`101`、`110` 微秒的记录经序列化恢复为 `RUNNING`、`SUCCESS(first)`、`FAILURE`。宿主保管回放记录。释放后树节点和回调捕获对象的弱引用均失效。新增依赖为既有 `GmgfBehaviorTree`、`GmgfResult` 和 Godot `RefCounted`，兼容已有 API、事件和存档协议。 [AI 决策契约](../addons/gmgf/gameplay/ai/README.md) · [复核断言](../tests/unit/ai/ai_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 为 `pass=3441`，较实测基线 3413 增加 28 条，较任务参照 3354 增加 87 条。`compat` 为 `pass=10`，`ai` 为 `pass=28`。三套件均为 `fail=0 skip=0` 且退出 0。全量日志复现基线中的五条探针及守卫诊断。验证覆盖 Windows 无头运行与独立兼容宿主。真实游戏接线及其他平台未验证，复核入口为 `ai`。

更新日期为 2026-12-04。**F041 已实现，全量与兼容门禁通过**。宿主按需启用 `GmgfFaction`，注入 F020 标签注册表并提供关系值上下限。`F041-A1` 实测 A→B 为 `-23`、B→A 为 `37`。`F041-A2` 实测输入 `[-500, 500]` 钳制为 `[-40, 70]`。`F041-A3` 以 `-10` 为阈值，关系 `[-11, -10, -9, -11]` 对应敌对判定 `[true, false, false, true]`。释放清空关系并解除注册表引用。新增 API 可独立接入，兼容现有事件与存档协议。 [阵营契约](../addons/gmgf/gameplay/faction/README.md) · [复核断言](../tests/unit/faction/faction_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 为 `pass=3413`，较工作区基线 3386 增加 27 条，较任务参照 3354 增加 59 条。`compat` 为 `pass=10`，`faction` 为 `pass=27`。三套件均为 `fail=0 skip=0` 且退出 0。全量日志复现基线的五条探针及守卫诊断。验证覆盖 Windows 无头运行和独立兼容宿主，其他平台未运行。复核入口为 `faction`。

更新日期为 2026-12-04。**F040 已实现，全量与兼容门禁通过**。宿主为每个统计所有者按需创建 `GmgfAchievement`，配置阈值定义，并显式录入正整数增量。`F040-A1` 实测计数到 `5` 时解锁，继续加到 `6` 后仍只有一次通知。`F040-A2` 实测计数 `4` 时保持锁定且通知为 `0`。`F040-A3` 恢复计数 `[5, 2]` 并清除目标实例中快照未包含的旧计数，恢复时通知为 `0`。`dispose()` 解除信号连接并清空状态。宿主可通过 F005 转发通知，现有事件及存档协议兼容。 [成就契约](../addons/gmgf/gameplay/achievement/README.md) · [复核断言](../tests/unit/achievement/achievement_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 为 `pass=3386`（比 3354 多 32），`compat` 为 `pass=10`，`achievement` 为 `pass=32`。三套件均为 `fail=0 skip=0` 且退出 0。全量日志包含已有的五条探针及守卫诊断。验证覆盖 Windows 无头运行，其他平台未执行。复核入口为 `achievement`。

更新日期为 2026-12-04。**F039 已实现，全量与兼容门禁通过**。宿主为每轮遭遇创建 `GmgfSpawn`，传入波次场景、数量、开始前的等待时间和在场总上限。宿主显式推进整数微秒时间，并接管返回的场景节点。`F039-A1` 实测首波分批生成 `3 + 1` 个单位，在场峰值为 `3`。`F039-A2` 实测距下一波到期还差 `1` 微秒时生成 `0` 个单位，到期时生成 `1` 个。`F039-A3` 实测 `3/3` 波发完即进入 `COMPLETED`，此时仍有 `4` 个单位在场。`dispose()` 清空资源引用和进度。组件由宿主按需启用，使用原生 `PackedScene` 和现有 `GmgfResult`，既有 API、事件和存档协议兼容。 [生成契约](../addons/gmgf/gameplay/spawn/README.md) · [复核断言](../tests/unit/spawn/spawn_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 通过 `3354` 条，较改动前实测 `3319` 新增 `35` 条，较任务参照 `3264` 多 `90` 条。`compat` 通过 `10` 条，`spawn` 通过 `35` 条。三套件均为 `fail=0 skip=0` 且退出 0。全量日志的五条探针及守卫诊断与基线一致。复核入口为 `spawn`。图形场景中的单位放置和其他平台未验证。

更新日期为 2026-12-04。**F038 已实现，全量与兼容门禁通过**。宿主按需调用 `GmgfCrafting.craft(recipe, inventory)`，显式传入配方和 F030 背包。`F038-A1` 实测两种材料和产物的库存从 `[7, 3, 1]` 变为 `[5, 2, 3]`。`F038-A2` 实测拒绝缺料请求并报告 `{alpha: 1, beta: 1}`，背包保持原样。`F038-A3` 实测三次制作均返回 `{product: 2}`，库存变化均为 `[-2, -1, 2]`。入库失败时恢复原槽位顺序。调用结束后不保留配方或背包引用。新增入口可由宿主独立接入，既有 API、事件与存档协议兼容。 [制作契约](../addons/gmgf/gameplay/crafting/README.md) · [复核断言](../tests/unit/crafting/crafting_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 通过 3319 条，较实测基线 3288 新增 31 条，较指定参照 3264 多 55 条。`compat` 通过 10 条，`crafting` 通过 31 条。三套件均为 0 失败、0 跳过且退出 0。全量日志复现基线探针诊断。复核入口为 `crafting`，验证覆盖 Windows 无头运行和独立兼容宿主。图形界面和其他平台未验证。

更新日期为 2026-12-04。**F034 重开修复已通过全量与兼容门禁**。钱包和技能的费用检查改按 ID 的文本字典序。`F034-D1` 实测反序请求 `{beta: 1, alpha: 7}` 返回 `货币 alpha 需要 7，余额 6`。`F034-D2` 至 `F034-D4` 覆盖三币种的六种请求顺序，验证首项失败、整笔余额保留和补足后的精确扣款。`F034-D5` 和 `F034-D6` 验证技能的首项余额不足和首项无效消耗。`F034-D9` 在修复前命中两处直接排序，修复后扫描 103 个脚本，命中 0 处。对外签名、功能开关、依赖、事件和存档协议兼容。 [货币契约](../addons/gmgf/gameplay/currency/README.md) · [技能契约](../addons/gmgf/gameplay/ability/README.md) · [源码扫描](../tests/unit/currency/currency_source_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`all` 通过 3288 条（较实测基线 3264 新增 24 条），`compat` 通过 10 条，`currency` 通过 51 条，`currency_source` 通过 3 条，`ability` 通过 39 条。各套件均为 0 失败、0 跳过且退出 0。复核入口为 `currency` 和 `currency_source`。验证覆盖 Windows 无头运行，图形交互和其他平台未验证。源码扫描覆盖显式类型声明与同文件中同名接收者的直接调用。

更新日期为 2026-12-04。**F037 已实现，全量与兼容门禁通过**。宿主按需创建 `GmgfDialogue`，传入对话定义、F015 本地化服务及当前条件值。`F037-A1` 实测选择 `ask` 后从 `entry` 推进到 `details`。`F037-A2` 实测条件为假或缺失时选项为 `[ask, skip]`，为真时为 `[ask, access, skip]`。`F037-A3` 实测选择 `finish` 后会话关闭，节点 ID、台词和选项清空。正常关闭和 `dispose()` 都解除对图和本地化服务的引用。新增 API 可由宿主独立接入，兼容现有调用、事件和存档协议。 [对话契约](../addons/gmgf/gameplay/dialogue/README.md) · [复核断言](../tests/unit/dialogue/dialogue_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`dialogue` 通过 33 条，`all` 通过 3264 条（较改动前实测 3231 多 33 条，较指定参照 3155 多 109 条），`compat` 通过 10 条。三套件均为 0 失败、0 跳过且退出 0。全量日志中的诊断与改动前一致。验证覆盖 Windows 无头运行与独立兼容宿主，图形交互和其他平台未验证。复核入口为 `dialogue` 套件。

更新日期为 2026-12-04。**F036 已实现，全量与兼容门禁通过，待独立复核**。宿主按需创建 `GmgfShop`，为每种商品登记同币种的买入价、卖出价及初始库存，并逐笔传入顾客的背包和钱包。`F036-A1` 实测库存 `6 → 4`、余额 `30 → 16`、背包数量 `1 → 3`。`F036-A2` 请求买入 2 件时库存仅 1 件，返回 `insufficient_stock`，库存、余额和背包数量保持 `[1, 30, 0]`。`F036-A3` 实测库存 `6 → 8`、余额 `30 → 36`、背包数量 `3 → 1`。背包拒绝时钱包恢复原余额。释放清空报价与库存。既有 API、事件和存档协议兼容。 [商店契约](../addons/gmgf/gameplay/shop/README.md) · [复核断言](../tests/unit/shop/shop_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`shop` 通过 37 条，`all` 通过 3231 条（较指定参照 3155 多 76 条，较改动前实测 3194 多 37 条），`compat` 通过 10 条。各套件均为 0 失败、0 跳过且退出 0。全量日志包含既有探针诊断。验证范围为 Windows 无头运行。独立复核入口为 `shop` 的 F036-A1 至 F036-A3。

更新日期为 2026-12-04。**F035 已实现，全量与兼容门禁通过，待独立复核**。宿主按需为每位所有者创建 `GmgfQuest` 并转发带稳定 ID 的领域事实。`F035-A1` 实测最终进度 `[3, 1]` 时状态从 `ACTIVE` 转为 `COMPLETED`，监听器读到已提交结果。`F035-A2` 实测同一事实经总线以序号 `1` 和 `2` 投递，进度保持 `[2, 2]`。`F035-A3` 实测重复任务重置后从 `COMPLETED` 回到 `AVAILABLE`，进度从 `[3, 1]` 归零为 `[0, 0]`，且可再次接取和完成。释放清空目标、已计数事件 ID 和信号连接。组件的启用与接线由宿主决定，既有事件与存档协议兼容。 [任务契约](../addons/gmgf/gameplay/quest/README.md) · [复核断言](../tests/unit/quest/quest_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，版本为 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`quest` 通过 39 条，`all` 通过 3194 条（基线 3155，增加 39 条），`compat` 通过 10 条，均为 0 失败、0 跳过且退出 0。全量日志包含既有探针诊断。验证范围为 Windows 无头运行，独立复核入口为 `quest` 的 F035-A1 至 F035-A3。

更新日期为 2026-12-03。**F034 已实现，全量与兼容门禁通过**。`gameplay.currency` 由宿主为每个所有者按需创建钱包并登记币种，余额以币种最小单位独立记账。`F034-A1` 实测支付 8 时余额 7 保持原值。`F034-A2` 实测 `beta` 余额 2、应付 3 时，`alpha`、`beta`、`gamma` 的余额仍为 `[10, 2, 30]`。`F034-A3` 实测补足后支付 `[4, 3]`，三项余额从 `[10, 3, 30]` 变为 `[6, 0, 30]`。钱包释放时清空余额和登记，弱引用验证共享定义未被钱包持有。新增运行时 API 兼容既有调用和存档。 [货币契约](../addons/gmgf/gameplay/currency/README.md) · [复核断言](../tests/unit/currency/currency_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，引擎版本为 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`currency` 通过 32 条，`all` 通过 3155 条（较实测基线 3123 多 32），`compat` 通过 10 条。套件均为 0 失败、0 跳过且退出 0。全量日志复现基线中的探针及守卫诊断。验证覆盖 Windows 无头运行，复核入口为 `currency` 的 F034-A1 至 F034-A3。

更新日期为 2026-12-03。**F033 已实现，全量与兼容门禁通过**。`gameplay.loot` 由宿主按需创建，配置使用物品定义并注入确定性随机流。`F033-A1` 两次都返回 `kept` 的两条必掉奖励，数量分别为 `3` 和 `2`。`F033-A2` 两个种子为 `314159` 的随机流在推进一次后抽出相同的 8 组完整奖励，恢复快照后重放结果一致。`F033-A3` 空表配置成功，连续两次返回 `[]` 并保留随机快照。释放时解除随机流引用，弱引用验证通过。宿主负责发放奖励。新增接口兼容既有调用与存档。 [掉落契约](../addons/gmgf/gameplay/loot/README.md) · [复核断言](../tests/unit/loot/loot_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，引擎版本为 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`loot` 通过 32 条，`all` 通过 3123 条（比任务参照 3021 多 102），`compat` 通过 10 条。套件均为 0 失败、0 跳过且退出 0。全量日志包含既有探针及守卫诊断。验证覆盖 Windows 无头运行，复核入口为 `loot` 的 `F033-A1` 至 `F033-A3`。

更新日期为 2026-12-03。**F032 已实现，全量与兼容门禁通过**。`gameplay.progression` 由宿主按需创建并提供累计经验曲线，可注入同一所有者的属性集应用各级成长。F032-A1 实测发放 `70` 经验后从 1 级升到 4 级，事件依次为 `[2, 3, 4]`。F032-A2 实测满级时经验截断为 `11`，再次发放后仍为 `11`。F032-A3 实测可查询第 2 级的 `guard` 从 `5.0` 变为 `3.0`、`power` 从 `20.0` 变为 `26.0`，以及第 4 级 `power` 从 `26.0` 钳制到 `100.0`。释放会移除组件自身的加成和订阅，属性集及订阅回调捕获对象的弱引用均失效。新增接口兼容既有调用与存档。 [成长契约](../addons/gmgf/gameplay/progression/README.md) · [复核断言](../tests/unit/progression/progression_suite.gd)

Windows 11 x64 build 26300 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe`，引擎版本为 `4.5.stable.official.876b29033`。执行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`progression` 通过 33 条，`all` 通过 3091 条（比工作区基线 3058 多 33，比任务参照 3021 多 70），`compat` 通过 10 条。套件均为 0 失败、0 跳过且退出 0。全量复现基线探针诊断。验证覆盖 Windows 无头环境。独立复核入口为 `progression` 套件的 F032-A1 至 A3。

更新日期为 2026-12-03。**F029 已实现，全量与兼容门禁通过**。`gameplay.card` 提供卡牌定义、独立卡牌实例和单所有者的牌库、手牌与弃牌堆，由宿主按需创建并注入 `GmgfRandomService`。F029-A1 实测从末尾抽出顶部的 `shared`，牌库 `3 → 2`。F029-A2 实测两种策略均返回 `null`，默认策略保留弃牌，回洗策略补入 2 张后等待下一次抽牌。F029-A3 实测种子 `314159` 的两组洗牌均为 `[b, c, a, g, e, f, d, h]`。释放时清空三堆和随机服务引用，弱引用验证通过。新增运行时接口兼容既有调用与存档。 [卡牌契约](../addons/gmgf/gameplay/card/README.md) · [复核断言](../tests/unit/card/card_suite.gd)

Windows 11 x64 build 26300／Godot `4.5.stable.official.876b29033` 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 导入退出 0。以同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`card` 通过 37 条，`all` 通过 3058 条（基线 3021，增加 37 条），`compat` 通过 10 条，均为 0 失败、0 跳过且退出 0。全量日志包含既有探针和守卫诊断。验证覆盖 Windows 无头运行。独立复核入口为 `card` 的 F029-A1 至 A3。

更新日期为 2026-12-03。**F028 已实现，全量与兼容门禁通过**。`gameplay.turn` 由宿主按需创建并配置单场对局的参与者顺序，支持常规回合、跳过、额外回合、同步插入行动和轮次查询。F028-A1 实测常规末位结束后回到 `first`，轮次 `1 → 2`。F028-A2 实测跳过首位和末位都保留轮次 `1`。F028-A3 实测 `insert_a`、`insert_b` 按入队顺序在当前回合退出之后、下一个回合就绪之前执行。宿主停用时调用 `dispose()`，取消待执行工作并释放行动引用。组件可独立运行，兼容现有调用与存档。 [回合契约](../addons/gmgf/gameplay/turn/README.md) · [复核断言](../tests/unit/turn/turn_suite.gd)

Windows 11 x64 build 26300／Godot `4.5.stable.official.876b29033` 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 导入退出 0。以同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`turn` 通过 36 条，`all` 通过 3021 条（比实测基线 2985 多 36，比要求参照的 2911 多 110），`compat` 通过 10 条。三项均为 0 失败、0 跳过、退出 0。全量日志重现已有探针及守卫诊断。验证覆盖 Windows 无头执行，其他平台和图形模式未运行。独立复核入口为 `turn` 的 F028-A1 至 A3。

更新日期为 2026-12-03。**F027 已实现，全量与兼容门禁通过**。`gameplay.ability` 提供每个施放者独立的整数余额和冷却，显式注入游戏时钟和可选目标校验器。F027-A1 冷却拒绝时返回 `cooldown` 和 `2.5` 秒。F027-A2 非法目标返回 `invalid_target`，两项余额保持 `8` 和 `5`。F027-A3 成功后两项余额从 `11` 和 `2` 降到 `8` 和 `0`，冷却为 `6.0` 秒。宿主按需创建组件，并在停用时释放余额、冷却和依赖引用。宿主在收到成功结果后调用伤害或效果逻辑。新增接口只使用运行时状态，兼容既有调用和存档。 [技能契约](../addons/gmgf/gameplay/ability/README.md) · [复核断言](../tests/unit/ability/ability_suite.gd)

Windows x64 build 26300／Godot `4.5.stable.official.876b29033` 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 导入退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`ability` 通过 37 条，`all` 通过 2985 条（比工作区基线 2948 多 37，比要求的 2911 多 74），`compat` 通过 10 条。三项均为 0 失败、0 跳过、退出 0。全量日志重现已有探针输出。验证覆盖 Windows 无头执行，独立复核入口为 `ability` 的 F027-A1 至 A3。

更新日期为 2026-12-03。**F049 已实现，全量与兼容门禁通过**。属性集、生命组件、伤害管线和效果容器新增 `bind_events(bus)`，由宿主在装配时注入共享总线，缺省继续使用私有总线。共享总线实测收到属性变化、生命变化、死亡、伤害结算和效果结束，统一编号为 1 至 5。组件释放后，四组订阅捕获的弱引用均失效，宿主和另一属性集仍可收取事件。注入 `null` 返回 `ERR_INVALID_PARAMETER`，注入已关闭的总线返回 `ERR_UNAVAILABLE`。总线新增按发布者订阅和关闭接口。原有结算、事件载荷与存档契约兼容。 [注入契约](../addons/gmgf/gameplay/event_bus_injection/README.md) · [复核断言](../tests/integration/event_bus_injection/event_bus_injection_suite.gd)

Windows x64 build 26300／Godot `4.5.stable.official.876b29033` 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 导入退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all` 和 `--suite=compat`，实测 `all` 通过 2948 条（基线 2911 条，新增 37 条），`compat` 通过 10 条，均为 0 失败、0 跳过、退出 0。全量日志重现基线中的探针错误输出。当前验证覆盖 Windows 无头运行，复核入口为 `event_bus_injection` 的 F049-A1 至 A4。

更新日期为 2026-12-03。**F031 已实现，待独立复核**。`gameplay.equipment` 复用物品定义和属性修改器，为单个所有者提供类型化槽位、穿脱及同槽替换，操作返回旧装备、新装备和受影响属性的前后值。F031-A1 实测类型不符返回 `slot_type_mismatch`，已穿戴的 `first` 及属性值 `13.0` 得以保留。F031-A2 实测穿戴时两项属性从 `20.0 → 26.0` 和 `5.0 → 3.0`，脱下后恢复为 `20.0` 和 `5.0`。F031-A3 实测槽位从 `first` 换为 `second`，旧装备专属加成被移除，另一槽位加成保留。由调用方选择启用组件并负责背包转移。组件释放会移除自身加成并清理属性集引用。代码新增两个公开类型，复用既有依赖和接口，兼容既有调用及存档。 [装备契约](../addons/gmgf/gameplay/equipment/README.md) · [复核断言](../tests/unit/equipment/equipment_suite.gd)

Windows 11 x64／Godot `4.5.stable.official.876b29033` 运行 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 退出 0。以同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`equipment` 通过 32 条，`all` 通过 2911 条（比改动前的 2879 多 32 条，比要求的 2802 多 109 条），`compat` 通过 10 条。三个套件均为 0 失败、0 跳过且退出 0。`all` 重现了改动前的探针错误输出。验证覆盖 Windows 无头环境。独立复核入口为 `equipment` 套件的 F031-A1 至 A3。

更新日期为 2026-12-03。**F026 已实现，待独立复核**。`gameplay.effect` 为单个实体维护持续效果，显式注入 `GmgfTimeService`，到期先移除再发布 `effect_ended`。F026-A1 实测同一效果 ID 和来源 ID 合并为 1 项、2 层、1 个计时器。F026-A2 实测到期后效果和计时器各剩 0，结束事件为 1 条。F026-A3 实测暂停前后剩余时间均为 4.0 秒。同源重挂会增加一层至上限并刷新整项时长。启用由调用方按需创建容器，释放后自有计时器、时钟及订阅引用均清除。新增 API 和事件兼容既有调用与存档。 [效果契约](../addons/gmgf/gameplay/effect/README.md) · [复核断言](../tests/unit/effect/effect_suite.gd)

Windows 11 x64／Godot `4.5.stable.official.876b29033` 运行 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 退出 0。以同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`effect` 通过 37 条，`all` 通过 2879 条（比改动前的 2842 多 37 条，比要求的 2802 多 77 条），`compat` 通过 10 条。三项均为 0 失败、0 跳过且退出 0。`all` 重现了改动前已有的探针错误输出。其他平台及图形模式未验证。独立复核入口为 `effect` 套件的 F026-A1 至 A3。

更新日期为 2026-12-03。**F025 已实现，待独立复核**。`gameplay.combat` 通过 `GmgfDamagePipeline.resolve` 依次判定命中、计算伤害、修正和应用。相同输入得到相同快照。四个阶段分别拦截时均返回对应原因，目标生命保持 `20.0`。成功结果事件实测包含命中 `true`、计算值 `10.0`、修正值 `5.0` 和生命值 `20.0 → 15.0`。命中输入和可选规则由调用方提供，新增 API 和事件复用生命组件及域内事件总线，兼容既有调用和存档。 [战斗契约](04-modules/COMBAT_SPEC.md) · [复核断言](../tests/unit/combat/combat_suite.gd)

Windows x64／Godot `4.5.stable.official.876b29033` 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 导入退出 0。以同一引擎执行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`combat` 通过 40 条，`all` 通过 2842 条（比改动前的 2802 多 40 条），`compat` 通过 10 条。三项均为 0 失败、0 跳过且退出 0。`all` 重现了改动前已有的探针错误输出。验证覆盖 Windows 无头环境。独立复核入口为 `combat` 套件的 F025-A1 至 A3。

更新日期为 2026-12-03。**F030 已实现，待独立复核**。`gameplay.inventory` 提供按槽位计容量的物品容器、按定义堆叠的整笔添加与移除、查询副本与实例释放。F030-A1 实测需要 3 个槽位、空闲 2 个时返回 `capacity_exceeded`，库存保持 0 格。F030-A2 实测堆叠上限 5，继续放入后占 2 格，数量为 `[5, 2]`。F030-A3 实测移除不存在的物品返回 `item_not_found`，库存保持原值。配置由调用方提供，新增依赖为既有核心结果类型，公开 API 为容器与物品定义，兼容既有调用及存档。 [容器契约](../addons/gmgf/gameplay/inventory/README.md) · [复核断言](../tests/unit/inventory/inventory_suite.gd)

Windows x64／Godot `4.5.stable.official.876b29033` 使用 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf --editor --import` 导入退出 0。以同一引擎运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`inventory` 通过 35 条，`all` 通过 2802 条（比本次改动前的 2767 多 35 条，比要求的 2722 多 80 条），`compat` 通过 10 条。三项均 0 失败、0 跳过且退出 0。`all` 重现了改动前已有的探针错误输出。其他平台和图形模式未验证。独立复核入口为 `inventory` 套件的 F030-A1 至 A3。

更新日期为 2026-12-03。**F024 已实现，待独立复核**。`gameplay.health` 提供属性上限同步、扣血、死亡与复活，并在提交后发布带来源 ID 的事件。F024-A1 至 A3 实测归零时死亡事件 1 次、死后继续扣血新增事件 0 条、复活后生命值 `6.25` 且死亡标记为 `false`。释放时属性集与订阅捕获对象的弱引用由有效转为失效。Windows x64／Godot `4.5.stable.official.876b29033` 无头导入退出 0。以 `C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 复测，`health` 通过 45 条，`all` 通过 2767 条（比改动前 2722 多 45 条，比要求的 2692 多 75 条），`compat` 通过 10 条。三项均为 0 失败、0 跳过且退出 0。其他平台和图形模式未验证。 [生命契约](../addons/gmgf/gameplay/health/README.md) · [复核断言](../tests/unit/health/health_suite.gd)

更新日期为 2026-12-03。**F022 已实现，待独立复核**。`core.capability` 在宿主调用工厂前校验已启用模块的能力声明。必需缺口实测 3 条，工厂调用 0 次。可选缺口实测警告 1 条，宿主成功发布入口，停止后两个实例的弱引用均失效。Windows x64／Godot `4.5.stable.official.876b29033` 运行 `--headless --path C:/dsh/gmgf --editor --import` 退出 0。使用 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，改动前 `all` 为 2692 条，独立 `capability` 尚无注册。改动后三项均退出 0，输出 `SUMMARY suite=capability pass=30 fail=0 skip=0`、`SUMMARY suite=all pass=2722 fail=0 skip=0` 和 `SUMMARY suite=compat pass=10 fail=0 skip=0`。验证覆盖 Windows 无头环境。独立复核入口为 `capability` 套件的 F022-A1 与 F022-A2。 [F022 能力契约](04-modules/CORE_SPEC.md#f022-能力声明与匹配)

更新日期为 2026-12-03。**F023 已实现，待独立复核**。`gameplay.attribute` 提供有上下限的基础值、确定性修改器、计算轨迹、值快照和提交后通知。Windows x64／Godot `4.5.stable.official.876b29033` 无头导入退出 0。以 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>` 执行，`attribute` 通过 45 条，`all` 通过 2692 条（比要求的基线 2586 多 106 条，比本次改动前多 45 条），`compat` 通过 10 条，三项均为 0 失败、0 跳过且退出 0。释放断言实测订阅者捕获引用 `before=true after=false`。其他平台和图形模式未验证。复核入口为 `attribute` 套件及 F023-A1 至 A4。 [F023 契约与断言入口](04-modules/ATTRIBUTE_SPEC.md)

更新日期为 2026-12-03。**F021 已实现，待独立复核**。`core.scheduler` 提供按游戏时间执行的单次和周期任务、暂停恢复及取消。Windows x64／Godot `4.5.stable.official.876b29033` 无头导入退出 0，运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`scheduler` 通过 30 条，`all` 通过 2647 条（比要求的基线 2586 多 61 条，比 F020 多 30 条），`compat` 通过 10 条，均为 0 失败、0 跳过且退出 0。释放实测回调捕获引用 `before=true after=false`。其他平台和图形模式未验证。复核入口为 `scheduler` 套件及 F021-A1 至 A3 断言。 [F021 契约与断言入口](../addons/gmgf/core/scheduler/README.md)

更新日期为 2026-12-03。**F020 已实现，待独立复核**。`core.tags` 提供标签注册、层级匹配及集合内互斥，由调用方按需实例化并显式注入。Windows x64／Godot `4.5.stable.official.876b29033` 运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`tags` 通过 31 条，`all` 通过 2617 条（比基线多 31 条），`compat` 通过 10 条，均为 0 失败、0 跳过且退出 0。释放断言实测 `before=true after=false`。其他平台和图形模式未验证。复核入口为 `tags` 套件及 F020-A1 至 A3 断言。 [F020 契约与断言入口](../addons/gmgf/core/tags/README.md)

更新日期为 2026-12-03。**F019 已实现，待独立复核**。`core.command` 提供提交校验、显式 tick、FIFO 交付和身份诊断，由调用方按需实例化。Windows x64／Godot `4.5.stable.official.876b29033` 运行 `--headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=<suite>`，`command` 通过 29 条，`all` 通过 2586 条，`compat` 通过 10 条，均为 0 失败且退出 0。其他平台和图形模式未验证。 [F019 契约与断言入口](../addons/gmgf/core/command/README.md)

更新日期为 2026-12-03。**P8-05 门禁通过，待项目负责人复核**。独立 Service Demo 同时启动八个服务，两个假 sink 各收到一次调用。两个 Inspector 实测显示 `运行模块 8`、`服务 8` 和 `运行模块 3`、`服务 0`。`integration8` 通过 88 条，`all` 通过 2539 条，`compat` 通过 10 条，`visual` 通过 65 条，均为 0 失败。 [Phase 8 门禁、截图与基准](evidence/PHASE8.md)

更新日期为 2026-12-03。**P7-03F 门禁通过，待复核**。`integration7` 通过 63 条，`all` 通过 1901 条，`compat` 通过 10 条，均为 0 失败。默认 Profile 和禁用计分的 Profile 实测启动数分别为 3 和 2，面板显示与启动结果一致。已重拍四张 SHA-256 互异的窗口截图，Inspector 时间线包含状态与计分两种主题。 [P7-03F 门禁证据](evidence/PHASE7.md#p7-03f-门禁与场景观察)

更新日期为 2026-12-03。**P7-03 门禁通过，Phase 7 待复核收口**。`integration7` 通过 52 条，`all` 通过 1890 条，`compat` 通过 10 条，均为 0 失败。可见 Demo 已接入只读 Inspector，四张窗口截图的 SHA-256 互异。空载与真实 Demo 并发条件下各跑两轮 11 项基准。 [Phase 7 门禁证据](evidence/PHASE7.md)

更新日期为 2026-12-03。**P7-02 门禁通过，待评审**。`inspector` 通过 89 条，`all` 通过 1838 条，`compat` 通过 10 条，均为 0 失败。真实 Inspector model 的记录基准两轮约 1.23 和 1.21 µs/次。 [P7-02 门禁报告](modules/P7-02-REPORT.md)

更新日期为 2026-12-03。**P7-01F 门禁通过，待 Hermes 复核**。`bench` 通过 123 条，`all` 通过 1749 条，`compat` 通过 10 条，均为 0 失败。两组基准复测均有 11 项，名称集合 `diff = 0`。 [P7-01F 门禁结果](03-development/BENCHMARK.md#p7-01f-门禁结果)

更新日期为 2026-12-03。**P6-02F 门禁通过，待 Hermes 复核新截图**。HUD 独立显示真实 HFSM 路径和反应栈。`visual` 从 58 增至 65，`all` 从 1619 增至 1626，`compat` 通过 10 条，均为 0 失败。两次窗口截图同名哈希一致，三张图哈希互异。 [P6-02F 门禁证据](evidence/PHASE6.md#p6-02f-hud-修正)

更新日期为 2026-12-02。**P6-03 门禁通过，Phase 6 待项目负责人复核收口**。`animtree` 通过 69 条，`visual` 通过 58 条，`all` 通过 1619 条，`compat` 通过 10 条。窗口命令两次生成三张非空、哈希互异的 PNG，同名文件两次哈希一致。画面证据仅 3 张静态截图，未验证动画流畅度。 [Phase 6 门禁证据](evidence/PHASE6.md)

更新日期为 2026-12-02。**P6-02 可见 Demo 无头门禁通过，待项目负责人复核**。`visual` 通过 58 条，`all` 从 1561 增至 1619。 [P6-02 门禁报告](03-development/P6-02-REPORT.md)

更新日期为 2026-12-02。**P6-01 真 AnimationTree 适配器门禁通过，待项目负责人复核**。`animtree` 通过 69 条，`all` 从 1492 增至 1561，独立 `compat` 通过 10 条。 [P6-01 门禁报告](modules/P6-01-REPORT.md)

更新日期为 2026-12-02。**P5-03 门禁通过，Phase 5 待项目负责人复核收口**。`integration5` 通过 86 条，`all` 从 1405 增至 1492，独立 `compat`、`integration3`、`integration4` 通过。 [Phase 5 门禁证据](evidence/PHASE5.md)

更新日期为 2026-12-02。**P5-02 行为树基础件门禁通过，待项目负责人复核**。`bt` 通过 110 条，`all` 从 1295 增至 1405，独立 `compat` 通过 10 条。 [P5-02 门禁报告](modules/P5-02-REPORT.md)

更新日期为 2026-12-02。**P5-01 栈式状态机门禁通过，待项目负责人复核**。`stack` 通过 143 条，`all` 从 1152 增至 1295，独立 `compat` 通过 10 条。 [P5-01 门禁报告](modules/P5-01-REPORT.md)

更新日期为 2026-12-02。**P4-03 四条门禁通过，Phase 4 待项目负责人复核收口**。`integration4` 通过 64 条，`all` 从 1087 增至 1152，独立 `compat` 通过 10 条，`integration3` 原有 56 条全过。引擎锁定 Godot 4.5.stable.official.876b29033。 [Phase 4 门禁证据](evidence/PHASE4.md)

P3-03 四条门禁通过，Phase 3 待项目负责人复核收口。`integration3` 通过 56 条，`all` 从 813 增至 870，独立 `compat` 通过 10 条。 [Phase 3 门禁证据](evidence/PHASE3.md) · [Phase 2 门禁证据](evidence/PHASE2.md)

Phase 0 已校验 35 份交付文档、92 处相对链接（含 3 个章节锚点）、任务／验收／决策编号和逐文件 diff 空白。两份输入的 SHA-256 与任务开始时一致。Git 暂存区为空，文档作为未跟踪文件留在工作区。逐文件查看补丁可用 `git diff --no-index -- /dev/null <文件>`。

## 任务进度

| 任务 | 状态 | 行动或证据入口 |
|---|---|---|
| Phase 0 文档交付 | 待评审 | [架构审查](01-architecture/ARCHITECTURE_REVIEW.md)、[文档验收](03-development/ACCEPTANCE_CRITERIA.md) |
| P1-01 | 已验收 | 导入和启动通过，`probe` 24 项通过，`failcheck` 按预期退出 1。见[验收报告](03-development/P1-01-REPORT.md) |
| P1-02 | 已验收 | 导入通过，`assembly` 107 项、`all` 131 项通过。见[验收报告](modules/P1-02-REPORT.md) |
| P1-03 | 已验收 | 导入通过，`lifecycle` 86 项、`all` 217 项通过。见[验收报告](modules/P1-03-REPORT.md) |
| P1-04 | 已验收 | 导入通过，`events` 55 项、`all` 272 项通过。见[验收报告](modules/P1-04-REPORT.md) |
| P1-05 | 已验收 | 导入通过，`demo` 48 项、`all` 320 项通过，图形窗口点击已核对。见[验收报告](modules/P1-05-REPORT.md) |
| P1-06 | 已验收 | `280b21c` 记录 Phase 1 收口，`compat` 10 项通过，`all` 330 项通过。历史失败见 [Phase 1 证据](evidence/PHASE1.md)。 |
| P1-06F | 已验收 | `280b21c` 将宿主事件名移出核心，P2-01 开工前复跑 `all` 330 项通过。 |
| P2-01 | 已验收 | 新增 `GmgfResult` 和 `GmgfSchema`，`schema` 52 项、`all` 382 项、`compat` 10 项通过。见 [门禁报告](modules/P2-01-REPORT.md)。 |
| P2-02 | 已验收 | 新增 `GmgfDataLoader` 和 `GmgfDataRegistry`，`data` 64 项、`all` 446 项、`compat` 10 项通过。见 [门禁报告](modules/P2-02-REPORT.md)。 |
| P2-03 | 已验收 | 新增 `GmgfSaveManager`，`save` 118 项、`all` 564 项、`compat` 10 项通过。见 [门禁报告](modules/P2-03-REPORT.md)。 |
| P2-04 | 已验收 | Demo 验证真实 JSON 驱动计分、存档及跨实例还原，四条门禁均退出 0。见 [门禁证据](evidence/PHASE2.md)。 |
| P3-01 | 已验收 | 普通状态机、六字段转换表和请求队列。独立 `fsm` 120 条，`all` 727 条，`compat` 10 条均通过。见 [门禁报告](modules/P3-01-REPORT.md)。 |
| P3-02 | 已验收 | 进入 token、两帧异步失效及运行期回调隔离。退出报错按 Phase 3 契约保留来源并撤销 token。见 [门禁报告](modules/P3-02-REPORT.md)。 |
| P3-03 | 已验收 | 三模块 Demo 验证定义驱动守卫、异步计分失效、状态 ID 存读档和旧档兼容。见 [门禁证据](evidence/PHASE3.md)。 |
| P4-01 | 已验收 | 同类型子机组合、inner-first 冒泡、子机队列优先及点路径记录。独立 `hfsm` 99 条、`all` 969 条、`compat` 10 条通过。 [门禁报告](modules/P4-01-REPORT.md) |
| P4-02 | 已验收 | 命名状态域、独立队列与 token、按登记顺序推进及隔离故障。独立 `parallel` 118 条、`all` 1087 条、`compat` 10 条通过。 [门禁报告](modules/P4-02-REPORT.md) |
| P4-03 | 已验收 | `demo.battle` 与原流程并行运行，验证数据守卫、故障帧隔离、最深路径写盘及跨宿主还原。 [门禁证据](evidence/PHASE4.md) |
| P5-01 | 已验收 | 栈深 8，弹栈调用 `resume`，弹栈回调中的压栈下一轮执行。验证栈顶转换、token 失效及故障回滚。 [门禁报告](modules/P5-01-REPORT.md) |
| P5-02 | 已验收 | 七种行为树节点、显式栈跨帧续跑、32 层与 512 节点上限、显式黑板绑定及模拟时钟。 [门禁报告](modules/P5-02-REPORT.md) |
| P5-03 | 已验收 | 动画桥逐批交付，真实受击栈恢复及行为树跨帧续跑，十帧收尾为分数 7、栈深度 1、sink 调用 11 次。 [门禁证据](evidence/PHASE5.md) |
| P6-01 | 待评审 | 复用原动画桥，将状态提交和参数写入接到原生 AnimationTree。 [门禁报告](modules/P6-01-REPORT.md) |
| P6-02 | 待评审 | 零素材 Demo 验证 HFSM、受击栈、原生动画和无头序列。窗口截图入口已交付。 [门禁报告](03-development/P6-02-REPORT.md) |
| P6-03 | 待评审 | 修复窗口布局和受击帧呈色，交付三张可复现的视口截图，聚合与兼容门禁通过。 [门禁证据](evidence/PHASE6.md) |
| P6-02F | 待评审 | HUD 分别显示 HFSM 路径与反应栈，补齐受击、恢复和虚假路径回归断言，并重拍三张截图。 [门禁证据](evidence/PHASE6.md#p6-02f-hud-修正) |
| P7-01 | 待评审 | 11 项基准和 JSON 归档已交付，性能门禁经 P7-01F 修正后通过。 [实测与门禁](03-development/BENCHMARK.md) |
| P7-01F | 待评审 | 基准上限按操作类型分档，三条门禁通过。 [验证结果](03-development/BENCHMARK.md#p7-01f-门禁结果) |
| P7-02 | 待评审 | 交付纯逻辑 model 和代码构造面板，验证真实 EventBus 订阅接线与双轮记录基准。 [门禁报告](modules/P7-02-REPORT.md) |
| P7-03 | 待评审 | 可见 Demo 接入 Inspector，新增窗口取证、52 条集成断言和 11 项负载对比。 [门禁证据](evidence/PHASE7.md) |
| P7-03F | 待评审 | 宿主实测模块数与两类事件接入 Inspector，修正日志汇总和快照保留。 [门禁证据](evidence/PHASE7.md#p7-03f-门禁与场景观察) |
| P8-05 | 待评审 | 同宿主装配、逆序释放、假 sink、Inspector 读数和两张截图已验证。 [门禁证据](evidence/PHASE8.md) |

实施包状态使用未开始、进行中、已验收、已放弃。额外的待评审用于阶段门。受阻时保留包状态并记录原因和解除条件。通过命令、实际可观察输出或人工验收记录证明状态变化。

## 接力说明

P8-05 的复核入口为项目负责人核对同宿主装配、逆序回收、两张窗口截图和八服务启动基准。 [Phase 8 门禁证据](evidence/PHASE8.md)

Phase 7 的复核入口是 Hermes 和项目负责人检查 P7-03F 的窗口截图、3／2 模块对照与门禁证据，再确认阶段收口。 [P7-03F 门禁证据](evidence/PHASE7.md)

P7-01F 的下一入口是 Hermes 复核分档上限和三条门禁。 [P7-01F 复测命令](03-development/BENCHMARK.md#复测)

Phase 6 的复核入口是 Hermes 打开 P6-02F 的三张新截图完成人眼复核，并由项目负责人确认收口。 [门禁证据](evidence/PHASE6.md#p6-02f-hud-修正)

## 变更记录

| 日期 | 变化 | 下一步 |
|---|---|---|
| 2026-12-02 | Phase 0 建立项目治理、架构设计与审查、工程规范、模块索引、任务包和 ADR | 项目负责人评审并决定是否启动 Phase 1 |
| 2026-12-02 | P1-01 建立 Godot 工程、占位主场景和无头门禁，通过 24 项引擎探针及故意失败验证 | 按任务单接续 P1-02 |
| 2026-12-02 | P1-02 交付显式清单、启用覆盖、依赖图排序和诊断，通过独立及聚合门禁 | 按任务单接续 P1-03 |
| 2026-12-02 | P1-03 交付模块宿主与服务登记，验证原子发布、失败回滚和重新启动 | 按任务单接续 P1-04 |
| 2026-12-02 | P1-04 交付同步 EventBus，验证提交后通知、作用域开关、重入拒绝、订阅者错误隔离与有界 trace | 按任务单接续 P1-05 |
| 2026-12-02 | P1-05 交付计分 Demo 与 FeatureConfig，通过独立、聚合和图形窗口验收 | 项目负责人独立复核 P1-05 门禁 |
| 2026-12-02 | P1-06 交付临时宿主、严格路径扫描与离线阶段门禁。现有 Demo 事件名命中扫描 | 项目负责人决定事件归属和兼容处理 |
| 2026-12-02 | P1-06F 完成宿主事件归属修正，Phase 1 收口 | 按任务单接续 P2-01 |
| 2026-12-02 | P2-01 交付结果类型和声明式 Schema，独立及聚合门禁通过 | 等待派发 P2-02 |
| 2026-12-02 | P2-02 交付一次解析缓存、可定位诊断和批量定义索引，独立及聚合门禁通过 | 等待派发 P2-03 |
| 2026-12-02 | P2-03 交付存档校验、覆盖备份、未知模块保留及迁移协调，独立及聚合门禁通过 | 等待派发 P2-04 |
| 2026-12-02 | P2-04 交付数据驱动计分、存读档和端到端断言，独立及聚合门禁通过 | 项目负责人复核 Phase 2 |
| 2026-12-02 | P3-01 交付同步状态机，验证队列优先级、只读查询、历史上限和回调错误隔离 | 项目负责人复核 P3-01 |
| 2026-12-02 | P3-02 交付进入 token，验证跨帧写入保护、帧更新与回调故障恢复 | 项目负责人复核 P3-02 |
| 2026-12-02 | P3-03 交付三模块 Demo，跑通数据定义、异步计分和状态读档，四条门禁通过 | 项目负责人复核 Phase 3 |
| 2026-12-02 | P4-01 交付层级状态机，验证父子回调顺序、冒泡、点路径与错误隔离 | 项目负责人复核 P4-01 |
| 2026-12-02 | P4-02 交付并行状态域，验证队列、token、历史及故障隔离 | 项目负责人复核 P4-02 |
| 2026-12-02 | P4-03 交付战斗场景、两域同帧隔离和最深路径存读档，四条门禁通过 | 项目负责人复核 Phase 4 |
| 2026-12-02 | P5-01 交付栈式状态机，独立、聚合及兼容门禁通过 | 项目负责人复核 P5-01 |
| 2026-12-02 | P5-02 交付行为树基础件，验证跨帧断点、装配边界及黑板隔离 | 项目负责人复核 P5-02 |
| 2026-12-02 | P5-03 交付动画桥，验证战斗受击栈、决策树和动画调用十帧一致 | 项目负责人复核 Phase 5 |
| 2026-12-02 | P6-01 交付原生动画树适配器，验证播放节点、参数及真实桥接 | 项目负责人复核 P6-01 |
| 2026-12-02 | P6-02 交付零素材可见 Demo、截图脚本和 58 条无头断言 | P6-03 窗口截图及人工看图 |
| 2026-12-02 | P6-03 交付三张窗口截图与逐图观察，补齐 A24–A26，聚合和兼容门禁通过 | Hermes 人眼复核与项目负责人确认 Phase 6 收口 |
| 2026-12-03 | P6-02F 修正 HUD 字段，`visual` 增至 65 条，重新生成三张窗口截图 | Hermes 复核新截图与项目负责人确认 Phase 6 收口 |
| 2026-12-03 | P7-01 跑通 11 项基准的复测与归档，记录 D33 超限 | 复核 P7-01 性能门禁 |
| 2026-12-03 | P7-01F 按操作类型设置基准上限并通过独立、聚合与兼容门禁 | Hermes 复核 P7-01F |
| 2026-12-03 | P7-02 交付只读 Runtime Inspector 面板，`all` 从 1749 增至 1838，记录基准切换至真实 model | 复核 P7-02，后续由项目负责人派发 P7-03 |
| 2026-12-03 | P7-03 完成可见 Demo 接线、四张窗口截图、两组基准对比，`all` 从 1838 增至 1890 | 项目负责人复核并确认 Phase 7 收口 |
| 2026-12-03 | P7-03F 用宿主启动结果驱动 Inspector，追踪两类事件，重拍四图，`all` 从 1890 增至 1901 | Hermes 与项目负责人复核修正 |


## Phase 2（已授权开工 2026-12-02）

范围（D09–D14）：Schema 校验 + 结果类型、DataLoader/DataRegistry、SaveManager（备份/校验和/迁移协调/未知模块保留）、数据驱动 Demo 端到端。四包顺序派发，脚本 `tools/run_phase2.sh`，账本 `docs/evidence/PHASE2-LEDGER.md`。不做通用 FSM（D14）。

硬约束：Phase 1 的 330 条断言不缩水、`compat` 保持绿、addon 不许出现宿主引用。


## Phase 3（已授权开工 2026-12-02）

范围（D15–D18）：普通 FSM（状态基类、六字段转换表、请求入队与统一消化、当前状态只读、异步 token 失效）、与模块/数据/存档集成。三包顺序派发，脚本 `tools/run_phase3.sh`，账本 `docs/evidence/PHASE3-LEDGER.md`。不做 HFSM/Parallel/Stack/Animation（D15）。

硬约束：Phase 1+2 的 607 条断言不缩水、`compat` 保持绿、addon 无宿主与业务状态名。

遗留为阶段复核。验证覆盖 Windows 无头运行、真实 Demo 节点和独立兼容宿主；图形窗口手工点击和其他平台未验证。流程存档的已定边界是还原状态 ID，挂起的计分任务随原实例结束。


## Phase 4（已授权开工 2026-12-02）

范围（D19–D22）：层级状态机（状态持子机、进入父→子、退出子→父、请求 inner-first 并支持冒泡到父层、点路径 id）、并行状态域（独立队列/token/历史，一域失败不阻断其它域）、与数据层/存档集成（最深路径存档与逐级还原）。三包顺序派发，脚本 `tools/run_phase4.sh`，账本 `docs/evidence/PHASE4-LEDGER.md`。不做 Stack/Animation 状态机、行为树、编辑器可视化。

硬约束：Phase 1–3 的 870 条断言不缩水、`compat` 保持绿、addon 无宿主与业务状态名。

遗留为阶段复核。Stack FSM、Animation 状态机和行为树未实施。本次覆盖 Windows 无头引擎、真实场景帧驱动、存档以及独立兼容宿主。图形窗口手工交互及其他平台未验证。


## Phase 5（已授权开工 2026-12-02）

范围（D23–D26）：栈式状态机（push/pop、pop 走 resume 不重放 enter、栈深 8、弹栈回调里的 push 排队）、行为树基础件（Sequence/Selector/Inverter/Repeat/Cooldown/Condition/Action，RUNNING 跨帧续跑，深度/节点上限，显式黑板）、动画桥（纯逻辑映射表 + sink，不自造动画状态机，真 AnimationTree 适配器可选且不进断言）。三包顺序派发，脚本 `tools/run_phase5.sh`，账本 `docs/evidence/PHASE5-LEDGER.md`。不做 BlendTree、可视化编辑器、感知、导航。

硬约束：Phase 1–4 的 1152 条断言不缩水、`compat` 保持绿、addon 无宿主与业务名。动画仅验证参数与调用，未验证画面。


## Phase 6（已授权开工 2026-12-02）

范围（D27–D30）：真 `AnimationTree` 适配器（薄壳 sink，`travel`/参数写入，用引擎对象读回验证）、可见 Demo（`examples/visual_demo/`，零美术素材，HFSM `battle.round.active` + 受击压栈 + HUD）、画面证据（窗口模式 `--rendering-driver opengl3` 截图三张，存 `docs/evidence/visual/`）。脚本 `tools/run_phase6.sh`，账本 `docs/evidence/PHASE6-LEDGER.md`。

硬约束：Phase 1–5 的 1492 条断言不缩水、`compat` 绿、addon 无宿主名；适配器不许有状态；截图不许用 headless 空白图冒充。


## Phase 7（已授权开工 2026-12-02）

范围（D31–D34）：性能基准（`tools/bench.gd`，11 项固定指标、3 轮取中位数、写 `docs/evidence/bench/latest.json`，门禁按操作类型设宽松上限）、Runtime Inspector（`GmgfInspectorModel` 纯逻辑环形缓冲 + `GmgfInspectorPanel` 代码构造面板）、真实 Demo 接线与第四张截图 `inspector.png`。脚本 `tools/run_phase7.sh`，账本 `docs/evidence/PHASE7-LEDGER.md`。

硬约束：1626 条断言不缩水、`compat` 绿、Inspector 只读、断言打 model 不打像素、面板零外部素材。


## Phase 8（已授权开工 2026-12-03）

范围（D35–D38）：设计文档 §04 的 8 个 `service.*` 模块 —— `random`/`time`/`settings`/`pool`/`input`/`localization`/`audio`/`scene`。每个服务 = 纯逻辑（`RefCounted`，可 headless 断言）+ 模块壳（`GmgfModuleInstance`）；引擎耦合的 `audio`/`scene` 再加 sink 接口，addon 内禁止出现 `get_tree`/`AudioServer`/`Input.`/`ResourceLoader`（静态扫描进断言）。

五包：`svc_core`(≥60) → `svc_state`(≥60) → `svc_io`(≥70) → `svc_host`(≥70) → `integration8`(≥40)，`all` 门槛 1961/2021/2091/2161/2201。脚本 `tools/run_phase8.sh`，账本 `docs/evidence/PHASE8-LEDGER.md`。

边界：只做机制不做规则；不改 `visual_demo` 的 3 模块 profile（`integration7` 有断言）；真实播放/真实加载/真实设备一律不碰。
