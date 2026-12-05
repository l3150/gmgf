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
| [基线 Profile](baseline.png) | 索引 58 个模块、磁盘未登记 0、文档未落地 0；安装 2 项，依赖 1 条，状态 `idle`，数据问题 0 个 | 1280×720 | `5d7141c20a00b4a5c919d117d9b99876f2ef3d0e3533f66bfbac0ef04db09321` |
| [扩展装配](assembly.png) | 安装 3 项，依赖 2 条，覆盖 1 项，状态 `ready` | 1280×720 | `438c115f02679c719abb3fe643caeed5940ae8053d907a9c9d9d0717ba341d07` |
| [验证告警](validation.png) | 已禁用 `preview.source`，装配阻断，状态 `blocked`，数据面板列出 2 项 Schema 诊断 | 1280×720 | `98013cde4aea0136af86a48c040e1107e1242d9adc4e0045942b38e243bc4db4` |

截图由预览场景在视口绘制完成后保存。预览读取仓库的模块索引，驱动独立的内存 Profile、状态机及事件源，并使用预览目录内的 JSON 验证夹具。
