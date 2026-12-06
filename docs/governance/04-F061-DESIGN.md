# F061 任务重新设计（含 F062 / F063 / G-001）

> 状态：**设计草案，未启动**。按你的第 7 条与第 9 条重做，不沿用之前那版「依赖方向 = 路径 grep」的写法。

## 〇、总原则

| 任务 | 内容 | 是否动保护文件 | 谁能执行 |
|---|---|---|---|
| F061 | 分层依赖扫描（符号级） | 否 | 普通 Feature，进当前队列 |
| F062 | 事件总线跨模块重入与丢失 | 否 | 普通 Feature |
| F063 | 数据所有权组合场景 | 否 | 普通 Feature |
| G-001 | 门禁机制完整性（manifest + 哈希 + 状态机收紧） | **是** | **独立治理任务，需你单独授权，不进 Feature 队列** |

三条 Feature 都**不修改** `tests/compatibility/**`、`tools/compat_host/**`、`tools/gate.sh`、`tools/run_phase1_gate.sh`、`tests/run.gd` 协议段。
在 `tests/run.gd` 的注册列表里加一行是允许的（F053–F060 一直是这么做的，协议段指参数解析与 `SUMMARY` 输出）。
如果任何一条在做的时候发现**必须**改 `gate.sh` 才能完成——**停手，写 SUMMARY 说明**，不要顺手改。这是硬约束。

---

## 一、F061：分层依赖扫描（符号级，不是字符串 grep）

### 为什么 grep 不够（这是上一版设计的致命缺陷）

`grep -r "gameplay/" addons/gmgf/core` 只能抓到写死的路径字符串。下面四种真实违规它一个都抓不到：

```gdscript
# 1. extends 一个 class_name，无路径
extends GmgfLootTable

# 2. 类型注解引用
var _table: GmgfLootTable

# 3. 资源里挂脚本
const DROP: Resource = preload("res://examples/card_demo/data/drops.tres")  # tres 内部 ExtResource 指向 gameplay

# 4. 动态加载（字符串拼接）
var path := "res://addons/gmgf/" + ("game" + "play") + "/loot/loot_table.gd"
load(path)
```

另外 grep 会**误报**：注释里、日志文案里、测试夹具里的路径字符串都不构成依赖。

### 扫描器设计

新增 `tools/governance/dependency_scanner.gd`（`RefCounted`，纯函数式，输入是「路径 → 源码文本」的字典，不自己读盘、不依赖引擎状态）。这样测试可以直接喂合成源码，不需要把违规代码放进 `addons/`（否则 `compat` 会红，而且真有违规代码躺在仓里是更糟的事）。

**提取的依赖形态**（每条都要单独断言）：

| 形态 | 例子 | 解析方式 |
|---|---|---|
| `preload` 字面量 | `preload("res://a/b.gd")` | 字面量 → 路径 |
| `load` 字面量 | `load("res://a/b.tres")` | 字面量 → 路径，再解析 `.tres` 的 `ExtResource` 二跳 |
| `load` 动态 | `load(prefix + name)` | 记为 `dynamic`，**必须出现在 unresolved 列表**，不许静默放行 |
| `extends` 路径形式 | `extends "res://a/b.gd"` | 路径 |
| `extends` 类名形式 | `extends SomeClass` | 查全仓 `class_name` 表 → 路径；查不到记 unresolved |
| 类型注解 | `var x: Foo`、`func f() -> Foo`、`func f(a: Foo)` | 查类名表 |
| 转换/判断 | `x as Foo`、`x is Foo` | 查类名表 |
| 泛型数组 | `Array[Foo]` | 查类名表 |
| 导出类型 | `@export var x: Foo` | 查类名表 |
| 资源字面量 | `preload("res://x/y.tres")` | 路径 + tres 内 `ExtResource("n","res://...")` 二跳 |
| Autoload 名 | `ProjectSettings` 里的 autoload | 名称表（当前 0 个 autoload，写成「集合为空也要有断言」） |

**排除项**（必须做正向对照，证明排除是真的按语法在排除）：

- `#` 注释里的路径、类名
- 普通字符串常量里的路径（没进 `load`/`preload` 的）
- `print("res://addons/gmgf/gameplay/x.gd")` 这类日志文本

### 分层允许矩阵（断言表）

| 来源 \ 目标 | core | service | gameplay | kits | editor | examples | tests/tools |
|---|---|---|---|---|---|---|---|
| core | ✅ | ✅（注入，不 `new()`） | ❌ | ❌ | ❌ | ❌ | ❌ |
| service | ✅ | ⚠️ 仅注入接口 | ❌ | ❌ | ❌ | ❌ | ❌ |
| gameplay | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| kits | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| editor | ✅ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ |
| examples | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| tests/tools | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

### 断言清单（34 条，全部可无头执行）

**A 组：提取能力（12 条）**
1–6：上表前六种形态各一条，断言「得到 1 条指向 gameplay 的边，且带 `file:line`」
7–9：`as` / `is` / `Array[Foo]` 各一条
10：`func f(a: Foo) -> Bar`（参数 + 返回两个类）→ 2 条边
11：`.tres` → 二跳解析到 gameplay 脚本
12：`@export var x: Foo`

**B 组：排除与正向对照（5 条）**
13：注释里的 `preload("res://.../gameplay/x.gd")` → 0 条边
14：日志字符串里的路径 → 0 条边
15：动态 `load(拼接)` → **unresolved 里出现，且违规列表不含它**（两种情况必须区分）
16：`extends` 一个不存在的类名 → unresolved，不是静默通过
17：**反向对照**：把一条本来违规的 fixture 改成合规写法的同义代码 → 违规数从 1 变 0（证明检测器不是恒报错）

**C 组：矩阵判定（12 条）**
18–29：矩阵里 7 个合法组合各 1 条放行断言 + 5 个非法组合各 1 条报错断言；报错信息必须包含 `来源层`、`目标层`、`file:line`

**D 组：全仓真实扫描（5 条）**
30：扫描 `addons/**/*.gd` 的真实结果 **违规 0 条**（当前仓库是干净的，这条同时是「不许倒退」的守卫）
31：扫描文件数 ≥ 实际文件数（防止扫描器空转当通过）
32：unresolved 列表为空，或每一项都在 `tools/governance/unresolved_allowlist.json` 里带理由
33：两次扫描结果深相等（幂等）
34：扫描耗时打印（**不进门槛**，只记录；你说过绝对性能数字不进门槛）

### 交付边界

- 允许路径：`tools/governance/**`（新建）、`tests/unit/governance/**`（新建）、`tests/governance/fixtures/**`（新建）、`tests/run.gd` 加一行注册、`docs/**`
- **禁止**：`addons/**`（扫描器不改被扫对象）、`tests/compatibility/**`、`tools/gate.sh`、`tools/run_phase1_gate.sh`
- 门槛：`all ≥ 4149 + 20`、`compat 10/0`

---

## 二、F062：共享事件总线的重入与丢失（跨模块）

### 现状（已核）

- `event_bus.gd:78 publish()` 在派发期间被再次调用 → 返回 `ERR_BUSY`，内层事件**不投递**
- `tests/unit/events/events_suite.gd:69-85` 断言了这一点，但：**单总线、同模块、没有计数口径**，也没有「被丢掉的事件多不多、谁丢的、能不能查」的证据

### 设计

1. **加只读计数**（兼容性新增，按新分级自动执行）：`rejected_publishes() -> int`、`last_rejected() -> Dictionary`（含事件名与调用序号）
2. 断言组（26 条）：
   - 跨模块：真实 `GmgfModuleInstance` 装配 A、B 两个模块；A 订阅、B 发布、A 在回调里发布 → 内层 `ERR_BUSY`，`rejected_publishes()` 从 0 → 1
   - 派发中 `unsubscribe` 自己 → 其余订阅者仍收到（不跳过、不漏）
   - 派发中 `subscribe` 新订阅者 → **本事件不投递给它**（语义写死并断言）
   - 5 个订阅者 × 1000 次发布 → 每个恰好收到 1000（不丢）
   - 两层嵌套重入 → 只丢最内层，外层完成，计数 = 1
   - 同一发布者连续发布 3 条 → 接收顺序一致（只保证同源顺序，不承诺跨源）
   - 单个 handler 返回错误/抛错 → 不影响其余订阅者（错误隔离）
   - 断开后再连 → 计数不串
3. 允许路径：`addons/gmgf/core/events/**`、`tests/**`、`docs/**`

> 这条的治理价值：现在「重入会被拒绝」是个**实现细节**，只在单测里出现过。跨模块之后，一个模块在事件里触发另一个模块，就会静默丢事件——除非调用方检查 `ERR_BUSY`。计数把「静默」变成「可观测」。

---

## 三、F063：数据所有权（组合场景，不是通知顺序）

### 为什么现在不算证明

`health_component.gd` 的 `_commit()` 先改状态再发 `HEALTH_CHANGED`。这只证明**通知时状态已是新值**，即顺序正确。它不能证明：

- 只有 health 在写这个状态（可能有别的组件也存了一份 `current_health`）
- 派生值（最大值修正后）是从权威重算的，还是各自缓存的
- 组合两个以上模块后，消费者读到的是不是同一个值

### 设计

三个真实模块组合：`health`（权威）+ `attribute`（修正 `max_health`）+ 一个只读消费者（用现有 `progression` 或写一个最小消费者）。

断言组（24 条）：

**A 唯一写入者（静态，6 条）**
1. 全仓扫描：字段 `_current_health` 的赋值只出现在 `gameplay/health/health_component.gd`
2. 全仓扫描：`current_health` 的 setter 只有一处
3. 正向对照：fixture 里在别的模块赋值 → 扫描器必须报错
4. 消费者模块不持有 `current_health` 字段（只有读取方法）
5. `maximum_health` 同理（权威是 attribute，health 只读）
6. 事件 payload 里的 `current_health` 不是独立存储

**B 可重算（5 条）**
7. 独立重算 `clamp(base + Σmodifiers)` == 运行时 `current_health`
8. 连续三次修改后仍相等（防累积漂移）
9. 修正在 `HEALTH_CHANGED` 之后到达 → 重算值与运行时值仍一致（顺序无关）
10. 死亡/复活边界上仍可重算
11. 重算函数本身不读运行时缓存（纯函数断言）

**C 组合一致（7 条）**
12. 一次 `heal()` 之后，同一帧内三处读取（直接 API / 消费者缓存 / 事件 payload）三值相等
13. 消费者在 `dispose()` 之后，authority 仍正确（证明消费者不是写入者）
14. 消费者先于 authority 释放不崩、不改变 authority 值
15. 两个消费者同时订阅 → 都收到新值，且都不改它
16. 在 `HEALTH_CHANGED` 回调里再次 `heal()` → 按定义返回 `ERR_BUSY` 或被拒绝，最终值可预测
17. 绕过 API 直接改字段（模拟影子写入）→ 提供的不一致检测能报出来
18. 存档往返后，重算值仍等于运行时值

**D 反向（6 条）**
19–24：每条静态/运行时断言配一个「故意破坏」的对照：加一个影子字段、把重算换成缓存、让消费者写状态——各自必须被抓到

> 这条的判定标准写在 `03-ENGINEERING-STANDARD-EXTENSION.md` 第 6 节：三条证明都齐了才算「数据权威单点」。

---

## 四、G-001：门禁机制完整性（独立治理任务）

**不进 Feature 队列，必须你单独授权。** 详细问题清单见 `05-GATE-INTEGRITY.md`。

一旦获授权才做的事：

1. `tools/guard_manifest.json`：保护文件路径 + `sha256` + 引入版本
2. `tools/check_guard.py`：与清单比对，输出 `GUARD OK` / 差异清单
3. `run_features.sh`：codex 调用前后各跑一次，**变更即拒绝提交**
4. `feature_status.py`：
   - `accept` 要求 `awaiting_review == true`
   - 记录 `implemented_by`（`start` 时的执行者）与 `accepted_by`，二者不得相同
   - baseline 单调：新 `all` 小于现 baseline 时拒绝
5. CI 增加 `GUARD OK` 步骤
6. 新增 ADR：`ADR-00xx-gate-integrity.md`，写明谁能改守门文件、怎么留痕

预计 22 条断言 + 1 条 CI 步骤。**它会改到 `run_features.sh` 与 `feature_status.py`（执行体系）**，所以必须你批。

---

## 五、顺序与依赖

```
F061（扫描器，独立）──┐
F062（事件总线，独立）─┼─→ 都完成后，G-001 才有意义（G-001 依赖 F061 的扫描器做「保护文件是否被改函数签名」的补充）
F063（数据权威，独立）─┘
```

三条 Feature 之间无依赖，可以串行跑（当前队列一次一条）；G-001 必须最后，且单独授权。

## 六、不需要做的（你否掉的方向）

- ❌ 强制所有模块共用一个时间服务 → 改为「同域同源 + 域间不混算 + 可注入」（在 F061 里做静态扫描，注入测试在 F064 之后再排）
- ❌ 把「先提交再通知」当作数据权威证明 → 见 F063
- ❌ 把 12 节草案的完成标准写进任何文件 → 不写
- ❌ 让普通 Feature 顺手修门禁 → 拒绝，走 G-001
