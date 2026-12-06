# F061 规格：分层依赖扫描（符号级）

## 背景

`grep -r "gameplay/" addons/gmgf/core` 只能抓到写死的路径字符串。下面四种真实违规它抓不到：

```gdscript
extends GmgfLootTable                      # 类名，无路径
var _table: GmgfLootTable                  # 类型注解
const DROP := preload("res://examples/x.tres")   # tres 内部 ExtResource 指向 gameplay
load("res://addons/gmgf/" + "gameplay/x.gd")     # 动态拼接
```

而 grep 又会误报：注释、日志文案、fixture 里的路径字符串都不构成依赖。
所以本 Feature 交付一个**符号级扫描器**，并把「分层矩阵」变成可执行断言。

## 允许 / 禁止

允许修改：

- 新增 `tools/analysis/dependency_scanner.gd`（纯函数扫描器）
- 新增 `tools/analysis/scan_repo.gd`（无头入口，读盘 + 打印 JSON）
- 新增 `tools/analysis/unresolved_allowlist.json`
- 新增 `tests/unit/governance/dependency_suite.gd`
- `tests/run.gd`（只加 `dependency` 一行注册）
- `docs/**`

禁止：改 `addons/**`（扫描器不改被扫对象）、改 `tests/compatibility/**`、`tools/gate.sh`、`tools/feature_status.py`、`tools/run_features.sh`、`tools/governance/**`（受保护目录，另需专项授权）、`AGENTS.md` 与规范文件；不联网、不加依赖、不 commit。

> 注意：设计稿 `docs/governance/04-F061-DESIGN.md` 里写的 `tools/governance/dependency_scanner.gd` **不采用**——`tools/governance` 是受保护目录，普通 Feature 不许写入。落点改为 `tools/analysis/`，语义不变。

## 扫描器契约

```gdscript
extends RefCounted

# 输入：{"res://a/b.gd": "<源码>", "res://a/c.tres": "<文本>", ...}
# 输出：
# {
#   "edges":      [{ "from": String, "to": String, "form": String, "line": int,
#                    "source_layer": String, "target_layer": String, "ok": bool }],
#   "unresolved": [{ "from": String, "line": int, "kind": String, "detail": String }],
#   "stats":      { "files": int, "edges": int, "unresolved": int },
# }
func scan(sources: Dictionary) -> Dictionary
func violations(result: Dictionary) -> Array        # 只返回 ok == false 的边
func layer_of(path: String) -> String               # core/service/gameplay/kits/editor/examples/tests_tools/unknown
func allowed(source_layer: String, target_layer: String) -> bool
```

要求：

- **不读盘、不依赖引擎状态**（测试直接喂合成源码，不需要把违规代码放进 `addons/`）。
- 依赖形态必须逐条提取并附 **准确行号**：

| 形态 | `form` 取值 | 说明 |
|---|---|---|
| `preload("res://…")` | `preload` | 字面量 |
| `load("res://…")` | `load` | 字面量；若目标是 `.tres`，再解析其 `ExtResource` 得到**二跳边**（`form=res`） |
| 动态 `load(expr)` | — | 不进 edges，进 `unresolved {kind:"dynamic_load"}` |
| `extends "res://…"` | `extends_path` | 路径形式 |
| `extends Name` | `extends_class` | 查类名表；查不到进 unresolved `{kind:"unknown_class"}` |
| `var x: Foo`、`func f(a: Foo) -> Bar`、`@export var x: Foo` | `type_annotation` | 查类名表 |
| `x as Foo` / `x is Foo` | `cast` / `is_check` | 查类名表 |
| `Array[Foo]`、`Dictionary[K, V]` | `generic` | 查类名表 |

- **必须排除**（带正向对照）：注释里的路径/类名、普通字符串常量里的路径（没进 `load`/`preload`/`extends`）、`print("res://…")` 这类日志文本。
  字符串常量要能识别 `#` 在字符串里的情况（`"a # b"` 不能被当成注释截断）。
- 类名表来自输入源码里的 `class_name X`；同一类名重复定义记 unresolved `{kind:"duplicate_class"}`。
- 内建类型不加边：`String`/`int`/`float`/`bool`/`Array`/`Dictionary`/`Callable`/`Signal`/`Node`/`Resource`/`RefCounted`/`Object`/`Variant`/`StringName`/`Vector2` 等白名单。

## 分层矩阵（必须与代码一致）

| 来源 \ 目标 | core | service | gameplay | kits | editor | examples | tests_tools |
|---|---|---|---|---|---|---|---|
| core | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| service | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| gameplay | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| kits | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| editor | ✅ | ✅ | ❌ | ❌ | ✅ | ❌ | ❌ |
| examples | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| tests_tools | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

`service → service` 允许（同一层的服务通过注入互持接口，运行时不 `new()`，那是另一条规则）。

违规信息必须包含：来源层、目标层、`from:line` → `to`、命中形态。

## 断言（suite `dependency`，≥34 条，全部无头）

**A 提取（12）** 九种形态各一条，加 `func f(a: Foo) -> Bar` 双类、`.tres` 二跳、`@export` 类型；每条断言「1 条指向 gameplay 的边且行号正确」。

**B 排除与对照（5）**

- 注释里的违规路径 → 0 条边
- 日志字符串里的路径 → 0 条边
- 动态 `load` → 进 unresolved、**不进 violations**
- `extends` 未知类名 → unresolved，不静默通过
- 反向对照：同义写成合规形态 → 违规数 1 → 0

**C 矩阵（12）** 7 个合法组合放行 + 5 个非法组合报错（含文案三要素）。

**D 全仓真实扫描（5）**

- `tools/analysis/scan_repo.gd` 扫 `addons/**/*.gd`：**违规 0 条**
- 扫描到的文件数 ≥ 磁盘实际 `.gd` 数（防空转）
- unresolved 为空，或每项都在 `unresolved_allowlist.json` 里带理由
- 两次扫描结果深相等（幂等）
- 打印耗时，**不进门槛**

门槛：`all ≥ 4169`（4149 + 20）、`compat 10/0`。

## 交付报告要求

SUMMARY 里写：新增文件、每条验收标准对应的断言名、`all`/`compat` 实际数字、扫描到的文件数与边数、unresolved 明细、任何偏离本规格的地方。
