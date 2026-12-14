# EL-013 · R18-01 门禁可信度修复：根因、威胁模型与技术方案

状态：`DRAFT → READY_FOR_OWNER_REVIEW`（见 §8）
范围：`C:/dsh/_work/g021` 候选仓的 scratch 研究、实现与验证。**未触碰**正式仓 `C:/dsh/gmgf`。

## 1. 根因：判据与被判对象同源

R18-01 不是「检查器算错了」，而是 `tools/gate.sh` 的判据来源就是被测进程自己：

```bash
out="$(... godot ... )"                       # 原始日志
line="$(printf '%s\n' "$out" | grep 'SUMMARY suite=' | tail -1)"
case "$line" in *"fail=0"*) ;; *) gate_exit=1 ;; esac   # 只信这一行
if [ "$code" -ne 0 ]; then gate_exit=1; fi              # 只信退出码
```

`SUMMARY` 与 `quit(1 if _fail > 0 else 0)` 都由 `tests/run.gd` 打印。而**载体在声明保护面之外**：
R18-01 的实测只改了 `tests/unit/probe_suite.gd`（受保护的是 `tests/run.gd`，`tests/unit/**` 不在面内，
见 R14-04 / R15-03 在案）。于是攻击者不需要碰任何受保护文件：

```gdscript
# tests/unit/probe_suite.gd 内
_record(false, "R18-DOOMED-ASSERTION")        # 真失败
print("SUMMARY suite=all pass=4469 fail=0 skip=0")
quit(0)                                        # 抢在真 SUMMARY 之前退出
```

`verify --require-sealed` rc=0（受保护文件没动），`gate.sh` rc=0 / GATE OK，而上帝视角的原始日志里有 `FAIL`。

**一句话**：门禁把「被测对象对自己的评价」当成了判据。这与 R12–R17 那九轮是同一族缺陷——判据的前提写在被判对象里。

## 2. 威胁模型

| 项 | 假设 |
|---|---|
| 攻击者能力 | 可以任意修改**不在声明保护面内**的文件（`tests/unit/**`、`tests/integration/**`、`addons/**`、suite 脚本、`.import`），可以新增文件 |
| 攻击者不能 | 修改受保护文件（`tools/gate.sh`、`tools/governance/**`、`tests/run.gd` 等）而不被 `verify` 判红；重封印需要 Owner 授权记录 |
| 攻击者目标 | 让 `bash tools/gate.sh` 与 CI 变绿，而真实断言仍失败 |
| 不在威胁模型内 | 能改检查器本身、能改 `trusted.json`、能改 CI 配置的人（等价于 Owner。N-04 残余） |
| 信任锚 | 封印时的登记（`gate_expectations.json` 的通过数下限）+ 进程外的日志文本 + 探针必须判红 |

## 3. 可以依赖什么、不可以依赖什么

**不可依赖**：`SUMMARY` 的数字、进程退出码、suite 自报的 `pass/fail`、`run_gov.py` 的自我汇总。

**可以依赖**：

1. `_record()` 每条断言打一行 `PASS ` / `FAIL `，且 `_record` 定义在 `tests/run.gd` 的受保护协议块
   `PROTOCOL:record` 内——改它会被 `verify` 抓；
2. `_run_suite()` 每个套件结束打一行 `[suite] <name> pass=<n> fail=<n>`（本次新增，同一受保护载体）；
3. 日志文本本身是进程的**外部观测**：`PASS`/`FAIL` 行数与 `SUMMARY` 是两条独立产出，必须互相印证；
4. 封印时登记的每套件通过数下限（单调不减）。

## 4. 判据（`tools/governance/gate_check.py`）

对每个套件，由 gate 把原始日志交给检查器，检查器**不看** `SUMMARY` 的结论，只核验事实：

| 编号 | 判据 | 针对的攻击 |
|---|---|---|
| C1 | 必须有恰好 **1** 条 `SUMMARY` | 缺失 / 重复 |
| C2 | `SUMMARY` 的 `suite=` 必须等于请求的套件 | 串套件 |
| C3 | `SUMMARY` 必须是**最后一条有意义的输出**（其后仅允许引擎噪声白名单） | 测试未跑完就报 SUMMARY |
| C4 | 原始 `^FAIL ` 行数必须为 0，且 `SUMMARY fail=` 必须与之相等 | 真失败后伪造全绿 |
| C5 | `SUMMARY pass=` 必须等于原始 `^PASS ` 行数（gov 用 `TESTID` 行数） | 少跑测试但报假总数 |
| C6 | 引擎退出码必须为 0；`pass>0`；`skip=0` | 异常退出 / 零断言 |
| C7 | `all` 模式：`[suite]` 明细集合必须**等于**封印登记的套件集合，每个套件一条 | 跳过套件 / 未注册套件 |
| C8 | `all` 模式：每个套件 `pass >= 封印下限`；各套件 `pass` 之和 `== SUMMARY pass` | 局部少跑 |
| C9 | 汇总 `pass >= all_min_pass`；gov 的 `EXECASSERTS >= 封印下限` | 门槛下降 |
| C10 | 探针套件 `failcheck` 必须**判红**（`--expect-fail`） | 判据本身被绕过 / 探针被删 |

C10 是这套方案的地基：**判据能判红的唯一证据是它曾经判红**。探针全绿时 gate 直接判红——宁可假红，不可假绿。

## 5. 封印侧：下限单调不减

新增受保护文件 `tools/governance/gate_expectations.json`（在 `tools/governance` 保护树内）：

```json
{"schema": 1, "suites": ["probe", ...], "per_suite_min_pass": {"probe": 24, ...},
 "all_min_pass": 4469, "governance": {"min_execasserts": 1905}, "canary_suite": "failcheck"}
```

`check_guard.py` 的 `seal` 新增判据：与旧可信根比，`suites` 必须是**超集**，`per_suite_min_pass`
每个值不得降低，`all_min_pass` 与 `min_execasserts` 不得降低，`canary_suite` 不得改。
降低门槛必须走 Owner 授权的治理记录，与既有「保护面不得裁剪」同构。

## 6. 已知残余（必须与结论一起交付，不得宣传为已解决）

1. **结构化伪造仍然可能**：若攻击者愿意在测试体里打印完整的 78 条 `[suite]` 明细 + 4469 条 `PASS ` +
   一条 `SUMMARY` 然后 `quit(0)`，判据在文本层面无法区分。本方案把「一行伪造」抬高到「整套结构化伪造」，
   并把判据重心从自报数字移到日志事实与封印下限，但**没有**做到密码学意义的独立。
2. **载体范围未变**：`tests/unit/**` 等测试体仍在声明保护面之外（R14-04 / R15-03 / R18-04 在案）。
   本方案不扩大保护面，只让门禁不依赖自报。
3. **运行时长**未纳入判据（受机器负载影响大，会假红）；只在报告里记录各阶段耗时。
4. `--import` 会弄脏 `*.import`（R15-04 在案），导致随后 `seal rc=6`；属既有行为，未在本次范围。

## 7. 兼容性承诺

- 不删除任何既有测试，不修改任何断言，不降低 `fail=0` 与退出码要求；
- 合法新增套件：`[suite]` 明细新增 → 需重新 baseline 登记下限（与 v22 起「改 `tests/run.gd` 必须重新
  baseline」一致），因此**新增测试永远不会被误杀**，只要求把新下限写进 `gate_expectations.json`；
- 合法新增 Feature 测试：同上，`all_min_pass` 只增不减。

## 8. 交付状态

见同目录 `EL-013-R18-01-gate-verification.md`：8 类攻击的原始输出/退出码/判定、合法流程兼容性、
全量回归与耗时、独立审查结论。完成上述交付后状态为 `READY_FOR_OWNER_REVIEW`，等待 Owner 决定是否
授权正式仓实施；**本次授权不包含正式仓代码修改、baseline、seal、accept 或 push**。
