# Use a Mouse Like a Normal Person

> Come on, macOS. Make scroll wheels and side buttons work the way people expect.

**Normal Mouse** 是一款免费的 macOS 菜单栏应用，让普通蓝牙或 USB 鼠标的滚轮和侧键按你的习惯工作。

## 支持的功能

- **鼠标侧键和中键自定义** · 支持为单击、双击、长按和四向拖动绑定系统动作或自定义键盘快捷键。
- **滚轮自定义** · 支持分别反转垂直和水平滚动，也可以调节滚动速度或启用平滑滚动。触控板保持系统原有滚动方向。
- **桌面切换手势** · 支持将按住侧键左右拖动绑定为切换相邻桌面，可调整拖动阈值和左右动作。
- **菜单栏控制** · 支持一键暂停和恢复鼠标增强，也可以开启登录时自动启动。

## 默认设置

首次使用并开启「辅助功能」后，垂直和水平滚轮默认反转，只有「按钮 4」的左右拖动预设为切换相邻桌面。其他按键动作可自行绑定。平滑滚动和登录启动默认关闭。

## 快速开始

支持搭载 Intel 或 Apple 芯片的 Mac，需要 macOS 13 或更新版本。两种 Mac 使用同一个通用应用，均可原生运行。

1. 打开应用，点击菜单栏的鼠标图标，进入「鼠标设置」。
2. 在「系统权限」中开启「辅助功能」，让应用能够调整鼠标输入和发送已绑定的快捷键。
3. 在「滚轮」中调整滚动方向，或在「按键」中录入中键、侧键并选择动作。
4. 如需登录后自动运行，在「通用」中打开「登录时自动启动」。

支持 macOS 能识别的普通蓝牙和 USB 鼠标。滚轮调整适用于离散滚轮。侧键录入需要设备向 macOS 报告鼠标按键事件。

## 参与贡献

- 安装 Xcode 命令行工具后，运行 `make SIGNING_IDENTITY=-` 即可用临时签名构建 `build/NormalMouseAction.app`。运行 `make install SIGNING_IDENTITY=-` 构建并安装，运行 `make test` 执行本机测试。
- 自定义版本时，可在 `Resources/Info.plist` 中更新 `CFBundleShortVersionString` 和 `CFBundleVersion`。应用会在「鼠标设置 → 通用」中显示版本和构建号。
- 遇到问题或有功能建议，欢迎先搜索现有 Issues。提交问题时，请附上 macOS 版本、鼠标型号、操作步骤和预期结果。
- 欢迎通过 Pull Request 改进功能、文档和翻译。请说明改动解决了什么，并关联相关 Issue。

## 致谢

Normal Mouse 受到 Noah Nuebling 的 [Mac Mouse Fix](https://github.com/noah-nuebling/mac-mouse-fix) 启发，尤其是独立调整鼠标滚轮和用侧键拖动切换桌面的想法。感谢 Noah 和项目贡献者在鼠标交互与可配置性上投入的工作。

## 许可

Normal Mouse 免费使用，并以 [MIT 许可证](LICENSE)开源。
