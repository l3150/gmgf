# Phase 2 契约（在 Phase 1 契约之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


`docs/PHASE1-CONTRACT.md` 全部条款继续有效（引擎路径、`SUMMARY` 协议、铁律、报告格式）。本文件只追加 Phase 2 特有的约束。

## 不能破的东西

1. **Phase 1 的 330 条断言一条不许少、不许改期望值。** `--suite=all` 的 `pass` 只会增不会减。
2. **`compat` 必须一直绿。** addon 里不许出现 `demo.`、`res://examples`、`res://tests`、任何宿主模块名。新增 addon 代码同样受这条静态扫描约束。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tools/run_phase1_gate.sh`、`tests/run.gd` 的协议段。需要新增 suite 只能改 `SUITES` 数组与 `match` 分支。
4. **`GmgfEvents` 只装 `core.*`**；宿主事件名归宿主。

## Phase 2 专属铁律

5. **核心不认宿主**：`addons/gmgf/core/data/**`、`addons/gmgf/core/save/**` 里不许出现任何具体游戏的名字、字段（`score`、`action`、`demo` 都算）。只认 `id`、`Dictionary`、`Resource`。
6. **数据与实例分离**：任何"运行时会变的值"不许写回被共享的 `Resource` 定义；发现要改，就在实例侧复制成 `Dictionary`/独立对象，并在断言里证明原定义未变。
7. **一次解析**：同一路径的数据在一次进程内只解析一次（用计数器断言），禁止在 `_process` 里读文件。
8. **错误必须可定位**：校验/加载/存档的每个失败都要给出能指到位置的信息（字段路径如 `items[3].attack`、JSON 行列、slot + 模块 id），并且**一次收集全部错误**，不是遇到第一个就返回。
9. **不做范围外**：通用 FSM、战斗属性、编辑器插件、联网、加密存档都不做。需要就写进"待决事项"。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `schema` | P2-01 | `fail=0`，`pass>=30` |
| `data` | P2-02 | `fail=0`，`pass>=30` |
| `save` | P2-03 | `fail=0`，`pass>=35` |
| `integration2` | P2-04 | `fail=0`，`pass>=20`，且 `all` 里含前三个 suite 与 Phase 1 全部 suite |

`SUMMARY` 行格式不变：`SUMMARY suite=<name> pass=<n> fail=<n> skip=<n>`。
