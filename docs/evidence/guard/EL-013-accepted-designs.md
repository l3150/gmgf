# EL-013 已知残余与定型决策（accepted-design 登记）

状态：**助手建议方案，待 Owner 书面确认**（`Owner 确认` 一栏为空即未确认）。
本文件不是授权凭据，也不改变任何判据；它只记录「这些问题已知、为什么不修 / 修不动」，
避免每一轮复审重复发现同一条。

| 编号 | 问题 | 现状 | 建议处置 | 是否 Owner 已确认 |
|---|---|---|---|---|
| N-04 | `trusted.json` 无认证能力：攻击者可直接伪造一份「已封印」状态，`verify --require-sealed` 给 rc=0（仓内自校验无法证明「谁封印的」） | 未修 | 接受现状。控制点在仓外：Owner 亲自执行 seal，并在仓外记录/核对封印根 SHA 与清单摘要（封印动作本身是人对人的信任锚） | 空 |
| L-04 | 同上，历史记录里的表述 | 已存在 | 与 N-04 合并为同一条 | 空 |
| F-08 | 清单 `repo` 整键视为 volatile：换目录克隆不触发漂移 | 已定型 | 保留。`repo` 只影响报告显示，不参与判据 | 空 |
| F-05 | `exclude` 的语义边界 | 已定型（原登记作废） | **不再**是「把路径移出保护面」的通道：`exclude` 只允许出现在 `tools/governance` 树上、只允许点名 `guard_manifest.json` / `trusted.json`（这两个文件的内容本身就在树摘要之外），其它任何写法一律判非法（verify rc=2 / seal rc=9）。退出保护面只有一条路：真删文件并在 `removed[]` 里点名。原登记「加 exclude 后不再受保护」与实现不符，已撤销 | 空 |
| F-05b | 退休即永久不在保护面：`removed[]` 点名 + 条目已从清单删除（经授权缩减）后，该路径日后被重建不受校验 | 已定型 | 接受。退休语义就是「此后不管」；若要求「重建必须重新授权」，需新增墓碑机制（设计变更，待 Owner 决定） | 空 |

## 12th R12 后的判据变更（保护面下限）

- **保护面下限 = 磁盘事实**：凡是磁盘上仍存在的静态受保护文件/目录，清单必须包含它；`protected: []`、「靠授权记录把活文件移出保护面」都封不出去（seal rc=9）。
- **seal 与 verify 同源**：seal 的封印前置门现在跑与 verify 相同的完整协议判据（不再只比摘要），因此「seal rc=0 ⇒ verify rc=0」由构造保证，而不是靠两处代码碰巧一致。
- 夹具里 `tests/run.gd` 的协议占位原本缺 `BEGIN`/`SUITES` 分支，正是历史「能封出 verify rc=2 的根」的样本；已补成结构合法内容。
- **13th R13**：① 协议块集合必须与清单登记**完全一致**——多一个未登记块即 fail-closed（否则用 `# === PROTOCOL:x BEGIN/END ===` 包住任意 GDScript 就能绕过残差）；② 保护面下限对**文件与目录都按磁盘事实**，14 个静态文件不再能靠「删条目 + 自述 removed」裁剪；③ `removed[]` 的粒度是**逐个文件**（单文件退休已实测 seal 0 / verify 0）。
④ **整树退休的合法通道**（14th R14-03 更正）：`removed[]` 同时点名**目录名**与该目录下的**全部文件**，
并真的把目录从磁盘删掉，即可 `seal rc=0 / verify rc=0`（实测 C7d）。只点目录名、或只点文件、或删条目留目录，
三种半套写法都会被拒（`SEAL_PROTECTED_SHRINK` / 「未点名」 / 「目录不存在」）。此前 ④ 写的「无合法通道」是错的：
当时那条记录漏了 `reseal_from`，是我的复现脚本不完整，不是产品缺口。
（15th R15-02 更正两处自相矛盾）删条目**不会**被 `SEAL_PROTECTED_SHRINK(+fields)` 拒——C7c 实测「删条目 + 目录已删」
就是 `seal 0 / verify 0`；C7d（目录名 + 全部文件 + 真删目录）同样是 0/0。两种写法都合法，**不需要为 tree 退役再立新法**，
本条即立法。只有「留条目删目录」（C7e/C7f，`目录不存在`）与「只点目录名/只点文件」（C7a/C7b，`SEAL_PROTECTED_SHRINK`）被拒。

## 关于 seal 退出码（对应复审 9th N-04 相邻问题）

`seal` 实际返回 `0 / 2 / 4 / 6 / 9`（4 = 缺少清单/封印文件，先跑 baseline），各自含义见 `tools/governance/check_guard.py` 顶部文档字符串。
**不归并**：2、4、6 表示「前提不满足」（清单摘要不一致、缺清单、工作区脏），9 表示「判据拒绝」；
压成同一个码会让审计无法区分「操作者还没准备好」与「被判定为攻击」。

## 14th R14 后的判据变更（分支重名 + 协议载体下限）

1. **match 分支重名 = 解析错误**（R14-01 blocker 的一半）。GDScript 的 `match` 执行**首个**匹配分支，
   而解析时按名写 dict 是后者覆盖前者：在 `"probe":` 前插一个同名分支，注入体照常执行，摘要比对看的却是原分支，
   残差又把分支体整段剔除 → `verify --require-sealed` rc=0、`gate.sh` GATE OK 且 pass 计数 +1。
   现在 `parse_run_gd` 对同一分支名出现两次直接记解析错误，`verify` rc=2 / `seal` rc=9。
2. **新增分支名仍按设计允许**（`test_new_registration_allowed`）：加一个套件本来就该只改 runner +
   新增测试文件，不该逼着重封印。代价是"新增分支里写假断言"这条路仍然开着 → 归入下面第 4 条的 Owner 决策。
3. **协议载体本身进下限**（R14-02 high）：`tests/run.gd` 是 `gdscript_protocol` 单元，不在 `_STATIC_FILES` 里，
   于是"删条目 + 同步 trusted 摘要"就能让整块协议判据停用。现在 `_FLOOR_EXTRA_FILES` 把载体算进保护面下限：
   磁盘上还有这个文件、清单里没有它 → 拒绝封印。
4. **未修、需 Owner 决策**（R14-04/R14-05）：
   - `tests/unit/**`、`tests/integration/**`、`addons/**` 在保护面之外，且 `gate.sh` 只判 `fail=0`、没有断言数下限，
     所以"删掉若干探针家族"能得到 `pass` 变小但仍 `GATE OK` 的结果。要不要把测试体纳入保护面（以及纳入后
     开发成本），是产品口径问题，不是判据缺陷。
   - `tools/gate.sh --import` 会写受跟踪的 `*.import` 文件，随后的 `seal` 因此 rc=6（工作区脏）。CI 与封印同树
     串行时必然互相干扰，应在 CI 里分开工作区，或把 `*.import` 归入 volatile 声明——同样需要 Owner 拍板。

## 15th R15 后的判据变更（协议单元内部字段双向校验）

**漏洞**：`arms` / `suite_names` / `residual_sha256` 三个字段此前只做**正向**比对（清单登记了的分支必须存在且未改），
但没有反向判据。于是「从清单里删掉一行分支摘要」或「清空 `suite_names`」+ 一条可写的治理变更记录 → `seal rc=0`，
随后向受保护的 `tests/run.gd` 注入 `_record(true, ...)` → `verify --require-sealed` 仍 rc=0（CI 判据 `gate.yml:43`），
`gate.sh all` 还 GATE OK、pass 4469→4470。同族变体可整套静默删除 suite、或把「分支未执行断言」守卫改成 `if false:`。

**判据**：文件里有什么，清单就必须登记什么。三条反向检查：
1. 文件里的分支名未登记 → 拒绝（`存在未登记的分支`）；
2. `SUITES` 里的名字未登记在 `suite_names` → 拒绝（`存在未登记的测试注册`）；
3. 清单缺 `residual_sha256`（而文件有协议块与 SUITES）→ 拒绝（`清单缺少协议残差摘要`）。

**代价（有意接受）**：改 `tests/run.gd` 必须重新 baseline。它本来就是受保护载体，改它本就该走治理变更；
`test_new_registration_allowed` 因此改名 `test_new_registration_requires_rebaseline`，断言「未重建清单 → rc=2，
重新 baseline 后 → rc=0」，把合法演进路径也测到了。

## 16th R16 后的判据变更（协议区下限，堵「删标记 = 合法无块」）

**漏洞**：协议块与残差的「存在性」由**被保护文件自己的注释行**决定。`check_run_gd` 三处前提都是
`info["blocks"] and info["suite_line"]`，于是删掉 4 行 `# === PROTOCOL:... ===` 后：baseline 生成
`blocks=[]` / `residual_sha256=""` 的清单 → `seal rc=0` → 分支体之外（`_run` 的 SUMMARY/`_pass`/`_fail`/`quit`、
`_run_suite` 序言与「未执行断言」守卫）全部失守。实测可把真实失败洗成
`verify rc=0` + `gate.sh all pass=4469 fail=0 / GATE OK`（真跑出 `FAIL R16-FORCED-FAILURE`）。

**判据**：
1. `gdscript_protocol` 条目必须至少登记一个协议块（`清单未登记任何协议块`）；
2. `residual_sha256` 必须非空，且**不再以「文件里有块」为前提**（`清单缺少协议残差摘要`）；
3. `blocks[*].begin/end` 模板必须与协议格式一致（声明与实际不能长期不一致）。
回归用例：`test_protocol_markers_deleted_rejected`（删标记 → verify rc=2 且理由是「协议区…缺失」）。

**有意不加的**（R16-02）：`const_preloads` 不加反向判据。多一行 `const X = preload(...)` 不构成注入原语
——它不被分支引用就不会执行，而加分支必须先重新 baseline（R15-01 已关）。保留
`test_const_preload_added_allowed`，让「新增测试 = 改 runner + 加文件」的开发流程不必重封印。

**留给 Owner 的硬证据**（R16-05）：一旦 runner 失去保护，`fail=0` 与退出码可就地伪造。门禁侧要能自证，
需要「断言数 / pass 下限 + 门禁独立统计」，这不是检查器能补的，是门禁设计问题。

## 17th R17 后的判据变更（SUITES 行进残差；preload 的真实原因）

**漏洞（R17-01，第九个载体）**：`const SUITES: Array[String] = [...]` 整行被残差**整行剔除**，行内只比对引号里的名字。
在 `]` 后同行追加 `; func _finalize() -> void: print("SUMMARY suite=all pass=4469 fail=0"); quit(0)` 既不入残差、
也不改名字——250 行盲区扫描里它是唯一允许同行追加的行。追加后真输出 `FAIL 故意失败` 的套件仍被
`gate.sh` 判 GATE OK，且该状态可经 baseline+seal 固化成合法可信根（残差与原始相同 `80c603193ad6`）。

**判据**：SUITES 行不再剔除，整行（类型声明、名字顺序、行尾追加）都进残差。`Array[String]`→`Array`、
交换名字顺序、行尾追加语句三种改动全部 `verify rc=2`。回归：`test_suites_line_inline_append_rejected`。

**R17-03 更正 R16-02 的理由**：原来写「preload 不被分支引用就不会执行」是**错的**——`const X = preload(...)`
会在加载期触发被载脚本的 `static func _static_init()`（实测 `STATIC-INIT-RAN` 先于 `INITIALIZE-RAN`）。
单独一行 preload 仍不足以伪绿，真实原因是**加载期还没有主循环**（`Engine.get_main_loop()` 为 null）且
SUMMARY 顺序在前，不是「不执行」。结论仍为 low，但理由以此为准。

**R17-04 补测**：`test_protocol_markers_deleted_seal_rejected` 覆盖 seal 侧（此前只有 verify 侧用例）。
