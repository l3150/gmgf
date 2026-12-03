# P8-03 输入映射与本地化

## 输入映射

`GmgfInputService` 按实例持有动作和按键的映射。调用方提供每次查询用的原始轴值和按键状态，负责快照的持久化。

| 公共 API | 行为 |
|---|---|
| `bind(action: StringName, keys: Array[StringName]) -> Array[Dictionary]` | 替换该动作的绑定，保留键的首次出现顺序。忽略空动作和空键，无有效键时移除该动作。允许跨动作共用键，返回其他动作中与本次绑定相交的 `{action, key}` 条目。 |
| `unbind(action: StringName)`、`unbind_key(action: StringName, key: StringName)` | 删除整个动作或单个键。删除最后一个键时移除动作，缺失项可重复删除。 |
| `conflicts() -> Array[Dictionary]` | 对每个共用键列出所有参与者，每个 `{action, key}` 只出现一次。按动作登记和动作内的键顺序返回。 |
| `rebind(action: StringName, old_key: StringName, new_key: StringName) -> Error` | 按原位置换键。旧键缺失返回 `ERR_DOES_NOT_EXIST`，新键为空返回 `ERR_INVALID_PARAMETER`。新键被任一动作占用时返回 `ERR_ALREADY_EXISTS`，整个表保持原样。旧键与新键相同返回 `OK`。 |
| `axis(action: StringName, raw_value: float, deadzone: float = 0.2) -> float` | `abs(raw_value) <= deadzone` 时返回零。其余值按 `(abs(raw_value) - deadzone) / (1 - deadzone)` 归一化并保留符号。仅由数值入参决定结果。负死区按零处理，死区不小于 1 或任一数值非有限时返回零。 |
| `combine_axis(pos: float, neg: float, deadzone: float = 0.2) -> float` | 先计算 `pos - neg` 再应用同样的死区规则。两方向值相同则结果为零。 |
| `is_pressed(action: StringName, pressed: Dictionary) -> bool` | 调用方每次传入按键状态字典。任一绑定键的值为布尔值 `true` 时返回 `true`。缺失条目按未按下处理。 |
| `snapshot() -> Dictionary`、`apply(saved: Dictionary) -> Error` | 导出独立的动作 ID 到按键 ID 数组的字典。应用时接受 `StringName` 和 `String`，并保留跨动作共用键。空字典清空映射。格式错误（包括单个动作无键、空 ID 或动作内重复键）返回 `ERR_INVALID_DATA`，继续使用原表。 |
| `dispose()` | 清空映射并关闭实例，可重复调用。旧实例的 `apply` 和 `rebind` 返回 `ERR_UNAVAILABLE`，`bind` 返回空列表，纯轴计算仍可用。 |

## 本地化

`GmgfLocalizationService` 按实例持有调用方登记的文本表、当前语言、回退链和缺键诊断。调用方负责语言表来源、呈现和字体。

| 公共 API | 行为 |
|---|---|
| `add_table(lang: StringName, table: Dictionary) -> Error` | 复制后登记 `String` 或 `StringName` 键和文本值。重复语言返回 `ERR_ALREADY_EXISTS` 并保留旧表。空语言 ID 返回 `ERR_INVALID_PARAMETER`，非文本类型的表项返回 `ERR_INVALID_DATA`，无效表不会部分登记。 |
| `set_language(lang: StringName)`、`language() -> StringName` | 语言选择立即生效，可在登记文本表之前设置。初始语言为空。 |
| `set_fallback_chain(chain: Array[StringName])`、`fallback_chain() -> Array[StringName]` | 设置和读取时分别复制有序回退链，初始链为空。 |
| `t(key: StringName, args: Dictionary = {}) -> String` | 先查当前语言，再按回退链顺序查找。文本条目存在即命中，空译文也是有效值。命中后替换占位符。全链未命中时返回原键并累计次数。 |
| `translate(text: String, args: Dictionary = {}) -> String` | 将原文中匹配参数的 `{name}` 替换为参数的字符串值。缺少参数的占位符保持原样，插入的参数文本只处理一次。 |
| `missing_keys() -> Array[StringName]`、`missing_count(key: StringName) -> int` | 返回按首次全链缺失排列的去重键列表，或查询某个键的累计缺失次数。 |
| `languages() -> Array[StringName]`、`keys_count(lang: StringName) -> int` | 按登记顺序返回语言副本，或查询指定语言的条目数。未登记语言计为零。 |
| `dispose()` | 清空文本表、语言选择、回退链及缺键数据，释放占位符解析器。可重复调用。旧实例拒绝再登记表，返回 `ERR_UNAVAILABLE`。`t` 返回原键且不累计缺失。 |

## 宿主装配与回收

- 在 Profile 中加入 `GmgfInputModule.manifest()` 与 `GmgfLocalizationModule.manifest()`。清单 ID 为 `service.input.module` 和 `service.localization.module`。消费者分别用 `service.input` 和 `service.localization` 声明依赖。
- 宿主工厂显式注入现有的 `GmgfServiceModuleRegistry`。壳在激活时创建并登记服务，宿主成功启动后统一发布。用现有的 Profile overrides 可各自禁用。停用会注销并释放当轮实例，再次激活时构造新实例。
- 两项服务互无依赖，沿用已有宿主 API 和开关。输入快照由调用方管理，字典可直接使用，也可经 JSON 往返。此包新增两项服务，无既有存档迁移。

## P8-03 交付记录

门禁通过，待项目负责人复核。验证环境为 Windows NT 10.0.26300.0 和 Godot `4.5.stable.official.876b29033`。实现前 `svc_io` 尚未注册，退出 1。P8-02 的 `svc_state` 和聚合基线均退出 0。

```text
SUMMARY suite=svc_io pass=0 fail=1 skip=0
SUMMARY suite=svc_state pass=135 fail=0 skip=0
SUMMARY suite=all pass=2162 fail=0 skip=0
```

以下四条交付门禁均退出 0。聚合日志中的探针和故障注入诊断与基线一致。基准测试产生的临时归档已清理，原有基准文件已按原字节还原。

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=svc_io
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

```text
SUMMARY suite=svc_io pass=141 fail=0 skip=0
SUMMARY suite=all pass=2303 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

| 检查 | 实测 |
|---|---|
| 归一化和两键合成 | 死区为 0.2 时，`0.1 → 0`、`0.5 → 0.375`、`-0.5 → -0.375`，容差 `1e-6`。死区为 0 时，`±0.5 → ±0.5`。`combine_axis(1.0, 1.0) → 0`。 |
| 绑定冲突和快照 | `conflicts()` 列出动作 `first`、`second` 共用的 `k1`。占用重绑返回 32，整表保持原样。旧键缺失返回 33。快照缺键时按下判定为 `false`，`snapshot/apply` 前后差异为 0。 |
| 当前语言和回退 | 中文当前语言取得「你好」。当前法语和首个回退德语缺键，第二个回退英语取得「Hello」。`[zh, en]` 取得「你好」，`[en, zh]` 取得「Hello」。切换 zh → en 后立即从「你好」变为「Hello」。 |
| 插值、重复语言和缺键 | 全参数得到「你好 A，你有 3 金币」，只有 `name` 时得到「你好 A，你有 {n} 金币」。重复语言返回 32，旧表仍有 2 个键。键 `unknown` 查询 3 次都返回原键，集合只含 1 条，累计次数为 3。 |
| 生命周期与静态边界 | 两项服务都能由宿主启动并解析，可独立禁用。弱引用验证注销时释放服务和登记表。两个服务脚本和两个模块壳的 D36、设备及本地化引擎扫描均无命中。 |

改动路径为 `addons/gmgf/core/service/input/`、`addons/gmgf/core/service/localization/`、`tests/unit/svc_io/` 内的脚本及 UID，`tests/run.gd` 的套件注册，以及本规格和模块能力索引。本次验证覆盖锁定的 Windows 无头环境，其他平台未执行。任务状态记录在本规格内，项目状态页位于允许路径之外。包内无未完成项及待决事项，下一入口为项目负责人复核 P8-03。
