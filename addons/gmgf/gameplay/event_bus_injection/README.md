# F049 玩法组件的事件总线注入

`GmgfAttributeSet`、`GmgfHealthComponent`、`GmgfDamagePipeline` 和 `GmgfEffectSet` 各自默认使用私有事件总线。宿主可在装配时调用各组件的 `bind_events(bus: GmgfEventBus) -> Error`，把同一作用域的通知汇集到一条总线。通过总线的 `subscribe` 可按原主题订阅所有发布者。组件原有的订阅 API 仍按发布实例隔离，令牌由订阅时的组件管理。注入后的序号由共享总线统一分配。各组件继续显式提交属性、生命、伤害与到期结果，事件沿用既有名称和载荷。

| 绑定结果 | 条件 |
|---|---|
| `OK` | 组件可用、总线有效，且组件尚未绑定或成功订阅 |
| `ERR_INVALID_PARAMETER` | 总线为 `null` |
| `ERR_UNAVAILABLE` | 组件或总线已释放 |
| `ERR_ALREADY_IN_USE` | 组件已成功绑定或曾成功订阅 |
| `ERR_BUSY` | 组件正在通知或伤害管线正在结算 |

宿主负责让共享总线存活到参与组件释放。组件 `dispose()` 解除经该组件注册的订阅并释放总线引用，宿主和其他组件的订阅继续有效。宿主可在作用域结束时调用 `GmgfEventBus.dispose()` 关闭总线。共享总线依照既有同步派发契约拒绝广播中的嵌套发布。宿主通过显式调用驱动结算与时间推进，订阅回调只消费已提交结果。

验收入口为 `event_bus_injection` 套件的 `F049-A1` 至 `F049-A4`。
