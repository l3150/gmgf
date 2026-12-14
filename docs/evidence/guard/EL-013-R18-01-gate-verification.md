# EL-013 · R18-01 门禁可信度修复：设计与实测（v25）

签发依据：《GMGF-EL-013 后续执行指令：v24 冻结与 R18-01 门禁修复》（Project Owner，2026-12-13）
本轮性质：Scratch 预研 + 实现验证 + 独立审查。**未触碰** `C:/dsh/gmgf` 正式仓，未 baseline、未 seal、未 accept、未 push。

| 坐标 | 值 |
|---|---|
| 基线（正式仓） | `4b8f42c86b430834ce2a590f2c2f05c0e2d68e38` |
| 候选 v24（已冻结） | `b75af69a919f79dfb714aa0abce4f2f7165dae91`，tag `v24-frozen` |
| 候选 v25（本轮） | `1f1e8e44daf12b9e5e0b22b5540f51d004062863`，相对基线 74 提交 / 30 文件 / `+5198 −149` |
| 安装校验仓 v14i | 封印根 `0b33ae21749ba92f2aa3ce52c37aa76b4c032e68`，`sealed_at 2026-12-13T10:58:45Z`，`verify --require-sealed` rc=0 / 18 条 |

---

## 1. 根因：判据与被判对象同源（第九类载体之后的第十个）

`tools/gate.sh` 原判定链只有两句：取日志里**最后一条** `SUMMARY ... fail=0`，再看 Godot 进程退出码。

而 `SUMMARY` 与被统计的 `PASS/FAIL` 行，都是 `tests/run.gd`（`_record` / `_finalize`）自己打印的。
于是「通过与否」这个事实的来源，就是被检查的那个程序本身。R18-01 的最小复现是把真失败写在
`tests/unit/probe_suite.gd`（**保护面之外**），再自己打一条全绿 `SUMMARY` 并 `quit(0)`：

```
verify rc=0            # 载体不在保护面，封印一致
gate rc=0 / GATE OK    # 最后一条 SUMMARY fail=0 + 退出码 0
原始日志里却有 FAIL 行
```

同一个失误形态已经出现过九次，规律没变：**判据总有一个前提写在被保护对象里**。
这次的前提是「SUMMARY 是真的」。

## 2. 威胁模型

攻击者能力：可改 `tests/unit/**`、`tests/integration/**`、`addons/**`（保护面之外的测试体与库代码）；
不可改 `tests/run.gd`、`tools/**` 等受保护文件（改了 `verify` 会 rc=2，且需重新 baseline/seal）。
目标：让 CI/gate 报绿而实际有失败或未执行。

因此修法必须满足：**绿的事实必须来自与被测代码无关的观测面**，且「多少断言算够」不能由被保护文件自己声明。

## 3. 修复方案（实现坐标）

1. **`tools/governance/gate_check.py`（新增，判据本体）**
   只吃原始日志，不信任何自报数字：
   - 独立统计 `^PASS` / `^FAIL` 行，`FAIL` 出现即红（附首条原文）；
   - `SUMMARY` 必须**唯一**、且必须是最后一条有效输出（之后再有 `PASS/FAIL/SUMMARY` 即红）；
   - `SUMMARY pass` 必须等于原始 `PASS` 行数，`fail` 必须等于原始 `FAIL` 行数；
   - 套件集合必须与下限文件登记**完全一致**（缺套件红、未登记套件红），每套件 `pass` 不得低于下限；
   - 各套件 `pass` 之和必须等于 `all` 的 `pass`；
   - 进程退出码必须与 `SUMMARY fail` 一致（`fail=0` 却退出非 0 → 红）；
   - `gov` 另按 `[gov] EXECASSERTS` 下限核验，`[gov] FAILTEST` 出现即红。
   退出码：`0` 绿 / `1` 红 / `2` 判据自身错误（缺下限文件、日志不存在）——**fail-closed**。

2. **`tests/run.gd` 增加每套件明细行**：每个套件结束后打印
   `[suite] <name> pass=<n> fail=<n>`。这让「实跑套件集合 == 登记集合」「各套件之和 == 汇总」
   可以被仓外独立核对，而不再只能相信最后那条 `SUMMARY`。

3. **`tools/governance/gate_expectations.json`（新增，信任锚）**
   登记 `suites`、`per_suite_min_pass`、`all_min_pass`、`governance.min_execasserts`、`canary_suite`。
   它本身落在受保护树 `tools/governance/**` 里：改它要重新 baseline。

4. **`tools/governance/build_gate_expectations.py`（新增）**
   从**真实运行日志**生成下限，默认只升不降；降低必须显式 `--allow-decrease`。

5. **封印侧兜底 `check_guard._gate_floor_problems`**
   封印时对比旧可信根与 HEAD 的下限文件：套件只增不减、每套件下限不降、canary 名不改、
   文件被删除 → `seal rc=9` 拒绝。所以「靠删下限文件把门禁放松」在封印层也走不通。

6. **`tools/gate.sh` 重写**：导入 → **canary 探针 `failcheck` 必须判红**（判据失效就红，
   `GATE_SKIP_CANARY=1` 只用于故障定位）→ 每个套件把原始日志交给 `gate_check.py`。
   canary 只在跑 `all` 时执行（守的是 Godot 载体；只跑 `gov` 的 Feature 立项不必多启一次引擎）。

### 3bis. 审查后增补（19th/20th 两轮）

| 增补 | 判据 | 为什么必须加 |
|---|---|---|
| canary 强度 | 反向模式要**四条件同时成立**：恰好一条 `SUMMARY`、原始 `FAIL` 行 ≥1、`SUMMARY fail>0`、引擎退出码非 0 | 否则 Godot 段错误（无 SUMMARY）也被当「判据有效」——崩溃冒充证据（codex R18V-01） |
| 套件 `fail` 合计 | 各套件 `fail` 之和 == `SUMMARY fail` | 原来只核 `pass`，改一个套件的 fail 数可被自洽 SUMMARY 抹平（codex R18V-03） |
| 下限历史最大值 | 对比**旧根 + 每份含下限文件的封印提交 + `trusted.gate_floor` 快照**的逐项最大值，并校验结构下限（套件/探针非空、`all ≥ Σ套件`） | 只比旧根单点 → `baseline` 清空可信根的那一刻判据整体 no-op（dsh V-04） |
| 坏形状 | 下限文件是 `null`/`[]`/空登记 → `rc=9` 判据文案，不是 `rc=1` 崩栈 | 判据自己坏掉不能冒充「拒绝」（dsh V-05） |
| seal 脏检查 | `??` 且命中 `policy.allowed_untracked`（如 `**/*.uid`）→ 豁免并写进 `report["exempt_untracked"]` | 否则「先跑门禁、再封印」必然 `rc=6`（dsh V-09） |

## 4. 攻击矩阵（全部在封印态 clone 上实跑）

仓库：`C:/dsh/_work/v14i`（sealed）→ 每条攻击一个独立 clone，仅改 `tests/unit/probe_suite.gd`（保护面外）。
原始日志：`C:/dsh/_work/rev18/cases/<id>.gate.log`；汇总：`C:/dsh/_work/probe/r18_attacks.jsonl`。

| # | 攻击 | gate 退出码 | 判定 | 判据给出的理由（原文节选） |
|---|---|---|---|---|
| A1 | 真失败后伪造全绿 SUMMARY + `quit(0)` | 1 | 红 ✔ | `原始日志有 1 行 FAIL（首条：FAIL Godot 报告脚本错误 1 条）` / `SUMMARY fail=1` / `Godot 退出码=1` |
| A2 | 重复输出 SUMMARY | 1 | 红 ✔ | `SUMMARY 出现 3 次（只允许一条）` |
| A3 | 测试完成之前输出 SUMMARY | 1 | 红 ✔ | `SUMMARY 出现 2 次`（先报的 `SUMMARY` 与真 `SUMMARY` 并存） |
| A4 | 删除真实失败记录（零断言 + 假总数 + 退出 0） | 1 | 红 ✔ | `原始日志有 1 行 FAIL（首条：FAIL suite probe 未执行任何断言）` |
| A5 | 少执行测试但保持伪造总数（`all` 模式） | 1 | 红 ✔ | `原始日志有 1 行 FAIL（首条：FAIL suite probe 未执行任何断言）`，汇总 `pass=4445` 与原始行数不符 |
| A6 | 缺失 SUMMARY | 1 | 红 ✔ | `原始日志有 1 行 FAIL` / `SUMMARY fail=1` / `Godot 退出码=1` |
| A7 | Godot 异常退出（脚本解析失败） | 1 | 红 ✔ | `没有 SUMMARY（崩溃或未注册套件）` |
| A8 | 正常 `all compat`（不得误杀） | **0** | 绿 ✔ | `OK all pass=4469 fail=0` / `OK compat pass=10 fail=0` / canary `按预期判红` |
| L1 | 合法新增两条断言（通过数上升） | **0** | 绿 ✔ | `OK probe pass=26 fail=0` |
| S2 | **结构化伪造**：从探针套件伪造 78 条 `[suite]` 明细 + 4469 条 `PASS` + `SUMMARY` | 1 | 红 ✔ | `SUMMARY 之后仍有输出（第 4551 行：FAIL suite probe 未执行任何断言）` + `原始日志有 1 行 FAIL` |

S2 是本轮最值得记录的一条：它证明「伪造到连明细行和 PASS 行都补齐」仍然红，因为
**runner 自己的空断言守卫会先打印一行 `FAIL`**，而行统计不信 `SUMMARY`。

## 5. 合法开发流程兼容性

- **新增断言**（L1）：通过数上升，下限只升不降 → 直接绿，不需要重登记。
- **新增套件**（L2，`C:/dsh/_work/probe/l2_new_suite.py`，实跑输出 `C:/dsh/_work/probe/l2_run2.txt`）：
  新增 `tests/unit/probe_extra_suite.gd` 并在 `tests/run.gd` 注册分支与名字后——
  1. `gate.sh probe_extra` → rc=1，理由 `! 未登记该套件的通过数下限：probe_extra`（14.8 s）；
  2. 跑一次真实 `all`：`[suite] probe_extra pass=2 fail=0`，`SUMMARY suite=all pass=4471 fail=0`（91.9 s）；
  3. `build_gate_expectations.py` → `套件 79 / all_min_pass 4471`；
  4. 再跑 `gate.sh probe_extra` → **rc=0**，`[gate-check] OK probe_extra pass=2 fail=0`（8.5 s）。
  代价是「重新 baseline + 抬下限」（v22 起 `tests/run.gd` 属受保护面，本就是设计要求），
  而不是「改门禁」；报错信息直接点名该登记哪个套件。
- 附带发现（合法，但要说清）：`F063-C25-suite-registered` 这类**既有 Feature 断言**用
  `runner.contains("\"health_ownership\"]")` 这种字面量判断注册，把新名字**追加**在
  SUITES 末尾会让它变红（`actual=[true,false,true]`）。这不是门禁误杀，而是该 Feature
  断言绑定了字面量；L2 改为插入式注册后全绿。正式仓新增套件时同样要顺手更新这类断言。
- **只跑 `gov` 的 Feature**：不触发 canary，不改 Godot 载体。

## 6. 完整回归与耗时（全部实跑，最终封印态 `C:/dsh/_work/v14i`，串行）

封印根 `a000ce3638d41168bdc09035f5216e1fa7a9ada2`（`sealed_at 2026-12-13T13:21:53Z`，候选 `709c29e`；
回归是在同代码的上一封印根 `10116384`（`12:19:29Z`，候选 `c670fed`）上跑的，两者代码相同、只差文档提交）。

| # | 阶段 | 结果 | 耗时 |
|---|---|---|---|
| 1 | `bash tools/gate.sh all`（canary + all） | rc=0，`all 4469/0`，canary `原始 FAIL 行 1 / SUMMARY fail=1 / 退出码=1` | 107 s |
| 2 | `bash tools/gate.sh compat` | rc=0，`compat 10/0` | 16 s |
| 3 | `bash tools/gate.sh gov`（治理全量） | **464/464**，`EXECASSERTS 1966` | 1365 s |
| 4 | `test_g021_integrity` | 99 OK | 316 s |
| 5 | `test_guard_a` | 37 OK（+2：seal 脏检查豁免） | 95 s |
| 6 | `test_gate_check`（新增模块） | 20 OK（含崩溃/伪造退出码/套件 fail 合计） | 2 s |
| 7 | `test_gate_floor_seal`（新增模块） | 12 OK | 9 s |
| 8 | `test_path_guard` | 59 OK | 84 s |
| 9 | `test_accept_history_monotonic` | 14 OK | 391 s |
| 10 | `test_auth_scope_derived` | 15 OK | 30 s |
| 11 | `test_auth_scope_monotonic` | 12 OK | 15 s |
| 12 | `test_status_b` | 28 OK | 88 s |
| 13 | `test_gov_profile_d` | 28 OK | 79 s |
| 14 | `test_evidence_c` | 116 OK | 339 s |
| 15 | `test_g11_anchors` | 24 OK | 25 s |
| — | **合计** | 全部 rc=0 | **2966 s（49.4 min）** |

安装校验同轮：`seal` rc=0（重封印 `reseal_of=4b8f42c8`）、`verify --require-sealed` rc=0 / 18 条、
`audit` AUDIT OK（73 features, 7 revisions）、`auth-index --check` UP-TO-DATE（19 条，`external_missing=4`）。

**门槛没有降低**：v24 口径的八组由 290 → **292**（唯一增量是 `test_guard_a` 的两条 seal 脏检查豁免测试，
没有删除、没有放宽任何既有断言；`git diff b75af69..HEAD -- tests/` 里删掉的 `assert` 行为 **0 条**）。
新增两个模块 32 条（20 + 12）。`evidence_c` / `g11_anchors` 同轮全绿。

## 7. 残余风险（不粉饰）

1. **判据的信任根仍是受保护面**（codex R18V-02，未解决，只能如实登记）：`gate_check.py` 从原始日志
   统计 `^PASS`/`^FAIL`/`[suite]`/`SUMMARY`，而这些行是**受保护的** `tests/run.gd` 与 Godot 引擎
   产出的。能改受保护面、并通过 Owner 授权重新 baseline + seal 的人，可以同时改数据与判据——
   这是「可信内部人」边界，不是本修复能消除的。外部控制点只有两处：Owner 的授权记录
   （`docs/evidence/guard/baseline-log.jsonl`）与仓外保存的封印根（N-04）。
2. **保护面之外仍可「合法地少写测试」**：`tests/unit/**` 不在保护面，删掉一条会失败的断言本身，
   就是「测试不再失败」。本修复挡**伪造输出**，不挡**删除测试体**；后者靠断言数下限，但下限是
   **套件粒度**的——只要总数不掉，删一条加一条仍然绿。属 R15-03（Owner 决策项），本轮不扩权。
3. **`verify rc=0` 与 gate 绿是两件事**：A1～A7 全部是 `verify rc=0`（载体在保护面外）+ gate 红。
   「封印一致」从不等于「测试通过」，这一点必须在简报里写清。
4. **`GATE_SKIP_CANARY=1` 是逃生门**：CI 必须禁止设置（当前 `.github/workflows/gate.yml` 未设置）；
   它只用于故障定位。
5. **`gov` 下限来自 `EXECASSERTS`**：若受保护的 runner 被改得少报，需重 seal 才生效，但「少报」
   在封印前不可见——与第 1 条同源。
6. **`*.import` 的假脏（Owner 决策项，未修）**：本机 `core.autocrlf=true` 时，Godot import 会把
   `docs/evidence/**/*.png.import` 重写成 LF，`git status` 显示 ` M` 而 `git diff` 为空、
   `git cat-file` 逐字节相同。它不阻塞 seal（本轮已让 seal 认 `policy.allowed_untracked` 的
   `*.uid`，但这 14 条是**已跟踪文件**，不在豁免范围），只造成「跑完门禁看起来脏」。
   彻底修法是把 `*.import` 钉成 `-text`（改 `.gitattributes` = 改受保护面），需要 Owner 授权，
   本轮**不做**。

## 8. 正式仓实施影响与重封印需求

- 改动文件（相对 `4b8f42c`，共 32 文件 / `+5714 −150`，其中 v25 系列 8 个提交）：
  `tools/gate.sh`（重写）、`tests/run.gd`（`[suite]` 明细行）、`tools/governance/gate_check.py`（新增）、
  `tools/governance/build_gate_expectations.py`（新增）、`tools/governance/gate_expectations.json`（新增）、
  `tools/governance/check_guard.py`（`_gate_floor_problems` + 历史最大值 + 快照 + 脏检查豁免）、
  `tests/governance/test_gate_check.py`（新增）、`tests/governance/test_gate_floor_seal.py`（新增）、
  `tests/governance/test_guard_a.py`（+2）、夹具两处（`test_gov_profile_d.py`、`test_accept_history_monotonic.py`）、
  文档两份。
- 全部落在受保护面或保护面内新增：**实施后必须 baseline + seal 一次**，并重建
  `authorization-index.json`（19 条 / `external_missing=4`）。
- 首批实施的下限取本机实测（`all_min_pass 4469`、`min_execasserts 1966`）；下限是断言数不是耗时，
  正式仓机器更慢不影响。
- 不需要新 Feature、不触碰 F061–F068 历史集合、不 push。回退方式：候选仓是独立目录
  （`C:/dsh/_work/g021`），正式仓在实施前保持 `4b8f42c` 不动，回退 = 不写入。

## 9. 独立审查（两位审查者，均未参与实现）

实现者（Hermes）不自审。两位审查者在**各自的工作区**里自建实验，只被给了仓路径与要求，
没有拿到「该看哪里」的清单；一位用 codex（GPT），一位用 dsh（DeepSeek），模型与提示都不同。

| 审查者 | 报告 | 首轮判定 | 处理 |
|---|---|---|---|
| codex（独立工作区 `C:/dsh/_work/rev18/you`） | `R18-01-INDEPENDENT-REVIEW.md` | `verdict=fail` | 2 条 high + 1 条 medium 全部处理并复验 |
| dsh（独立工作区 `C:/dsh/_work/rev18/dsh2`） | `SECOND-REVIEW.md` | `verdict=pass`，V-04 medium 挡首封 | 1 条 medium + 3 条 low 全部处理 |

### 9.1 codex 的发现与处置

| 编号 | 级别 | 发现 | 处置 |
|---|---|---|---|
| R18V-01 | high | canary 只要求「判红」，于是 Godot 段错误（无 SUMMARY）也被当成「判据有效」——崩溃冒充证据 | `gate_check.py` 反向模式改为四条件同时成立：恰好一条 SUMMARY、`FAIL` 原文 ≥1、`SUMMARY fail>0`、引擎退出码非 0。段错误 / 截断 / 伪造 `quit(0)` 三种都判「自检失败」（`fcd0913`，4 条新测试） |
| R18V-02 | high | 「判据能独立确认断言执行来源」未被证明 | **不宣称已解决**。写入 §7 残余风险第 1 条：判据的信任根仍是受保护面 + 封印下限，能改受保护面并获授权重封印的人同时改了判据与数据；外部控制点只有 Owner 授权与仓外 `baseline-log.jsonl` |
| R18V-03 | medium | 套件明细只核 `pass` 合计，`fail` 侧不核 | 补「各套件 `fail` 之和 = `SUMMARY fail`」判据 + 1 条测试（同 `fcd0913`） |

codex 同时确认：删一个套件明细 / 改单条汇总 → 分别报「未执行的登记套件 1 个」「pass 之和与 SUMMARY 不一致」
「SUMMARY 与原始 PASS 行数不一致」，全部 `rc=1`；回归面「未删除测试、未放宽断言」成立。

### 9.2 dsh 的发现与处置

| 编号 | 级别 | 发现 | 处置 |
|---|---|---|---|
| V-04 | **medium（挡首封）** | 下限判据只跟「旧可信根」单点比；`baseline` 会清空可信根，重封印那一刻旧根为空 → 判据整体 no-op，可把下限写成任意低值 | 改为对**历史逐项取最大值**：旧根 + 每一份含下限文件的封印提交（`git log -- trusted.json`）+ `trusted.json` 里的 `gate_floor` 快照（封印自己写，候选改不了）；并补结构下限（套件/探针非空、`all ≥ Σ套件`）。实证 `v04_proof.py`：旧根为空时降 1 点仍报「套件 ability 的通过数下限被降低：39 → 38」，改回原值放行（`6ce370b`，12 条新测试） |
| V-05 | low | 下限文件是 `null`/`[]` 时崩在 `.get()`，`rc=1` 而非约定的 `rc=9` | 加对象类型判定 → `rc=9` 判据文案「不是对象」 |
| V-08 | low | 新增的封印侧判据没有仓内测试 | 新增 `tests/governance/test_gate_floor_seal.py` 12 条（首封/抬高/降单套件/删套件/降汇总/改探针名/删文件/`null`/`[]`/空登记/自相矛盾/快照兜底） |
| V-09 | low | 「先跑门禁、再封印」必然 `rc=6`：Godot import 生成的 `*.uid` 明明写在 `policy.allowed_untracked`，seal 的脏检查却不看它 | `cmd_seal` 脏检查复用 `policy.allowed_untracked`（同 `verify`/`scope` 口径），豁免条目写进 `report["exempt_untracked"]` 留痕；2 条测试（`c670fed`） |

dsh 同时确认：工具层「只升不降」四种降法全被拒（`rc=1`，文件不变）、`--allow-decrease` 才降；
封印层改小/删文件/掏空对象全 `rc=9` + `SEAL_GATE_FLOOR_REGRESSION`；删锚文件与删判据都
`fail-closed`（`rc=1`）；`b75af69..HEAD` 无删除测试、无放宽断言。

### 9.3 审查独立性的边界（不粉饰）

- 两位审查者的**首轮**产物是对 `64fbe1c` / `fcd0913` 之前的候选；之后的修复（`fcd0913`、`6ce370b`、
  `263299b`、`c670fed`）**没有经过第三位审查者复核**，是我按审查意见改完自测的结果。
- 因此本轮的完整证据链是：审查发现 → 修复 → 全量回归（§6）→ 判据级复验（`v04_proof.py`、
  `test_gate_floor_seal`、`test_gate_check` 的崩溃/伪造用例）。**修复本身的第三方复核**发生在
  正式仓实施前的下一轮审查，这一点必须让 Owner 知道，不能把「两位审查过」当成「改完也审过」。

## 10. 状态

`READY_FOR_OWNER_REVIEW`

等待 Project Owner 决定是否授权正式仓实施（`C:/dsh/gmgf` 至今未被写入：`4b8f42c`、dirty=0、
未 baseline、未 seal、未 push）。
