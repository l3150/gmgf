# GMGF（Godot Modular Game Framework）— 试验仓

本仓是一次**派活试验**：把一份 ChatGPT 对话里产出的 GMGF 总体设计原文交给 Codex 执行，看它按文档能走到哪一步。

- 来源对话：https://chatgpt.com/share/6b0f23cd-84ec-83e9-98d8-9f1aa7162651 （标题「Godot模块复用设计」）
- 设计输入（原文抓取，未实测）：
  - `docs/MODULAR-DESIGN-NOTES.md` —— 模块复用总体思路（一～十六节）
  - `docs/GMGF-DESIGN-BASELINE.md` —— 正式设计基线 + 工程规范 + AI 协作协议 + 分阶段计划 + 风险红线
  - `docs/CODEX-EXECUTION-NOTES.md` —— 模型分工、执行顺序，以及 Phase 0 提示词原文（评审补录）
- 任务单：`TASK-P0.md`（来源为该对话「七、第一次交给 Codex 的提示词」，原文保留，末尾追加本仓的执行约束）

## 与现役项目的关系

现役项目是 `C:\dsh\cardcore`（数据驱动通用卡牌内核，2750 断言）与 `C:\dsh\dsh_Shroom_and_Gloom`。本仓**不并入**它们，也不从它们复制代码：它是一个独立试验，用来测量「照文档从零长框架」的产出质量与代价。

## 状态

见 `docs/PROJECT_STATUS.md`（由 Codex 在 Phase 0 创建）。
