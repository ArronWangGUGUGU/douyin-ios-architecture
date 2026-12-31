# AVSync · 画面断供后补画还是追帧？

[第 48 篇](../../docs/audio-master-41.7.0.md) · [第 49 篇](../../docs/frame-pacing-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [AVSync.xcodeproj](AVSync.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 在恢复点停住

默认断供 200 ms。屏幕的第 36 个刷新时刻是 600 ms，左侧从第 10 帧开始补画，右侧直接取第 15 帧。试着按「后一帧」七次，在第 43 次刷新处两边第一次追平。也可以拖回零点再点「回放」。

切到 500 ms，设备时间变为 900 ms。左侧还在第 10 帧，右侧到第 22 帧。22 × 40 = 880 ms，所以右侧仍落后 20 ms。打开「冻结音频主时钟」后，左右都显示第 10 帧。相同的断供长度对应不同的恢复目标。

## 两种时间的来源

[Trace](App/Engine.swift)用 48 kHz 采样帧作整数单位，每次 60 Hz 刷新对应 800 个采样帧。冻结时从设备时间中扣去中断区间；否则媒体时钟照走。向前或向后拖动都会从头计算两个消费者，避免历史状态污染比较。

[画面](App/AVSyncApp.swift)来自 AVAssetReader 解码的前 40 帧，载入时逐张校验 25 fps 时间戳。回放每 100 ms 推进一步，便于观察。断供、音频时钟和刷新时刻均为模拟，没有播放声音或测量显示器延迟。要观察真实离线音频渲染可运行 [AudioMaster.swift](../Architecture/AudioMaster.swift)。

## 复验

按 ⌘U 运行 [UI 测试](UITests/AVSyncTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
