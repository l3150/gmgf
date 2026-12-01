# 系统架构

## 依赖边界

本方案随 [ADR-0001](../05-adr/ADR-0001-module-architecture.md) 和 [ADR-0004](../05-adr/ADR-0004-mvp-and-data-ownership.md) 进入评审。Godot 宿主承载一个进程。项目 Bootstrap 是装配入口，决定模块、配置、局部策略和场景所有权。通用包按 core、services、gameplay 划分。core 可使用 Godot 和自身契约；服务与玩法按显式契约使用 core，也可有经审查的单向同层依赖；服务禁止反向依赖玩法。表现层查询或监听公开结果，应用层安排业务步骤，领域层拥有数据和规则。类型扩展先位于项目，成熟后才进入包。

静态引用审查覆盖 `load`、`preload`、脚本路径、场景和资源引用及全局类名。框架引用仅能落在自己分发的文件，运行时不能依赖编辑器脚本、宿主的 `game/`、`data/`、`assets/`、`ui/`、`examples/` 或 `tests/`。把一个模块设为不启用仍可能由静态引用加载脚本。物理不安装的承诺以分发产物的依赖闭包和独立宿主导入为准。

## Godot 原生能力

| 原生能力 | 使用方式 | 有证据后再引入的框架逻辑 |
|---|---|---|
| Node、SceneTree、场景、PackedScene | 所有权、对象组合、场景切换、按需实例化 | 模块启动图和明确的应用装配 |
| Resource、`@export`、ResourceLoader | 检查器编辑、静态定义、配置与资源加载 | ID、类型、业务约束及对外部表格的校验 |
| RefCounted、GDScript 类型 | 实例状态、结果、无需场景树的逻辑 | 仅在真实调用方需要时添加公共协定 |
| Signal 与 Groups | 对象通知、领域通知、节点分类 | 订阅归属；需要观测时加作用域内诊断 |
| Autoload | 确有跨场景寿命的单一应用级所有者 | Phase 1 由主场景拥有装配根 |
| AnimationTree、AnimationPlayer | 动画状态与过渡 | 用领域自有逻辑处理玩法状态 |
| InputMap、Control、AudioServer、音频节点 | 输入动作、界面、音量和播放 | 项目所需的重绑定持久化或界面协调 |
| Timer、SceneTree 暂停、TranslationServer | 计时、暂停与本地化 | 有具体需求时补模拟时钟、暂停规则或内容流程 |
| RandomNumberGenerator、NavigationServer 与物理 API | 随机种子、导航和物理 | 明确的项目随机流或规则层 |
| FileAccess、DirAccess、JSON、ConfigFile | 本地文件读写、格式解码和用户设置 | 存档格式、完整性、备份及迁移 |
| EditorPlugin、`@tool`、Debugger、Profiler | 编辑器工具、检查与性能采样 | 经实战验证的模块浏览与定向检测 |

## 跨项目复用

项目依赖一个固定版本的 `addons/gmgf/` 及兼容引擎，自己持有 Profile、内容资源、规则、UI 与测试。分发关闭了某个模块时，还须检查其关联的脚本依赖。Phase 1 用临时独立工程验证包边界。Phase 6 使用不同游戏类型验证同一模块版本，记录公共 API 是否够用、需要哪些策略，以及是否出现硬编码项目概念。具体版本选择遵循[版本管理](../02-standards/VERSIONING_STANDARD.md)。
