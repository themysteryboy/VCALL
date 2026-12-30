# Core Audio Tap 跨进程实验

独立于 VCALL 和发布包。只用合成信号，不启动 ChatGPT，不写系统默认路由。需要 macOS 开发工具、本机同版本 VCALL 构建和 Samantha 语音。系统可能请求音频采集权限。

从项目根目录运行

```sh
sh Labs/Tap/build.sh
lab=.build/tap/TapLab.app/Contents/MacOS/TapLab
python3 Labs/Tap/fixture.py .build/tap/fixture.f32
"$lab" speech
"$lab" av
unlink .build/tap/fixture.f32
```

用 VCALL 的 --check-turn 验证一次完整捕获，再从同一合成波形按首个 token 的位置重建片段，包含 Hey Chat。转为 48 kHz 作为参考。测试程序只截取自身在内置纯输出设备上的第 0 条流，要求 CATapMuted，峰值限制在 −100 dBFS。另一个进程明确选择临时聚合输入。接收端对齐峰值后比较第一声道全部样本，包括片段外多余能量。缺段返回 7，归一化误差达到 0.1% 返回 8，AV 输入不可用返回 9，发送不足返回 10。检查 removed 和 defaultsUnchanged 均为 1。

本机 macOS 27.3 上 HAL 和 AVFoundation 各三次，131016 帧误差均为零。仅对转换后的合成数据成立。进程混音方式曾有约 1% 误差。private 模式下子进程找不到设备（预期返回 3），mixed 模式下子进程看不到可用输入流，public 模式下可见输入流，但 defaultEligible 为 0。hold 仅用于查看设备列表，终端回车或最多 180 秒后移除。

公开 Tap 与聚合输入无法限定只有 ChatGPT 能读取。禁止放入真实对话。仍需验证 ChatGPT 是否可以独立选择该输入、何时开始收音、如何无重复地衔接实时语音，以及异常退出后的清理。当前没有产品接入。

[Apple Core Audio Tap 示例](https://developer.apple.com/documentation/CoreAudio/capturing-system-audio-with-core-audio-taps)

双击 CheckRoute.command 运行静音诊断 v2。仅观察 ChatGPT 包内进程和这次创建的设备，不因系统默认输入、输出或提示音设备改变而提前结束。默认设备变化只记录数字 ID。回车或 180 秒后清理。连续四次采样观察到测试设备运行且 ChatGPT 的活动输入仅指向该设备时返回 0。若进程设备列表为空但两者同时活跃则返回 4，仅代表时间重合。其余未确认情况返回 2。设置页预览也可能开启输入，任何结果都不能单独证明 Voice 收到了缓存语音。

### Voice 单次验证

双击 CheckVoice.command，脚本调用本地 say 生成固定英文短句，用 --check-turn 校验并重建合成片段，退出时删除临时文件。选中测试输入并接通 Voice 后，等待同步活动提示，再在终端输入 1 并回车。此操作会将测试短句送到公开的临时设备，目标为官方 ChatGPT Voice，消耗正常语音用量。仅此模式把合成信号峰值提升到约 −14 dBFS。程序检查自身 Tap 静音状态，无法保证完全没有扬声器泄漏。不要传入个人音频。

若听到 Voice 复述 purple train seven，且本机扬声器没有先播出合成提问，记为接收成功的证据。发送完成提示本身无法证明识别成功。中断不重试。等待发送最多 180 秒，发送后请在 90 秒内结束通话、恢复原麦克风，再按回车。设备移除时客户端可能切回真实麦克风。

### 0.12 回归验证

先运行 ./build.sh 和 sh Labs/Tap/build.sh，再用前面的 fixture.py 生成 fixture.f32，执行 .build/tap/TapLab.app/Contents/MacOS/TapLab bridge。此命令用正式队列、静音输出和聚合设备，接收端是独立 AVFoundation 进程。实验构建使用 VCALL_SYNTHETIC_TEST，在静音判断之后衰减合成信号。不要用它处理私人音频。结束后删除合成文件。正式 App 的 --check-relay 参数接收一个已存在的本地输出目录，使用微弱测试音检查本机回路，渲染三个面板后移除设备，不触发 Voice。

### 0.13.0-rc.1 回路压力测试

关闭 VCALL 连续唤醒，确认没有应用使用测试设备。先运行 `./build.sh` 和 `sh Labs/Tap/build.sh`，再从项目根目录运行 `python3 Labs/Tap/timing.py --pairs 15`。脚本生成并清理专用合成样本，已有 fixture.f32 时会退出。每轮先执行与应用相同的静音自检，再检查独立 AVFoundation 接收进程的波形、首帧延迟、设备清理和默认路由。任意一轮异常都会使测试失败。设备无法清理或默认路由变化时立即停止。

计时从观察到聚合输入运行开始，至收到首个有效信号结束。两种时序交替测试。这里没有启动 ChatGPT，也没有模拟真实会话的全部状态检测。
