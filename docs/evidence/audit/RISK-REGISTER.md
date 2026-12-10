# 技术风险登记

登记口径：只记录**已实测、当前未修**的风险；每条写明现象、根因、影响边界、为何不立即修、复现命令。
不记录预期中的风险，也不记录已修复的历史问题（那些留 `progress.md` 与 `HANDOFF`）。

> **为什么这份登记放在 `docs/evidence/audit/`**：`docs/governance/**` 与 `docs/03-development/**`
> 都不在受保护清单的 `controlled` 里，而 F067 的合同只授权 12 条 `allowed_paths`——任何新增到
> 那两个目录的文件都会被 `check-paths --feature F067` 判成 P-5 越界。`docs/evidence/audit/**`
> 属受控路径（`guard_manifest.json` 的 `controlled` 与 `policy.allowed_untracked` 都含它），
> 所以治理待办与技术风险的登记件落在这里，既留下记录又不越权。

## R-001 F067 的 `--verify` 只在冻结种子 931 下成立

- 登记：2026-12-10（来源：F067 独立终审 F2，主代理已自行复现）
- 状态：**已知、未修**（不扩权；合同 A1～A10 只要求 `--seed=931` 通过）
- 位置：`examples/rogue_demo/main.gd` 的 `--verify` 夹具（A3 失败支线、A5/A6 通关支线）

**现象（主代理自己跑出的输出，非引用他人日志）**：

```
$ "$GODOT_BIN" --headless --path C:/dsh/gmgf res://examples/rogue_demo/main.tscn -- --verify --seed=932
[demo] A3.defeat FAIL 结果 失败，玩家生命 6（30 回合）
[demo] SUMMARY checks=55 fail=1
[demo] FAILED

$ ... -- --verify --seed=933
[demo] A3.battle3 FAIL 战斗结果 失败（敌方生命 24 → 12）
[demo] A5.done FAIL 完成房间 2 / 3
[demo] A6.settle FAIL 结算阶段 结束：
[demo] A6.balance FAIL 余额 20 → 0（结算 0）
```

**根因**：自检夹具写死了两条与种子强相关的假设——
① 失败支线假设「30 回合内玩家必被打死」，换种子后玩家剩 6 HP 仍未归零，A3.defeat 判失败；
② 通关支线假设「自动战斗出牌策略必能三连胜」，换种子后第三间战败，A5/A6 连锁失败。
两条假设都不由种子保证，也不由卡牌/敌人数值保证。

**影响边界**：
- 不影响 F067 的验收结论：合同 A1～A10 的判定种子就是 `931`（`F067.json` 固定），
  该种子下 `checks=55 fail=0 / OK`，独立终审在同一棵树上复现一致。
- 影响的是**证据强度**：`--verify` 不能被当作「数值与策略在任意随机局都成立」的证明，
  它只证明冻结种子下的一条确定性回放。
- 对玩家侧无影响：真实游玩不经这套夹具。

**为什么不立即修**：修它要改自检夹具的假设（把「必死/必胜」改成「按种子选一条可达路径」或
引入确定性桩），属实现范围内但会改变已验收候选的内容摘要，需要重跑证据与复审；且合同未要求
多种子。按「不扩展本次 Demo 范围」的原则登记为独立风险。

**后续建议**：为 `--verify` 增加 `--seeds=931,932,933` 扫描模式，把「夹具稳健性」与「验收判据」
分开报告；或在夹具里显式声明「本判据只对冻结种子成立」并在输出里打印该声明。

## R-002 `--verify` 的 A10 计数窗口从场景 `_ready` 开始

- 登记：2026-12-10（来源：F067 独立终审 F5）
- 状态：已知、未修（不影响合同 A10 的判定口径：A10 要求 `ErrorLogger` 计数为 0）
- 现象：`main.gd` 里 `OS.add_logger` 安装在 `_ready`，项目启动阶段（`_ready` 之前）的引擎
  ERROR 不会计入 `count`。
- 影响边界：只影响「启动期错误」这一类，与 Demo 逻辑无关；headless 自检实测 `count=0`。
- 后续建议：如需覆盖启动期，应在 `project.godot` 的 autoload 或 `main_loop` 层安装 logger。
