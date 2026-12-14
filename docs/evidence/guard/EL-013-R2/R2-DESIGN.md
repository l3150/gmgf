# GMGF-EL-013-R2 定向修复设计说明（R01 / R02 / R03）

授权：`GMGF-EL-013-R2`（Scratch 定向修复 + 独立第三方复审），审查对象 `5b75d356…`，
本文件描述的修改**只在 Scratch 克隆**中实施，正式仓 `C:/dsh/gmgf` 未写入。

## 1. 三条 P1 的根因

### R01 首封窗口的门禁下限历史继承缺陷

`tools/governance/check_guard.py::_gate_floor_history` 旧实现只从**碰过 `trusted.json`
的提交**（`git log -- trusted.json`）里收集历史下限。而 `gate_expectations.json` 在
候选仓里是先入库、之后 `trusted.json` 再没被碰过的形态 —— 于是该函数返回空列表，
`_gate_floor_problems` 走「历史里从未出现过 → 首次登记 → 直接放行」分支：

```
ability 下限 39 → 38  ⇒  history_len=0, problems=[]  （第三方复现实测）
```

根因不是「比较逻辑写错」，而是**比较基准的来源选错了**：基准必须来自**被保护对象自身的历史**，
不能来自另一个文件是否变动过。另外旧实现把「读不到 / 解析失败」当成「没有历史」，
等于给攻击者一个 fail-open 开关。

### R02 compat 单套件模式不校验套件明细

`gate_check.py` 的单套件路径只核 `SUMMARY` 的 `pass` 与原始 `^PASS` 行总数、退出码，
完全没有看 `tests/run.gd` 打印的 `[suite] <name> pass=<n> fail=<n>` 明细行。
于是「明细 `pass=9 fail=1`」「根本没有明细行」「明细名写成别的套件」在 `--suite compat`
下都是 `rc=0 / OK compat pass=10 fail=0`。

### R03 all 模式 PASS/FAIL 原始记录未与所属套件绑定

`all` 模式只核「原始 `^PASS` 总数 == `SUMMARY` 的 pass」「套件明细之和不超总数」，
没有核「**每一条原始记录属于哪个套件**」。把 `probe` 段的一条 `PASS` 搬到 `assembly` 段
（段内 24→23、下一段 +1），总数、明细之和、`SUMMARY` 全部不变 → 仍然 `OK all pass=4469`。
套件级的下限/覆盖率检查因此可以被绕过：某个套件实际少跑了一条，只要把记录挪到别的套件段里，
它自己那段的明细声明可以和被掏空的段对不上而不被发现。

共同病根：**判据的某个前提写回了被保护对象，或等价于自报**（R18-01 的同类形态）。

## 2. 修复

### R01：历史基准改为「下限文件自身的历史 ∪ 旧可信根 ∪ trusted 快照」，取逐项最大值

* `_floor_from_rev` 三态返回 `ok / absent / bad`，把「读不到」与「文件不存在」分开；
  `bad`（JSON 解析失败、不是对象）**立即 fail-closed**（`rc=9`，`SEAL_*` 血统拒绝）。
* `git log --format=%H --max-count=5000 <head> -- tools/governance/gate_expectations.json`
  枚举**HEAD 祖先里所有碰过该文件的提交**（不再依赖 `trusted.json` 是否变过）。
* `_floor_max_merge` 把多份历史下限**逐项取最大值**，再与新文件逐项比较：
  套件只增不减、每套件下限不降、`all_min_pass` 不降、`gov` 下限不降、探针名不改。
* 旧可信根被 baseline 清空（`old_com=None` 且无 `trusted.json`）时，祖先历史仍在 → 仍然拦得住。
* 真·首次登记（文件第一次进入该仓）没有比较基准，保持放行；这是无法回避的边界，
  由 Owner 审 diff + 第三方复审覆盖，已在残余风险登记。

### R02 + R03：单套件与全量走同一套「段归属」判据

`gate_check.py` 新增 `split_segments()` / `check_blocks()`：

* `tests/run.gd` 的 `[suite] <name> pass=<n> fail=<n>` 是**段结束标记**，
  它前面那段 `^PASS `/`^FAIL ` 行归属该套件（真实日志已核对该语义：`exp_all.log`
  78 段 / 4469 `^PASS`，明细行紧随各自记录之后）。
* 逐段核对：段内 `^PASS` 行数 == 明细 `pass`，段内 `^FAIL` 行数 == 明细 `fail`。
* 单套件模式：必须**恰好一条**明细且名字 == 请求的套件；`all` 模式：套件集合 == 登记集合、
  无重复、无未登记、明细之和 == `SUMMARY`（pass 与 fail 两侧都核）。
* 最后一条明细之后仍有 `^PASS`/`^FAIL` → 判红（「未归属任何套件」）。
* 这些判据与 `SUMMARY` 唯一性/位置、退出码、`all_min_pass`/`gov` 下限检查串在一条链上，
  任一条不成立即 `rc=1`。

### 协议与架构限制（如实登记，不假装已解决）

Godot 把 runner 与测试主体写到**同一个 stdout**，进程内代码可以在任意位置插入文本。
无法做到「证明每条 `PASS` 都来自断言执行」。本修复能保证的是：

> 任何与「明细行 / `SUMMARY` / 退出码」矛盾的日志都判红 —— **伪造不能换来绿**。

具体地：搬移或删改记录 → 段内计数与明细矛盾；自造明细行去吸收 → 套件名重复或未登记；
伪造 `SUMMARY` → 唯一性/位置判据；记了真 `FAIL` 后自打全绿并 `quit(0)` → `FAIL` 行仍在段内
或落在最后一条明细之后。**不能保证**的是「测试体加断言」——那本来就是合法行为（下限只约束不降）。
「断言是否真被执行」仍是 R18V-02 的仓内不可自证边界，本轮不宣称解决。

## 3. 攻击矩阵与证据

| 用例 | 修复前 | 修复后 | 证据 |
|---|---|---|---|
| R01a 首封窗口 ability 39→38 | 绿（缺陷） | 红 | `R01-RED-old.log` / `R01-GREEN-new.log` |
| R01b 39→39 | 绿 | 绿 | 同上 |
| R01c 39→40 | 绿 | 绿 | 同上 |
| R01d 清空旧根后 39→38 | 绿（缺陷） | 红 | 同上 |
| R01e 删除下限文件 | 绿（缺陷） | 红 | 同上 |
| R01f 历史里有坏 JSON 又改回 | 绿（缺陷） | 红 | 同上 |
| R01g trusted 快照形状非法 | 绿（缺陷） | 红 | 同上 |
| R01h 真·首次登记 | 绿 | 绿 | 同上 |
| R03a PASS 跨套件搬移 | 绿（缺陷，第三方原案） | 红 | `R03-RED-old.log` / `R03-GREEN-new.log` |
| R03b 明细互换 | 红（仅靠下限） | 红（段内计数） | 同上 |
| R03c 删一条 PASS | 红 | 红 | 同上 |
| R03d 复制一条 PASS | 红 | 红 | 同上 |
| R03e 段内伪造 PASS 行 | 红 | 红 | 同上 |
| R03f 伪造 SUMMARY | 红 | 红 | 同上 |
| R03g 重复明细边界 | 红 | 红 | 同上 |
| R02a 缺明细 | **绿（缺陷）** | 红 | 同上 |
| R02b 明细 pass=9 fail=1 | **绿（缺陷）** | 红 | 同上 |
| R02c 明细改成别的套件名 | **绿（缺陷）** | 红 | 同上 |
| R02d 明细重复 | **绿（缺陷）** | 红 | 同上 |

封印级端到端证明（`C:/dsh/_work/probe/r2_seal_proof.sh`，clone 副本内做，不碰正式仓）：

| 场景 | 结果 | 证据 |
|---|---|---|
| 旧实现 + 从未封印的候选仓 + ability 39→38 | `seal rc=0`，**封印成功**（P1 缺陷坐实） | `R01-seal-RED-old.log` |
| 新实现 + 同一场景 | `seal rc=9`，`SEAL_GATE_FLOOR_REGRESSION`：套件 ability 的通过数下限被降低：39 → 38 | `R01-seal-GREEN-new.log` |
| 新实现 + 合法首次封印（下限不动） | `seal rc=0`，`trusted["gate_floor"]` 写入 78 套件/ability=39 | `R01-seal-GREEN-firstseal.log` |
| 新实现 + 已封印仓重封印（下限不动） | `rc=9` `SEAL_RESEAL_UNAUTHORIZED`：重封印需要 Owner 授权记录（既有纪律，非 R01 误判） | `R01-seal-GREEN-keep.log` |

矩阵脚本：`C:/dsh/_work/probe/r2_r01_matrix.py`、`C:/dsh/_work/probe/r2_r03_matrix.py`
（对**真实日志** `exp_all.log` / `exp_compat_real.log` 做篡改，不是玩具输入）；
仓内固定边界：`tests/governance/test_gate_attacks.py`（20 例）、
`tests/governance/test_gate_floor_seal.py::FirstSealWindow`（7 例）、
`NormalDevelopment`（2 例：加断言、加登记套件都必须照常绿）。

## 4. 残余风险（本轮不修，继续登记）

1. **真·首次登记无本地基准**：某仓第一次引入 `gate_expectations.json` 时，本地没有任何历史可比；
   防线下限只能靠候选仓复审 + Owner 审 diff。正式仓实施时属于这一类。
2. **R18V-02**：判据能否确认「断言真的执行过」在仓内无法自证，保持已知信任边界。
3. **R15-03**、`*.import` 假脏、候选树 `verify` 自摘要不一致、嵌套 `.uid` 脏检查：本轮不动。
4. 进程内对手可读 `Callable.get_object()`（若测试体刻意这么做）——见 §2 的架构限制，
   本修复不宣称覆盖。

## 5. 第二轮独立复审的发现与修复（同一轮授权内）

第二轮复审（对象 `2746b254`）判 `FAIL / P0=0 / P1=1 / P2=1`。两条都不是新问题，
而是**第一轮修得不够深**——判据在纯函数里对，在封印入口上被跳过。

### P1-01（R01 的同一条缺陷，换了入口）

复审构造：仓里有 `trusted.json` 但从未封印（`trusted_governance_commit` 为空），
下限文件先入库 `probe=24`、再入库 `probe=20`，`baseline` 重建清单后 `seal`
→ 旧实现 `seal rc=0` 并把 20 写进 `trusted["gate_floor"]`，
而 `_gate_floor_problems()` 单独调用明明报得出「套件 probe 的通过数下限被降低：24 → 20」。

根因：`_gate_floor_problems()` 的调用点被包在 `seal` 的 `if old_com:` 分支内。
旧可信根是否存在是**历史形状**，与「下限有没有被调松」无关；首封（`old_com` 为空）时
整段比较被跳过。第一轮单测全部打在纯函数上，所以全绿却没修好入口。

修法：把这一关移到 `if old_com:` 之外，作为封印的独立前置检查，`old_com` 为空时照常执行。
新增封印级用例（真 git 仓 + 真 `cmd_baseline`/`cmd_seal`，不启动 Godot）：
`tests/governance/test_gate_floor_seal.py::SealLevelWindow`

| 用例 | 结果 |
|---|---|
| `test_first_window_lowering_is_rejected_by_seal`（24→20） | `rc=9` + `SEAL_GATE_FLOOR_REGRESSION` |
| `test_first_window_same_value_is_allowed_by_seal` | `rc=0` |
| `test_first_window_deleted_floor_is_rejected_by_seal` | `rc=9` |
| `test_history_canary_conflict_is_rejected_by_seal` | `rc=9`（见 P2-01） |

复审给出的五种仓形（`down` / `native` / `deleted` / `bad` / `fresh`）复跑：
前四例 `rc=9`，`fresh rc=0`。

### P2-01（历史合并把探针改名冲突压平）

`_floor_max_merge()` 对 `canary_suite` 只保留第一个非空值，于是
`failcheck → secondary → failcheck` 被合并成「没变过」，改名事实被静默丢掉。

修法：合并时记录历史出现过的全部探针名，多于一个值即判冲突并拒绝封印
（提示「探针套件名在历史里出现过多个值 failcheck, secondary，无法确定唯一基准」）。
同时修正：合并前只剔除「HEAD 那一份」（列表末位），不能按值剔除——
「改成 secondary 又改回 failcheck」正是靠同值的旧提交才看得出来。

### 顺带修掉的两处入口级 fail-open

- **治理变更记录解析器**：任何一条记录缺 `files` 字段都会让整份授权被判无效
  （`files` 不是 list → `return False, {}`），而 `reseal` 记录天然没有 `files`。
  本轮把 `reseal` 记录补成 `files: []`；解析器行为只登记不改（扩大改动面不在授权内）。
- **摘要口径**：`_governance_change_auth()` 按 **HEAD blob 原始字节**比对。
  写授权记录必须用 `git show HEAD:<path>` 的字节算 sha256，不能用工作区读盘 + CRLF→LF，
  否则 git 做换行转换时永远对不上（本轮首次重封印就是这么被拒的）。

### 本轮证据

- 单测三文件合计 **65 例 OK**（17.4 s）：`test_gate_floor_seal` 28 / `test_gate_check` 20 /
  `test_gate_attacks` 22，其中 `SealLevelWindow` 4 例是「封印入口」级用例（此前完全缺失）。
- 代码补丁：`C:/dsh/_work/rev20/R2-CODE-5b75d35-to-3896b17.diff`，4 个文件
  （`gate_check.py` / `check_guard.py` / `test_gate_attacks.py` / `test_gate_floor_seal.py`），
  `sha256=363c2baeee23df39b1eaf475b59ea2f59b50ccd854a9da74939b40f760412068`。
- 本仓（r2）已按新判据重封印：`verify --require-sealed` rc=0 / 18 条，工作区干净。
