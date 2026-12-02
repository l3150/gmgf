# P3-01 状态机核心交付报告

## 开工取证

Windows NT 10.0.26300.0，Godot `4.5.stable.official.876b29033`，仓库基线 `f7c99d8`。开工前导入退出 0，`fsm` 未注册并退出 1，Phase 1 和 Phase 2 聚合验证退出 0。

```text
FAIL 未知 suite：fsm
SUMMARY suite=fsm pass=0 fail=1 skip=0
SUMMARY suite=all pass=607 fail=0 skip=0
```

## 公共契约与兼容

新增 `GmgfState`、`GmgfTransition` 和 `GmgfStateMachine`。各状态机实例由调用方持有，使用既有结果与诊断类型。依赖、配置开关、事件协议和存档协议无变更。信号未桥接，外部通过 request。

批次内逐跳重新匹配，优先级相同按到达顺序。回调重入请求延后到下一批。混合批次保留已提交记录，同时返回首个失败码和各失败诊断。`physics_tick` 只转发物理更新。失败后恢复机器的已提交状态，状态回调产生的外部副作用由调用方管理。具体接口与语义见 [核心规格](../04-modules/CORE_SPEC.md#p3-01-普通状态机)。

## 验证

```powershell
$G = 'C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
& $G --headless --path C:/dsh/gmgf --import
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=fsm
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
& $G --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

最终四条命令均退出 0。新增套件逐条打印实际值，包含三请求的 `urgent → first → second` 执行顺序、六字段记录和最近 32 条的上下文序号 `8–39`。子进程捕获 7 个真实脚本断言错误，23 个子断言核对失败定位、状态保留、队列清理及后续切换。独立宿主导入、运行与停止正常，核心目录的宿主路径及业务状态名字面量扫描零命中。

开发过程中，首轮新增套件因调用 `PackedStringArray.filter()` 编译失败，改为遍历后发现 `Object.get("current")` 会返回方法本身。只读测试改为比较写入前后的方法值及状态值，复跑通过。另一次聚合运行退出 1 且未输出 `SUMMARY`，同一原生命令的完整复跑退出 0，首次退出原因未确定。

验证覆盖 Windows 无头运行和独立宿主。图形窗口和导出包未运行。检查工作树时保留了开工前已有的 `docs/evidence/PHASE3-LEDGER.md`，以及执行期间出现的 `project.godot` 编辑器注释和 `demo.avi`。

## 交付

改动文件：`addons/gmgf/core/fsm/{state,transition,state_machine}.gd`、`tests/unit/fsm/fsm_suite.gd`、`tests/support/fsm_fixtures/{recording_state,callback_error_check}.gd` 及其 `.gd.uid`，`tests/run.gd`，`docs/04-modules/CORE_SPEC.md`，`docs/PROJECT_STATUS.md`，`docs/modules/P3-01-REPORT.md`。  
新增 suite：`fsm`（120 条）。  
门禁输出：

```text
SUMMARY suite=fsm pass=120 fail=0 skip=0
SUMMARY suite=all pass=727 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

未完成：无。  
待决事项：无。  
下一入口：项目负责人复核 P3-01 后另行派发 P3-02。
