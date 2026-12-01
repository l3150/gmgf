<!-- 来源：https://chatgpt.com/share/6b0f23cd-84ec-83e9-98d8-9f1aa7162651 -->
<!-- 本文件为 ChatGPT 对话原文抓取，未做实测验证；作为设计输入，不作为已验证事实。 -->

==
你现在考虑的，其实已经不只是如何使用 Godot 开发一款游戏，而是如何建立一套**可复用、可配置、可扩展、低耦合的个人游戏开发框架（Game Framework）**。

尤其是你打算使用 AI 辅助开发游戏，这套框架非常值得建设。以后开发新游戏时，不需要让 AI 从零开始编写所有系统，而是选择已有模块、调整配置、实现当前游戏独有的玩法。

不过，我不建议直接建设一个包罗万象的万能游戏框架，而是建设一个**游戏模块库 + 项目装配系统 + 统一开发协议**。

最终希望达到这样的效果：

- 开发卡牌游戏：装配卡牌、回合、战斗、状态效果、存档模块。
- 开发修仙 RPG：装配属性、背包、装备、技能、修炼、任务模块。
- 开发肉鸽游戏：装配随机生成、战斗、掉落、成长、局外养成模块。
- 开发生存游戏：装配时间、天气、采集、制作、建造、生存属性模块。

各个项目可以共享底层能力，但拥有不同的游戏规则、美术表现和交互方式。

# 一、整体架构设计

<box border radius="xl" padding={3} gap={2}>
  <svg viewBox="0 0 350 398" width="100%">
    <rect x="5" y="5" width="340" height="76" rx="8" fill="#64748b" fillOpacity=".12" stroke="#64748b"/>
    <g fill="currentColor" textAnchor="middle" fontSize="12"><text x="175" y="23" fontWeight="bold">L4 · 具体游戏项目</text></g>
    {#each ["卡牌游戏","修仙 RPG","肉鸽游戏","生存游戏"] as t,i}
      <rect x={13+i*82} y="35" width="78" height="32" rx="4" fill="#64748b" fillOpacity=".15"/>
      <text x={52+i*82} y="55" fontSize="11" fill="currentColor" textAnchor="middle">{t}</text>
    {/each}
    <path d="M175 81 V98" stroke="currentColor" opacity=".5" strokeWidth="1.5"/><path d="M171 94 L175 100 L179 94" stroke="currentColor" fill="none"/>
    <rect x="5" y="101" width="340" height="65" rx="8" fill="#8b5cf6" fillOpacity=".1" stroke="#8b5cf6"/>
    <text x="175" y="122" fill="currentColor" fontSize="12" fontWeight="bold" textAnchor="middle">L3 · 游戏规则与适配层</text>
    <text x="175" y="141" fill="currentColor" fontSize="11" textAnchor="middle">项目配置 / 规则策略 / 模块装配</text>
    <text x="175" y="156" fill="currentColor" fontSize="10" textAnchor="middle">决定启用什么、如何运行</text>
    <path d="M175 166 V184" stroke="currentColor" opacity=".5"/><path d="M171 180 L175 186 L179 180" stroke="currentColor" fill="none"/>
    <rect x="5" y="187" width="340" height="102" rx="8" fill="#0d9488" fillOpacity=".1" stroke="#0d9488"/>
    <text x="175" y="206" textAnchor="middle" fontSize="12" fontWeight="bold" fill="currentColor">L2 · 可复用游戏领域模块</text>
    {#each ["属性系统","战斗系统","技能系统","状态效果","背包系统","任务系统","掉落系统","成长系统"] as t,i}
      <rect x={13+i%4*82} y={216+Math.floor(i/4)*32} width="78" height="26" rx="4" fill="#0d9488" fillOpacity=".15"/>
      <text x={52+i%4*82} y={233+Math.floor(i/4)*32} textAnchor="middle" fontSize="11" fill="currentColor">{t}</text>
    {/each}
    <path d="M175 289 V307" stroke="currentColor" opacity=".5"/><path d="M171 303 L175 309 L179 303" stroke="currentColor" fill="none"/>
    <rect x="5" y="310" width="340" height="83" rx="8" fill="#2563eb" fillOpacity=".09" stroke="#2563eb"/>
    <text x="175" y="330" textAnchor="middle" fontSize="12" fontWeight="bold" fill="currentColor">L1 · 通用基础设施</text>
    {#each ["模块管理","事件通信","数据管理","存档系统","音频管理","场景管理","时间管理","调试日志"] as t,i}
      <rect x={13+i%4*82} y={339+Math.floor(i/4)*25} width="78" height="21" rx="3" fill="#2563eb" fillOpacity=".13"/>
      <text x={52+i%4*82} y={353+Math.floor(i/4)*25} textAnchor="middle" fontSize="10" fill="currentColor">{t}</text>
    {/each}
  </svg>
  <caption>依赖方向：上层依赖下层，底层不应反向依赖具体游戏项目。同级模块通过明确的接口与事件协作。</caption>
</box>

这个架构的重点不是所有游戏都使用相同的代码，而是让所有游戏尽可能使用相同的基础能力，同时允许玩法规则存在差异。

# 二、哪些模块值得跨项目复用？

## 1. 基础设施模块

这类模块复用价值最高，通常与游戏类型无关。

| 模块 | 主要功能 | 复用程度 |
|---|---|---|
| ModuleManager | 模块加载、注册、依赖检查、生命周期 | 极高 |
| EventBus | 跨模块事件通信 | 极高 |
| DataManager | JSON、Resource、数据注册与校验 | 极高 |
| SaveManager | 存档、读档、版本迁移 | 极高 |
| ConfigManager | 游戏配置、功能开关 | 极高 |
| SceneManager | 场景切换、加载、过渡 | 极高 |
| AudioManager | 音乐、音效、音量控制 | 极高 |
| InputManager | 输入映射、按键绑定 | 高 |
| UIManager | 窗口管理、弹窗、界面层级 | 高 |
| TimeManager | 游戏时间、暂停、计时 | 高 |
| Localization | 多语言支持 | 极高 |
| DebugManager | 日志、调试面板、错误追踪 | 极高 |
| PoolManager | 对象池、资源复用 | 高 |

## 2. 游戏玩法模块

这些模块能够跨项目复用，但是需要允许不同游戏使用不同规则。

| 模块 | 可复用功能 |
|---|---|
| AttributeSystem 属性 | 基础属性、最终属性、属性修改器 |
| CombatSystem 战斗 | 伤害请求、伤害结算、战斗事件 |
| AbilitySystem 技能 | 技能释放、消耗、冷却、目标 |
| EffectSystem 效果 | 增益、减益、持续效果、叠层 |
| InventorySystem 背包 | 物品存取、堆叠、容量 |
| EquipmentSystem 装备 | 装备槽、穿戴、卸下 |
| ProgressionSystem 成长 | 经验、等级、成长曲线 |
| LootSystem 掉落 | 掉落表、权重、随机奖励 |
| QuestSystem 任务 | 任务条件、进度、奖励 |
| CurrencySystem 经济 | 货币、支付、收入 |
| ShopSystem 商店 | 商品、购买、刷新 |
| DialogueSystem 对话 | 分支对话、条件、选项 |
| AchievementSystem 成就 | 条件检测、进度统计 |
| TurnSystem 回合 | 回合顺序、阶段、行动权 |
| CraftingSystem 制作 | 配方、材料、产出 |
| AISystem 人工智能 | 状态机、目标选择、决策 |
| SpawnSystem 生成 | 怪物生成、波次、生成规则 |

## 3. 不应该过早通用化的部分

例如修仙境界突破、卡牌连携、独特的战斗规则、肉鸽地图路线、游戏特有的 UI。

这些应该先作为项目专用模块开发。等到第二个项目真正需要使用时，再提取出具有共性的部分。

**通常应该复用机制，而不是强行复用玩法。**

# 三、如何设计模块才能跨项目复用？

我建议采用以下八种设计思想，并结合 Godot 本身的特性实现。

| 设计思想 | 解决的问题 | Godot 实现方式 |
|---|---|---|
| 模块化 | 系统独立开发、独立维护 | 独立目录、Scene、Script |
| 组件化 | 按需组合角色能力 | Node 组件 |
| 数据驱动 | 修改数据而不是修改代码 | Resource、JSON、CSV |
| 配置驱动 | 控制功能的开启与关闭 | 自定义 Resource |
| 事件驱动 | 模块之间低耦合通信 | Signal、EventBus |
| 策略模式 | 不同项目使用不同规则 | 基类、继承、策略对象 |
| 依赖注入 | 模块不依赖具体项目 | 初始化参数、对象引用 |
| 状态机 | 管理复杂流程与状态 | FSM、HFSM |

这些设计并不需要引入其他大型框架，Godot 原生功能就能实现其中绝大部分。

Godot 官方也推荐场景尽可能独立，通过依赖注入、信号以及明确的对象关系来提高复用性。<Cite refs={["turn267867search0","turn267867search10"]}/>

## 3.1 模块标准内部结构

假设我们要开发一个通用战斗模块。

```text
combat/
├── manifest.tres            # 模块描述与依赖
├── combat_module.gd         # 模块入口
├── api/
│   └── combat_api.gd        # 对外接口
├── config/
│   └── combat_config.gd     # 功能配置
├── core/
│   ├── combat_service.gd    # 战斗服务
│   └── damage_pipeline.gd   # 伤害结算管线
├── components/
│   ├── health_component.gd
│   └── combat_component.gd
├── features/
│   ├── critical/            # 暴击
│   ├── dodge/               # 闪避
│   ├── block/               # 格挡
│   └── shield/              # 护盾
├── strategies/
│   ├── damage_strategy.gd
│   └── default_damage.gd
├── events/
│   └── combat_events.gd
├── models/
│   ├── damage_request.gd
│   └── damage_result.gd
├── tests/
├── examples/
└── README.md
```

<caption>这是成熟模块的目标结构。初期模块只有几个文件时，不需要提前建立所有目录。</caption>

一个模块应该拥有自己的逻辑、数据、配置、事件和测试。

外部项目主要通过 `api` 使用模块，不应该随意访问和修改模块内部数据。

## 3.2 模块生命周期

每个较大型的运行时模块可以遵循统一的生命周期。

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 310" width="100%">
    {#each [{n:"UNLOADED",d:"未加载"},{n:"REGISTERED",d:"已注册，检查依赖"},{n:"INITIALIZED",d:"读取配置，完成初始化"},{n:"ACTIVE",d:"正常运行，提供功能"},{n:"SUSPENDED",d:"暂停运行，保留数据"},{n:"SHUTDOWN",d:"释放资源，清理连接"}] as s,i}
      <rect x="52" y={5+i*51} width="236" height="39" rx="6" fill={i===3?"#0d9488":"#64748b"} fillOpacity=".12" stroke={i===3?"#0d9488":"#888888"} strokeOpacity=".65"/>
      <text x="170" y={20+i*51} textAnchor="middle" fontSize="11" fontWeight="bold" fill="currentColor">{s.n}</text>
      <text x="170" y={34+i*51} textAnchor="middle" fontSize="10" fill="currentColor">{s.d}</text>
      {#if i<5}<path d={`M170 ${44+i*51} v11 l-3 -4 m3 4 l3 -4`} stroke="currentColor" fill="none" opacity=".5"/>{/if}
    {/each}
    <path d="M288 228 H318 V177 H288 l5 -4 m-5 4 l5 4" fill="none" stroke="#0d9488"/>
    <text x="323" y="204" fontSize="10" fill="currentColor" textAnchor="middle">恢复</text>
  </svg>
</box>

模块可以提供统一方法，例如：

```gdscript
func initialize(context, config):
    pass

func activate():
    pass

func suspend():
    pass

func resume():
    pass

func shutdown():
    pass
```

由模块管理器负责协调生命周期，而不是每个模块各自决定何时启动。

小型纯计算模块不需要这套生命周期，直接使用普通类即可。

# 四、模块如何匹配不同的游戏项目？

这是整个框架最核心的部分。

我建议使用四级适配机制：

| 适配层级 | 作用 | 示例 |
|---|---|---|
| 项目装配 Profile | 决定使用哪些模块 | 卡牌游戏启用回合系统 |
| 功能开关 Feature | 决定启用哪些子功能 | 关闭暴击、闪避 |
| 参数配置 Config | 决定功能的数值 | 暴击倍率 1.5 |
| 规则策略 Strategy | 决定功能如何执行 | 更换伤害计算公式 |

## 4.1 项目装配系统 GameProfile

可以为不同游戏制作独立的项目配置文件。

例如：

```text
profiles/
├── card_game.tres
├── cultivation_rpg.tres
├── survival_game.tres
└── roguelike_game.tres
```

这些配置决定项目启动时加载哪些系统。

下面是一个可交互的项目装配示意，可以切换不同游戏类型，观察推荐的模块变化。

{@body const systems=["数据管理","存档管理","事件通信","音频管理","属性系统","战斗系统","技能系统","状态效果","回合系统","卡牌系统","背包系统","装备系统","任务系统","掉落系统","修炼系统","随机生成","采集系统","制作系统","建造系统","生存属性"]}
{@body const presets=[[0,1,2,3,4,5,6,7,8,9],[0,1,2,3,4,5,6,7,10,11,12,13,14],[0,1,2,3,4,5,7,10,11,13,15,16,17,18,19],[0,1,2,3,4,5,6,7,10,11,13,15]]}
{@body const [profile,setProfile]=DIL.useState("0")}
{@body const [active,setActive]=DIL.useState(presets[0])}
<card gap={3}>
  <title size="lg">游戏项目模块装配器</title>
  <segmented-control size="md" value={profile} options={[{"label":"卡牌","value":"0"},{"label":"修仙","value":"1"},{"label":"生存","value":"2"},{"label":"肉鸽","value":"3"}]} onChange={v=>{setProfile(v);setActive(presets[Number(v)])}}/>
  <row align="center">
    <box flex={1}>
      <caption>已启用模块</caption>
      <title size="2xl" tabularNums={true}>{active.length} / {systems.length}</title>
    </box>
    <button size="sm" variant="outline" color="secondary" onClick={()=>setActive(presets[Number(profile)])}>恢复默认</button>
  </row>
  <box height={7} background="surface-tertiary" radius="full" clip={true}>
    <box height={7} background="#0d9488" width={`${active.length/systems.length*100}%`} radius="full"/>
  </box>
  <caption>基础设施</caption>
  <grid columns={2} gap={2}>
    {#each systems.slice(0,4) as s,i}
      <grid-item>
        <checkbox checked={active.includes(i)} onChange={v=>setActive(old=>v?[...old,i]:old.filter(x=>x!==i))}>{s}</checkbox>
      </grid-item>
    {/each}
  </grid>
  <divider/>
  <caption>玩法与领域模块</caption>
  <grid columns={2} gap={2}>
    {#each systems.slice(4) as s,i}
      <grid-item>
        <checkbox checked={active.includes(i+4)} onChange={v=>setActive(old=>v?[...old,i+4]:old.filter(x=>x!==i+4))}>{s}</checkbox>
      </grid-item>
    {/each}
  </grid>
  <button block variant="outline" onClick={()=>GenUI.copy(JSON.stringify({profile:["card_game","cultivation_rpg","survival_game","roguelike_game"][Number(profile)],enabled_modules:systems.filter((s,i)=>active.includes(i))},null,2))}><icon name="copy" size="sm"/> 复制模块配置 JSON</button>
  <caption>概念演示：可以手动增删模块。实际工程中的装配器还需要执行依赖校验。</caption>
</card>

这样未来开发其他游戏时，AI 首先进行需求分析，然后生成项目装配方案，而不是重新实现所有模块。

## 4.2 模块内部的功能开关 Feature Toggle

你提到的模块内部各种功能需要设置开关，这是非常正确的方向。

例如，同样一个战斗系统：

| 功能 | 卡牌游戏 | 修仙 RPG | 动作肉鸽 |
|---|---|---|---|
| 基础伤害 | 开启 | 开启 | 开启 |
| 暴击 | 关闭 | 开启 | 开启 |
| 闪避 | 关闭 | 开启 | 开启 |
| 格挡 | 开启 | 开启 | 可选 |
| 护盾 | 开启 | 开启 | 开启 |
| 元素克制 | 可选 | 开启 | 可选 |
| 伤害浮字 | 可选 | 开启 | 开启 |
| 友军伤害 | 关闭 | 可选 | 关闭 |
| 吸血 | 可选 | 开启 | 开启 |
| 连击 | 关闭 | 可选 | 开启 |

在 Godot 中，可以创建自定义 Resource。

```gdscript
# combat_config.gd

class_name CombatConfig
extends Resource

@export_group("功能开关")
@export var enable_critical: bool = true
@export var enable_dodge: bool = false
@export var enable_block: bool = false
@export var enable_shield: bool = true

@export_group("数值配置")
@export var critical_chance: float = 0.1
@export var critical_multiplier: float = 1.5
@export var minimum_damage: float = 1.0
```

创建对应的 `.tres` 资源之后，就能够在 Godot 的检查器里直接编辑参数。

<card gap={2}>
  <row>
    <icon name="file-cog" color="secondary" size="xl"/>
    <box flex={1} gap=0>
      **combat_config.tres**
      <caption>Godot Inspector 概念示意</caption>
    </box>
    <icon name="ellipsis" color="secondary"/>
  </row>
  <divider/>
  <text color="secondary" weight="medium" size="sm">功能开关</text>
  {@body const [crit,setCrit]=DIL.useState(true)}
  {@body const [dodge,setDodge]=DIL.useState(false)}
  {@body const [block,setBlock]=DIL.useState(false)}
  {@body const [shield,setShield]=DIL.useState(true)}
  {@body const [chance,setChance]=DIL.useState(10)}
  {@body const [mult,setMult]=DIL.useState(1.5)}
  {@body const [base,setBase]=DIL.useState(100)}
  {#each [{n:"Enable Critical",v:crit,f:setCrit},{n:"Enable Dodge",v:dodge,f:setDodge},{n:"Enable Block",v:block,f:setBlock},{n:"Enable Shield",v:shield,f:setShield}] as f}
    <row>
      <box flex={1}><text size="sm">{f.n}</text></box>
      <checkbox checked={f.v} onChange={f.f}>启用</checkbox>
    </row>
  {/each}
  <divider/>
  <row><label>暴击概率</label><spacer/><text tabularNums={true}>{chance}%</text></row>
  <slider min={0} max={100} step={1} value={chance} onChange={setChance} disabled={!crit}/>
  <row><label>暴击倍率</label><spacer/><text tabularNums={true}>{mult.toFixed(1)}x</text></row>
  <slider min={1} max={5} step={0.1} value={mult} onChange={setMult} disabled={!crit}/>
  <row><label>基础伤害</label><spacer/><text>{base}</text></row>
  <slider min={10} max={200} step={10} value={base} onChange={setBase}/>
  <divider/>
  <grid columns={2}>
    <grid-item>
      <caption>普通伤害</caption>
      <title size="xl" color="default">{base}</title>
    </grid-item>
    <grid-item>
      <caption>{crit?"暴击伤害":"暴击功能已关闭"}</caption>
      <title size="xl" color={crit?"success":"secondary"}>{crit?Math.round(base*mult):"—"}</title>
    </grid-item>
    <grid-item span={2}>
      <caption>仅考虑暴击时的期望伤害</caption>
      <title size="xl">{(base*(crit?1+chance/100*(mult-1):1)).toFixed(1)}</title>
    </grid-item>
  </grid>
  <caption>示例只演算暴击功能，闪避、格挡与护盾需要各自的结算规则。</caption>
</card>

这种方式特别适合 AI 开发，因为 AI 可以独立调整配置，而不用每次都修改核心代码。

## 4.3 不要无限增加 if 判断

功能较少时，下面的代码没有问题。

```gdscript
if config.enable_critical:
    calculate_critical()

if config.enable_dodge:
    calculate_dodge()

if config.enable_shield:
    calculate_shield()
```

但是，如果战斗系统发展到几十种功能，所有功能都在一个文件中进行判断，最终还是会变成难以维护的巨型系统。

对于复杂模块，应该引入 **Pipeline（处理管线）**。

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 340" width="100%">
    {#each [{n:"DamageRequest",d:"伤害请求",c:"#64748b"},{n:"DodgeProcessor",d:"闪避判定",c:"#0d9488"},{n:"CriticalProcessor",d:"暴击计算",c:"#0d9488"},{n:"DefenseProcessor",d:"防御减伤",c:"#0d9488"},{n:"ShieldProcessor",d:"护盾吸收",c:"#0d9488"},{n:"HealthProcessor",d:"生命值结算",c:"#0d9488"},{n:"DamageResult",d:"最终伤害结果",c:"#64748b"}] as s,i}
      <rect x="45" y={3+i*48} width="250" height="37" rx="5" fill={s.c} fillOpacity=".1" stroke={s.c}/>
      <text x="170" y={17+i*48} textAnchor="middle" fill="currentColor" fontSize="11" fontWeight="bold">{s.n}</text>
      <text x="170" y={31+i*48} textAnchor="middle" fill="currentColor" fontSize="10">{s.d}</text>
      {#if i<6}<path d={`M170 ${40+i*48} v10 l-3 -4 m3 4 l3 -4`} stroke="currentColor" opacity=".5" fill="none"/>{/if}
    {/each}
  </svg>
  <caption>示例伤害处理顺序。不同游戏可以采用不同处理器与顺序，但需要验证规则之间的兼容性。</caption>
</box>

模块初始化时，根据功能配置装配处理器。

```gdscript
func build_pipeline(config: CombatConfig):
    processors.clear()

    if config.enable_dodge:
        processors.append(DodgeProcessor.new())

    if config.enable_critical:
        processors.append(CriticalProcessor.new())

    processors.append(DefenseProcessor.new())

    if config.enable_shield:
        processors.append(ShieldProcessor.new())
```

真正执行伤害时：

```gdscript
func calculate_damage(context):
    for processor in processors:
        processor.process(context)

    return context
```

如此一来，关闭暴击模块之后，暴击处理器就不会进入管线。

未来需要增加元素克制、伤害反弹或者护甲穿透时，可以增加新的处理器，而不是不断改动原有代码。

## 4.4 功能开关还需要区分作用范围

| 开关类型 | 示例 | 生效时机 |
|---|---|---|
| 项目级 | 不使用装备系统 | 项目启动 |
| 模块级 | 禁用整个战斗模块 | 初始化或安全切换点 |
| 功能级 | 禁用暴击功能 | 初始化或战斗开始 |
| 实体级 | 某个怪物不能暴击 | 实时 |
| 状态级 | 被沉默后不能释放技能 | 实时 |
| 调试级 | 开启无限生命 | 开发测试 |

尤其注意：被沉默、眩晕、冻结等不应该直接关闭全局技能模块，而应该修改当前角色的能力状态。

# 五、相同模块如何实现不同的游戏规则？

仅靠功能开关和参数配置是不够的。

例如三个游戏的伤害计算：

- 卡牌游戏：攻击力减去格挡值。
- 修仙游戏：攻击力乘以境界压制系数，再进行防御结算。
- 动作游戏：攻击力乘以技能倍率、部位倍率，再进行减伤。

这时就需要**策略模式（Strategy Pattern）**。

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 205" width="100%">
    <rect x="80" y="5" width="180" height="34" rx="6" fill="#64748b" fillOpacity=".12" stroke="#64748b"/>
    <text x="170" y="19" textAnchor="middle" fill="currentColor" fontSize="12" fontWeight="bold">CombatSystem</text>
    <text x="170" y="32" textAnchor="middle" fill="currentColor" fontSize="10">通用战斗系统</text>
    <path d="M170 39 V63" stroke="currentColor" opacity=".5"/>
    <rect x="80" y="63" width="180" height="42" rx="6" fill="#8b5cf6" fillOpacity=".12" stroke="#8b5cf6"/>
    <text x="170" y="80" textAnchor="middle" fill="currentColor" fontSize="12" fontWeight="bold">DamageStrategy</text>
    <text x="170" y="95" textAnchor="middle" fill="currentColor" fontSize="10">统一伤害计算协议</text>
    <path d="M170 105 V125 H57 V145 M170 125 V145 M170 125 H283 V145" stroke="currentColor" fill="none" opacity=".5"/>
    {#each ["卡牌伤害策略","修仙伤害策略","动作伤害策略"] as s,i}
      <rect x={4+i*113} y="145" width="106" height="46" rx="6" fill="#0d9488" fillOpacity=".12" stroke="#0d9488"/>
      <text x={57+i*113} y="163" fill="currentColor" fontSize="11" textAnchor="middle" fontWeight="bold">{s}</text>
      <text x={57+i*113} y="180" fill="currentColor" fontSize="10" textAnchor="middle">项目独立实现</text>
    {/each}
  </svg>
</box>

通用模块只定义一个基础类型。

```gdscript
# damage_strategy.gd
class_name DamageStrategy
extends Resource

func calculate(attack: float, defense: float) -> float:
    return maxf(0.0, attack - defense)
```

卡牌游戏可以使用自己的策略：

```gdscript
class_name CardDamageStrategy
extends DamageStrategy

func calculate(attack: float, defense: float) -> float:
    return maxf(0.0, attack - defense)
```

修仙游戏可以换成另一种：

```gdscript
class_name CultivationDamageStrategy
extends DamageStrategy

func calculate(attack: float, defense: float) -> float:
    return attack * 100.0 / (100.0 + maxf(defense, 0.0))
```

在战斗系统中：

```gdscript
@export var damage_strategy: DamageStrategy

func calculate_damage(attack: float, defense: float) -> float:
    return damage_strategy.calculate(attack, defense)
```

以后只需要在检查器中选择对应的策略资源。

真实项目中还可以将攻击力、防御力、境界、技能倍率等封装为 `DamageContext`，避免参数越来越多。

这就是模块能够匹配不同项目的关键。

**相同的系统框架，不同的规则实现。**

# 六、Godot 模块之间应该如何通信？

Godot 的信号完全可以使用，而且非常适合这种架构。

但是不能所有通信都使用 Signal，否则随着项目增大，很难知道一条指令到底触发了哪些系统。

我建议建立六种通信方式。

| 通信方式 | 用途 | 示例 |
|---|---|---|
| Method 方法调用 | 执行明确指令 | 添加物品 |
| Query 查询 | 获取数据 | 查询剩余生命 |
| Local Signal 局部信号 | 对象内部状态变化 | 生命值变化 |
| EventBus 全局事件 | 多系统响应某个事件 | 敌人死亡 |
| Dependency Injection | 提供依赖服务 | 商店获取背包服务 |
| Group 节点组 | 查找某类节点或群体操作 | 查找所有敌人 |

## 6.1 指令和事件一定要分开

例如玩家使用一张卡牌。

**指令 Command：**

```gdscript
card_service.play_card(card_id, target_id)
```

意思是：请尝试执行这张卡牌。

执行之后可能成功，也可能因为法力不足而失败。

**事件 Event：**

```gdscript
card_played.emit(card_id, target_id)
```

意思是：这张卡牌已经成功使用。

其他模块可以根据事件做出反应。

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 335" width="100%">
    <rect x="110" y="5" width="120" height="30" rx="5" fill="#64748b" fillOpacity=".12" stroke="#64748b"/>
    <text x="170" y="24" fontSize="12" fill="currentColor" textAnchor="middle">玩家操作</text>
    <path d="M170 35 V62" stroke="#2563eb" strokeWidth="1.5"/>
    <text x="179" y="51" fill="currentColor" fontSize="10">方法调用</text>
    <rect x="90" y="62" width="160" height="37" rx="5" fill="#2563eb" fillOpacity=".1" stroke="#2563eb"/>
    <text x="170" y="77" textAnchor="middle" fontSize="12" fill="currentColor">CardSystem</text>
    <text x="170" y="90" textAnchor="middle" fontSize="10" fill="currentColor">校验并执行卡牌</text>
    <path d="M170 99 V126" stroke="#2563eb" strokeWidth="1.5"/>
    <text x="179" y="116" fontSize="10" fill="currentColor">伤害指令</text>
    <rect x="90" y="126" width="160" height="37" rx="5" fill="#2563eb" fillOpacity=".1" stroke="#2563eb"/>
    <text x="170" y="141" textAnchor="middle" fontSize="12" fill="currentColor">CombatSystem</text>
    <text x="170" y="154" textAnchor="middle" fontSize="10" fill="currentColor">完成伤害结算</text>
    <path d="M170 163 V192" stroke="#0d9488" strokeWidth="1.5" strokeDasharray="4 3"/>
    <text x="178" y="181" fontSize="10" fill="currentColor">Signal</text>
    <rect x="45" y="192" width="250" height="40" rx="6" fill="#0d9488" fillOpacity=".13" stroke="#0d9488"/>
    <text x="170" y="207" textAnchor="middle" fill="currentColor" fontWeight="bold" fontSize="12">EventBus</text>
    <text x="170" y="222" textAnchor="middle" fill="currentColor" fontSize="10">damage_applied / entity_died</text>
    <path d="M170 232 V255 H42 V278 M128 255 V278 M212 255 V278 M298 255 V278" fill="none" stroke="#0d9488" strokeDasharray="4 3"/>
    {#each [["UI系统","刷新血条"],["音频系统","播放音效"],["任务系统","统计击杀"],["掉落系统","生成奖励"]] as s,i}
      <rect x={2+i*85} y="278" width="80" height="46" rx="5" fill="#64748b" fillOpacity=".1" stroke="#888888" strokeOpacity=".5"/>
      <text x={42+i*85} y="295" fill="currentColor" textAnchor="middle" fontSize="11" fontWeight="bold">{s[0]}</text>
      <text x={42+i*85} y="311" fill="currentColor" textAnchor="middle" fontSize="10">{s[1]}</text>
    {/each}
  </svg>
  <row wrap="wrap">
    <row align="center" gap={1}><box background="#2563eb" size="10px" radius="sm"/><caption>主动指令</caption></row>
    <row align="center" gap={1}><box background="#0d9488" size="10px" radius="sm"/><caption>结果事件</caption></row>
  </row>
</box>

战斗系统不需要知道游戏是否存在任务、成就、掉落系统。

如果这些系统存在，就订阅相应的事件；如果不存在，也不会影响基本战斗流程。

## 6.2 EventBus 全局事件总线

Godot 可以通过 Autoload 创建一个全局事件总线。

```gdscript
# event_bus.gd
extends Node

signal entity_died(entity_id: StringName)
signal damage_applied(result)
signal item_acquired(item_id: StringName, amount: int)
signal level_up(entity_id: StringName, level: int)
signal battle_finished(result)
```

战斗系统发布事件：

```gdscript
EventBus.entity_died.emit(enemy_id)
```

任务系统订阅事件：

```gdscript
func _ready():
    EventBus.entity_died.connect(_on_entity_died)

func _on_entity_died(entity_id: StringName):
    update_quest_progress(entity_id)
```

掉落系统也可以订阅同一个事件。

```gdscript
func _ready():
    EventBus.entity_died.connect(_on_entity_died)

func _on_entity_died(entity_id: StringName):
    generate_loot(entity_id)
```

两个系统不需要互相认识。

不过大型跨项目框架不适合把所有信号都集中在一个越来越庞大的 EventBus 文件中，可以进一步划分为 CombatEvents、InventoryEvents、WorldEvents 等领域事件。

## 6.3 哪些情况不应该使用信号？

| 场景 | 推荐方式 |
|---|---|
| 查询玩家生命值 | 方法调用 |
| 判断背包是否有空间 | 方法调用 |
| 请求购买物品 | 方法调用 |
| 扣除技能消耗 | 方法调用 |
| 通知生命值已经改变 | 局部信号 |
| 通知玩家已经升级 | 全局事件 |
| 通知战斗已经结束 | 全局事件 |

核心逻辑需要确定的执行顺序和返回结果，应该通过方法调用实现，而不是依靠多个信号监听者的执行顺序。

Godot 默认的信号连接通常是同步执行的，并不意味着信号会自动在下一帧执行，也不等于多线程或者异步消息队列。

# 七、Godot 的状态机可以用吗？

不仅可以用，而且我建议将状态机作为通用模块之一。

状态机（FSM）主要解决的问题是：**系统现在处于什么状态，当前允许做什么，满足什么条件才能进入下一个状态。**

## 7.1 哪些模块适合使用状态机？

| 模块 | 状态示例 |
|---|---|
| 游戏流程 | 主菜单、加载、游戏、结算 |
| 角色控制 | 待机、移动、攻击、死亡 |
| 战斗系统 | 准备、战斗、胜利、失败 |
| 回合系统 | 回合开始、行动、结算、结束 |
| 技能系统 | 准备、施法、释放、冷却 |
| 卡牌系统 | 抽取、手牌、打出、弃牌 |
| 任务系统 | 未接取、进行中、已完成 |
| AI 系统 | 巡逻、追踪、攻击、逃跑 |
| 模块管理 | 初始化、运行、暂停、关闭 |
| 修炼系统 | 修炼、瓶颈、突破、失败 |

## 7.2 可复用的回合状态机示例

{@body const phases=[{name:"回合开始",desc:"重置行动资源，初始化当前回合。"},{name:"抽牌阶段",desc:"从牌库抽取卡牌，处理抽牌效果。"},{name:"玩家行动",desc:"允许打出卡牌、使用技能或结束行动。"},{name:"回合结算",desc:"处理持续伤害、状态效果和弃牌规则。"},{name:"敌人行动",desc:"敌方执行预定行为并进行伤害结算。"},{name:"回合结束",desc:"检查战斗结果，决定是否继续下一回合。"}]}
{@body const [phase,setPhase]=DIL.useState(0)}
{@body const [round,setRound]=DIL.useState(1)}
<card gap={3}>
  <row>
    <box flex={1}>
      <title size="lg">回合状态机演示</title>
      <caption>第 {round} 回合</caption>
    </box>
    <badge color="success">运行中</badge>
  </row>
  {#each phases as p,i}
    <row align="center" gap={3}>
      <box size="30px" radius="full" background={i===phase?"#0d9488":"surface-tertiary"} align="center" justify="center">
        {#if i<phase}<icon name="check" color="secondary" size="sm"/>{:else}<text color={i===phase?"#ffffff":"secondary"} weight="medium">{i+1}</text>{/if}
      </box>
      <box flex={1} border={i===phase?{size:1,color:"#0d9488"}:false} radius="md" padding={2} gap={1}>
        <text weight={i===phase?"semibold":"normal"} color={i===phase?"default":"secondary"}>{p.name}</text>
        {#if i===phase}<caption>{p.desc}</caption>{/if}
      </box>
      {#if i===phase}<icon name="play" color="success" size="sm"/>{/if}
    </row>
    {#if i<phases.length-1}<box padding={{left:"14px"}}><box width="1px" height="8px" background="border"/></box>{/if}
  {/each}
  <row>
    <button color="secondary" variant="outline" onClick={()=>{setPhase(0);setRound(1)}}><icon name="rotate-ccw" size="sm"/> 重置</button>
    <button block onClick={()=>{if(phase===5){setPhase(0);setRound(r=>r+1)}else{setPhase(p=>p+1)}}}>{phase===5?"开始下一回合":"进入下一状态"} <icon name="arrow-right" size="sm"/></button>
  </row>
  <caption>交互示意：实际状态机还需要胜负判定、合法转换检查及异步动画处理。</caption>
</card>

## 7.3 状态机应该如何设计？

通用状态机只负责管理状态，不应该知道具体的游戏玩法。

```text
state_machine/
├── state.gd
├── state_machine.gd
├── state_transition.gd
└── tests/
```

每个状态遵守统一协议。

```gdscript
class_name GameStateNode
extends Node

signal transition_requested(next_state: StringName)

func enter():
    pass

func exit():
    pass

func update(delta: float):
    pass

func physics_update(delta: float):
    pass
```

在具体游戏中：

```text
TurnStateMachine
├── TurnStartState
├── DrawState
├── PlayerActionState
├── ResolveState
├── EnemyActionState
└── TurnEndState
```

通用状态机负责状态注册、状态切换、进入状态、退出状态、检验转换条件和更新当前状态。

具体状态负责自己的特殊游戏逻辑。

因此，即使以后你不做卡牌游戏了，也可以拿同一个状态机去实现修仙突破、怪物 AI、角色控制等系统。

## 7.4 信号与状态机之间的关系

| 工具 | 核心职责 |
|---|---|
| Signal | 告诉其他对象发生了什么 |
| State Machine | 决定当前处于什么状态 |
| Command | 请求执行某个操作 |
| Config | 决定启用了哪些能力 |
| Pipeline | 决定处理过程的顺序 |
| Strategy | 决定具体如何执行 |

这些不是互相替代的关系，而是互相配合。

例如敌人死亡后发送 `entity_died` 信号，战斗状态机收到事件后检查是否满足胜利条件，如果满足才切换为 Victory 状态。

# 八、角色组件化设计

除了全局游戏模块，我还建议建设一套可复用的实体组件库。

不要建设一个包含几千行代码的 Player.gd，然后每个角色都继承它。

应该让角色通过不同组件进行组合。

<grid columns={2} gap={3}>
  <grid-item>
    <box border radius="lg" padding={3} gap={2}>
      **修仙玩家**
      {#each ["AttributeComponent","HealthComponent","MovementComponent","AbilityComponent","InventoryComponent","EquipmentComponent","CultivationComponent"] as s}
        <box background="surface-secondary" radius="sm" padding={1}>
          <text size="xs">{s}</text>
        </box>
      {/each}
    </box>
  </grid-item>
  <grid-item>
    <box border radius="lg" padding={3} gap={2}>
      **普通怪物**
      {#each ["AttributeComponent","HealthComponent","MovementComponent","AbilityComponent","AIComponent","LootComponent"] as s}
        <box background="surface-secondary" radius="sm" padding={1}>
          <text size="xs">{s}</text>
        </box>
      {/each}
    </box>
  </grid-item>
  <grid-item>
    <box border radius="lg" padding={3} gap={2}>
      **卡牌战斗单位**
      {#each ["AttributeComponent","HealthComponent","EffectComponent","AbilityComponent","TurnComponent"] as s}
        <box background="surface-secondary" radius="sm" padding={1}>
          <text size="xs">{s}</text>
        </box>
      {/each}
    </box>
  </grid-item>
  <grid-item>
    <box border radius="lg" padding={3} gap={2}>
      **可破坏宝箱**
      {#each ["HealthComponent","InteractComponent","LootComponent"] as s}
        <box background="surface-secondary" radius="sm" padding={1}>
          <text size="xs">{s}</text>
        </box>
      {/each}
    </box>
  </grid-item>
</grid>

其中 HealthComponent 可以是这样：

```gdscript
class_name HealthComponent
extends Node

signal health_changed(current: float, maximum: float)
signal died

@export var max_health: float = 100.0

var current_health: float

func _ready():
    current_health = max_health

func take_damage(amount: float):
    if current_health <= 0.0:
        return

    current_health = maxf(
        0.0,
        current_health - maxf(amount, 0.0)
    )

    health_changed.emit(current_health, max_health)

    if current_health <= 0.0:
        died.emit()
```

这个组件不需要知道自己的拥有者是玩家、怪物、宝箱、建筑物还是卡牌单位。

这才是真正具有跨项目复用价值的代码。

# 九、模块之间的依赖关系

可复用不意味着所有模块都能够完全独立运行。

例如装备系统需要物品定义，商店系统可能需要背包和货币系统。

应该将依赖关系明确写入模块描述文件。

```json
{
  "id": "equipment",
  "version": "1.0.0",
  "required_dependencies": [
    "item_database",
    "inventory"
  ],
  "optional_dependencies": [
    "attribute",
    "effect"
  ],
  "features": {
    "durability": false,
    "equipment_sets": true,
    "random_affixes": true
  }
}
```

<box border radius="lg" padding={3}>
  <svg viewBox="0 0 340 213" width="100%">
    {#each [{x:8,y:5,w:324,n:"项目装配器 ModuleManager"},{x:8,y:62,w:100,n:"装备系统"},{x:120,y:62,w:100,n:"商店系统"},{x:232,y:62,w:100,n:"任务系统"},{x:8,y:119,w:100,n:"背包系统"},{x:120,y:119,w:100,n:"货币系统"},{x:232,y:119,w:100,n:"事件总线"},{x:8,y:176,w:324,n:"数据定义与基础设施"}] as s}
      <rect x={s.x} y={s.y} width={s.w} height="32" rx="5" fill="#64748b" fillOpacity=".1" stroke="#64748b" strokeOpacity=".6"/>
      <text x={s.x+s.w/2} y={s.y+20} fill="currentColor" textAnchor="middle" fontSize="11">{s.n}</text>
    {/each}
    <g stroke="#0d9488" strokeWidth="1.3" fill="none">
      <path d="M170 37 V49 H58 V62 M170 49 V62 M170 49 H282 V62"/>
      <path d="M58 94 V119 M170 94 V119 M145 94 V105 H83 V119 M282 94 V119"/>
      <path d="M58 151 V176 M170 151 V176 M282 151 V176"/>
    </g>
  </svg>
  <caption>示例模块关系。真实依赖需要由模块声明，装配器负责校验。</caption>
</box>

模块管理器需要解决依赖是否存在、版本是否兼容、初始化顺序、循环依赖、功能冲突以及可选模块缺失时的降级行为。

例如背包系统关闭后，装备模块如果将其声明为必需依赖，就不能继续启动。

但成就系统关闭后，战斗系统应该依然能够运行。

# 十、模块的作用域如何设计？

很多 Godot 初学者容易将所有系统都设置成 Autoload。

我不推荐这么做。Godot 官方同样建议根据数据所有权和生命周期选择 Autoload 或普通节点，而非将所有管理器全局化。<Cite refs={["turn267867search4","turn267867search8"]}/>

| 作用域 | 生命周期 | 适合模块 |
|---|---|---|
| Application | 整个游戏程序 | 配置、日志、音频 |
| GameSession | 一次游戏存档或会话 | 玩家数据、世界进度 |
| World | 当前游戏世界 | 天气、NPC、生成系统 |
| Battle | 一场战斗 | 回合、战斗结算 |
| Entity | 一个游戏实体 | 生命、属性、技能 |
| UI | 一个界面 | 列表选择、窗口状态 |

对应的场景树可以这样设计：

```text
Root
├── App                         # Autoload
│   ├── ModuleManager
│   ├── ConfigService
│   └── SaveService
│
└── Main
    ├── GameSession
    │   ├── PlayerData
    │   ├── QuestService
    │   └── World
    │       ├── WeatherService
    │       ├── SpawnService
    │       ├── Player
    │       │   ├── HealthComponent
    │       │   ├── AttributeComponent
    │       │   └── AbilityComponent
    │       └── Battle
    │           ├── CombatService
    │           └── TurnStateMachine
    └── UI
```

一次战斗结束之后，Battle 下面的模块可以随着该节点一起释放，而不必一直占用内存。

普通计算逻辑还可以使用 `RefCounted`，不需要所有系统都继承 Node。

# 十一、Godot 原生功能如何对应整个框架？

| Godot 原生功能 | 在框架中的使用方式 |
|---|---|
| Node | 具有生命周期的组件和服务 |
| Scene | 可复用的实体和功能组合 |
| Resource | 数据定义、模块配置、游戏策略 |
| RefCounted | 纯逻辑对象、请求、结算结果 |
| Signal | 局部通知、领域事件 |
| Autoload | 应用级全局服务 |
| Groups | 节点分类、群体查找 |
| PackedScene | 动态装配实体和运行时模块 |
| class_name | 声明可复用类型 |
| @export | 暴露可编辑配置和依赖 |
| FileAccess | 配置文件和存档读取 |
| AnimationTree | 动画状态管理 |
| EditorPlugin | 模块安装、编辑器扩展 |
| @tool | 编辑器配置检查和可视化工具 |

这里需要注意，AnimationTree 中的动画状态机不等于通用游戏逻辑状态机。后者通常需要自己编写或者引入成熟的状态机插件。

# 十二、建立跨项目模块仓库

单独建设一个 Git 仓库，专门存放经过验证的通用模块。

我暂时将其命名为 **Godot Modular Game Framework（GMGF）**。

```text
godot_modular_framework/
│
├── addons/
│   └── gmgf/
│       ├── core/
│       │   ├── module_manager/
│       │   ├── event_bus/
│       │   ├── state_machine/
│       │   └── config/
│       │
│       ├── services/
│       │   ├── data/
│       │   ├── save/
│       │   ├── audio/
│       │   ├── scene/
│       │   └── localization/
│       │
│       ├── gameplay/
│       │   ├── attribute/
│       │   ├── combat/
│       │   ├── effect/
│       │   ├── ability/
│       │   ├── inventory/
│       │   ├── equipment/
│       │   ├── progression/
│       │   ├── quest/
│       │   ├── loot/
│       │   └── turn/
│       │
│       └── editor/
│           ├── module_browser/
│           ├── project_builder/
│           └── debugger/
│
├── examples/
│   ├── card_demo/
│   ├── rpg_demo/
│   └── survival_demo/
│
├── tests/
├── docs/
├── CHANGELOG.md
└── project.godot
```

Godot 官方建议将第三方扩展集中于 `addons/` 目录，因此独立框架也可以采用这种组织方式。<Cite refs={["turn267867search1"]}/>

未来每个具体游戏项目都有自己的目录：

```text
my_card_game/
├── addons/
│   └── gmgf/                # 固定版本的通用框架
├── game/
│   ├── profiles/
│   ├── configs/
│   ├── rules/
│   ├── adapters/
│   ├── cards/
│   ├── characters/
│   └── scenes/
├── data/
├── assets/
├── ui/
└── project.godot
```

项目之间可以通过 Git Submodule、版本发布包或者模块安装工具共享代码。

每个游戏固定自己使用的框架版本，不应该因为通用仓库更新就自动修改所有游戏。

# 十三、未来制作一个框架管理插件

当核心模块成熟之后，可以使用 Godot 的 EditorPlugin 制作一个可视化管理工具。

<box border radius="lg" padding={2} gap={2}>
  <row align="center">
    <icon name="blocks" size="lg"/>
    **GMGF · Module Manager**
    <spacer/>
    <caption>概念设计</caption>
  </row>
  <divider/>
  <row align="start" gap={2}>
    <box width="100px" background="surface-secondary" radius="md" padding={2} gap={3}>
      {#each ["项目概览","模块市场","已安装模块","功能配置","依赖检查","事件监控","状态机监控","自动化测试"] as s,i}
        <text size="xs" weight={i===2?"semibold":"normal"} color={i===2?"default":"secondary"}>{s}</text>
      {/each}
    </box>
    <box flex={1} gap={2}>
      <text weight="medium" size="sm">已安装模块</text>
      {#each [{n:"Core Framework",v:"1.0.0",on:true},{n:"Combat System",v:"1.1.0",on:true},{n:"Attribute System",v:"1.0.0",on:true},{n:"Inventory System",v:"1.2.0",on:false},{n:"Turn System",v:"1.0.0",on:true}] as m}
        <box border radius="md" padding={2}>
          <row align="center">
            <box flex={1} gap=1>
              <text weight="medium" size="xs">{m.n}</text>
              <caption>v{m.v}</caption>
            </box>
            <text size="xs" color={m.on?"success":"secondary"}>{m.on?"启用":"停用"}</text>
          </row>
        </box>
      {/each}
      <box background="surface" border radius="md" padding={2}>
        <row><icon name="check-circle" color="success"/><text size="xs">依赖检查通过</text></row>
        <caption>未发现必需依赖缺失</caption>
      </box>
    </box>
  </row>
</box>

最终这个工具能够负责模块安装、模块更新、功能配置、依赖图生成、事件监控、状态机监控、测试及项目初始化。

但需要明确，Godot 编辑器插件自身的启用和游戏运行时模块的启用是两回事，需要分别管理。

# 十四、如何让 AI 参与这套框架的开发？

你使用 AI 辅助开发时，最大的风险之一是不同 Agent 使用不同架构，各自建设一套互不兼容的系统。

因此，每个模块需要有标准化的开发交付物。

| 文件 | 用途 |
|---|---|
| README.md | 模块用途和使用教程 |
| manifest.tres | 模块元信息与依赖 |
| API.md | 对外方法、参数和返回值 |
| EVENTS.md | 发布与订阅的事件 |
| CONFIG.md | 功能开关与配置参数 |
| STATE.md | 状态与合法转换规则 |
| SAVE_SCHEMA.md | 存档数据结构 |
| CHANGELOG.md | 版本变更 |
| tests/ | 自动化测试 |
| examples/ | 最小可运行示例 |

AI 开发时需要遵守统一规则，例如不允许模块引用具体项目目录，不允许直接修改其他模块的内部数据，不允许随意增加全局单例，不允许使用信号替代所有函数调用。

当 AI 需要开发新游戏时，可以采用这样的工作流。

<box border radius="lg" padding={3}>
  <list connector="solid" marker="number" gap={2}>
    <list-item>**游戏需求分析**

      确定游戏玩法、类型、核心循环。</list-item>
    <list-item>**模块能力匹配**

      检索已有模块、功能与版本。</list-item>
    <list-item>**项目装配设计**

      选择模块，检查依赖关系及冲突。</list-item>
    <list-item>**配置与规则适配**

      调整 Feature、Config、Strategy。</list-item>
    <list-item>**差异化功能开发**

      只编写当前游戏独有的规则和表现。</list-item>
    <list-item>**集成测试**

      验证模块通信、状态转换和数据一致性。</list-item>
    <list-item>**通用能力沉淀**

      将经过多个项目验证的通用能力纳入框架新版本。</list-item>
  </list>
</box>

这样你的模块库会随着游戏项目不断成长，而不是每开发一款游戏就重新积累一套散乱的代码。

这也可以成为你之前规划的多 Agent 开发体系中的游戏开发专用能力库。

# 十五、现阶段应该优先开发哪些模块？

考虑到你目前正在学习 Godot 的数据驱动、卡表读取、信号连接等内容，我建议直接以你现在的卡牌项目作为框架的第一个试验项目，而不是先独立开发几十个复杂系统。

<box border radius="lg" padding={3} gap={3}>
  {#each [{p:"阶段一",n:"基础能力",m:"数据管理、配置资源、事件通信、日志",goal:"完成卡表读取、数据验证与展示"},{p:"阶段二",n:"架构基础",m:"状态机、模块装配、组件基类",goal:"完成一场可运行的回合流程"},{p:"阶段三",n:"战斗核心",m:"属性、生命、伤害、状态效果、技能",goal:"实现完整的卡牌战斗闭环"},{p:"阶段四",n:"游戏闭环",m:"掉落、货币、成长、存档",goal:"实现战斗、奖励、成长、下一场战斗"},{p:"阶段五",n:"跨项目验证",m:"制作一个小型实时战斗 RPG",goal:"验证已有模块是否真正可以复用"},{p:"阶段六",n:"框架工具化",m:"编辑器插件、模块安装、配置与监控",goal:"将成熟模块整理为标准化开发框架"}] as s,i}
    <row align="start" gap={3}>
      <box size="30px" background="surface-tertiary" radius="full" align="center" justify="center"><text weight="medium">{i+1}</text></box>
      <box flex={1} gap={1}>
        <caption>{s.p}</caption>
        **{s.n}**
        <text size="sm">{s.m}</text>
        <text size="sm" color="secondary">验收目标：{s.goal}</text>
      </box>
    </row>
    {#if i<5}<divider/>{/if}
  {/each}
</box>

# 十六、最终架构原则

如果将整个方案浓缩成一套工程规范，我建议采用以下原则：

| 原则 | 含义 |
|---|---|
| Modular | 模块化，按需装配 |
| Component-based | 组件化，组合优于复杂继承 |
| Data-driven | 数据与逻辑分离 |
| Config-driven | 行为可配置，功能可开关 |
| Event-driven | 通过事件通知解耦 |
| Strategy-based | 游戏规则可替换 |
| State-driven | 复杂流程通过状态管理 |
| Contract-first | 模块先定义通信协议 |
| Scope-based | 按生命周期管理对象 |
| Testable | 模块能够独立运行和测试 |
| Versioned | 模块独立进行版本管理 |
| AI-friendly | 结构统一、文档明确、边界清晰 |

以上方案默认使用 Godot 4.x、GDScript，以单机游戏为初期目标。多人联网、服务器权威状态、存档迁移等需要后续专项设计。代码属于架构教学示例，尚未组成经过实际运行测试的完整框架。

**我最推荐的不是建设一个万能游戏引擎，而是建设一个能够不断进化的游戏能力库。**

以后 AI 开发新游戏时，已有的通用能力直接复用，存在差异的能力通过配置和策略适配，真正独特的玩法再进行独立开发。

长期积累下来，你拥有的就不仅是一款游戏，而是一条属于自己的、能够持续生产不同类型游戏的 AI 游戏开发流水线。
