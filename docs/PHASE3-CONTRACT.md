# Phase 3 契约（在 Phase 1、2 之上追加）

> **状态：HISTORICAL。** 本文件是当时阶段的契约快照；其中的条数（如「1901 条」）、文件清单、
> 套件名与命令均为历史值，**不代表当前门槛或当前状态**。现行规则见
> `docs/02-standards/ENGINEERING_STANDARD.md`；门槛看 `tools/run_features.sh` 与
> `docs/evidence/feature-baseline.json`；保护文件清单见工程规范 §12。


`docs/PHASE1-CONTRACT.md`、`docs/PHASE2-CONTRACT.md` 全部条款继续有效。本文件只追加状态机特有的约束。

## 不能破的

1. **`--suite=all` 的 607 条断言一条不许少**，期望值不许改；`all` 的 `pass` 只增不减。
2. **`compat` 保持绿**：addon 内不许出现 `demo.`、`res://examples`、`res://tests`、具体模块名或状态名。状态机的核心代码里**不许出现** `idle`、`battle`、`prepare` 这类业务状态名字面量（测试夹具里可以）。
3. **守门文件不许改**：`tests/compatibility/**`、`tools/compat_host/**`、`tests/run_phase1_gate.sh`、`tools/run_phase2.sh`、`tests/run.gd` 的协议段。

## Phase 3 专属铁律

4. **当前状态只读**：`GmgfStateMachine` 不许提供 `set_current()` 之类的入口；外部只能 `request(trigger, context)`。断言必须包含「外部改不动」的证据（无 setter / 直接赋值不生效）。
5. **每次转换必须能说清六个字段**：`from`、`to`、`trigger`、`guard`、`priority`、`context` 全部出现在物化的转换记录里（测试要打印实际记录）。
6. **不许在 `request()` 里递归切换**：`request()` 只入队，切换发生在 `flush()`/`tick()`；断言同一帧内连续 3 个 request 全部按优先级+到达顺序处理，且 `enter/exit` 调用序列可预测。
7. **异步必须可失效**：任何 `await` 之后要写数据的地方，必须先用 token 校验；测试要构造「await 期间状态已退出」并断言写入被阻止、且没有额外加分。
8. **回调异常不许炸机器**：`enter/exit/update/guard` 抛错时机器保持可用（当前状态不变、队列不留半截、诊断有记录）。
9. 不做 HFSM、Parallel、Stack、Animation 状态机；不做编辑器可视化；不做网络同步。

## 新增 suite 与判据

| suite | 负责包 | 判据 |
|---|---|---|
| `fsm` | P3-01 | `fail=0`，`pass>=45` |
| `fsm_async` | P3-02 | `fail=0`，`pass>=35` |
| `integration3` | P3-03 | `fail=0`，`pass>=20` |
