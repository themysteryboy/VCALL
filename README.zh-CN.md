![VCALL — Hey Chat](Assets/banner.svg)

在 Mac 上说 **Hey Chat**，就能启动官方 ChatGPT 的语音对话。唤醒词在本地识别，无需 API 密钥。

**[下载 v0.14.0-alpha.3 · Apple 芯片](https://github.com/themysteryboy/VCALL/releases/download/v0.14.0-alpha.3/VCALL-0.14.0-alpha.3-arm64.dmg)** · 预发布版 · [已发布版本](https://github.com/themysteryboy/VCALL/releases) · [English](README.md)

退出其他 VCALL 版本后再打开预览版。设置独立，可能需要重新授权。内置麦 + 仅识别模式下，单独说三次 Hey Chat，点击「使用这三次练习」保存个人节奏和音量。设置中可删除。最小化展开需关闭监听、仅授权 ChatGPT 后手动勾选，窗口可能切到前台。

**声纹筛选（实验）**　先关闭监听，选内置麦和 Hey Chat，关闭整句练习。在设置中启用声纹筛选，到「仅识别」独自练习三次，等到 3/3 再测试。关闭筛选或退出会清除模板。开启时不自动恢复下次监听。可能误拒、误放，不能防录音重放。自动降噪仅作用于唤醒识别，通话保留原声。

## 安装

把 VCALL 拖进「应用程序」并打开。预览版面向 macOS 27.3，未经 Apple 公证。如果系统阻止打开，请保留安全保护，按下方说明从源码构建。

1. **测试快捷键**　打开 ChatGPT，保持主窗口未最小化。按 **⌃⇧V** 启动语音，再结束通话。
2. **试喊唤醒词**　点击菜单栏的 VCALL，选择「Mac 内置麦」和「仅识别」。允许使用麦克风后试说三次 **Hey Chat**，这一步不会发起通话。
3. **开始对话**　在诊断页只授权控制 **ChatGPT**，选择「唤醒 Voice」，再说 **Hey Chat**。在 ChatGPT 里结束通话后，VCALL 会自动恢复监听。

待机监听会持续使用麦克风。VCALL 不保存或上传待机音频。私密谈话时请关闭监听，避免误触发。

**连续唤醒（实验性）**　想一口气说完 “Hey Chat, what does shawty mean?”，请先关闭监听，在设置中启用连续唤醒，再在 ChatGPT 中选择 **VCALL Voice**，最后回到 VCALL 开启「唤醒 Voice」。使用 Mac 内置麦和耳机。若首字缺失，关闭监听后启用兼容时序。

此模式需要系统音频权限。唤醒词和后续语音会经过其他应用也能访问的本地输入，请勿用于敏感对话。停用前先在 ChatGPT 选回原麦克风。[隐私说明](PRIVACY.md)

<details>
<summary>查看设置截图</summary>

<img src="Assets/setup.png" width="320" alt="初次设置"> <img src="Assets/settings.png" width="320" alt="待机麦克风和唤醒词设置">

</details>

<details>
<summary>无法唤醒？</summary>

- 展开 ChatGPT 主窗口，再试一次 **⌃⇧V**。
- 没有弹窗？在诊断页点「定位当前版本」和「打开系统设置」。用 ＋ 添加这份 VCALL，只选择 ChatGPT。路径为「系统设置 → 隐私与安全性 → System & App Protection Override」。如果只能授权控制所有应用，请留在「仅识别」模式。
- 状态不明时，先确认 ChatGPT 没有正在进行的通话，再重置 VCALL。退出 VCALL 不会挂断通话。

</details>

<details>
<summary>从源码构建</summary>

准备 Swift 6、Python 3 和 macOS 27.3 SDK，在项目根目录运行以下命令。

```sh
./Tools/verify.sh
open Delivery/0.14.0-alpha.3/VCALL.app
```

旧版 SDK 可尝试 `VCALL_PRACTICE_ONLY=1 ./Tools/verify.sh`，仅练习唤醒词，不自动拨通。

</details>

[隐私](PRIVACY.md) · [性能测试](PERFORMANCE.md) · [参与开发](CONTRIBUTING.md) · [第三方依赖](THIRD_PARTY.md) · [MIT © Rui](LICENSE)
