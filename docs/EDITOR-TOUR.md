# 在 Godot 编辑器里点一遍 8 个面板（点检清单）

目的：**人工确认这 8 个工具在真编辑器里能用**。到这一步为止，它们只被无头断言和程序化截图验证过，没有人用鼠标点过。

预计 10 分钟。发现不对的地方照最后一节记下来给我。

---

## 第 1 步：打开工程

**PowerShell**（或 cmd 里把 `&` 去掉、路径不引号也行）：

```powershell
& "C:\Godot_v4.5-stable_win64.exe\Godot_v4.5-stable_win64.exe" --path C:\dsh\gmgf --editor
```

用带 `console` 字样的那个 exe 会多一个黑窗口，能看到报错——**建议就用 `Godot_v4.5-stable_win64.exe\Godot_v4.5-stable_win64_console.exe`**，出问题时有输出可抄。

## 第 2 步：启用插件（一次性）

`项目` → `项目设置` → `插件` 页签 → 找到 **GMGF** → 勾上「启用」。

描述现在写的是：`GMGF 编辑器工具：模块浏览 / 安装 / 装配 / 配置 / 依赖图 / 事件 / 状态机 / 数据验证`。

启用后 8 个面板会分别落在编辑器左右两侧的 dock 槽里（同一槽位的会叠成标签页）：

| 位置 | 面板 |
|---|---|
| 左上 | Module Browser、Profile Config |
| 左下 | Module Install、Project Assembly |
| 右上 | Dependency Graph、Data Validation |
| 右下 | Event Monitor、State Machine Monitor |

**没看到任何面板 = 第一条要记的问题。**

## 第 3 步：对照默认值

默认读 `examples/visual_demo/modules/default_profile.tres`（3 个模块：`vis.battle` / `vis.reaction` / `vis.score`）和 `examples/card_demo/data`。你应该看到：

| 面板 | 应该显示 |
|---|---|
| Module Browser | `Modules: 58` / `Index only: 0` / `Disk only: 0` / `Scan: Complete` / `Diagnostics: 0` |
| Module Install | `Installed: 3`，列出 `vis.battle`、`vis.reaction`、`vis.score` |
| Project Assembly | `Ordered modules: 3` / `Services: 3` / `Errors: 0` / `Warnings: 0` / `Plan: Ready` |
| Profile Config | `Overrides: 0` / `Unknown overrides: 0` / `Using module defaults` |
| Dependency Graph | `Nodes: 3` / `Edges: 0` / `Layers: 1` / `Cycles: 0` |
| Event Monitor | `Events: 0`（编辑器里没跑游戏，没有事件是正常的） |
| State Machine Monitor | `Machines: 0`（同上） |
| Data Validation | `Files: 5` / `Problems: 0` / `Validation passed` |

**任何一块还写着 `Awaiting model data` = 接线没生效，记下来。**

## 第 4 步：让它动起来（三个练习）

### 练习 A：数据面板会自己发现错误

1. 打开 `examples/card_demo/data/units.json`
2. 故意删掉某一个逗号（或把一个 `30` 改成 `"30"`），保存
3. 松开手看 **Data Validation** 面板 → 应立刻出现 `Problems: 1`，详情里带 **行号**
4. 同时 **Module Browser 不变**、**Project Assembly 不变**（这类错误只属于数据层）

改回去再保存，`Problems` 应回到 0。

### 练习 B：改装配，三个面板一起变

1. 打开 `examples/visual_demo/modules/default_profile.tres`
2. 在 `modules = [...]` 里删掉 `SubResource("Score")`，保存
3. 应看到 **Project Assembly** 变 `Ordered modules: 2`、**Module Install** 变 `Installed: 2`、**Dependency Graph** 变 `Nodes: 2`

改回去保存，三个数字应一起回到 3。

### 练习 C：换成别的 Profile

1. `项目设置` 里搜 `gmgf`，把 `gmgf/editor/profile` 设为另一个 profile 路径（例如 `examples/minimal_demo/default_profile.tres`，`examples/card_demo/profile.tres` 也行）
2. 关掉插件再启用（或改任意文件触发刷新）
3. 面板整体换数据；**Path not found 之类的真实错误也要能显示出来，而不是空着**

## 第 5 步：体感检查（这是这次新增的）

1. 在编辑器里随便改一个文件保存 → 面板刷新，**不应该卡顿 1–3 秒**
2. 连续保存 5 次 → 不应越来越慢
3. 只有改 Profile 那一次会慢一下（要重新读声明），这是设计内的

---

## 出问题时怎么记

每条按这五行写，我按这个修：

```
面板名：
看到的内容：
期望的内容：
控制台/输出面板的报错（原样抄前 5 行）：
做的操作顺序：
```

三类最常见的坏法，对照着看：

- **全是 `Awaiting model data`** → 接线没生效（`plugin.gd` 没调 `push_to`）
- **数字对不上**（比如 `Modules: 47`）→ 读的不是这个工程，或索引被改过
- **启插件时报 SCRIPT ERROR** → 插件入口在真编辑器环境里挂了，无头断言测不到这一层

## 已知边界（不是 bug）

- Event Monitor / State Machine Monitor 在编辑器里大概率是空的：它们看的是**运行时**事件与状态机，编辑器里没跑游戏
- 编辑器里改 Profile 后，`vis.*` 这些模块 id 是虚拟的（对应 `visual_demo` 里的占位脚本），装配能算，但不会真的拉到可运行的模块
