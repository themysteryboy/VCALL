![VCALL — Hey Chat](Assets/banner.svg)

在 Mac 上说 **Hey Chat**，就能启动官方 ChatGPT 的语音对话。唤醒词在本地识别，无需 API 密钥。

**[下载 Apple Silicon 版（DMG）](https://github.com/themysteryboy/VCALL/releases/download/v0.10.0-beta/VCALL-0.10.0-beta-arm64.dmg)** · [0.10.0 测试版与校验值](https://github.com/themysteryboy/VCALL/releases/tag/v0.10.0-beta) · [English](README.md)

## 安装

把 VCALL 拖进「应用程序」并打开。测试版面向 macOS 27.3，未经 Apple 公证。如果系统阻止打开，请保留安全保护，按下方说明从源码构建。

1. **测试快捷键**　打开 ChatGPT，保持主窗口未最小化。按 **⌃⇧V** 启动语音，再结束通话。
2. **试喊唤醒词**　点击菜单栏的 VCALL，选择「Mac 内置麦」和「仅识别」。允许使用麦克风后试说三次 **Hey Chat**，这一步不会发起通话。
3. **开始对话**　在诊断页只授权控制 **ChatGPT**，选择「唤醒 Voice」，再说 **Hey Chat**。在 ChatGPT 里结束通话后，VCALL 会自动恢复监听。

待机监听会持续使用麦克风。VCALL 不保存或上传待机音频。私密谈话时请关闭监听，避免误触发。

<details>
<summary>查看设置截图</summary>

<img src="Assets/setup.png" width="320" alt="初次设置"> <img src="Assets/settings.png" width="320" alt="待机麦克风和唤醒词设置">

</details>

<details>
<summary>无法唤醒？</summary>

- 展开 ChatGPT 主窗口，再试一次 **⌃⇧V**。
- 没有授权弹窗时，查看「系统设置 → 隐私与安全性 → System & App Protection Override」。如果只能授权控制所有应用，请留在「仅识别」模式。
- 状态不明时，先确认 ChatGPT 没有正在进行的通话，再重置 VCALL。退出 VCALL 不会挂断通话。

</details>

<details>
<summary>从源码构建</summary>

准备 Swift 6、Python 3 和 macOS 27.3 SDK，在项目根目录运行以下命令。

```sh
./Tools/verify.sh
open Delivery/0.10.0/VCALL.app
```

旧版 SDK 可尝试 `VCALL_PRACTICE_ONLY=1 ./Tools/verify.sh`，仅练习唤醒词，不自动拨通。

</details>

[隐私](PRIVACY.md) · [性能测试](PERFORMANCE.md) · [参与开发](CONTRIBUTING.md) · [第三方依赖](THIRD_PARTY.md) · [MIT © Rui](LICENSE)
