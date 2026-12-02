# P2-04 集成验收

在仓库根运行以下命令。PowerShell 的 `$G` 指向 [阶段契约](../../../docs/PHASE1-CONTRACT.md)锁定的 Godot 控制台程序。

```powershell
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=integration2
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
```

`425` 是 `tools/run_phase2.sh` 中 P2-03 的 `allmin_of` 门槛。在 `all` 中，`integration2` 先断言前序套件的通过数至少为 425，再运行自身的集成断言。Phase 1 契约保护的原始集合共有 330 条断言。P2-03 的实际前序基线是 564 条。P2-04 的整组门槛是 `integration2 pass>=20`、`all pass>=445`，两者均须 `fail=0`。 [阶段账本](../../../docs/evidence/PHASE2-LEDGER.md)

套件实例化真实 Demo 场景，读取仓库的 `actions.json`，在隔离的 `user://` 中写临时 JSON 和 `saves/p2demo.json`，结束时清理本轮文件并恢复用户目录设置。聚合与独立执行的结果见[门禁记录](../../../docs/evidence/PHASE2.md)。
