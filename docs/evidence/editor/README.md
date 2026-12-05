# F058 编辑器面板截图

在 Windows x64、Godot `4.5.stable.official.876b29033` 上执行 `bash tools/capture_editor.sh`。Godot 使用 AMD Radeon RX 6750 GRE 的 OpenGL 3.3 Compatibility 上下文，脚本和 Godot 均退出 0。Windows 输入后端在启动时报告了 12 条超出 JoyButton 范围的设备按键诊断，绘制和保存正常。

```text
EDITOR_WINDOW display=Windows driver=opengl3
EDITOR_CAPTURE saved=baseline.png size=(1280, 720)
EDITOR_CAPTURE saved=assembly.png size=(1280, 720)
EDITOR_CAPTURE saved=validation.png size=(1280, 720)
EDITOR_CAPTURE exit=0
```

## 看图核对

三张图中均能读清八个标题。上排为 Module Browser、Module Install、Project Assembly、Profile Config，下排为 Dependency Graph、Event Monitor、State Machine Monitor、Data Validation。

| 画面 | 直接看到的内容 | 尺寸 | SHA-256 |
| --- | --- | --- | --- |
| [基线 Profile](baseline.png) | 安装 2 项，依赖 1 条，状态 `idle`，数据问题 0 个 | 1280×720 | `63e5edb3149614ae99408bc42a91f1e5483eff99cc33d139b8c51d574ce65460` |
| [扩展装配](assembly.png) | 安装 3 项，依赖 2 条，覆盖 1 项，状态 `ready` | 1280×720 | `97ad6f39a00a8751ea7e5e88b4b134d5f16f87fe332ebac0e20b2f2a57b55fa2` |
| [验证告警](validation.png) | 已禁用 `preview.source`，装配阻断，状态 `blocked`，数据面板列出 2 项 Schema 诊断 | 1280×720 | `e14e4bf504240ea99b25eeae8a4371bb26450b82055e7ea9e61a8189fa97eb6f` |

截图由预览场景在视口绘制完成后保存。预览读取仓库的模块索引，驱动独立的内存 Profile、状态机及事件源，并使用预览目录内的 JSON 验证夹具。
