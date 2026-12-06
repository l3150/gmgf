# docs/evidence —— 证据归档

| 路径 | 内容 | 是否入 Git |
|---|---|---|
| `feature-baseline.json` | 当前门禁基线（顶层 `all` / `compat`，兼容旧读取方） | 是 |
| `accept-history.json` | 验收事务历史（`tx_id`、前后数字、证据路径、候选指纹、三种角色） | 是 |
| `guard/<FID>-auth.json` | 任务 `start` 时冻结的授权（`base_commit` / `allowed_paths` / `spec_digest`） | 是 |
| `gates/<FID>/<run_id>/evidence.json` | 一次独立门禁运行的结构化证据 | 是 |
| `gates/<FID>/<run_id>/*.log` | 该次运行的原始日志（`gate.log` 全量 + 分套件摘录） | 否（本机归档 + CI artifact） |
| `reviews/<FID>-<run_id>.json` | 独立审查记录 | 是 |
| `audit/<FID>-fail-<run_id>.json` | 验收失败诊断日志（不推进状态） | 是 |
| `audit/intent.json` | **存在即表示有未完成事务**，队列暂停 | 不入库（临时） |

## 一条证据怎么产生

```bash
python tools/governance/gate_evidence.py produce --feature F061 --runner-id hermes
```

它做四件事：跑现有 `bash tools/gate.sh`、把原始日志写进 `gates/<FID>/<run_id>/`、记录运行前后的内容指纹、写 `evidence.json`（含 guard 结论与任务授权）。

- 测试期间内容变了 → `content_changed_during_run=true`，退出 3，**证据无效**。
- 证据没写下去 → 退出 4，**禁止验收**。
- guard 不通过 → 退出 7。
- 同一 `run_id` 已存在 → 退出 5（不同运行必须不同 id）。

## 本地 vs CI

```bash
python tools/governance/gate_evidence.py compare --local <本地 evidence.json> --ci <CI artifact 里的 evidence.json>
```

比对：内容指纹、策略版本、检查器版本、引擎、命令、三段退出码、SUMMARY 原文。一致才打印 `COMPARE OK`。

## 边界

证据的 `guard` 结论只是「本次 `verify --require-sealed` 通过」的记录。所有工具与代码在同一个可写范围里，**这是流程级可追溯性，不是不可绕过的安全边界**；证据是否可信，最终靠独立重跑与人工审查。
