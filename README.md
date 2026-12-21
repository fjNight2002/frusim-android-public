# FRU-Sim Android · 移植代码

**1.0.0-rc.4 · 仅公开移植代码 · 不提供 APK**

这是绝伊甸单人机制练习模拟器的非官方安卓移植代码摘录。原项目作者为 [WCGH / Waju](https://github.com/WCGH/FRU-Sim)，此移植基于 [etnAtker 的国服分支](https://github.com/etnAtker/FRU-Sim/tree/1130c95275efa6d4af04cc93546138950b4501dd) 的上游 1.7.1，使用 Godot 4.3。

这里提供移动端新增的触控、HUD、设置、中文界面、性能面板、画质切换接口和部分开发工具。**不是一个可独立运行或构建的 Godot 工程；没有 APK，也不能用这里的文件复现 APK。** 完整场景、继承的上游代码及其改动、游戏资源、低画质角色重绘和沙漏资源、完整工程配置及打包材料均未收录。画质脚本引用未公开的低模模块；这里的测试和工具也只供阅读，运行依赖原完整开发工程。

- 移动和多触点分配：[摇杆](scenes/mobile/mobile_joystick.gd) / [触控](scenes/mobile/mobile_touch.gd)
- 界面和设置：[HUD](scenes/mobile/mobile_hud.gd) / [设置](scenes/mobile/mobile_settings.gd) / [中文术语](scenes/mobile/mobile_zh.gd)
- 画质与性能：[画质切换接口](scenes/mobile/mobile_graphics.gd) / [性能统计](scenes/mobile/mobile_performance.gd)

[LICENSE](LICENSE) 的 MIT 仅适用于 [SOURCE-MANIFEST.json](SOURCE-MANIFEST.json) 标为 MIT 的原创移植文件及说明。附带字体按 [SIL OFL 1.1](assets/common/fonts/fru-cjk/OFL.txt) 分发。上游和游戏内容不在 MIT 范围内。完整署名和边界见 [NOTICE](NOTICE.md)。

### English

This is a source-only snapshot of selected original contributions to an unofficial Android port. It is not a complete Godot project and cannot be run or used to reproduce the APK on its own. There is no APK or bundled game asset. The package is independent of, and is not endorsed by, Square Enix. The MIT license applies to the listed port contributions, while the font is distributed separately under the SIL OFL 1.1.
