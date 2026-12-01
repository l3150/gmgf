# P1-06 独立宿主验收报告

P1-06 的初次门禁与完整输出见 [Phase 1 验收证据](../evidence/PHASE1.md#最终门禁)。

## 修订单 P1-06F

2026-12-02，Codex 在 Windows x64 10.0.26300.0、Git Bash 5.2.37、PowerShell、Python 3.14.9 和锁定的 Godot `4.5.stable.official.876b29033` 上执行本次修订。工作区基线为 `53afa57`。

### 根因及修前复现

P1-04 将示例事件名列进了 `GmgfEvents`，导致 addon 源码包含由宿主拥有的 `demo.action_completed`。这违反 D02 的依赖方向，触发 P1-06 的 addon 源码扫描。修改前运行 `bash tools/run_phase1_gate.sh`，得到以下原文摘录。

```text
[import] exit=0
[all] exit=1
COMPAT res://addons/gmgf/core/events/events.gd:10: const ACTION_COMPLETED: StringName = &"demo.action_completed"
FAIL addon 源码无宿主路径
SUMMARY suite=all pass=329 fail=1 skip=0
[make_host] exit=0
[compat] exit=1
FAIL addon 源码无宿主路径
  res://addons/gmgf/core/events/events.gd:10: const ACTION_COMPLETED: StringName = &"demo.action_completed"
SUMMARY suite=compat pass=9 fail=1 skip=0
Phase 1 gate exit=1
```

### 上一轮验证

宿主发布、订阅及允许路径内的测试引用已切换至 `DemoEvents.ACTION_COMPLETED`。总线仍收到 `demo.action_completed`。测试保留原 trace 文本期望。Godot 导入和 `demo` 均退出 0。

```text
SUMMARY suite=demo pass=48 fail=0 skip=0
```

以下命令在宿主侧迁移后独立执行。两条均退出 1，唯一失败仍为 addon 源码扫描。

```bash
G='C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

### P1-06F2 授权补丁与复验

本轮在同一工作区和锁定引擎上执行。修改前重跑 `bash tools/run_phase1_gate.sh`，退出 1，复现上文两条 `SUMMARY` 和同一处源码命中。

- `addons/gmgf/core/events/events.gd` 移除了宿主的 `ACTION_COMPLETED`，保留 `MODULE_READY`、`MODULE_STOPPED` 及注释。
- `tests/support/fixtures/event_fixture.gd` 预加载宿主脚本，发布时使用 `DemoEvents.ACTION_COMPLETED`。事件值、提交顺序、载荷与 trace 断言文本沿用上一轮的行为和期望值。
- `docs/04-modules/CORE_SPEC.md` 更新 `GmgfEvents` 的定义段，明确核心和宿主分别拥有的事件名。

调用方应通过 `DemoEvents.ACTION_COMPLETED` 引用该常量。总线收到的事件名仍为 `demo.action_completed`。本轮没有新增开关或第三方依赖。已有宿主改动、trace 断言和守门文件的 SHA-256 与修前一致。

在仓库根目录执行以下三条命令，退出码均为 0。门禁脚本内的导入、聚合测试、宿主生成和独立宿主测试均退出 0。addon 源码扫描由失败转为通过，`all` 仍含 330 项断言，`compat` 仍含 10 项断言。聚合输出中的错误日志来自已有的节点访问、模块构造和订阅者断言探针。日志保留原文和行序，Markdown 中仅去除了导入进度的 ANSI 颜色转义和行尾空格。

```bash
G='C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
bash tools/run_phase1_gate.sh
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
"$G" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
```

<details>
<summary><code>bash tools/run_phase1_gate.sh</code> 原始输出（退出 0）</summary>

```text

[import] exit=0
Godot Engine v4.5.stable.official.876b29033 - https://godotengine.org

[   0% ] first_scan_filesystem | Started 项目初始化 (5 steps)
[   0% ] first_scan_filesystem | 正在扫描文件结构……
[  16% ] first_scan_filesystem | 正在加载全局类名……
[  33% ] first_scan_filesystem | 正在校验 GDExtension……
[  50% ] first_scan_filesystem | 正在创建自动加载脚本……
[  66% ] first_scan_filesystem | 正在初始化插件……
[  83% ] first_scan_filesystem | 正在启动文件扫描……
[ DONE ] first_scan_filesystem

[   0% ] update_scripts_classes | Started 正在注册全局类…… (2 steps)
[   0% ] update_scripts_classes | GmgfEvents
[  33% ] update_scripts_classes |
[ DONE ] update_scripts_classes

[   0% ] loading_editor_layout | Started 正在加载编辑器 (5 steps)
[   0% ] loading_editor_layout | 正在加载编辑器布局……
[ DONE ] loading_editor_layout


[all] exit=0
Godot Engine v4.5.stable.official.876b29033 - https://godotengine.org

PASS ResourceSaver.save(user://gmgf_probe_26916_238916.tres) 返回 OK
PASS 资源原生 get_class() 保存前=Resource，读取后=Resource
PASS 重新读取的资源 is ProbeResource=true
PASS 导出字段 label 保存前=资源往返，读取后=资源往返
PASS 导出字段 count 保存前=17，读取后=17
PASS 移除探针文件返回 OK
PASS Signal.connect 返回 OK
PASS Signal.emit 调用前计数=0，返回时计数=1
PASS 父子 _ready 顺序=["child_ready", "parent_ready"]
PASS queue_free 返回时顺序=["child_ready", "parent_ready", "queue_free_requested", "queue_free_returned"]
PASS queue_free 返回时父节点仍有效且在删除队列=true
PASS 下一帧开始时顺序=["child_ready", "parent_ready", "queue_free_requested", "queue_free_returned", "parent_tree_exited", "next_process_frame"]
PASS 下一帧开始时父节点有效=false，子节点有效=false
PASS PackedScene.instantiate 返回带 ProbeDynamic 脚本的节点=true
PASS 入树前场景导出字段 value=42（脚本默认值 -1）
PASS 入树前 is_inside_tree=false，顺序=["instantiate_returned"]
PASS 入树前 get_node(LocalChild)=LocalChild:<Node#39661340049>
OBSERVE 入树前调用 get_node(/root)，预期引擎报告绝对路径查找错误
ERROR: Can't use get_node() with absolute paths from outside the active scene tree.
   at: get_node_or_null (scene/main/node.cpp:1842)
   GDScript backtrace (most recent call first):
       [0] _probe_dynamic (res://tests/unit/probe_suite.gd:144)
       [1] run (res://tests/unit/probe_suite.gd:35)
       [2] _probe_tree (res://tests/unit/probe_suite.gd:116)
ERROR: Node not found: "/root" (absolute path attempted from "DynamicProbe").
   at: get_node (scene/main/node.cpp:1904)
   GDScript backtrace (most recent call first):
       [0] _probe_dynamic (res://tests/unit/probe_suite.gd:144)
       [1] run (res://tests/unit/probe_suite.gd:35)
       [2] _probe_tree (res://tests/unit/probe_suite.gd:116)
PASS 入树前 get_node(/root)=<Object#null>
PASS 入树后回调顺序=["instantiate_returned", "add_child_called", "ready", "add_child_returned"]
PASS 入树后 is_inside_tree=true，get_node(/root)=root:<Window#39007028575>，匹配树根=true
PASS 工厂收到和返回的对象均 is FactoryBinding=true
PASS 工厂收到和返回的对象均为绑定的同一实例=true
PASS DisplayServer.get_name()=headless
PASS OS.has_feature("headless")=false
PASS 正序注册：预检成功且无诊断
PASS 正序注册：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 逆序注册：预检成功且无诊断
PASS 逆序注册：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 再次正序注册：预检成功且无诊断
PASS 再次正序注册：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 三个独立模块：预检成功且无诊断
PASS 三个独立模块：顺序 ["test.a", "test.b", "test.c"]，期望 ["test.a", "test.b", "test.c"]
PASS 通过服务名建立依赖：预检成功且无诊断
PASS 通过服务名建立依赖：顺序 ["test.a", "test.action"]，期望 ["test.a", "test.action"]
PASS 只安装提供者：预检成功且无诊断
PASS 只安装提供者：顺序 ["test.a"]，期望 ["test.a"]
PASS 覆盖关闭消费者：预检成功且无诊断
PASS 覆盖关闭消费者：顺序 ["test.a"]，期望 ["test.a"]
PASS 三层依赖链：预检成功且无诊断
PASS 三层依赖链：顺序 ["test.a", "test.b", "test.c"]，期望 ["test.a", "test.b", "test.c"]
PASS 同层模块按 ID 排序：预检成功且无诊断
PASS 同层模块按 ID 排序：顺序 ["test.a", "test.z", "test.aa"]，期望 ["test.a", "test.z", "test.aa"]
PASS 模块 ID 与服务名解析到同一提供者：预检成功且无诊断
PASS 模块 ID 与服务名解析到同一提供者：顺序 ["test.a", "test.action"]，期望 ["test.a", "test.action"]
PASS 模块 ID 优先于同名服务：预检成功且无诊断
PASS 模块 ID 优先于同名服务：顺序 ["test.a", "test.b", "test.score", "test.action"]，期望 ["test.a", "test.b", "test.score", "test.action"]
PASS 构造计数器能观察输入清单的复制
PASS 缺依赖服务：预检失败
PASS 缺依赖服务：没有可执行的顺序
PASS 缺依赖服务：诊断码 missing_dep
PASS 缺依赖服务：诊断关联 test.action
PASS 缺依赖服务：诊断详情包含 score
PASS 缺依赖服务：预检期间构造次数 0，期望 0
PASS 自循环：预检失败
PASS 自循环：没有可执行的顺序
PASS 自循环：诊断码 cycle
PASS 自循环：诊断关联 test.a
PASS 自循环：诊断详情包含 test.a -> test.a
PASS 自循环：预检期间构造次数 0，期望 0
PASS 双节点循环：预检失败
PASS 双节点循环：没有可执行的顺序
PASS 双节点循环：诊断码 cycle
PASS 双节点循环：诊断关联 test.a
PASS 双节点循环：诊断详情包含 test.a -> test.b -> test.a
PASS 双节点循环：预检期间构造次数 0，期望 0
PASS 重复模块 ID：预检失败
PASS 重复模块 ID：没有可执行的顺序
PASS 重复模块 ID：诊断码 dup_id
PASS 重复模块 ID：诊断关联 test.a
PASS 重复模块 ID：诊断详情包含 test.a
PASS 重复模块 ID：预检期间构造次数 0，期望 0
PASS 依赖指向未知模块 ID：预检失败
PASS 依赖指向未知模块 ID：没有可执行的顺序
PASS 依赖指向未知模块 ID：诊断码 unknown_id
PASS 依赖指向未知模块 ID：诊断关联 test.a
PASS 依赖指向未知模块 ID：诊断详情包含 test.unknown
PASS 依赖指向未知模块 ID：预检期间构造次数 0，期望 0
PASS 覆盖引用未知模块 ID：预检失败
PASS 覆盖引用未知模块 ID：没有可执行的顺序
PASS 覆盖引用未知模块 ID：诊断码 unknown_id
PASS 覆盖引用未知模块 ID：诊断关联 test.unknown
PASS 覆盖引用未知模块 ID：诊断详情包含 test.unknown
PASS 覆盖引用未知模块 ID：预检期间构造次数 0，期望 0
PASS 覆盖启用消费者并关闭提供者：预检失败
PASS 覆盖启用消费者并关闭提供者：没有可执行的顺序
PASS 覆盖启用消费者并关闭提供者：诊断码 missing_dep
PASS 覆盖启用消费者并关闭提供者：诊断关联 test.b
PASS 覆盖启用消费者并关闭提供者：诊断详情包含 test.a
PASS 覆盖启用消费者并关闭提供者：预检期间构造次数 0，期望 0
PASS 覆盖启用消费者且保留共享声明的默认状态：预检成功且无诊断
PASS 覆盖启用消费者且保留共享声明的默认状态：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 下一次预检仍使用默认启用状态：预检成功且无诊断
PASS 下一次预检仍使用默认启用状态：顺序 ["test.a"]，期望 ["test.a"]
PASS 环诊断定位实际回路而非被阻塞的消费者：预检失败
PASS 环诊断定位实际回路而非被阻塞的消费者：没有可执行的顺序
PASS 环诊断定位实际回路而非被阻塞的消费者：诊断码 cycle
PASS 环诊断定位实际回路而非被阻塞的消费者：诊断关联 test.b
PASS 环诊断定位实际回路而非被阻塞的消费者：诊断详情包含 test.b -> test.c -> test.b
PASS 环诊断定位实际回路而非被阻塞的消费者：预检期间构造次数 0，期望 0
PASS 依赖服务的所有提供者均已关闭：预检失败
PASS 依赖服务的所有提供者均已关闭：没有可执行的顺序
PASS 依赖服务的所有提供者均已关闭：诊断码 missing_dep
PASS 依赖服务的所有提供者均已关闭：诊断关联 test.action
PASS 依赖服务的所有提供者均已关闭：诊断详情包含 未启用
PASS 依赖服务的所有提供者均已关闭：预检期间构造次数 0，期望 0
PASS 多个已启用模块提供同一个必需服务：预检失败
PASS 多个已启用模块提供同一个必需服务：没有可执行的顺序
PASS 多个已启用模块提供同一个必需服务：诊断码 ambiguous_service
PASS 多个已启用模块提供同一个必需服务：诊断关联 test.action
PASS 多个已启用模块提供同一个必需服务：诊断详情包含 test.a, test.z
PASS 多个已启用模块提供同一个必需服务：预检期间构造次数 0，期望 0
PASS 同名服务只解析启用的提供者：预检成功且无诊断
PASS 同名服务只解析启用的提供者：顺序 ["test.z", "test.action"]，期望 ["test.z", "test.action"]
PASS 重复声明同一个依赖：预检失败
PASS 重复声明同一个依赖：没有可执行的顺序
PASS 重复声明同一个依赖：诊断码 dup_dep
PASS 重复声明同一个依赖：诊断关联 test.b
PASS 重复声明同一个依赖：诊断详情包含 test.a
PASS 重复声明同一个依赖：预检期间构造次数 0，期望 0
PASS 清单 ID 格式错误：预检失败
PASS 清单 ID 格式错误：没有可执行的顺序
PASS 清单 ID 格式错误：诊断码 invalid_manifest
PASS 清单 ID 格式错误：诊断关联 Test.a
PASS 清单 ID 格式错误：诊断详情包含 点分小写
PASS 清单 ID 格式错误：预检期间构造次数 0，期望 0
PASS 覆盖值须为布尔值：预检失败
PASS 覆盖值须为布尔值：没有可执行的顺序
PASS 覆盖值须为布尔值：诊断码 invalid_profile
PASS 覆盖值须为布尔值：诊断关联 test.a
PASS 覆盖值须为布尔值：诊断详情包含 布尔值
PASS 覆盖值须为布尔值：预检期间构造次数 0，期望 0
PASS 宿主采用预检顺序
PASS 预检后的构造计数为零
PASS 预检时入口与登记表为空
PASS 两模块正常启动
PASS 实际激活顺序为 A、B
PASS B 激活时得到 A 提供的同一服务实例
PASS B 激活期间 registry 已登记 demo.store
PASS 最后一个模块激活期间入口仍为空
PASS 整组成功后发布的入口可取得已登记服务
PASS B 的注入面只有声明服务、配置和诊断
PASS B 取得自己的嵌套配置
PASS 激活回调内重入启动被拒绝
PASS 激活回调内重入停止被拒绝
PASS 运行中再次启动返回失败
PASS 重复启动给出宿主状态诊断
PASS 运行时拒绝更换模块组合
PASS 拒绝操作保留运行中的入口、登记与实例
PASS 首次停止无关停错误
PASS 正常停止逆序释放 B、A
PASS 正常停止逆序停用并释放
PASS 停用前撤销入口，释放后旧服务失效
PASS 停止清空入口和登记
PASS 第二次停止安全
PASS 重复停止未重复释放
PASS 同一宿主与 Profile 可重新启动
PASS 重新启动创建新的服务实例
PASS 重新启动从 Profile 取得未被实例改写的配置
PASS 上一轮入口持续失效
PASS 构造错误子进程完成全部回滚检查
PASS 固定引擎确实从模块 _init 报出预期脚本错误
SCRIPT ERROR: Assertion failed: P1-03 BrokenModule._init
PASS factory_failed 启动失败
PASS factory_failed 入口未发布
PASS factory_failed 记录阶段与模块 ID
PASS factory_failed 保留实际激活顺序
PASS factory_failed A 释放次数与构造次数一致
PASS factory_failed B 释放次数与构造次数一致
PASS factory_failed 按构造逆序释放，包括失败实例
PASS factory_failed 停用与释放覆盖实际进入的阶段
PASS factory_failed 登记表已清空
PASS factory_failed 同一宿主重试成功
PASS factory_failed 重试完成整组激活
PASS 子进程执行并返回全部 11 条构造回滚断言
PASS initialize_failed 启动失败
PASS initialize_failed 入口未发布
PASS initialize_failed 记录阶段与模块 ID
PASS initialize_failed 保留模块补充诊断
PASS initialize_failed 保留实际激活顺序
PASS initialize_failed A 释放次数与构造次数一致
PASS initialize_failed B 释放次数与构造次数一致
PASS initialize_failed 按构造逆序释放，包括失败实例
PASS initialize_failed 停用与释放覆盖实际进入的阶段
PASS initialize_failed 登记表已清空
PASS initialize_failed 同一宿主重试成功
PASS initialize_failed 重试完成整组激活
PASS activate_failed 启动失败
PASS activate_failed 入口未发布
PASS activate_failed 记录阶段与模块 ID
PASS activate_failed 保留实际激活顺序
PASS activate_failed A 释放次数与构造次数一致
PASS activate_failed B 释放次数与构造次数一致
PASS activate_failed 按构造逆序释放，包括失败实例
PASS activate_failed 停用与释放覆盖实际进入的阶段
PASS activate_failed 登记表已清空
PASS activate_failed 同一宿主重试成功
PASS activate_failed 重试完成整组激活
PASS service_registration_failed 启动失败
PASS service_registration_failed 入口未发布
PASS service_registration_failed 记录阶段与模块 ID
PASS service_registration_failed 保留实际激活顺序
PASS service_registration_failed A 释放次数与构造次数一致
PASS service_registration_failed B 释放次数与构造次数一致
PASS service_registration_failed 按构造逆序释放，包括失败实例
PASS service_registration_failed 停用与释放覆盖实际进入的阶段
PASS service_registration_failed 登记表已清空
PASS service_registration_failed 同一宿主重试成功
PASS service_registration_failed 重试完成整组激活
PASS 工厂缺失在预检中被定位
PASS 预检失败时整组零构造
PASS Profile 关闭模块后不要求其工厂
PASS 禁用模块没有构造
PASS 模块 ID 依赖保留激活顺序
PASS 模块 ID 依赖不会授予未声明的服务
PASS 关停失败夹具成功启动
PASS 关停记录 B 的停用错误
PASS 关停记录 B 的释放错误
PASS 关停错误不阻断逆序回收
PASS 单订阅发布成功
PASS publish 返回时恰好通知一次
PASS 订阅者收到指定事件名
PASS 订阅者读取原样 payload
PASS 多订阅发布成功
PASS 三个订阅者按订阅先后同步执行
PASS 有效 token 解除订阅
PASS 重复解除返回 false
PASS 解除订阅后仍可发布
PASS 已移除 token 不再收到通知
PASS 同一 Callable 的两次订阅分别持有 token
PASS 重复订阅可正常发布
PASS 重复订阅触发两次并保留先后顺序
PASS 新总线的 trace 为空
PASS 第一次事实发布成功
PASS 无匹配订阅者的发布成功
PASS 发布不同事件后仍可继续发布
PASS 序号从 1 开始，跨事件名及无监听的发布递增
PASS 正常发布每次写入一条按序 trace
PASS 重入拒绝不改变外层发布成功结果
PASS 外层只调用一次，内部发布返回 ERR_BUSY
PASS 被拒绝的重入没有通知任何内层订阅者
PASS 重入只写入一条定位到外层序号和内层事件名的诊断
PASS 解除捕获总线的外层回调
PASS 广播返回后同一总线可继续发布
PASS 重入未占用序号，也没有排队到后续发布
PASS 作用域默认启用时可发布
PASS 三个作用域默认都收到通知
PASS 禁用作用域后可发布
PASS 只跳过被禁用作用域的订阅者
PASS 恢复作用域后可发布
PASS 恢复后原订阅按原顺序执行
PASS 连续 40 次发布全部成功
PASS 环形缓冲保留最近 32 条
PASS 缓冲按序保留第 9 至第 40 次发布
PASS 较大 limit 不突破容量上限
PASS 较小 limit 返回最近的记录
PASS 非正 limit 返回空数组
PASS 调用方编辑返回数组不影响缓冲内容
PASS 订阅者返回非零错误码时事实发布仍成功
PASS 失败订阅者之后的订阅者仍被通知
PASS 非零返回值留下一条含失败 token 和错误码的诊断
PASS 固定引擎实际报告订阅者的断言错误
PASS 断言错误有诊断，后续订阅仍执行，当前及下次发布均成功
SCRIPT ERROR: Assertion failed: P1-04 subscriber assertion
PASS 广播中移除或禁用立即生效，新增订阅从下次发布生效
PASS 解除修改订阅的回调
PASS 下次发布按序调用恢复及新增订阅
PASS 宿主通过已声明服务装配总线和计数模块
PASS 宿主向调用方发布总线和计数实例
PASS RefCounted 计数器提交前的值为 0
PASS 直接 API 写入计数后同步发布事实
PASS 订阅者读取到位值完整的已提交整数
PASS 事件携带与已提交状态相同的值
PASS 调用方在停止宿主前移除观察者
PASS 持有总线的测试宿主正常停止
PASS 未配置开关的来源为默认值
PASS 未配置开关使用调用方默认值
PASS Profile 的 false 覆盖默认 true
PASS 启动期快照与原字典隔离
PASS 运行期覆盖优先于 Profile
PASS 运行期覆盖的来源可查
PASS 双模块由宿主发布
PASS 计分服务初始为 0
PASS 分数标签初始为 0
PASS 直接调用动作一次返回成功及新分数 3
PASS 一次动作提交 3 分
PASS 恰好收到一次指定完成事件
PASS 完成事件携带新分数 3
PASS 完成事件的 ID 来自动作定义
PASS 观察者在通知中读取已提交的分数
PASS 通知中的同实例重入返回失败
PASS 同实例重复动作返回失败
PASS 重复动作保留 3 分
PASS 重复动作未再发布完成事件
PASS Profile 覆盖后动作结果为 5
PASS Profile 覆盖后计分服务为 5
PASS 完成事件携带覆盖后的 5 分
PASS Profile 覆盖后共享动作定义仍为 3
PASS 关闭时装配在总线上建立的完成提示订阅数为 0
PASS 关闭开关的来源为 Profile
PASS 装配读取到关闭值
PASS 关闭完成提示时动作仍成功
PASS 关闭完成提示时观察者仍收到一次完成事件
PASS 关闭完成提示时总线记录一次正常发布
PASS 关闭时没有产生完成提示
PASS Profile 只启动计分模块
PASS 仅启用计分时可查询初始 0
PASS 仅启用计分时宿主入口没有动作服务
PASS 动作缺席时宿主调用路径返回失败
PASS 两轮宿主装配使用同一计分清单资源
PASS 共享清单装配出两个独立计分实例
PASS 第一个实例加分独立
PASS 第二个实例加分独立
PASS 计分清单字段及 score 快照保持不变
PASS 场景入树后完成宿主装配
PASS 场景就绪后标签显示 0
PASS 场景包含完成动作按钮
PASS 发送按钮 pressed 后标签显示 3
PASS 默认配置收到并显示完成提示
PASS 再次发送 pressed 后仍显示 3
PASS 场景显示重复动作拒绝
PASS 退树时宿主撤销入口
PASS 退树后发布不会调用已释放的场景
COMPAT C:/Users/Administrator/AppData/Local/Temp/gmgf-compat-zukal3v3
PASS addon 文件集合（仓库 31 个，副本 31 个，缺失 []，多余 []）
PASS 宿主源码无仓库路径
PASS addon 源码无宿主路径
PASS 独立宿主导入 exit=0，检查 stdout 与 stderr
PASS 实例化独立主场景
PASS 构建并配置 GmgfModuleHost
PASS 按依赖顺序装配两个模块（实际 ["compat.score_module", "compat.action_module"]）
PASS 通过注入调用计分（0 → 1，返回 1）
PASS stop() 逆序清理，每个模块停用、释放各一次（实际 ["停用动作", "释放动作", "停用计分", "释放计分"]，诊断 0 条）
PASS stop() 后已发布的两个服务均被撤销
SUMMARY suite=all pass=330 fail=0 skip=0

[make_host] exit=0
C:/Users/Administrator/AppData/Local/Temp/gmgf-compat-oceh08vp

[compat] exit=0
Godot Engine v4.5.stable.official.876b29033 - https://godotengine.org

PASS addon 文件集合（仓库 31 个，副本 31 个，缺失 []，多余 []）
PASS 宿主源码无仓库路径
PASS addon 源码无宿主路径
PASS 独立宿主导入 exit=0，检查 stdout 与 stderr
PASS 实例化独立主场景
PASS 构建并配置 GmgfModuleHost
PASS 按依赖顺序装配两个模块（实际 ["compat.score_module", "compat.action_module"]）
PASS 通过注入调用计分（0 → 1，返回 1）
PASS stop() 逆序清理，每个模块停用、释放各一次（实际 ["停用动作", "释放动作", "停用计分", "释放计分"]，诊断 0 条）
PASS stop() 后已发布的两个服务均被撤销
SUMMARY suite=compat pass=10 fail=0 skip=0

门禁日志 C:/Users/Administrator/AppData/Local/Temp/tmp.4ovHnC62S5
Phase 1 gate exit=0
```

</details>

<details>
<summary><code>--suite=all</code> 原始输出（退出 0）</summary>

```text
Godot Engine v4.5.stable.official.876b29033 - https://godotengine.org

PASS ResourceSaver.save(user://gmgf_probe_12764_261208.tres) 返回 OK
PASS 资源原生 get_class() 保存前=Resource，读取后=Resource
PASS 重新读取的资源 is ProbeResource=true
PASS 导出字段 label 保存前=资源往返，读取后=资源往返
PASS 导出字段 count 保存前=17，读取后=17
PASS 移除探针文件返回 OK
PASS Signal.connect 返回 OK
PASS Signal.emit 调用前计数=0，返回时计数=1
PASS 父子 _ready 顺序=["child_ready", "parent_ready"]
PASS queue_free 返回时顺序=["child_ready", "parent_ready", "queue_free_requested", "queue_free_returned"]
PASS queue_free 返回时父节点仍有效且在删除队列=true
PASS 下一帧开始时顺序=["child_ready", "parent_ready", "queue_free_requested", "queue_free_returned", "parent_tree_exited", "next_process_frame"]
PASS 下一帧开始时父节点有效=false，子节点有效=false
PASS PackedScene.instantiate 返回带 ProbeDynamic 脚本的节点=true
PASS 入树前场景导出字段 value=42（脚本默认值 -1）
PASS 入树前 is_inside_tree=false，顺序=["instantiate_returned"]
PASS 入树前 get_node(LocalChild)=LocalChild:<Node#39661340049>
OBSERVE 入树前调用 get_node(/root)，预期引擎报告绝对路径查找错误
ERROR: Can't use get_node() with absolute paths from outside the active scene tree.
   at: get_node_or_null (scene/main/node.cpp:1842)
   GDScript backtrace (most recent call first):
       [0] _probe_dynamic (res://tests/unit/probe_suite.gd:144)
       [1] run (res://tests/unit/probe_suite.gd:35)
       [2] _probe_tree (res://tests/unit/probe_suite.gd:116)
ERROR: Node not found: "/root" (absolute path attempted from "DynamicProbe").
   at: get_node (scene/main/node.cpp:1904)
   GDScript backtrace (most recent call first):
       [0] _probe_dynamic (res://tests/unit/probe_suite.gd:144)
       [1] run (res://tests/unit/probe_suite.gd:35)
       [2] _probe_tree (res://tests/unit/probe_suite.gd:116)
PASS 入树前 get_node(/root)=<Object#null>
PASS 入树后回调顺序=["instantiate_returned", "add_child_called", "ready", "add_child_returned"]
PASS 入树后 is_inside_tree=true，get_node(/root)=root:<Window#39007028575>，匹配树根=true
PASS 工厂收到和返回的对象均 is FactoryBinding=true
PASS 工厂收到和返回的对象均为绑定的同一实例=true
PASS DisplayServer.get_name()=headless
PASS OS.has_feature("headless")=false
PASS 正序注册：预检成功且无诊断
PASS 正序注册：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 逆序注册：预检成功且无诊断
PASS 逆序注册：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 再次正序注册：预检成功且无诊断
PASS 再次正序注册：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 三个独立模块：预检成功且无诊断
PASS 三个独立模块：顺序 ["test.a", "test.b", "test.c"]，期望 ["test.a", "test.b", "test.c"]
PASS 通过服务名建立依赖：预检成功且无诊断
PASS 通过服务名建立依赖：顺序 ["test.a", "test.action"]，期望 ["test.a", "test.action"]
PASS 只安装提供者：预检成功且无诊断
PASS 只安装提供者：顺序 ["test.a"]，期望 ["test.a"]
PASS 覆盖关闭消费者：预检成功且无诊断
PASS 覆盖关闭消费者：顺序 ["test.a"]，期望 ["test.a"]
PASS 三层依赖链：预检成功且无诊断
PASS 三层依赖链：顺序 ["test.a", "test.b", "test.c"]，期望 ["test.a", "test.b", "test.c"]
PASS 同层模块按 ID 排序：预检成功且无诊断
PASS 同层模块按 ID 排序：顺序 ["test.a", "test.z", "test.aa"]，期望 ["test.a", "test.z", "test.aa"]
PASS 模块 ID 与服务名解析到同一提供者：预检成功且无诊断
PASS 模块 ID 与服务名解析到同一提供者：顺序 ["test.a", "test.action"]，期望 ["test.a", "test.action"]
PASS 模块 ID 优先于同名服务：预检成功且无诊断
PASS 模块 ID 优先于同名服务：顺序 ["test.a", "test.b", "test.score", "test.action"]，期望 ["test.a", "test.b", "test.score", "test.action"]
PASS 构造计数器能观察输入清单的复制
PASS 缺依赖服务：预检失败
PASS 缺依赖服务：没有可执行的顺序
PASS 缺依赖服务：诊断码 missing_dep
PASS 缺依赖服务：诊断关联 test.action
PASS 缺依赖服务：诊断详情包含 score
PASS 缺依赖服务：预检期间构造次数 0，期望 0
PASS 自循环：预检失败
PASS 自循环：没有可执行的顺序
PASS 自循环：诊断码 cycle
PASS 自循环：诊断关联 test.a
PASS 自循环：诊断详情包含 test.a -> test.a
PASS 自循环：预检期间构造次数 0，期望 0
PASS 双节点循环：预检失败
PASS 双节点循环：没有可执行的顺序
PASS 双节点循环：诊断码 cycle
PASS 双节点循环：诊断关联 test.a
PASS 双节点循环：诊断详情包含 test.a -> test.b -> test.a
PASS 双节点循环：预检期间构造次数 0，期望 0
PASS 重复模块 ID：预检失败
PASS 重复模块 ID：没有可执行的顺序
PASS 重复模块 ID：诊断码 dup_id
PASS 重复模块 ID：诊断关联 test.a
PASS 重复模块 ID：诊断详情包含 test.a
PASS 重复模块 ID：预检期间构造次数 0，期望 0
PASS 依赖指向未知模块 ID：预检失败
PASS 依赖指向未知模块 ID：没有可执行的顺序
PASS 依赖指向未知模块 ID：诊断码 unknown_id
PASS 依赖指向未知模块 ID：诊断关联 test.a
PASS 依赖指向未知模块 ID：诊断详情包含 test.unknown
PASS 依赖指向未知模块 ID：预检期间构造次数 0，期望 0
PASS 覆盖引用未知模块 ID：预检失败
PASS 覆盖引用未知模块 ID：没有可执行的顺序
PASS 覆盖引用未知模块 ID：诊断码 unknown_id
PASS 覆盖引用未知模块 ID：诊断关联 test.unknown
PASS 覆盖引用未知模块 ID：诊断详情包含 test.unknown
PASS 覆盖引用未知模块 ID：预检期间构造次数 0，期望 0
PASS 覆盖启用消费者并关闭提供者：预检失败
PASS 覆盖启用消费者并关闭提供者：没有可执行的顺序
PASS 覆盖启用消费者并关闭提供者：诊断码 missing_dep
PASS 覆盖启用消费者并关闭提供者：诊断关联 test.b
PASS 覆盖启用消费者并关闭提供者：诊断详情包含 test.a
PASS 覆盖启用消费者并关闭提供者：预检期间构造次数 0，期望 0
PASS 覆盖启用消费者且保留共享声明的默认状态：预检成功且无诊断
PASS 覆盖启用消费者且保留共享声明的默认状态：顺序 ["test.a", "test.b"]，期望 ["test.a", "test.b"]
PASS 下一次预检仍使用默认启用状态：预检成功且无诊断
PASS 下一次预检仍使用默认启用状态：顺序 ["test.a"]，期望 ["test.a"]
PASS 环诊断定位实际回路而非被阻塞的消费者：预检失败
PASS 环诊断定位实际回路而非被阻塞的消费者：没有可执行的顺序
PASS 环诊断定位实际回路而非被阻塞的消费者：诊断码 cycle
PASS 环诊断定位实际回路而非被阻塞的消费者：诊断关联 test.b
PASS 环诊断定位实际回路而非被阻塞的消费者：诊断详情包含 test.b -> test.c -> test.b
PASS 环诊断定位实际回路而非被阻塞的消费者：预检期间构造次数 0，期望 0
PASS 依赖服务的所有提供者均已关闭：预检失败
PASS 依赖服务的所有提供者均已关闭：没有可执行的顺序
PASS 依赖服务的所有提供者均已关闭：诊断码 missing_dep
PASS 依赖服务的所有提供者均已关闭：诊断关联 test.action
PASS 依赖服务的所有提供者均已关闭：诊断详情包含 未启用
PASS 依赖服务的所有提供者均已关闭：预检期间构造次数 0，期望 0
PASS 多个已启用模块提供同一个必需服务：预检失败
PASS 多个已启用模块提供同一个必需服务：没有可执行的顺序
PASS 多个已启用模块提供同一个必需服务：诊断码 ambiguous_service
PASS 多个已启用模块提供同一个必需服务：诊断关联 test.action
PASS 多个已启用模块提供同一个必需服务：诊断详情包含 test.a, test.z
PASS 多个已启用模块提供同一个必需服务：预检期间构造次数 0，期望 0
PASS 同名服务只解析启用的提供者：预检成功且无诊断
PASS 同名服务只解析启用的提供者：顺序 ["test.z", "test.action"]，期望 ["test.z", "test.action"]
PASS 重复声明同一个依赖：预检失败
PASS 重复声明同一个依赖：没有可执行的顺序
PASS 重复声明同一个依赖：诊断码 dup_dep
PASS 重复声明同一个依赖：诊断关联 test.b
PASS 重复声明同一个依赖：诊断详情包含 test.a
PASS 重复声明同一个依赖：预检期间构造次数 0，期望 0
PASS 清单 ID 格式错误：预检失败
PASS 清单 ID 格式错误：没有可执行的顺序
PASS 清单 ID 格式错误：诊断码 invalid_manifest
PASS 清单 ID 格式错误：诊断关联 Test.a
PASS 清单 ID 格式错误：诊断详情包含 点分小写
PASS 清单 ID 格式错误：预检期间构造次数 0，期望 0
PASS 覆盖值须为布尔值：预检失败
PASS 覆盖值须为布尔值：没有可执行的顺序
PASS 覆盖值须为布尔值：诊断码 invalid_profile
PASS 覆盖值须为布尔值：诊断关联 test.a
PASS 覆盖值须为布尔值：诊断详情包含 布尔值
PASS 覆盖值须为布尔值：预检期间构造次数 0，期望 0
PASS 宿主采用预检顺序
PASS 预检后的构造计数为零
PASS 预检时入口与登记表为空
PASS 两模块正常启动
PASS 实际激活顺序为 A、B
PASS B 激活时得到 A 提供的同一服务实例
PASS B 激活期间 registry 已登记 demo.store
PASS 最后一个模块激活期间入口仍为空
PASS 整组成功后发布的入口可取得已登记服务
PASS B 的注入面只有声明服务、配置和诊断
PASS B 取得自己的嵌套配置
PASS 激活回调内重入启动被拒绝
PASS 激活回调内重入停止被拒绝
PASS 运行中再次启动返回失败
PASS 重复启动给出宿主状态诊断
PASS 运行时拒绝更换模块组合
PASS 拒绝操作保留运行中的入口、登记与实例
PASS 首次停止无关停错误
PASS 正常停止逆序释放 B、A
PASS 正常停止逆序停用并释放
PASS 停用前撤销入口，释放后旧服务失效
PASS 停止清空入口和登记
PASS 第二次停止安全
PASS 重复停止未重复释放
PASS 同一宿主与 Profile 可重新启动
PASS 重新启动创建新的服务实例
PASS 重新启动从 Profile 取得未被实例改写的配置
PASS 上一轮入口持续失效
PASS 构造错误子进程完成全部回滚检查
PASS 固定引擎确实从模块 _init 报出预期脚本错误
SCRIPT ERROR: Assertion failed: P1-03 BrokenModule._init
PASS factory_failed 启动失败
PASS factory_failed 入口未发布
PASS factory_failed 记录阶段与模块 ID
PASS factory_failed 保留实际激活顺序
PASS factory_failed A 释放次数与构造次数一致
PASS factory_failed B 释放次数与构造次数一致
PASS factory_failed 按构造逆序释放，包括失败实例
PASS factory_failed 停用与释放覆盖实际进入的阶段
PASS factory_failed 登记表已清空
PASS factory_failed 同一宿主重试成功
PASS factory_failed 重试完成整组激活
PASS 子进程执行并返回全部 11 条构造回滚断言
PASS initialize_failed 启动失败
PASS initialize_failed 入口未发布
PASS initialize_failed 记录阶段与模块 ID
PASS initialize_failed 保留模块补充诊断
PASS initialize_failed 保留实际激活顺序
PASS initialize_failed A 释放次数与构造次数一致
PASS initialize_failed B 释放次数与构造次数一致
PASS initialize_failed 按构造逆序释放，包括失败实例
PASS initialize_failed 停用与释放覆盖实际进入的阶段
PASS initialize_failed 登记表已清空
PASS initialize_failed 同一宿主重试成功
PASS initialize_failed 重试完成整组激活
PASS activate_failed 启动失败
PASS activate_failed 入口未发布
PASS activate_failed 记录阶段与模块 ID
PASS activate_failed 保留实际激活顺序
PASS activate_failed A 释放次数与构造次数一致
PASS activate_failed B 释放次数与构造次数一致
PASS activate_failed 按构造逆序释放，包括失败实例
PASS activate_failed 停用与释放覆盖实际进入的阶段
PASS activate_failed 登记表已清空
PASS activate_failed 同一宿主重试成功
PASS activate_failed 重试完成整组激活
PASS service_registration_failed 启动失败
PASS service_registration_failed 入口未发布
PASS service_registration_failed 记录阶段与模块 ID
PASS service_registration_failed 保留实际激活顺序
PASS service_registration_failed A 释放次数与构造次数一致
PASS service_registration_failed B 释放次数与构造次数一致
PASS service_registration_failed 按构造逆序释放，包括失败实例
PASS service_registration_failed 停用与释放覆盖实际进入的阶段
PASS service_registration_failed 登记表已清空
PASS service_registration_failed 同一宿主重试成功
PASS service_registration_failed 重试完成整组激活
PASS 工厂缺失在预检中被定位
PASS 预检失败时整组零构造
PASS Profile 关闭模块后不要求其工厂
PASS 禁用模块没有构造
PASS 模块 ID 依赖保留激活顺序
PASS 模块 ID 依赖不会授予未声明的服务
PASS 关停失败夹具成功启动
PASS 关停记录 B 的停用错误
PASS 关停记录 B 的释放错误
PASS 关停错误不阻断逆序回收
PASS 单订阅发布成功
PASS publish 返回时恰好通知一次
PASS 订阅者收到指定事件名
PASS 订阅者读取原样 payload
PASS 多订阅发布成功
PASS 三个订阅者按订阅先后同步执行
PASS 有效 token 解除订阅
PASS 重复解除返回 false
PASS 解除订阅后仍可发布
PASS 已移除 token 不再收到通知
PASS 同一 Callable 的两次订阅分别持有 token
PASS 重复订阅可正常发布
PASS 重复订阅触发两次并保留先后顺序
PASS 新总线的 trace 为空
PASS 第一次事实发布成功
PASS 无匹配订阅者的发布成功
PASS 发布不同事件后仍可继续发布
PASS 序号从 1 开始，跨事件名及无监听的发布递增
PASS 正常发布每次写入一条按序 trace
PASS 重入拒绝不改变外层发布成功结果
PASS 外层只调用一次，内部发布返回 ERR_BUSY
PASS 被拒绝的重入没有通知任何内层订阅者
PASS 重入只写入一条定位到外层序号和内层事件名的诊断
PASS 解除捕获总线的外层回调
PASS 广播返回后同一总线可继续发布
PASS 重入未占用序号，也没有排队到后续发布
PASS 作用域默认启用时可发布
PASS 三个作用域默认都收到通知
PASS 禁用作用域后可发布
PASS 只跳过被禁用作用域的订阅者
PASS 恢复作用域后可发布
PASS 恢复后原订阅按原顺序执行
PASS 连续 40 次发布全部成功
PASS 环形缓冲保留最近 32 条
PASS 缓冲按序保留第 9 至第 40 次发布
PASS 较大 limit 不突破容量上限
PASS 较小 limit 返回最近的记录
PASS 非正 limit 返回空数组
PASS 调用方编辑返回数组不影响缓冲内容
PASS 订阅者返回非零错误码时事实发布仍成功
PASS 失败订阅者之后的订阅者仍被通知
PASS 非零返回值留下一条含失败 token 和错误码的诊断
PASS 固定引擎实际报告订阅者的断言错误
PASS 断言错误有诊断，后续订阅仍执行，当前及下次发布均成功
SCRIPT ERROR: Assertion failed: P1-04 subscriber assertion
PASS 广播中移除或禁用立即生效，新增订阅从下次发布生效
PASS 解除修改订阅的回调
PASS 下次发布按序调用恢复及新增订阅
PASS 宿主通过已声明服务装配总线和计数模块
PASS 宿主向调用方发布总线和计数实例
PASS RefCounted 计数器提交前的值为 0
PASS 直接 API 写入计数后同步发布事实
PASS 订阅者读取到位值完整的已提交整数
PASS 事件携带与已提交状态相同的值
PASS 调用方在停止宿主前移除观察者
PASS 持有总线的测试宿主正常停止
PASS 未配置开关的来源为默认值
PASS 未配置开关使用调用方默认值
PASS Profile 的 false 覆盖默认 true
PASS 启动期快照与原字典隔离
PASS 运行期覆盖优先于 Profile
PASS 运行期覆盖的来源可查
PASS 双模块由宿主发布
PASS 计分服务初始为 0
PASS 分数标签初始为 0
PASS 直接调用动作一次返回成功及新分数 3
PASS 一次动作提交 3 分
PASS 恰好收到一次指定完成事件
PASS 完成事件携带新分数 3
PASS 完成事件的 ID 来自动作定义
PASS 观察者在通知中读取已提交的分数
PASS 通知中的同实例重入返回失败
PASS 同实例重复动作返回失败
PASS 重复动作保留 3 分
PASS 重复动作未再发布完成事件
PASS Profile 覆盖后动作结果为 5
PASS Profile 覆盖后计分服务为 5
PASS 完成事件携带覆盖后的 5 分
PASS Profile 覆盖后共享动作定义仍为 3
PASS 关闭时装配在总线上建立的完成提示订阅数为 0
PASS 关闭开关的来源为 Profile
PASS 装配读取到关闭值
PASS 关闭完成提示时动作仍成功
PASS 关闭完成提示时观察者仍收到一次完成事件
PASS 关闭完成提示时总线记录一次正常发布
PASS 关闭时没有产生完成提示
PASS Profile 只启动计分模块
PASS 仅启用计分时可查询初始 0
PASS 仅启用计分时宿主入口没有动作服务
PASS 动作缺席时宿主调用路径返回失败
PASS 两轮宿主装配使用同一计分清单资源
PASS 共享清单装配出两个独立计分实例
PASS 第一个实例加分独立
PASS 第二个实例加分独立
PASS 计分清单字段及 score 快照保持不变
PASS 场景入树后完成宿主装配
PASS 场景就绪后标签显示 0
PASS 场景包含完成动作按钮
PASS 发送按钮 pressed 后标签显示 3
PASS 默认配置收到并显示完成提示
PASS 再次发送 pressed 后仍显示 3
PASS 场景显示重复动作拒绝
PASS 退树时宿主撤销入口
PASS 退树后发布不会调用已释放的场景
COMPAT C:/Users/Administrator/AppData/Local/Temp/gmgf-compat-1fiv9lqe
PASS addon 文件集合（仓库 31 个，副本 31 个，缺失 []，多余 []）
PASS 宿主源码无仓库路径
PASS addon 源码无宿主路径
PASS 独立宿主导入 exit=0，检查 stdout 与 stderr
PASS 实例化独立主场景
PASS 构建并配置 GmgfModuleHost
PASS 按依赖顺序装配两个模块（实际 ["compat.score_module", "compat.action_module"]）
PASS 通过注入调用计分（0 → 1，返回 1）
PASS stop() 逆序清理，每个模块停用、释放各一次（实际 ["停用动作", "释放动作", "停用计分", "释放计分"]，诊断 0 条）
PASS stop() 后已发布的两个服务均被撤销
SUMMARY suite=all pass=330 fail=0 skip=0
```

</details>

<details>
<summary><code>--suite=compat</code> 原始输出（退出 0）</summary>

```text
Godot Engine v4.5.stable.official.876b29033 - https://godotengine.org

COMPAT C:/Users/Administrator/AppData/Local/Temp/gmgf-compat-q6p5jt4m
PASS addon 文件集合（仓库 31 个，副本 31 个，缺失 []，多余 []）
PASS 宿主源码无仓库路径
PASS addon 源码无宿主路径
PASS 独立宿主导入 exit=0，检查 stdout 与 stderr
PASS 实例化独立主场景
PASS 构建并配置 GmgfModuleHost
PASS 按依赖顺序装配两个模块（实际 ["compat.score_module", "compat.action_module"]）
PASS 通过注入调用计分（0 → 1，返回 1）
PASS stop() 逆序清理，每个模块停用、释放各一次（实际 ["停用动作", "释放动作", "停用计分", "释放计分"]，诊断 0 条）
PASS stop() 后已发布的两个服务均被撤销
SUMMARY suite=compat pass=10 fail=0 skip=0
```

</details>

## 交付

上一轮改动文件

- `examples/minimal_demo/main.gd`、`examples/minimal_demo/modules/action.gd`、`examples/minimal_demo/modules/demo_events.gd` 及其 `.gd.uid`
- `tests/unit/events/events_suite.gd`、`tests/integration/demo/demo_suite.gd`
- `docs/modules/P1-04-REPORT.md`、`docs/modules/P1-05-REPORT.md`、`docs/PROJECT_STATUS.md`、本报告

本轮改动文件

- `addons/gmgf/core/events/events.gd`、`tests/support/fixtures/event_fixture.gd`、`docs/04-modules/CORE_SPEC.md`、本报告

新增 suite 为无。

P1-06F2 门禁输出

```text
Phase 1 gate exit=0
SUMMARY suite=all pass=330 fail=0 skip=0
SUMMARY suite=compat pass=10 fail=0 skip=0
```

本次授权范围内的改动和三条门禁均已完成。验证环境为 Windows x64，图形界面及其他平台未在本轮复验。

后续由项目负责人独立复核阶段门禁。`CORE_SPEC.md` 的计分 Demo 段仍引用旧常量名，`PROJECT_STATUS.md` 仍记录上轮阻塞。这两处超出本轮授权的具体位置，待后续同步。
