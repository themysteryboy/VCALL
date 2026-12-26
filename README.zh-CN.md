![VCALL](Assets/banner.svg)

[English](README.md) · **[下载 Apple Silicon 版 · 0.10.0 beta（DMG）](https://github.com/themysteryboy/VCALL/releases/download/v0.10.0-beta/VCALL-0.10.0-beta-arm64.dmg)** · [发布说明和校验值](https://github.com/themysteryboy/VCALL/releases/tag/v0.10.0-beta)

打开 DMG，将 VCALL 拖入「应用程序」，再从那里启动。测试版使用临时签名，未经 Apple 公证。如果 macOS 阻止打开，请保持系统安全保护开启，改用[源码构建](#安装)。

直接说 **Hey Chat**，让 Mac 上已运行的官方 ChatGPT 打开 Voice。待机关键词识别在本地运行，通话和用量由 ChatGPT 管理。无需 API 密钥。

<img src="Assets/setup.png" width="320" alt="初次设置"> <img src="Assets/settings.png" width="320" alt="待机麦克风和唤醒词设置">

## 安装

完整功能面向 Apple Silicon、macOS 27.3。仅源码构建需要对应 SDK、Swift 6 和 Python 3。首次构建从上游下载并校验依赖。解压源码后，在根目录执行以下命令。

```sh
./Tools/verify.sh
open Delivery/0.10.0/VCALL.app
```

旧 SDK 可尝试 `VCALL_PRACTICE_ONLY=1 ./Tools/verify.sh`，只提供本地练习和状态检查。最低部署目标 14.2，其他机器尚待验证。构建使用本地临时签名，请勿关闭系统安全保护。

## 第一次使用

1. 确认官方 ChatGPT 已登录、主窗口展开，手动按 ⌃⇧V 能进入 Voice，再结束这次通话。
2. 点击菜单栏 VCALL，首次默认关闭。选择内置麦和「仅识别」，允许麦克风后试说 Hey Chat。练习模式也需要 ChatGPT 正在运行且可确认空闲。
3. 在诊断页只允许 VCALL 控制 ChatGPT。若没有弹窗，查看系统设置 → 隐私与安全性 → System & App Protection Override。若只能授权所有应用，留在练习模式。
4. 选择「唤醒 Voice」。等待监听后说一次 Hey Chat。接通后再说问题，在 ChatGPT 结束通话。两个信号持续空闲至少两秒后重新待机。

## 使用边界

- 麦克风指示可能持续显示。待机音频只在内存中处理，不保存、不上传。近音词可能误触真实通话，敏感场合请关闭。关闭 VCALL 不会挂断已有通话。
- 自定义词支持 2–4 个英文单词，至少 6 个字母，含空格不超过 40 个字符。重置恢复 Hey Chat。误触时试严格档或换一个辨识度高的词。
- 待机输入离线时优先回退至内置麦。实际通话由 ChatGPT 和系统选麦。最小化可能导致唤醒失败。状态未知时可手动完成一次 Voice。未确认接通时先核对没有通话，再重置。
- 卸载前关闭登录启动，退出并移除应用，在系统设置撤销权限。

[测试结果](PERFORMANCE.md) · [隐私](PRIVACY.md) · [第三方清单](THIRD_PARTY.md)。[MIT 许可证](LICENSE)，版权归 Rui 所有。第三方组件保留各自许可证。
