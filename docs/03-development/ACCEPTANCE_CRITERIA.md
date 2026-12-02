# 验收标准

## Phase 0 文档验收

两份设计输入按只读处理。新增交付均为 Markdown，具备完整骨架与正文。检查相对文档链接、任务及 ADR 编号一致性、各域的契约与边界、风险和待决事项，以及 Git 工作区差异。工作区不含本轮新增的 Godot 工程、引擎脚本或场景。Phase 0 不运行引擎用例。

## Phase 1 验收清单

| ID | 操作与通过判据 |
|---|---|
| A01 | 从无导入缓存的测试副本运行引擎版本、导入和 `probe`。精确版本和平台可复现，主场景可实例化。以最小 Node 例验证树回调、触发与完成释放的时序。Resource 能保存再加载为正确类型；工厂可收到已绑定对象；原生 Signal 同步回调可观测。正常 runner 退出 0，故意断言失败退出 1。 |
| A02 | `assembly`：安装顺序打乱仍得相同计划，提供者排在消费者之前，无依赖同级按 ID 排序；仅提供者的 Profile 有效。重复安装／启用 ID、非法或未知 ID、缺工厂、重复／缺失／未启用的依赖、自循环、双节点循环、无关或错误类型的配置覆盖均拒绝。失败诊断定位原因且工厂调用数为零。 |
| A03 | `lifecycle`：提供者先激活，消费者才获得注入。全组提交前宿主得不到可调用入口。正常停止消费者先释放。分别注入消费者构造、初始化和激活失败，核对已接管的失败实例、提供者和工厂临时资源全部回收，后来工厂不调用，旧入口和旧回调无法继续工作。重复停止安全，运行中重复启动及生命周期重入拒绝，回收后在同一根上新启动成功。 |
| A04 | `demo`：使用主场景，初始 Ready／0；走一次完成入口，默认 Completed／3，发送一次含定义 ID 和新计分的事件。错误配置预检失败，重复请求及同步监听者重入返回失败，状态、计分和事件次数不变。观察者不在场时操作仍成功。手动点击同一入口时标签更新且默认有完成提示。 |
| A05 | `demo`：覆盖配置为 5 且关闭 `show_completion` 时，操作提交 Completed／5，仍能被测试观察者收到一次，表现无完成提示且未建立该订阅。仅启用提供者时可查询 0，动作入口不可用。共享同一定义的两个实例中完成其中一个，另一实例及原定义不变。 |
| A06 | `compat`：复制 `addons/gmgf/` 到干净宿主，新增宿主工程与专用 runner。用固定版本导入，核对文件集合、导入输出和两侧源码边界，启动两个模块、完成跨模块调用并逆序释放。 |
| A07 | 聚合 `all` 成功退出且预期套件均执行，故意失败用例在单独子运行验证。记录手动场景冒烟、引擎、平台、包标识、全部退出码和日志。核对规格、状态与变更清单，已知问题有负责人及影响记录。 |

## 结果记录

以下命令在仓库根执行。PowerShell 的 `$G` 指向 [Phase 1 契约](../PHASE1-CONTRACT.md) 锁定的 Godot 控制台程序。执行环境、工件、退出码与阶段门禁完整输出见 [Phase 1 证据](../evidence/PHASE1.md)。

| ID | 实际命令或操作 | 结论与证据 |
|---|---|---|
| A01 | `& $G --version`、`& $G --headless --path C:/dsh/gmgf --import`、`& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=probe`、同入口 `--suite=failcheck`、`& $G --headless --path C:/dsh/gmgf --quit-after 2` | 已通过。首次无缓存导入和主场景退出 0，`probe` 24 项通过，`failcheck` 按预期退出 1。见 [P1-01 实际运行](P1-01-REPORT.md#实际运行)。 |
| A02 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=assembly` | 已通过。107 项通过，退出 0。见 [P1-02 门禁](../modules/P1-02-REPORT.md#实际门禁)。 |
| A03 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=lifecycle` | 已通过。86 项通过，退出 0。见 [P1-03 门禁](../modules/P1-03-REPORT.md#实际门禁)。 |
| A04 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=demo`，以及同版本 Godot 图形窗口中的按钮点击 | 已通过。无头和图形窗口均观测到分数 0 → 3，重复动作被拒绝。见 [P1-05 门禁](../modules/P1-05-REPORT.md#实际门禁)及[图形窗口记录](../modules/P1-05-REPORT.md#图形窗口点击)。 |
| A05 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=demo` | 已通过。关闭提示时仍提交 5 分，覆盖仅提供者及共享清单隔离。见 [P1-05 行为记录](../modules/P1-05-REPORT.md#接口与行为)。 |
| A06 | `python C:/dsh/gmgf/tools/compat_host/make_host.py`，再执行 `& $G --headless --path $hostPath -s res://tests/compatibility/compat_runner.gd`，其中 `$hostPath` 为生成器输出 | 未通过。独立宿主 9 项通过，addon 扫描命中 `demo.action_completed`，runner 退出 1。见 [P1-06 门禁](../evidence/PHASE1.md#最终门禁)。 |
| A07 | `bash tools/run_phase1_gate.sh`，另跑 `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=failcheck` | 未通过。聚合执行全部六个 suite，329 项通过、1 项失败，退出 1。故意失败探针退出 1 符合预期，图形窗口沿用 P1-05 实测。见 [P1-06 门禁](../evidence/PHASE1.md#最终门禁)及 [P1-05 图形窗口记录](../modules/P1-05-REPORT.md#图形窗口点击)。 |

P1-04 的 D04、D08 事件与 trace 验收使用 `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=events`，55 项通过，退出 0。复现命令与预期错误诊断见 [P1-04 门禁](../modules/P1-04-REPORT.md#实际门禁)。

Phase 1 由项目负责人在 A06、A07 均通过后确认收口。

## Phase 2 验收清单

以下命令在仓库根执行，PowerShell 的 `$G` 使用同一锁定引擎。四项沿真实 Demo 场景入口验收。 [Phase 2 门禁证据](../evidence/PHASE2.md)

| ID | 实际命令 | 操作与通过判据 |
|---|---|---|
| A08 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2` | 合法 JSON 的两条定义经 Schema 校验，分别覆盖 `cooldown` 缺省与提供。非法定义导致启动失败，Label 一次展示分值、缺字段和重复 ID 的位置。 |
| A09 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2` | 索引命中两条定义，查询所得 `power` 与实际 JSON 一致。临时副本改变 `power` 后，新实例得分随之改变。每条定义路径在进程内只解析一次。 |
| A10 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2` | 场景退出写出 `user://saves/p2demo.json`，`demo.score` 信封包含分数和 `schema_version=1`。重存时保留 `gameplay.ghost` 的数据及版本。 |
| A11 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2` | 新宿主从同槽读回分数并显示在 UI。主档损坏时从备份恢复并显示错误摘要。双档损坏时仍可启动，Label 定位两个文件，退出保留损坏文件。 |

## Phase 3 验收清单

以下命令在仓库根执行，`$G` 使用同一锁定引擎。所有条目已通过。 [Phase 3 门禁证据](../evidence/PHASE3.md#最终门禁)

| ID | 实际命令 | 通过判据 |
|---|---|---|
| A12 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm` | 同一帧提交的三个请求在 `flush()` 前保持当前状态。消化时逐跳应用优先级与到达顺序，实际 `enter`、`exit` 顺序及六字段转换记录符合预期。 |
| A13 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm` | 当前状态通过 `current()` 查询。测试检查公开方法、属性及属性写入，确认外部无法直接修改当前状态。 |
| A14 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm_async` 和 `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3` | 有效进入等待两帧后提交 registry 定义的分数。转换离开 `acting` 或宿主停机使旧 token 失效，恢复后的回调无法写分或发布计分结果。 |
| A15 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration3` | 版本 1 的流程快照只含字符串状态 ID。新宿主直接启动到该状态并只调用一次 `enter`。还原 `acting` 时等待两帧，分数及异步活动均无变化。 |

## Phase 4 验收清单

`integration4` 至少通过 20 条，`all` 至少通过 970 条，`integration3` 的 56 条原有断言全绿。阶段门禁、独立兼容宿主与 `compat` 全部退出 0，addon 业务名字面量及宿主引用扫描命中 0。 [Phase 4 门禁证据](../evidence/PHASE4.md)

| 编号 | 验证命令 | 通过标准 |
|---|---|---|
| A16 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4` | 无档宿主同时装配两域，战斗域按 `battle.enter → round.enter → prepare.enter` 进入。退出时由最深层开始，每层调用恰好一次。 |
| A17 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4` | 真实动作定义的 `power=3` 放行，`power=1` 拒绝。内层优先选中 `battle.round.resolve`。`abort` 冒泡到 `round` 并先执行 `active.exit`。各层均未命中时返回 `no_matching_transition`。 |
| A18 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4` | 战斗守卫抛错时，汇总诊断定位战斗域。流程域同帧完成转换，普通更新计数恰加 1，两域快照仍可保存和回读。 |
| A19 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration4` | 版本 1 的战斗快照只含 `state` 字符串，值为最深路径 `battle.round.active`。新宿主只调用一次 `battle`、`round`、`active` 的 `enter`，`prepare` 和 `resolve` 的进入计数均为 0，读档后的 `resolve` 转换可达。 |

## Phase 5 验收清单

锁定 Godot 版本下运行 `integration5`，至少 25 条通过且失败为 0。聚合 `all` 检查前序通过数至少为 1242，总通过数至少为 1267。阶段门禁及独立 `compat`、`integration3`、`integration4` 均退出 0。 [Phase 5 门禁证据](../evidence/PHASE5.md)

| 编号 | 验证命令 | 通过标准 |
|---|---|---|
| A20 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration5` | 压入 `hit` 的顺序为 `active.exit → hit.enter`，弹出为 `hit.exit → active.resume`。两次恢复后 `active.enter` 仍为 1，压栈和恢复结果含栈顶、上下文及层数。 |
| A21 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration5` | 连续两帧推进 `RUNNING`，本次决策的前置 Condition 只执行一次。受击期间保留断点，恢复后继续扣分。相反条件走加分分支。 |
| A22 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration5` | 纯逻辑夹具验证层级的最深路径和栈的栈顶、调用顺序与参数、同路径两次重入、批量提交、未映射的空 travel 与 `animation_unmapped` 诊断，以及解绑后的调用计数。 |
| A23 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration5` | 实际战斗场景按固定顺序推进十帧。逐帧分数、栈深度、sink 调用数与预期一致，收尾为 `7 / 1 / 11`，受击帧调用 `hit_pose` 和 `pose/intensity=0.5`。 |

## Phase 6 验收清单

使用同一锁定 Godot 版本。实测 `animtree` 69 条，`visual` 58 条，`all` 1619 条，`compat` 10 条，均退出 0。 [Phase 6 门禁证据](../evidence/PHASE6.md)

| 编号 | 验证命令 | 通过标准 |
|---|---|---|
| A24 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=animtree` | `parameters/playback` 读回原生 `AnimationNodeStateMachinePlayback`。推进动画树后读回实际节点切换，写入的参数经 `tree.get("parameters/pose/intensity")` 读回。 |
| A25 | `& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=visual`，并逐张查看窗口 PNG | 无头断言验证层级状态、受击栈、HUD 和原生播放节点一致。窗口图的 HUD 与动作一致，`idle` 方块居中、`move` 方块右移、`hit` 方块变红。 |
| A26 | `bash tools/capture_visual.sh`，列出三个文件并计算 SHA-256 | Windows OpenGL3 窗口按 `idle,move,hit` 生成三个非空的 480×270 视口 PNG。三者哈希互异。实测同环境复跑后同名文件的哈希各自一致。 |
