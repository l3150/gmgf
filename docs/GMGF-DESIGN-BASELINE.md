<!-- 来源：https://chatgpt.com/share/6b0f23cd-84ec-83e9-98d8-9f1aa7162651 -->
<!-- 本文件为 ChatGPT 对话原文抓取，未做实测验证；作为设计输入，不作为已验证事实。 -->

==
我将前面讨论的方案正式定义为 **GMGF（Godot Modular Game Framework）—— Godot 模块化游戏开发框架**。

这套框架不仅服务于当前的卡牌游戏，还将作为未来开发修仙 RPG、肉鸽、生存、策略等不同类型游戏的公共技术底座，并且面向 AI Agent 协同开发进行专门设计。

开发文档与工程规范将分为两个部分：

- **开发设计文档（Technical Design Document）**：定义框架的目标、总体架构、模块体系、运行机制、技术选型、项目适配方式和开发路线。
- **工程开发规范（Engineering Standard）**：约束人类开发者与 AI Agent 的代码组织、模块边界、通信协议、功能开关、状态机、数据管理、测试、版本管理和交付验收。

默认技术基线为 Godot 4.x + GDScript，优先支持单机游戏，同时为未来多人联网预留架构扩展点。框架采用渐进式建设方式，不要求第一阶段实现全部模块。

# 第一部分：GMGF 开发设计文档

<box border radius="lg" padding={3} gap={1}>
  <title size="xl">GMGF Technical Design Document</title>
  <text color="secondary">Godot 模块化游戏开发框架 · 技术设计文档</text>
  <divider/>
  <row><text color="secondary">项目代号</text><spacer/>GMGF</row>
  <row><text color="secondary">文档版本</text><spacer/>V1.0.0</row>
  <row><text color="secondary">开发语言</text><spacer/>GDScript</row>
  <row><text color="secondary">引擎基线</text><spacer/>Godot 4.x</row>
  <row><text color="secondary">开发模式</text><spacer/>AI Agent + 人类协作</row>
  <row><text color="secondary">架构模式</text><spacer/>模块化、组件化、数据驱动</row>
  <row><text color="secondary">文档状态</text><spacer/><badge>初始设计草案</badge></row>
</box>

## 01. 项目定位

### 1.1 项目目标

建设一套独立于具体游戏项目的、能够持续迭代的 Godot 游戏开发基础框架。

框架应当支持：

- 跨项目复用游戏系统与基础设施。
- 根据游戏类型自动或手动装配模块。
- 模块级、功能级、实体级功能控制。
- 不同游戏的规则替换与扩展。
- 标准化模块通信与数据交换。
- 模块独立开发、测试、升级与维护。
- 游戏数据与程序逻辑分离。
- AI Agent 自主检索、理解、开发和集成模块。
- 可视化模块管理、事件追踪与状态监控。
- 持续积累经过实际项目验证的通用游戏能力。

### 1.2 非目标

GMGF 不负责重新实现 Godot 已经具备的成熟能力，不追求成为一个独立游戏引擎，也不要求所有游戏使用完全相同的玩法架构。

原则上不重新实现 Godot 的渲染、物理、动画、资源加载、场景树等底层系统。

### 1.3 核心设计指标

| 指标 | 设计要求 |
|---|---|
| 可复用性 | 通用模块不依赖具体游戏 |
| 可移植性 | 模块能够安装到其他 Godot 项目 |
| 可配置性 | 常规玩法参数不需要修改核心代码 |
| 可替换性 | 规则实现能够通过策略替换 |
| 可组合性 | 通过模块与组件组合形成游戏能力 |
| 可观测性 | 能够追踪事件、状态与模块运行情况 |
| 可测试性 | 核心逻辑可以脱离完整游戏进行测试 |
| 可维护性 | 模块拥有明确的职责与公共接口 |
| AI 友好性 | AI 能够通过标准文档理解模块 |
| 向后兼容性 | 破坏性变更必须有版本与迁移方案 |

---

## 02. 总体技术架构

<box border radius="xl" padding={3}>
  <svg viewBox="0 0 360 550" width="100%">
    {#each [{y:5,h:66,n:"L6 · 游戏应用层 Application",d:["卡牌游戏","修仙 RPG","肉鸽","生存游戏"],c:"#64748b"},{y:91,h:66,n:"L5 · 项目适配层 Adaptation",d:["项目配置","规则策略","适配器","游戏流程"],c:"#8b5cf6"},{y:177,h:91,n:"L4 · 玩法领域层 Gameplay",d:["战斗","技能","属性","效果","背包","装备","任务","成长"],c:"#0d9488"},{y:288,h:66,n:"L3 · 通用服务层 Services",d:["数据","存档","音频","场景"],c:"#2563eb"},{y:374,h:66,n:"L2 · 框架核心层 Core",d:["模块管理","事件通信","状态机","配置"],c:"#b7791f"},{y:460,h:80,n:"L1 · Godot 引擎层 Engine",d:["Node","Resource","Signal","Scene","Physics","Animation","Rendering","Input"],c:"#64748b"}] as l,i}
      <rect x="4" y={l.y} width="352" height={l.h} rx="7" fill={l.c} fillOpacity=".09" stroke={l.c} strokeOpacity=".8"/>
      <text x="180" y={l.y+19} fill="currentColor" fontSize="12" fontWeight="bold" textAnchor="middle">{l.n}</text>
      {#each l.d as d,j}
        <rect x={12+j%4*85} y={l.y+29+Math.floor(j/4)*24} width="81" height="21" rx="3" fill={l.c} fillOpacity=".15"/>
        <text x={52+j%4*85} y={l.y+43+Math.floor(j/4)*24} fill="currentColor" fontSize="10" textAnchor="middle">{d}</text>
      {/each}
      {#if i<5}<path d={`M180 ${l.y+l.h} v18 l-4 -5 m4 5 l4 -5`} fill="none" stroke="currentColor" opacity=".5"/>{/if}
    {/each}
  </svg>
  <caption>依赖总体向下。编辑器工具作为独立工具链存在，不参与正常游戏运行时的核心依赖。</caption>
</box>

### 2.1 架构模式

| 架构模式 | 应用范围 |
|---|---|
| Modular Architecture | 整体框架 |
| Component Architecture | 游戏实体能力 |
| Data-Driven Design | 游戏内容与数值 |
| Event-Driven Architecture | 模块间结果通知 |
| Dependency Injection | 服务依赖管理 |
| Strategy Pattern | 游戏规则替换 |
| Pipeline Pattern | 多阶段逻辑处理 |
| State Machine | 状态与流程控制 |
| Adapter Pattern | 不同项目及第三方系统适配 |
| Composition Root | 项目启动与模块装配 |
| Command Pattern | 游戏操作请求 |
| Registry Pattern | 模块、数据与能力注册 |

### 2.2 逻辑与表现分离

框架必须区分三个部分：

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 205" width="100%">
    {#each [{y:5,n:"Presentation · 表现层",d:"UI / 动画 / 特效 / 音频 / 玩家输入",c:"#8b5cf6"},{y:75,n:"Application · 应用层",d:"操作指令 / 游戏流程 / 模块协调",c:"#2563eb"},{y:145,n:"Domain · 领域逻辑层",d:"属性 / 伤害 / 技能 / 物品 / 游戏规则",c:"#0d9488"}] as l,i}
      <rect x="15" y={l.y} width="310" height="50" rx="6" fill={l.c} fillOpacity=".1" stroke={l.c}/>
      <text x="170" y={l.y+19} fill="currentColor" fontSize="12" fontWeight="bold" textAnchor="middle">{l.n}</text>
      <text x="170" y={l.y+36} fill="currentColor" fontSize="11" textAnchor="middle">{l.d}</text>
      {#if i<2}<path d={`M150 ${l.y+50} v20 l-4 -5 m4 5 l4 -5 M190 ${l.y+70} v-20 l-4 5 m4 -5 l4 5`} stroke="currentColor" opacity=".5" fill="none"/>{/if}
    {/each}
  </svg>
</box>

例如攻击命中后，战斗系统负责计算伤害并修改生命值，而动画、音效、伤害浮字系统根据结果进行表现。

战斗系统不应该依赖伤害浮字节点是否存在。

同样，不能因为某个攻击动画播放失败，就导致已经完成的伤害结算失效。

---

## 03. 工程目录设计

### 3.1 框架主仓库

```text
GMGF/
├── addons/
│   └── gmgf/
│       ├── core/
│       │   ├── bootstrap/
│       │   ├── module_manager/
│       │   ├── service_registry/
│       │   ├── dependency/
│       │   ├── event_bus/
│       │   ├── state_machine/
│       │   ├── command/
│       │   ├── config/
│       │   └── diagnostics/
│       │
│       ├── services/
│       │   ├── data/
│       │   ├── save/
│       │   ├── audio/
│       │   ├── scene/
│       │   ├── input/
│       │   ├── time/
│       │   ├── localization/
│       │   └── pooling/
│       │
│       ├── gameplay/
│       │   ├── attribute/
│       │   ├── health/
│       │   ├── combat/
│       │   ├── ability/
│       │   ├── effect/
│       │   ├── inventory/
│       │   ├── equipment/
│       │   ├── progression/
│       │   ├── currency/
│       │   ├── loot/
│       │   ├── quest/
│       │   ├── dialogue/
│       │   ├── shop/
│       │   ├── turn/
│       │   ├── card/
│       │   ├── crafting/
│       │   └── spawn/
│       │
│       ├── components/
│       ├── contracts/
│       ├── shared/
│       └── editor/
│
├── examples/
│   ├── minimal_demo/
│   ├── card_demo/
│   ├── rpg_demo/
│   └── survival_demo/
│
├── tests/
│   ├── unit/
│   ├── integration/
│   ├── compatibility/
│   └── performance/
│
├── tools/
│   ├── module_validator/
│   ├── data_validator/
│   └── project_generator/
│
├── docs/
│   ├── architecture/
│   ├── standards/
│   ├── modules/
│   ├── tutorials/
│   └── adr/
│
├── AGENTS.md
├── README.md
├── CHANGELOG.md
├── VERSION
├── LICENSE
└── project.godot
```

### 3.2 具体游戏项目

```text
MyGame/
├── addons/
│   └── gmgf/
│
├── game/
│   ├── bootstrap/
│   ├── profiles/
│   ├── configs/
│   ├── rules/
│   ├── adapters/
│   ├── features/
│   ├── entities/
│   ├── worlds/
│   └── flows/
│
├── data/
│   ├── definitions/
│   ├── tables/
│   └── schemas/
│
├── assets/
│   ├── characters/
│   ├── environments/
│   ├── icons/
│   ├── effects/
│   └── audio/
│
├── ui/
├── tests/
├── docs/
├── AGENTS.md
└── project.godot
```

框架代码和游戏代码必须具有明确的物理目录边界。

`addons/gmgf/` 不允许反向引用 `game/`、`assets/` 和具体游戏的 UI 目录。

---

## 04. 模块体系与开发优先级

定义四个开发优先级。

| 优先级 | 定义 |
|---|---|
| P0 | 框架运行与首个 Demo 必需 |
| P1 | 常见游戏核心能力 |
| P2 | 特定游戏类型扩展能力 |
| P3 | 高级能力与工具化 |

### 4.1 核心基础设施模块

| 模块 ID | 职责 | 优先级 |
|---|---|---|
| core.bootstrap | 框架启动与初始化 | P0 |
| core.module_manager | 模块注册与生命周期 | P0 |
| core.service_registry | 服务注册与依赖注入 | P0 |
| core.config | 配置加载与验证 | P0 |
| core.event_bus | 领域事件通信 | P0 |
| core.state_machine | 通用状态机 | P0 |
| core.diagnostics | 日志与运行诊断 | P0 |
| core.command | 操作请求协议 | P1 |
| core.tags | 游戏标签管理 | P1 |
| core.scheduler | 延迟任务与调度 | P2 |
| core.capability | 能力声明与匹配 | P2 |

### 4.2 通用服务模块

| 模块 ID | 职责 | 优先级 |
|---|---|---|
| service.data | 数据加载、索引、验证 | P0 |
| service.save | 存档、读档、迁移 | P1 |
| service.audio | 音频播放与管理 | P1 |
| service.scene | 场景切换与加载 | P1 |
| service.input | 输入映射与绑定 | P1 |
| service.time | 游戏时间与计时 | P1 |
| service.localization | 多语言 | P2 |
| service.pool | 对象池 | P2 |
| service.settings | 用户设置 | P1 |
| service.random | 可控随机数与随机种子 | P1 |

### 4.3 通用玩法模块

| 模块 ID | 职责 | 优先级 |
|---|---|---|
| gameplay.attribute | 属性与修改器 | P0 |
| gameplay.health | 生命与死亡状态 | P0 |
| gameplay.combat | 伤害与战斗结算 | P0 |
| gameplay.effect | Buff、Debuff、持续效果 | P1 |
| gameplay.ability | 技能与能力释放 | P1 |
| gameplay.turn | 回合管理 | P1 |
| gameplay.card | 卡牌、牌库、手牌 | P1 |
| gameplay.inventory | 背包与物品容器 | P1 |
| gameplay.equipment | 装备与装备槽 | P1 |
| gameplay.progression | 经验、等级与成长 | P1 |
| gameplay.loot | 掉落与奖励 | P1 |
| gameplay.currency | 货币与支付 | P1 |
| gameplay.quest | 任务与条件 | P2 |
| gameplay.shop | 商店与交易 | P2 |
| gameplay.dialogue | 对话与分支 | P2 |
| gameplay.crafting | 制作与配方 | P2 |
| gameplay.spawn | 生成与波次 | P2 |
| gameplay.achievement | 成就与统计 | P2 |
| gameplay.faction | 阵营与关系 | P2 |
| gameplay.ai | AI 决策基础设施 | P2 |

### 4.4 类型扩展模块

类型扩展模块不属于框架的必需核心。

| 扩展包 | 包含能力 |
|---|---|
| CardKit | 牌组、抽牌、弃牌、卡牌目标、卡牌效果 |
| RPGKit | 装备、技能树、任务、角色成长 |
| RoguelikeKit | 随机地图、奖励选择、局内局外成长 |
| SurvivalKit | 采集、制作、饥饿、天气、建造 |
| CultivationKit | 修炼、境界、突破、功法、灵根 |
| StrategyKit | 网格、行动点、寻路、战术单位 |

具体玩法首先在项目中实现，经过复用验证后，再决定是否进入扩展包。

---

## 05. 模块标准结构

每个模块采用统一的工程模板。

```text
module_name/
├── manifest.tres
├── module_name_module.gd
│
├── api/
├── contracts/
├── config/
├── core/
├── models/
├── components/
├── features/
├── strategies/
├── events/
├── adapters/
├── persistence/
│
├── tests/
├── examples/
└── docs/
    ├── README.md
    ├── API.md
    ├── EVENTS.md
    ├── CONFIG.md
    └── CHANGELOG.md
```

小型模块允许省略不需要的目录，禁止为了符合模板而创建大量空文件。

### 5.1 模块描述协议 ModuleManifest

模块必须声明自身能力和依赖。

```gdscript
class_name GMGFModuleManifest
extends Resource

@export var module_id: StringName
@export var version: String = "0.1.0"

@export var display_name: String
@export_multiline var description: String

@export var required_dependencies: Array[StringName]
@export var optional_dependencies: Array[StringName]

@export var provided_capabilities: Array[StringName]
@export var required_capabilities: Array[StringName]

@export var module_scene: PackedScene
@export var default_config: Resource

@export var enabled_by_default: bool = false
```

模块描述文件后续还应扩展版本范围、冲突声明、作用域及存档版本等字段。

### 5.2 模块能力声明

AI 不应该只能根据模块名称判断其用途，而应该能够查询模块提供的具体能力。

例如：

```json
{
  "module_id": "gameplay.combat",
  "version": "1.0.0",
  "capabilities": [
    "combat.damage",
    "combat.healing",
    "combat.critical",
    "combat.dodge",
    "combat.shield"
  ],
  "required_dependencies": [
    "gameplay.attribute",
    "gameplay.health"
  ],
  "optional_dependencies": [
    "gameplay.effect"
  ]
}
```

如果项目需求包含护盾，AI 可以通过能力索引查询已有模块，而不是重新编写一个护盾系统。

---

## 06. 模块生命周期管理

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 350 365" width="100%">
    {#each [{n:"DISCOVERED",d:"发现模块"},{n:"VALIDATED",d:"验证配置与依赖"},{n:"REGISTERED",d:"注册服务"},{n:"INITIALIZED",d:"注入依赖并初始化"},{n:"ACTIVE",d:"模块运行"},{n:"STOPPING",d:"停止接收新请求"},{n:"DISPOSED",d:"清理并释放"}] as s,i}
      <rect x="65" y={5+i*51} width="200" height="38" rx="5" fill={i===4?"#0d9488":"#64748b"} fillOpacity=".12" stroke={i===4?"#0d9488":"#888888"}/>
      <text x="165" y={19+i*51} textAnchor="middle" fontSize="11" fontWeight="bold" fill="currentColor">{s.n}</text>
      <text x="165" y={33+i*51} textAnchor="middle" fontSize="10" fill="currentColor">{s.d}</text>
      {#if i<6}<path d={`M165 ${43+i*51} v13 l-3 -4 m3 4 l3 -4`} stroke="currentColor" fill="none" opacity=".6"/>{/if}
    {/each}
    <rect x="277" y="207" width="69" height="38" rx="5" fill="#b7791f" fillOpacity=".12" stroke="#b7791f"/>
    <text x="311" y="221" fill="currentColor" fontSize="9" textAnchor="middle">SUSPENDED</text>
    <text x="311" y="235" fill="currentColor" fontSize="10" textAnchor="middle">暂停</text>
    <path d="M265 219 H277 M277 234 H265" stroke="currentColor" fill="none"/>
  </svg>
  <caption>初始化失败进入 FAILED 状态，并由模块管理器执行清理与错误报告。</caption>
</box>

### 6.1 启动流程

```mermaid
flowchart TD
    A[启动游戏] --> B[加载 GameProfile]
    B --> C[发现已安装模块]
    C --> D[解析必需依赖]
    D --> E{依赖与配置有效?}
    E -->|否| F[输出错误并停止启动]
    E -->|是| G[计算初始化顺序]
    G --> H[创建模块实例]
    H --> I[注册服务与注入依赖]
    I --> J[初始化模块]
    J --> K{初始化成功?}
    K -->|否| L[逆序清理已初始化模块]
    K -->|是| M[激活模块]
    M --> N[启动游戏流程]
```

### 6.2 模块管理器职责

ModuleManager 必须负责模块发现、依赖解析、初始化排序、循环依赖检测、服务注册、模块激活、失败回滚、模块停止和运行状态查询。

不得负责具体战斗、背包、技能等玩法逻辑。

### 6.3 模块生命周期接口

```gdscript
class_name GMGFModule
extends Node

func initialize(
    context: GMGFModuleContext,
    config: Resource
) -> Error:
    return OK

func activate() -> Error:
    return OK

func suspend() -> void:
    pass

func resume() -> void:
    pass

func shutdown() -> void:
    pass
```

`GMGFModuleContext` 是待实现的统一上下文类型。

生命周期方法由 ModuleManager 调用。模块不得在 `_ready()` 中擅自完成所有跨模块初始化，以免产生初始化顺序问题。

---

## 07. 项目装配与适配系统

GMGF 采用五层装配机制。

<box border radius="lg" padding={3} gap={2}>
  {#each [{n:"Profile",d:"项目需要哪些模块？",e:"启用战斗、卡牌、回合"},{n:"Feature",d:"模块内部需要哪些功能？",e:"关闭闪避、开启护盾"},{n:"Config",d:"功能使用什么参数？",e:"初始手牌 5 张"},{n:"Strategy",d:"游戏规则如何执行？",e:"卡牌伤害计算规则"},{n:"Adapter",d:"如何接入项目特有系统？",e:"接入修仙境界与灵力"}] as s,i}
    <row align="center" gap={3}>
      <box background="surface-tertiary" radius="md" width="75px" padding={2} align="center"><text weight="medium" size="sm">{s.n}</text></box>
      <box flex={1} gap=1>
        **{s.d}**
        <caption>{s.e}</caption>
      </box>
    </row>
    {#if i<4}<divider/>{/if}
  {/each}
</box>

### 7.1 GameProfile 项目配置

```gdscript
class_name GMGFGameProfile
extends Resource

@export var profile_id: StringName

@export var enabled_modules: Array[StringName]

@export var module_configs: Dictionary

@export var debug_enabled: bool = false

@export var strict_validation: bool = true
```

### 7.2 不同项目装配方案

{@body const profiles=[{name:"卡牌游戏",mods:["attribute","health","combat","effect","ability","turn","card","loot","save"],rules:["turn_based","card_damage"],features:{critical:false,dodge:false,shield:true,element:true}},{name:"修仙 RPG",mods:["attribute","health","combat","effect","ability","inventory","equipment","progression","cultivation","quest","loot","save"],rules:["real_time","realm_suppression"],features:{critical:true,dodge:true,shield:true,element:true}},{name:"动作肉鸽",mods:["attribute","health","combat","effect","ability","progression","loot","spawn","save"],rules:["real_time","skill_multiplier"],features:{critical:true,dodge:true,shield:false,element:false}},{name:"生存游戏",mods:["attribute","health","combat","inventory","crafting","gathering","building","time","weather","save"],rules:["real_time","survival_damage"],features:{critical:false,dodge:false,shield:false,element:false}}]}
{@body const [idx,setIdx]=DIL.useState("0")}
<card gap={3}>
  <title>GameProfile 配置示例</title>
  <segmented-control options={profiles.map((p,i)=>({label:p.name,value:String(i)}))} value={idx} onChange={setIdx}/>
  <caption>玩法模块与服务节选（不包含所有核心依赖）</caption>
  <row wrap="wrap" gap={1}>
    {#each profiles[Number(idx)].mods as m}
      <box background="surface-tertiary" radius="md" padding={1}><text size="xs">{m}</text></box>
    {/each}
  </row>
  <divider/>
  <caption>战斗功能</caption>
  {#each [{n:"暴击",k:"critical"},{n:"闪避",k:"dodge"},{n:"护盾",k:"shield"},{n:"元素克制",k:"element"}] as f}
    <row><text size="sm">{f.n}</text><spacer/><text color={profiles[Number(idx)].features[f.k]?"success":"secondary"} size="sm">{profiles[Number(idx)].features[f.k]?"开启":"关闭"}</text></row>
  {/each}
  <divider/>
  <caption>项目规则策略</caption>
  {#each profiles[Number(idx)].rules as r}
    <text size="sm">{r}</text>
  {/each}
  <button variant="outline" block onClick={()=>GenUI.copy(JSON.stringify(profiles[Number(idx)],null,2))}>复制示例配置</button>
</card>

---

## 08. 功能开关系统 Feature System

### 8.1 功能控制等级

| 等级 | 作用对象 | 示例 |
|---|---|---|
| Installation | 模块是否安装 | 项目不包含卡牌模块 |
| Module | 模块是否激活 | 禁用任务系统 |
| Feature | 子功能是否启用 | 禁用暴击 |
| Entity | 实体是否拥有能力 | 某怪物免疫暴击 |
| Runtime | 当前是否允许执行 | 沉默时禁止施法 |
| Debug | 开发调试功能 | 无敌模式 |

### 8.2 功能开关约束

关闭功能不仅意味着不执行对应代码，还需要明确该功能的数据、事件、UI、定时器和存档行为。

例如关闭装备耐久度后，不应继续执行耐久度扣减、损坏判定和耐久度 UI 更新。

### 8.3 功能依赖与冲突

```json
{
  "feature_id": "combat.lifesteal",
  "requires": [
    "combat.damage",
    "health.healing"
  ],
  "conflicts": [],
  "default_enabled": false,
  "runtime_toggle": false
}
```

功能系统必须支持依赖验证、冲突检测、默认配置与安全切换。

### 8.4 配置优先级

从低到高依次为：

<box border radius="lg" padding={3} gap={1}>
  {#each ["框架默认配置","模块默认配置","GameProfile 项目配置","游戏模式配置","实体配置","运行时合法覆盖"] as s,i}
    <box background="surface-secondary" radius="sm" padding={2}>
      <row><text color="secondary" size="xs">{i+1}</text><text weight="medium" size="sm">{s}</text></row>
    </box>
    {#if i<5}<row justify="center"><icon name="arrow-down" color="secondary" size="xs"/></row>{/if}
  {/each}
  <caption>后一级只能覆盖被明确允许覆盖的字段。配置与运行时状态必须分离。</caption>
</box>

### 8.5 运行时开关策略

V1 阶段默认不支持任意模块热卸载。

模块启用和关闭优先在游戏启动、场景切换、战斗开始等安全节点执行。

运行时需要频繁变化的能力，例如眩晕、沉默、无敌，应通过状态效果、能力标签或实体状态实现，而不是反复卸载模块。

---

## 09. 模块通信系统

### 9.1 通信协议分类

| 类型 | 语义 | 是否需要返回结果 |
|---|---|---|
| Command | 请求执行操作 | 是 |
| Query | 查询当前数据 | 是 |
| Event | 通知已经发生的事实 | 否 |
| Signal | 对象局部变化通知 | 否 |
| Service API | 调用模块公共能力 | 根据接口 |
| State Transition | 请求合法状态切换 | 是 |

### 9.2 通信选择原则

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 350 290" width="100%">
    <rect x="95" y="5" width="160" height="32" rx="5" fill="#64748b" fillOpacity=".12" stroke="#64748b"/>
    <text x="175" y="25" fontSize="12" fill="currentColor" textAnchor="middle">需要模块通信</text>
    <path d="M175 37 V57" stroke="currentColor" opacity=".5"/>
    <rect x="90" y="57" width="170" height="34" rx="5" fill="#8b5cf6" fillOpacity=".1" stroke="#8b5cf6"/>
    <text x="175" y="78" fill="currentColor" textAnchor="middle" fontSize="11">是否需要确定的执行结果？</text>
    <path d="M175 91 V108 H82 V132 M175 108 H268 V132" fill="none" stroke="currentColor" opacity=".5"/>
    <text x="92" y="122" fontSize="10" fill="currentColor">是</text><text x="278" y="122" fontSize="10" fill="currentColor">否</text>
    {#each [{x:8,n:"执行或查询？"},{x:190,n:"局部或跨模块？"}] as s}
      <rect x={s.x} y="132" width="152" height="36" rx="5" fill="#64748b" fillOpacity=".1" stroke="#888888"/>
      <text x={s.x+76} y="154" fontSize="11" fill="currentColor" textAnchor="middle">{s.n}</text>
    {/each}
    <path d="M84 168 V190 H43 V211 M84 190 H127 V211 M266 168 V190 H220 V211 M266 190 H307 V211" fill="none" stroke="currentColor" opacity=".5"/>
    {#each [{x:4,n:"Command",d:"执行操作"},{x:89,n:"Query",d:"读取数据"},{x:181,n:"Signal",d:"局部通知"},{x:266,n:"EventBus",d:"领域事件"}] as s}
      <rect x={s.x} y="211" width="80" height="47" rx="5" fill="#0d9488" fillOpacity=".12" stroke="#0d9488"/>
      <text x={s.x+40} y="229" fontSize="11" fill="currentColor" textAnchor="middle" fontWeight="bold">{s.n}</text>
      <text x={s.x+40} y="245" fontSize="10" fill="currentColor" textAnchor="middle">{s.d}</text>
    {/each}
  </svg>
</box>

### 9.3 领域事件标准

每个领域拥有自己的事件定义。

```text
events/
├── combat_events.gd
├── inventory_events.gd
├── progression_events.gd
├── quest_events.gd
└── world_events.gd
```

事件命名采用已经发生的事实。

| 正确命名 | 不推荐命名 |
|---|---|
| damage_applied | do_damage |
| entity_died | kill_enemy |
| item_added | add_item |
| level_increased | level_up_now |
| battle_finished | finish_battle |

### 9.4 事件数据协议

跨模块重要事件应当使用类型明确的数据对象，而不是任意 Dictionary。

```gdscript
class_name GMGFDamageAppliedEvent
extends RefCounted

var event_id: String
var source_id: StringName
var target_id: StringName

var requested_damage: float
var applied_damage: float

var is_critical: bool
var is_lethal: bool

var battle_id: StringName
var sequence: int
```

事件数据原则上在发布之后只读。

GDScript 不会自动保证这些字段不可变，因此必须通过 API 设计、数据复制或工程约定保护事件内容。

### 9.5 事件执行约束

核心游戏逻辑不得依赖多个信号监听者的执行顺序。

例如购买商品必须由交易服务明确完成：

```mermaid
flowchart TD
    A[购买请求] --> B[验证商品]
    B --> C[验证余额与背包容量]
    C --> D[执行交易]
    D --> E{交易成功?}
    E -->|否| F[回滚或拒绝]
    E -->|是| G[返回购买结果]
    G --> H[发布 purchase_completed]
    H --> I[UI 更新]
    H --> J[成就统计]
    H --> K[音效播放]
```

交易过程中不能单纯广播扣钱、发放物品等信号，然后假设所有监听者都成功执行。

---

## 10. 状态机系统

### 10.1 状态机分类

| 类型 | 使用场景 |
|---|---|
| FSM | 回合、技能、任务、角色行为 |
| HFSM | 复杂角色行为与分层游戏流程 |
| Parallel FSM | 移动、战斗等相互独立的状态域 |
| Stack FSM | 可恢复的临时状态与嵌套流程 |
| Animation State Machine | 动画表现控制 |

V1 优先实现普通 FSM，不提前实现所有高级状态机类型。

### 10.2 通用状态接口

```gdscript
class_name GMGFState
extends Node

signal transition_requested(
    target_state: StringName
)

func enter(context: Variant) -> void:
    pass

func exit() -> void:
    pass

func update(delta: float) -> void:
    pass

func physics_update(delta: float) -> void:
    pass

func can_enter(context: Variant) -> bool:
    return true
```

### 10.3 状态转换协议

每次转换必须明确：

| 字段 | 说明 |
|---|---|
| from_state | 当前状态 |
| to_state | 目标状态 |
| trigger | 触发原因 |
| guard | 转换条件 |
| priority | 冲突处理优先级 |
| context | 转换上下文 |

### 10.4 战斗状态机示例

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 300" width="100%">
    {#each [{x:105,y:5,n:"PREPARE",d:"准备"},{x:105,y:67,n:"ACTIVE",d:"战斗中"},{x:105,y:129,n:"RESOLVE",d:"结算"},{x:8,y:196,n:"VICTORY",d:"胜利"},{x:202,y:196,n:"DEFEAT",d:"失败"},{x:105,y:258,n:"FINISHED",d:"结束"}] as s}
      <rect x={s.x} y={s.y} width="130" height="36" rx="5" fill="#0d9488" fillOpacity=".09" stroke="#0d9488"/>
      <text x={s.x+65} y={s.y+14} fontSize="11" fontWeight="bold" fill="currentColor" textAnchor="middle">{s.n}</text>
      <text x={s.x+65} y={s.y+28} fontSize="10" fill="currentColor" textAnchor="middle">{s.d}</text>
    {/each}
    <g stroke="currentColor" opacity=".55" fill="none">
      <path d="M170 41 V67 M170 103 V129 M170 165 V180 H73 V196 M170 180 H267 V196 M73 232 V245 H170 V258 M267 232 V245 H170"/>
      <path d="M235 147 H320 V85 H235 l5 -4 m-5 4 l5 4"/>
    </g>
    <text x="278" y="116" fontSize="9" fill="currentColor" textAnchor="middle">继续战斗</text>
  </svg>
</box>

### 10.5 状态机约束

状态切换必须由状态机统一管理，禁止外部代码直接修改当前状态变量。

状态转换过程中产生的新转换请求应排队处理或明确拒绝，避免重入问题。

异步状态必须支持取消或失效检测，防止已经退出的状态在 `await` 结束后继续修改游戏数据。

---

## 11. 数据驱动系统

数据分为五种类型。

| 类型 | 示例 | 推荐实现 |
|---|---|---|
| Definition | 卡牌、技能、物品定义 | Resource / JSON |
| Configuration | 模块参数与功能开关 | Resource |
| Runtime State | 当前生命、手牌、冷却 | Node / RefCounted |
| Persistent State | 玩家存档与世界进度 | 序列化数据 |
| Derived Data | 最终攻击力、战斗评分 | 计算结果 |

### 11.1 数据与实例分离

例如一把青云古剑：

```text
ItemDefinition
├── item_id = weapon.qingyun_sword
├── display_name = 青云古剑
├── base_attack = 50
└── max_durability = 100

ItemInstance
├── instance_id = unique_0001
├── definition_id = weapon.qingyun_sword
├── current_durability = 67
├── enhancement_level = 3
└── random_affixes
```

多个物品实例可以共享同一个物品定义，但不能共享各自的耐久度和强化状态。

特别注意 Godot 的 Resource 通常可以被多个对象共享。如果直接修改共享 Resource 中的运行时生命值、耐久度等字段，可能同时影响其他实例。

### 11.2 数据加载流程

```mermaid
flowchart TD
    A[JSON CSV Resource] --> B[DataLoader]
    B --> C[SchemaValidator]
    C --> D{数据是否合法}
    D -->|否| E[错误报告]
    D -->|是| F[DataRegistry]
    F --> G[建立 ID 索引]
    G --> H[游戏模块查询数据]
```

数据原则上加载一次、建立索引、按需查询。

禁止在 `_process()` 中重复读取和解析静态游戏数据文件。

---

## 12. 存档系统

### 12.1 模块独立存档

每个拥有持久化数据的模块必须声明自己的存档结构。

```json
{
  "save_version": 1,
  "game_version": "0.1.0",
  "profile_id": "card_game",
  "modules": {
    "gameplay.inventory": {
      "schema_version": 1,
      "data": {}
    },
    "gameplay.progression": {
      "schema_version": 1,
      "data": {}
    },
    "gameplay.quest": {
      "schema_version": 1,
      "data": {}
    }
  }
}
```

### 12.2 存档模块职责

SaveManager 负责存档组织、文件写入、读取、备份、完整性验证和迁移协调。

各个玩法模块负责自身数据的导出、导入和结构迁移。

禁止直接序列化整个场景树作为通用存档方案。

存档应保存稳定 ID 与必要的状态数据，而不是运行时节点引用。

### 12.3 模块关闭后的存档行为

如果一个存档包含装备模块的数据，而当前项目配置关闭了装备模块，应当根据兼容策略保留、迁移或者明确拒绝加载。

禁止无提示地删除未知模块的存档数据。

---

## 13. 调试与可观测性

框架应逐步建设以下监控能力。

<box border radius="lg" padding={3} gap={2}>
  <row>
    <icon name="activity" size="lg"/>
    **GMGF Runtime Inspector**
    <spacer/>
    <caption>目标界面示意</caption>
  </row>
  <divider/>
  <grid columns={3}>
    <grid-item><caption>运行模块</caption><title size="xl">12</title></grid-item>
    <grid-item><caption>事件 / 秒</caption><title size="xl">24</title></grid-item>
    <grid-item><caption>异常</caption><title size="xl" color="success">0</title></grid-item>
  </grid>
  <divider/>
  **事件追踪**
  {#each [{t:"00:01.021",n:"card.play_requested",s:"CardSystem"},{t:"00:01.022",n:"combat.damage_applied",s:"CombatSystem"},{t:"00:01.023",n:"health.entity_died",s:"HealthComponent"},{t:"00:01.024",n:"loot.reward_generated",s:"LootSystem"},{t:"00:01.025",n:"battle.finished",s:"BattleFSM"}] as e}
    <row align="start">
      <text size="xs" color="secondary">{e.t}</text>
      <box flex={1} gap=0>
        <text size="xs" weight="medium">{e.n}</text>
        <caption>{e.s}</caption>
      </box>
    </row>
  {/each}
  <divider/>
  **状态机监控**
  <row><caption>BattleFSM</caption><spacer/><text size="sm">ACTIVE → VICTORY</text></row>
  <row><caption>TurnFSM</caption><spacer/><text size="sm">RESOLVE</text></row>
  <caption>以上为设计示例数据，不代表已经实现的运行工具。</caption>
</box>

调试系统应能够记录模块状态、事件来源、事件参数、状态转换、命令结果、执行耗时和错误信息。

发布版本应支持关闭高频事件追踪，避免日志本身成为性能瓶颈。

---

# 第二部分：GMGF 工程开发规范

**GMGF Engineering Standard V1.0**

以下规范适用于所有框架开发者、游戏项目开发者和 AI Agent。

规范等级定义：

| 等级 | 含义 |
|---|---|
| MUST | 必须遵守 |
| MUST NOT | 明确禁止 |
| SHOULD | 默认遵守，例外需要说明 |
| MAY | 可选实现 |

---

## ES-001 模块边界规范

| 编号 | 等级 | 规范 |
|---|---|---|
| 001-01 | MUST | 每个模块具有明确职责 |
| 001-02 | MUST | 模块声明必需依赖与可选依赖 |
| 001-03 | MUST | 模块通过公共 API 对外提供能力 |
| 001-04 | MUST NOT | 直接修改其他模块内部状态 |
| 001-05 | MUST NOT | 通用模块引用具体游戏目录 |
| 001-06 | MUST NOT | 存在未处理的循环依赖 |
| 001-07 | SHOULD | 模块能够独立测试 |
| 001-08 | SHOULD | 模块提供最小可运行示例 |

## ES-002 GDScript 代码规范

### 命名约定

| 对象 | 命名方式 | 示例 |
|---|---|---|
| 文件 | snake_case | damage_service.gd |
| 目录 | snake_case | state_machine |
| 类 | PascalCase | GMGFDamageService |
| 函数 | snake_case | calculate_damage |
| 变量 | snake_case | current_health |
| 内部成员 | 下划线前缀 | _processors |
| 常量 | UPPER_SNAKE_CASE | MAX_STACKS |
| 信号 | snake_case | damage_applied |
| 枚举 | PascalCase | BattleState |
| 枚举成员 | UPPER_SNAKE_CASE | IN_PROGRESS |
| 数据 ID | 稳定命名空间 | item.weapon.sword |

通用框架公开的 `class_name` 建议统一使用 `GMGF` 前缀，避免与其他插件和游戏类产生全局命名冲突。

### 脚本结构

```gdscript
class_name GMGFExampleComponent
extends Node

## 组件用途说明

signal value_changed(value: float)

enum State {
    IDLE,
    ACTIVE
}

const DEFAULT_VALUE: float = 100.0

@export var max_value: float = 100.0

var current_value: float
var _state: State = State.IDLE


func _ready() -> void:
    current_value = max_value


func set_value(value: float) -> void:
    current_value = clampf(value, 0.0, max_value)
    value_changed.emit(current_value)


func get_value() -> float:
    return current_value


func _internal_update() -> void:
    pass
```

公开 API 应使用明确的参数类型和返回值类型。复杂函数需要说明前置条件、失败行为和副作用。

---

## ES-003 模块通信规范

| 编号 | 等级 | 规范 |
|---|---|---|
| 003-01 | MUST | 区分指令、查询和事件 |
| 003-02 | MUST | 核心操作提供明确的成功或失败结果 |
| 003-03 | MUST | 重要领域事件具有稳定的数据协议 |
| 003-04 | MUST NOT | 依赖信号监听顺序完成核心结算 |
| 003-05 | MUST NOT | 使用全局事件总线处理所有局部通信 |
| 003-06 | MUST NOT | 未声明的跨模块访问 |
| 003-07 | SHOULD | 优先使用类型明确的公共 API |
| 003-08 | SHOULD | 重要事件支持调试追踪 |

### 推荐的结果对象

```gdscript
class_name GMGFOperationResult
extends RefCounted

var success: bool = false
var error_code: StringName
var message: String
var data: Variant
```

例如背包添加物品后返回操作结果，而不是仅仅打印一条日志。

---

## ES-004 配置与功能开关规范

| 编号 | 等级 | 规范 |
|---|---|---|
| 004-01 | MUST | 模块拥有明确的默认配置 |
| 004-02 | MUST | 功能开关具有明确的作用范围 |
| 004-03 | MUST | 声明功能依赖与冲突 |
| 004-04 | MUST | 配置在激活模块之前完成验证 |
| 004-05 | MUST NOT | 将项目特有规则硬编码到通用模块 |
| 004-06 | MUST NOT | 随意修改共享的配置 Resource |
| 004-07 | SHOULD | 优先通过检查器编辑配置 |
| 004-08 | SHOULD | 复杂功能采用独立处理器或策略 |

---

## ES-005 状态机规范

| 编号 | 等级 | 规范 |
|---|---|---|
| 005-01 | MUST | 明确初始状态 |
| 005-02 | MUST | 定义合法状态转换 |
| 005-03 | MUST | 状态切换统一经过状态机 |
| 005-04 | MUST | 退出状态时清理临时资源 |
| 005-05 | MUST NOT | 直接从外部修改当前状态 |
| 005-06 | MUST NOT | 已退出状态继续执行失效的异步逻辑 |
| 005-07 | SHOULD | 状态转换支持日志记录 |
| 005-08 | SHOULD | 简单状态优先使用枚举实现 |

并非所有布尔值都需要升级为状态机。只有当多个状态之间存在明确的转换关系、进入退出行为或复杂约束时，才引入完整 FSM。

---

## ES-006 数据管理规范

| 编号 | 等级 | 规范 |
|---|---|---|
| 006-01 | MUST | 数据定义与运行时实例分离 |
| 006-02 | MUST | 游戏内容拥有稳定 ID |
| 006-03 | MUST | 外部数据经过结构验证 |
| 006-04 | MUST | 存档数据具有结构版本 |
| 006-05 | MUST NOT | 每帧重复读取静态数据 |
| 006-06 | MUST NOT | 使用显示名称作为唯一标识 |
| 006-07 | MUST NOT | 将节点引用直接写入存档 |
| 006-08 | SHOULD | 数据查询使用索引而不是反复遍历 |

---

## ES-007 性能与生命周期规范

性能优化以实际 Profiler 数据为依据，不提前建设无意义的复杂优化系统。

| 编号 | 等级 | 规范 |
|---|---|---|
| 007-01 | MUST | 模块明确自身生命周期与作用域 |
| 007-02 | MUST | 模块停止后清理订阅、定时器与任务 |
| 007-03 | MUST NOT | 无限制增加 Autoload |
| 007-04 | MUST NOT | 在高频循环中重复加载静态资源 |
| 007-05 | SHOULD | 不需要逐帧更新的节点关闭处理 |
| 007-06 | SHOULD | 高频生成对象经过性能测试后采用对象池 |
| 007-07 | SHOULD | 大批量数据处理考虑分帧或线程 |
| 007-08 | SHOULD | 发布版本关闭不必要的调试监控 |

线程中的任务不得擅自访问不具备线程安全保证的场景树对象。

---

## ES-008 测试规范

框架必须建立多层测试体系。

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 220" width="100%">
    <path d="M170 5 L215 65 H125 Z" fill="#8b5cf6" fillOpacity=".22" stroke="#8b5cf6"/>
    <path d="M125 69 H215 L250 117 H90 Z" fill="#2563eb" fillOpacity=".18" stroke="#2563eb"/>
    <path d="M90 121 H250 L290 173 H50 Z" fill="#0d9488" fillOpacity=".18" stroke="#0d9488"/>
    <path d="M50 177 H290 L320 215 H20 Z" fill="#64748b" fillOpacity=".16" stroke="#64748b"/>
    <g fill="currentColor" textAnchor="middle" fontSize="11">
      <text x="170" y="48">端到端</text>
      <text x="170" y="98">跨项目兼容测试</text>
      <text x="170" y="151">模块集成测试</text>
      <text x="170" y="200">单元测试</text>
    </g>
  </svg>
  <caption>优先覆盖纯逻辑和模块接口，再验证完整游戏流程。</caption>
</box>

### 8.1 测试范围

| 测试类型 | 验证内容 |
|---|---|
| 单元测试 | 伤害公式、属性计算、物品堆叠 |
| 集成测试 | 战斗与生命、商店与背包 |
| 配置测试 | 开关组合、参数边界 |
| 生命周期测试 | 初始化、停止、失败回滚 |
| 状态机测试 | 合法转换、非法转换、重入 |
| 存档测试 | 读写一致性、旧版本迁移 |
| 兼容测试 | 同一模块在不同项目运行 |
| 性能测试 | 大量实体、事件与数据 |
| 回归测试 | 修复问题后不破坏原有功能 |

可以选择 GUT 或 GdUnit4 作为测试框架，具体版本应在确定 Godot 引擎版本后锁定。

### 8.2 战斗模块测试示例

{@body const testGroups=[{n:"基础结算",items:["普通伤害计算正确","零伤害不会错误扣血","生命值不会低于零","死亡事件只触发一次"]},{n:"功能开关",items:["关闭暴击后不执行暴击处理器","关闭护盾后不吸收伤害","缺少必需功能时拒绝初始化"]},{n:"模块集成",items:["没有任务模块时战斗正常运行","没有掉落模块时战斗正常运行","伤害结算后正确发布事件"]},{n:"跨项目复用",items:["卡牌伤害策略运行正常","实时战斗伤害策略运行正常","更换策略无需修改框架核心"]}]}
{@body const [checked,setChecked]=DIL.useState([])}
<card gap={3}>
  <row>
    <title>Combat 模块验收清单</title>
    <spacer/>
    <text color="secondary" tabularNums={true}>{checked.length}/13</text>
  </row>
  <box height="6px" background="surface-tertiary" radius="full" clip={true}><box height="6px" background="#0d9488" width={`${checked.length/13*100}%`}/></box>
  {#each testGroups as g,i}
    **{g.n}**
    {#each g.items as t,j}
      <checkbox checked={checked.includes(`${i}-${j}`)} onChange={v=>setChecked(old=>v?[...old,`${i}-${j}`]:old.filter(x=>x!==`${i}-${j}`))}>{t}</checkbox>
    {/each}
  {/each}
  <button variant="outline" block onClick={()=>GenUI.copy(testGroups.map((g,i)=>`## ${g.n}\n`+g.items.map((t,j)=>`- [${checked.includes(`${i}-${j}`)?"x":" "}] ${t}`).join("\n")).join("\n\n"))}>复制验收清单</button>
</card>

---

## ES-009 版本管理规范

采用语义化版本管理 SemVer。

```text
MAJOR.MINOR.PATCH

1.2.3
│ │ └── 修复问题
│ └──── 向后兼容的新功能
└────── 破坏性接口变更
```

模块可以独立维护版本，但框架发布版本必须提供一套经过集成测试的兼容模块版本组合。

具体游戏通过锁定文件记录框架版本与模块版本。

```json
{
  "framework_version": "0.1.0",
  "engine_version": "待锁定",
  "modules": {
    "core.event_bus": "0.1.0",
    "gameplay.combat": "0.2.0",
    "gameplay.attribute": "0.1.0"
  }
}
```

禁止未经测试直接将所有游戏升级到框架最新版本。

---

## ES-010 Git 工程协作规范

### 分支管理

```text
main
├── develop
├── feature/combat-pipeline
├── feature/inventory-system
├── fix/state-machine-reentry
└── refactor/event-contracts
```

### 提交命名

| 类型 | 示例 |
|---|---|
| feat | feat(combat): add shield processor |
| fix | fix(health): prevent duplicate death event |
| refactor | refactor(core): simplify service registry |
| test | test(combat): add critical damage tests |
| docs | docs(api): update combat contract |
| perf | perf(data): optimize definition lookup |
| chore | chore(build): update test configuration |

多个 AI Agent 同时开发时，使用独立分支或 Git Worktree，禁止多个 Agent 无协调地修改同一份核心文件。

---

## ES-011 架构决策记录 ADR

涉及核心架构的变更必须记录 ADR。

```text
docs/adr/
├── ADR-0001-module-architecture.md
├── ADR-0002-event-communication.md
├── ADR-0003-state-machine.md
├── ADR-0004-resource-configuration.md
└── ADR-0005-save-versioning.md
```

每份 ADR 应包含决策背景、问题描述、候选方案、最终决定、选择原因、风险、影响范围和迁移方案。

已经确认的架构原则不能由单个 AI Agent 随意推翻。

---

# 第三部分：AI Agent 开发协作协议

## 14. AI Agent 角色设计

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 350 285" width="100%">
    {#each [{x:105,y:5,w:140,n:"项目负责人"},{x:105,y:60,w:140,n:"架构 Agent"},{x:5,y:120,w:110,n:"模块开发 Agent"},{x:120,y:120,w:110,n:"项目适配 Agent"},{x:235,y:120,w:110,n:"工具开发 Agent"},{x:32,y:184,w:138,n:"代码审查 Agent"},{x:180,y:184,w:138,n:"测试 Agent"},{x:105,y:245,w:140,n:"集成与交付 Agent"}] as s}
      <rect x={s.x} y={s.y} width={s.w} height="34" rx="5" fill="#64748b" fillOpacity=".12" stroke="#888888"/>
      <text x={s.x+s.w/2} y={s.y+21} fill="currentColor" fontSize="11" textAnchor="middle">{s.n}</text>
    {/each}
    <g stroke="currentColor" opacity=".5" fill="none">
      <path d="M175 39 V60 M175 94 V107 H60 V120 M175 107 V120 M175 107 H290 V120"/>
      <path d="M60 154 V168 H249 V184 M175 154 V168 M290 154 V168 H101 V184 M101 218 V231 H175 V245 M249 218 V231 H175"/>
    </g>
  </svg>
</box>

| Agent | 职责 |
|---|---|
| 项目负责人 | 确定需求、范围、优先级 |
| 架构 Agent | 模块边界、接口、依赖设计 |
| 模块开发 Agent | 开发通用模块 |
| 项目适配 Agent | 配置与游戏规则适配 |
| 工具开发 Agent | 编辑器工具、验证器 |
| 代码审查 Agent | 架构与代码质量审查 |
| 测试 Agent | 测试设计、执行与回归 |
| 集成 Agent | 模块集成、版本锁定、交付 |

这些是逻辑角色，不要求必须部署八个独立 Agent。小型项目可以由同一个 Agent 分阶段承担不同职责。

## 15. AI 开发任务标准

每一个开发任务必须包含统一任务包。

```yaml
task_id: GMGF-COMBAT-001

title: 实现基础伤害结算模块

module: gameplay.combat

objective:
  实现可配置的基础伤害处理管线

allowed_paths:
  - addons/gmgf/gameplay/combat/
  - tests/unit/combat/

dependencies:
  - gameplay.attribute
  - gameplay.health

deliverables:
  - damage_request.gd
  - damage_result.gd
  - damage_pipeline.gd
  - combat_config.gd
  - test_damage_pipeline.gd
  - API.md

acceptance_criteria:
  - 支持基础伤害计算
  - 支持独立处理器
  - 支持功能开关
  - 不依赖具体游戏
  - 自动化测试通过

requires_approval:
  - 修改核心事件协议
  - 修改其他模块公共接口
  - 引入新的第三方依赖
```

## 16. AGENTS.md 框架开发指令

以下内容可以作为框架根目录 `AGENTS.md` 的初始版本，提供给 AI 编程工具和项目经理 Agent。

<WritingBlock id="86241" variant="document"># GMGF AI Agent Engineering Protocol

## 一、项目定位

本项目是基于 Godot 4.x 和 GDScript 的跨项目模块化游戏开发框架。目标是构建可复用、可配置、可组合、可扩展、可测试的游戏能力库，而非开发绑定单一游戏的业务代码。

## 二、开发前置要求

执行任务前必须阅读：

- README.md
- AGENTS.md
- 工程开发规范
- 相关模块的 manifest、API、EVENTS、CONFIG 文档
- 相关架构决策记录 ADR
- 现有测试与任务验收标准

必须先检索已有模块和能力，不得未经检查重复实现已有系统。

## 三、架构约束

1. 通用模块不得依赖具体游戏项目。
2. 模块通过公开 API、类型协议和领域事件进行协作。
3. 优先采用组件组合，不建立过度复杂的继承体系。
4. 游戏数据、运行时状态、配置、表现逻辑必须分离。
5. 功能差异优先通过配置、策略、处理器和适配器解决。
6. 信号用于结果通知，方法调用用于确定性操作。
7. 状态机统一管理合法状态转换。
8. 禁止未经批准增加全局单例。
9. 禁止绕过模块公共接口修改其他模块内部状态。
10. 禁止未经批准改变已冻结的核心架构与通信协议。

## 四、模块开发流程

1. 分析需求并检索已有能力。
2. 确定模块职责与依赖。
3. 定义公共接口和数据协议。
4. 定义配置、功能开关与扩展点。
5. 实现最小可用功能。
6. 编写单元测试。
7. 编写模块集成测试。
8. 提供最小运行示例。
9. 更新模块文档与版本记录。
10. 提交代码审查与验收。

## 五、权限约束

允许在任务授权范围内创建、修改和测试代码。

以下操作需要审批：

- 修改框架核心架构。
- 修改其他模块公共接口。
- 删除或迁移持久化数据。
- 引入新的第三方依赖。
- 修改已冻结的数据结构。
- 执行破坏性 Git 操作。
- 大规模跨模块重构。

## 六、质量要求

所有新增公共 API 必须具备明确的输入、输出、失败行为和使用说明。

所有新增模块必须声明依赖、版本、配置和生命周期。

不得通过删除测试、隐藏错误、降低验收标准等方式使任务通过。

不得将未实现的占位代码描述为已完成的功能。

## 七、交付报告

任务结束时必须提供：

- 实现内容
- 修改文件清单
- 新增或修改的公共接口
- 新增功能开关
- 模块依赖变化
- 测试执行结果
- 已知问题
- 未完成事项
- 兼容性风险
- 后续建议

如果无法执行测试，必须明确说明原因，不得声称测试已经通过。</WritingBlock>

---

# 第四部分：分阶段开发计划

不建议让 AI 一次性生成整个框架。应采用可运行的纵向开发方式，每一个阶段都交付可以实际运行的成果。

<box border radius="lg" padding={3} gap={3}>
  <title size="lg">GMGF 开发路线</title>
  {#each [{v:"V0.1",n:"最小框架核心",w:1,d:"模块注册、配置、日志、依赖注入"},{v:"V0.2",n:"数据与通信",w:1,d:"数据注册、事件、状态机"},{v:"V0.3",n:"基础战斗闭环",w:2,d:"属性、生命、伤害、处理管线"},{v:"V0.4",n:"卡牌游戏验证",w:2,d:"卡牌、回合、技能、状态效果"},{v:"V0.5",n:"通用成长与存档",w:2,d:"背包、掉落、成长、存档"},{v:"V0.6",n:"第二项目复用验证",w:2,d:"实时 RPG、规则适配、接口修正"},{v:"V0.7",n:"框架工具化",w:2,d:"模块浏览器、配置器、调试监控"},{v:"V1.0",n:"稳定版本发布",w:1,d:"兼容矩阵、文档、测试、版本发布"}] as s,i}
    <box gap={1}>
      <row align="center">
        <text color="secondary" size="xs">{s.v}</text>
        **{s.n}**
      </row>
      <caption>{s.d}</caption>
      <box background="surface-tertiary" height="9px" radius="sm">
        <row gap={0}>
          <box width={`${[0,1,2,4,6,8,10,12][i]/13*100}%`}/>
          <box background="#0d9488" height="9px" width={`${s.w/13*100}%`} radius="sm"/>
        </row>
      </box>
    </box>
  {/each}
  <caption>横向长度表示相对开发工作量与阶段顺序，不代表已经确定的工期。</caption>
</box>

## Phase 0：工程初始化

| 任务 ID | 开发任务 | 交付成果 |
|---|---|---|
| P0-001 | 创建框架仓库 | 基础目录结构 |
| P0-002 | 锁定引擎版本 | 技术基线 |
| P0-003 | 建立工程规范 | AGENTS.md |
| P0-004 | 配置测试工具 | 测试工程 |
| P0-005 | 建立 CI 流程 | 自动测试 |
| P0-006 | 创建最小 Demo | 可运行场景 |

验收：能够启动项目、运行最小场景、执行自动化测试。

## Phase 1：框架核心

| 任务 ID | 开发任务 |
|---|---|
| P1-001 | ModuleManifest |
| P1-002 | GameProfile |
| P1-003 | ModuleContext |
| P1-004 | ServiceRegistry |
| P1-005 | ModuleManager |
| P1-006 | DependencyResolver |
| P1-007 | FeatureConfig |
| P1-008 | Diagnostics |

验收：能够装配两个具有依赖关系的示例模块，正确初始化、验证错误并逆序释放。

## Phase 2：数据与通信

| 任务 ID | 开发任务 |
|---|---|
| P2-001 | DataLoader |
| P2-002 | DataRegistry |
| P2-003 | SchemaValidator |
| P2-004 | DomainEvents |
| P2-005 | OperationResult |
| P2-006 | StateMachine |
| P2-007 | StateTransition |
| P2-008 | EventTrace |

验收：能够读取卡牌 JSON，建立 ID 索引，查询卡牌，并通过状态机与事件完成简单交互。

## Phase 3：基础战斗

| 任务 ID | 开发任务 |
|---|---|
| P3-001 | AttributeSystem |
| P3-002 | AttributeModifier |
| P3-003 | HealthComponent |
| P3-004 | DamageRequest |
| P3-005 | DamageResult |
| P3-006 | DamagePipeline |
| P3-007 | CriticalProcessor |
| P3-008 | ShieldProcessor |
| P3-009 | DamageStrategy |
| P3-010 | CombatEvents |

验收：两个独立战斗实体能够进行伤害结算，可以通过配置开关暴击、护盾等功能，并支持不同伤害策略。

## Phase 4：卡牌项目实战验证

| 任务 ID | 开发任务 |
|---|---|
| P4-001 | 卡牌数据定义 |
| P4-002 | 牌库与手牌 |
| P4-003 | 抽牌与弃牌 |
| P4-004 | 回合状态机 |
| P4-005 | 行动资源 |
| P4-006 | 卡牌目标选择 |
| P4-007 | 技能与效果 |
| P4-008 | 敌人行动 |
| P4-009 | 战斗胜负 |
| P4-010 | 卡牌战斗 UI |

验收：实现从进入战斗、抽牌、使用卡牌、敌人行动到战斗结束的完整闭环。

## Phase 5：成长与持久化

完成物品定义、背包、货币、掉落、奖励选择、经验、等级、存档与迁移。

验收：实现战斗、奖励、成长、存档、下一场战斗的完整循环。

## Phase 6：第二项目复用验证

使用同一框架制作一个小型实时战斗 RPG Demo。

重点不是完成一款 RPG，而是验证属性、生命、战斗、技能、效果、背包、掉落等模块能否脱离卡牌项目运行。

如果必须大量修改通用模块才能运行，说明原有模块边界或者规则抽象存在问题，需要进行重构。

## Phase 7：编辑器工具化

建设 Godot EditorPlugin，实现模块浏览、模块安装、项目装配、配置编辑、依赖图、事件监控、状态机监控和数据验证。

## Phase 8：正式发布

冻结 V1 公共 API，完成兼容测试、性能测试、示例工程、模块文档、版本锁定和升级指南。

---

# 第五部分：项目交付文档体系

正式工程建议维护以下文档，而不是长期将所有设计放在一个巨型 Markdown 文件中。

```text
docs/
├── 00-project/
│   ├── PROJECT_OVERVIEW.md
│   ├── PROJECT_CONSTITUTION.md
│   └── ROADMAP.md
│
├── 01-architecture/
│   ├── SYSTEM_ARCHITECTURE.md
│   ├── MODULE_ARCHITECTURE.md
│   ├── MODULE_LIFECYCLE.md
│   ├── DEPENDENCY_MANAGEMENT.md
│   ├── COMMUNICATION_PROTOCOL.md
│   ├── FEATURE_SYSTEM.md
│   ├── STATE_MACHINE.md
│   ├── DATA_ARCHITECTURE.md
│   └── SAVE_ARCHITECTURE.md
│
├── 02-standards/
│   ├── ENGINEERING_STANDARD.md
│   ├── CODING_STANDARD.md
│   ├── MODULE_STANDARD.md
│   ├── TESTING_STANDARD.md
│   ├── VERSIONING_STANDARD.md
│   └── AI_AGENT_PROTOCOL.md
│
├── 03-development/
│   ├── DEVELOPMENT_PLAN.md
│   ├── TASK_BACKLOG.md
│   ├── ACCEPTANCE_CRITERIA.md
│   └── RELEASE_CHECKLIST.md
│
├── 04-modules/
│   ├── CORE_SPEC.md
│   ├── DATA_SPEC.md
│   ├── COMBAT_SPEC.md
│   ├── ATTRIBUTE_SPEC.md
│   └── ...
│
└── 05-adr/
```

每份文档需要有明确的权威范围。例如工程规范负责约束开发行为，模块 API 文档负责描述接口，ADR 负责解释为什么采用当前架构。

避免同一个设计决策在十几个文件中重复记录，最终导致文档之间互相冲突。

---

# 第六部分：架构风险与设计红线

| 风险 | 应对方案 |
|---|---|
| 框架过度设计 | 以实际游戏 Demo 驱动建设 |
| 功能开关爆炸 | 功能组件化、依赖验证 |
| EventBus 成为隐式依赖中心 | 领域事件、直接 API、事件追踪 |
| 状态机无限复杂化 | 简单枚举优先，按需引入 HFSM |
| Autoload 数量失控 | 按作用域管理生命周期 |
| 共享 Resource 被污染 | 数据定义与实例状态分离 |
| AI 重复开发系统 | 模块能力索引与开发前检索 |
| AI 擅自修改核心架构 | ADR、权限审批、代码审查 |
| 模块升级破坏旧游戏 | 版本锁定、迁移、兼容测试 |
| 模块复用名不副实 | 至少两个不同类型项目验证 |
| 运行时卸载造成状态损坏 | V1 限制热卸载 |
| 为未来联网过早增加复杂度 | 保留接口边界，暂不实现联网框架 |

## 最终建设原则

我建议把 GMGF 的发展方向定义为：

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 275" width="100%">
    {#each [{y:5,n:"第一阶段 · 可复用代码库",d:"积累组件、函数、数据结构"},{y:73,n:"第二阶段 · 模块化框架",d:"统一接口、配置、通信、生命周期"},{y:141,n:"第三阶段 · 游戏装配平台",d:"按游戏需求选择模块与规则"},{y:209,n:"第四阶段 · AI 游戏生产系统",d:"AI 规划、装配、开发、测试与交付"}] as s,i}
      <rect x="12" y={s.y} width="316" height="50" rx="6" fill="#0d9488" fillOpacity={.06+i*.04} stroke="#0d9488" strokeOpacity=".7"/>
      <text x="170" y={s.y+20} fill="currentColor" textAnchor="middle" fontSize="12" fontWeight="bold">{s.n}</text>
      <text x="170" y={s.y+37} fill="currentColor" textAnchor="middle" fontSize="10">{s.d}</text>
      {#if i<3}<path d={`M170 ${s.y+50} v18 l-4 -5 m4 5 l4 -5`} fill="none" stroke="currentColor" opacity=".5"/>{/if}
    {/each}
  </svg>
</box>

未来你只需要向项目经理 Agent 描述想开发的游戏，Agent 就能够分析需求、查询 GMGF 模块能力、生成项目装配方案、分配差异化开发任务、进行测试和交付。

新游戏中出现的通用能力，再经过审查和跨项目验证回流到 GMGF 框架中，形成持续积累的开发体系。

**每开发一款游戏，都应该让下一款游戏的开发成本进一步降低。**

本版文档是正式工程的总体设计基线，而不是已经实现并验证的框架。具体 Godot 小版本、测试工具、许可证、多人联网方案和各模块详细 API 尚未锁定；模块命名、开发优先级和首个卡牌验证项目属于本次设计采用的默认决策。后续应先冻结核心协议，再按开发阶段逐个编写模块详细设计规格并实施，避免 AI 在总体设计尚未验证时一次性生成大量难以维护的代码。
