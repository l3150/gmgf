# F048 StrategyKit

StrategyKit 管理一场战术对局的方格、单位占用、行动点与单位回合。它使用 F028 `GmgfTurnManager` 推进回合，使用 Godot 原生 `AStarGrid2D` 查询最短四向路径。宿主在同一线程提供阵容、地形与费用，并显式提交行动和结束回合。

## 装配与释放

把模块清单加入 Profile 并注册工厂。通过 `result.entry.get_service(GmgfStrategyKitModule.SERVICE_NAME) as GmgfStrategyKit` 获取一份独立会话。

```gdscript
profile.modules.append(GmgfStrategyKitModule.manifest())
factories[GmgfStrategyKitModule.MODULE_ID] = func(_context: GmgfModuleContext) -> GmgfModuleInstance:
	return GmgfStrategyKitModule.new()
```

模块 ID 为 `kit.strategykit.module`，发布服务为 `kit.strategykit`。省略模块或将其 Profile override 设为 `false` 可关闭。也可直接调用 `GmgfStrategyKit.new()` 创建会话。F039 生成的场景节点与 F042 的决策结果由宿主按需接入，模块清单无需依赖其他已注册服务。

`host.stop()` 撤销服务并释放寻路网格、回合管理器和全部单位状态。直接使用时由调用方执行可重复的 `dispose()`。已释放的会话永久关闭。单位场景、动画与存档由宿主管理。新增契约限于 StrategyKit，既有 API、事件和存档协议兼容。

## 配置

- `region: Rect2i` 支持负坐标起点，宽高须为正，网格最多 `65536` 格，边界右侧与下侧采用半开区间并须在 `Vector2i` 整数范围内。
- `definitions: Array[GmgfStrategyUnitDefinition]` 至少有一个单位，数组顺序即回合顺序。`id` 须非空且唯一，`start_cell` 须在网格内且无占用与地形阻挡。`action_points_per_turn` 默认为 0，接受非负整数。会话启动时复制字段，阵容固定到本局结束。
- `cost_per_step: int` 由宿主指定，须为正整数。本局每一步费用相同。`blocked_cells` 默认为空，坐标须全部在网格内，重复坐标视为同一格。

## 会话接口

| API | 行为 |
|---|---|
| `start(region, definitions, cost_per_step, blocked_cells = []) -> Error` | 原子启动，首位单位进入第 1 轮。各单位从各自配置的满额行动点开始。非法配置返回 `ERR_INVALID_PARAMETER`，可修正后重试。运行中重复启动返回 `ERR_ALREADY_IN_USE`，释放后返回 `ERR_UNAVAILABLE`。 |
| `current_unit() -> StringName`、`round_number() -> int` | 返回当前单位和轮次。无活动对局时返回空 ID 和 0。 |
| `unit_cell(unit_id) -> Vector2i`、`action_points(unit_id) -> int` | 未知单位分别返回 `NO_CELL` 和 `-1`。 |
| `unit_at(cell) -> StringName` | 返回占用该格的单位。空格或越界时返回空 ID。 |
| `end_turn() -> Error` | 按阵容顺序推进，回到首位时增加轮次。只补满新回合单位的行动点。无活动对局时返回 `ERR_UNAVAILABLE`。 |
| `set_blocked(cell, blocked) -> Error` | 更新空格的地形阻挡。越界返回 `ERR_INVALID_PARAMETER`，被单位占用返回 `ERR_ALREADY_IN_USE`，无活动对局时返回 `ERR_UNAVAILABLE`。 |
| `find_path(unit_id, destination) -> Array[Vector2i]` | 查找含起点和终点的完整路径，可用于预览任一单位。地形与其他单位占用均阻挡路径。查询本单位原地返回单格路径，未知单位、越界、阻挡或不可达时返回空数组。同一 Godot 版本和网格状态下，相同输入得到相同结果。 |
| `move(unit_id, destination) -> GmgfResult` | 仅当前单位可沿完整路径移动。成功时同步提交位置、占用和行动点，回执包含 `path`、`cost`、`remaining_action_points`。原地移动费用为 0。失败返回 `kit_unavailable`、`unknown_unit`、`not_unit_turn`、`out_of_bounds`、`no_path` 或 `insufficient_action_points`，保留位置、占用与行动点。 |

## 验收

运行 `--suite=strategykit`。断言 `F048-A1-*` 打印费用、位置、余额和回合恢复值。断言 `F048-A2-*` 打印地形绕路、封路、解封和单位让路的结果。套件也覆盖宿主装配、禁用、重启、释放及与 F039、F042 的宿主侧组合。
