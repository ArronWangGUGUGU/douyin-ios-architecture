# VideoDecoder · 225 个回调为何只取出 223 帧？

[第 46 篇](../../docs/packet-queue-41.7.0.md) · [第 47 篇](../../docs/vt-decode-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [VideoDecoder.xcodeproj](VideoDecoder.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 跟着一包数据走

1. 打开[输入队列](App/VideoDecoderApp.swift)。前四项输出 PTS 为 0、160、80、40 ms。解码顺序中，未来的参考图可能先到。
2. 连点三次「解一包」。队首出列后从样本数组补一项。前三张图到齐，按最小时间戳取出 0 ms，留下 80 和 160。再解一包，取出 40。
3. 点「读到末尾」。测试中 VideoToolbox 成功返回 225 张图，实验自身的重排队列仍有两张。点「排空尾帧」，检查从 0 到 8960 ms 是否每次递增 40 ms。批量模式只预览最后取出的画面。

## 对照两种排空

[Pipeline](App/Engine.swift) 用 AVAssetReader 读取固定样片的压缩样本。四槽限制的是可提交的窗口，全片压缩数据已经在内存中。每次同步调用 VideoToolbox，只有回调成功并返回图像才计入提交和回调数。演示用两帧前瞻适用于此样片，真实重排深度取决于码流。

模拟器对硬解属性返回「未报告」，不能据此判断底层解码方式。需要硬件确认时运行[第 47 篇的 Mac 程序](../Architecture/VTDecode.swift)。[第 46 篇的 FFmpeg 实验](../Architecture/PacketQueue.c)排空的是编解码器内部缓存，这里单独展示应用层的延迟交付。

## 复验

按 ⌘U 运行 [UI 测试](UITests/VideoDecoderTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
