# P6-01 AnimationTree 适配器交付报告

## 开工取证

环境为 Windows NT 10.0.26300.0、Godot `4.5.stable.official.876b29033`，工作区基线为 `a8f9891`。实现前 `all` 退出 0，独立 `animtree` 因尚未注册退出 1。

```text
SUMMARY suite=all pass=1492 fail=0 skip=0
FAIL 未知 suite：animtree
SUMMARY suite=animtree pass=0 fail=1 skip=0
```

## API 与兼容

新增 `GmgfAnimationTreeSink`。调用方显式传入树，沿用 Phase 5 动画桥的两个 sink 方法。依赖 Godot 原生动画类、`GmgfResult` 与 `GmgfDiagnostic`，新增开关和外部依赖均为无。适配器使用引擎的当前播放对象，调用方负责激活、推进和释放树。空树构造失败后的验证路径是用有效树创建新实例。已就绪实例遇到未知状态或参数后，可继续接收合法请求。 [核心规格](../04-modules/CORE_SPEC.md#p6-01-animationtree-适配器)

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=animtree
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

四条命令均退出 0。独立 `animtree` 无脚本或引擎报错。聚合增加 69 条，与新套件断言数一致，日志包含既有 Phase 1 失败探针和 Phase 4 守卫拒绝的输出。

夹具以代码构造三种 `AnimationNodeAnimation` 状态，由根状态机将 `pose/intensity` 注册到原生参数列表。手动模式下初始化和每次切换各调用一次 `tree.advance(1.0 / 60.0)`。同名测试先额外推进两步取得非零播放位置，再对三次同名请求各推进一步。空名与未知状态请求后各推进一步并查询原生播放对象。验证范围为 Windows 无头动画逻辑与独立兼容宿主，画面与其他平台未执行。

```text
PASS 树提供原生播放对象，实际 true
PASS 推进一次后的引擎节点，实际 move
PASS 同名请求保持播放进度，实际 0.016667 → 0.066667
PASS 推进一次后的引擎节点，实际 hit
PASS 引擎读回 pose/intensity，实际 0.5
PASS 空名请求前后的引擎节点，实际 [&"hit", &"hit"]
PASS 未知状态请求前后的引擎节点，实际 [&"hit", &"hit"]
PASS 框架转换经桥交付后的引擎节点，实际 move
PASS 桥交付后引擎读回参数，实际 0.75
```

## 交付

改动文件

- `addons/gmgf/core/presentation/animation_tree_sink.gd` 及对应的 `.gd.uid`
- `tests/support/animtree_fixtures/tree_fixture.gd` 及对应的 `.gd.uid`
- `tests/unit/animtree/animtree_suite.gd` 及对应的 `.gd.uid`
- `tests/run.gd`
- `docs/04-modules/CORE_SPEC.md`
- `docs/PROJECT_STATUS.md`
- `docs/modules/P6-01-REPORT.md`

新增 suite 为 `animtree`（69 条）。

门禁输出原文

```text
SUMMARY suite=animtree pass=69 fail=0 skip=0
SUMMARY suite=all pass=1561 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

包内未完成项为无。待决事项为无。下一入口是项目负责人复核 P6-01。
