# F063 规格：数据所有权（组合场景，不是通知顺序）

## 一、要证明什么

`health_component.gd` 的 `_commit()` 先改状态再发 `HEALTH_CHANGED`，只能证明「通知时状态已是新值」。它证明不了三件事：

1. 只有 health 写这个状态（别处是否存了第二份 `_current_health`）；
2. 派生值（最大值修正后）是从权威重算的，还是各自缓存；
3. 三模块组合后，消费者读到的与权威是同一个值。

本 Feature 用**真实组合**证明：`health`（唯一写入者）+ `attribute`（`max_health` 的权威）+ 一个只读消费者，三条证明缺一不可。

## 二、允许改动

- `addons/gmgf/gameplay/health/**`（含新增的只读消费者文件）
- `tests/unit/health/**`、`tests/run.gd`（只新增 `health_ownership` 注册与 preload）
- `docs/**`

禁止：`addons/gmgf/gameplay/attribute/**` 及其它 gameplay 模块、`core/**`、`tools/**`、`tests/compatibility/**`、`examples/**`、规范与 `AGENTS.md`。不联网、不加依赖、不 `git commit`。

`attribute` 只允许**读**（`get_value` / `explain` / `add_modifier` 由测试调用），不许改它的实现。

## 三、新增的生产代码（最小）

### 1. `health_component.gd` 增加只读一致性检查

```gdscript
## 用调用方算出的期望值核对权威值。只读：不改状态、不发事件。
## 返回 {"ok": bool, "expected": float, "actual": float, "mismatch_total": int}
## 不一致时 mismatch_total 自增（单调），用于「影子写入」检测证据。
func verify(expected: float) -> Dictionary

## 累计发现的不一致次数；未发现过为 0。只读。
func mismatch_total() -> int
```

要求：
- 用**精确比较**（`expected == actual`）而不是近似，测试侧负责构造精确值（`0.1 + 0.2` 这类不可精确的值不许出现在用例里）。
- `verify()` 不得触发 `HEALTH_CHANGED`，不得改 `current_health`。
- 未 `configure` 时 `verify()` 返回 `ok=false`、`actual=NaN`，且不计入 `mismatch_total`。

### 2. 新增 `addons/gmgf/gameplay/health/health_reader.gd`（只读消费者）

```gdscript
class_name GmgfHealthReader
extends RefCounted

func bind(health: GmgfHealthComponent, bus: GmgfEventBus) -> Error
func read() -> float              ## 最近一次 HEALTH_CHANGED 带来的值；未收到过返回 NAN
func received_count() -> int
func snapshot() -> Dictionary      ## {"health": float, "max": float, "received": int}
func dispose() -> Error
```

要求：
- **没有任何写入路径**：不得出现 `_health =` / `set_health` / `current_health(` 之外的赋值；`dispose()` 后 `read()` 返回 `NAN`、`received_count()` 保留历史。
- `bind()` 重复调用返回 `ERR_ALREADY_IN_USE`；`bind()` 前 `read()` 返回 `NAN`。
- 不得读取文件、不得 `res://`、不得 `get_tree()`。

## 四、验收标准（27 条，全部无头可跑）

**A 唯一写入者（静态扫描，6 条）**

1. 全仓扫描：对 `_health` 的赋值只出现在 `addons/gmgf/gameplay/health/health_component.gd`。
2. 扫描：`health_component.gd` 内对 `_health =` 的赋值点只有 `_commit` 与 `configure`/`revive` 这些既有写入路径，新增的 `health_reader.gd` 与测试文件内 0 处。
3. 正向对照：fixture 文本（内联字符串，不写盘）在别的模块里加一行 `_health = 1.0` → 扫描器必须报错。
4. 消费者不持有可写健康字段：`health_reader.gd` 里 `_health`/`_current_health` 赋值 0 处，只有 `_last`。
5. `maximum_health` 权威在 attribute：`health_component.gd` 不出现 `base + modifier` 的求和实现（只调 `get_value`），扫描断言。
6. 事件 payload 不独立存储：`HEALTH_CHANGED` 的 payload 每次从当前状态构造（`verify()` 前后 `mismatch_total` 不变即证明没有旁路写）。

**B 可重算（5 条）**

7. 测试侧独立重算 `clamp(attribute.get_value(&"health"), 0, get_value(&"max_health"))` == `current_health()`。
8. 连续 3 次 `heal`/`apply_damage` 后仍相等（防漂移）。
9. 先 `refresh_maximum()` 再发 `HEALTH_CHANGED` 与先发事件再 `refresh_maximum()` 两种顺序，最终重算值都等于运行时值。
10. 死亡（`0`）与复活边界上重算仍等于运行时值。
11. 重算只用 attribute 的公开只读接口（`explain()` 里能取到 base 与 modifier 列表），证明它不是读 health 的缓存。

**C 组合一致（7 条）**

12. 一次 `heal()` 后，同一帧内三处取值相等：`health.current_health()` / `reader.read()` / 事件 payload 的 `health` 字段。
13. `reader.dispose()` 之后 authority 仍正确（值不变、`verify()` 仍 ok）——证明消费者不是写入者。
14. 先 `dispose()` 消费者、再 `dispose()` authority 不崩；反向顺序也不崩，且 authority 值不被消费者影响。
15. 两个 reader 同时订阅 → 都收到新值、`received_count()` 各为 1，且都不改 authority（`verify()` ok）。
16. 在 `HEALTH_CHANGED` 回调里再次 `heal()` → 内层返回 `ERR_BUSY`（复用 F062 的计数语义），最终值可预测且 `verify()` ok。
17. 绕开 API 直接构造不一致（测试侧把 reader 的缓存手动改成错误值）→ `verify()` 报 `ok=false` 且 `mismatch_total` 自增（证明检测不是恒真）。
18. 重建往返：`dispose()` 后用同一 attribute 与初始值重建 `health`，重算值仍等于重建后的运行时值（证明权威值可由数据重算，不依赖旧实例的缓存）。

**D 反向对照（6 条）**

19. 扫描器把「别的模块赋 `_health`」的 fixture 判为违规（对应 1/3）。
20. 扫描器把「reader 里出现 `_health =`」的 fixture 判为违规（对应 4）。
21. 把 `verify()` 改成恒 `ok=true` 的 fixture → 断言 17 必须失败。
22. 把重算函数改成读 `health.current_health()` 的 fixture → 断言 11 必须失败。
23. 让 reader 在回调里回写 authority 的 fixture → 断言 13/15 必须失败。
24. 把 payload 改成引用内部字典（不复制）→ 断言 6 必须失败（改 payload 后再次 `verify()` 仍 ok）。

**全量（3 条）**

25. 既有 `health` suite 全绿，断言数不减少。
26. 新 suite `health_ownership` 全绿且 `pass ≥ 24`（27 条标准，含反向对照）。
27. `all ≥ 4281`（基线 4261 + 20）、`compat` 保持 `10/0`。

## 五、交付

- 新增 `tests/unit/health/health_ownership_suite.gd`（＋如需 fixture 文本，内联常量，不写盘）。
- `health_reader.gd` 是新文件；`plugin.gd`、其它模块一律不动。
- 交付时必须贴 `--suite=health`、`--suite=health_ownership`、`--suite=all`、`--suite=compat` 四条真实 `SUMMARY`。
