# MP4Explorer · 首帧字节已到，为什么还得读索引？

[第 44 篇](../../docs/mp4-index-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [MP4Explorer.xcodeproj](MP4Explorer.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 看懂两种命中

1. 打开原文件。橙色是 moov，绿色是 mdat。首个样本占 [3638, 49185)，索引和样本都在前 64 KiB 内。
2. 选择「模拟尾置索引」。同一样本移到 [48, 45595)，前缀仍有数据，却缺少位于末尾的样本表。这里只根据已解析结果重算偏移，不改动文件。
3. 点 114、115、207，观察块号从 1 变为 2、3。展开原文件 Box 树，从 moov 依次找到 trak、mdia、minf、stbl。

## 从样本找到文件位置

[索引读取](App/Engine.swift)先按大端整数读长度。stsc 给出每块的样本数量，stco 给出块起点，stsz 提供逐个样本的长度。块内偏移等于这个块中之前各样本的长度之和，不能把前一个块的长度再算一次。

[界面](App/MP4ExplorerApp.swift)按解码顺序列出几个边界样本。仅支持固定的单视频轨、32 位大小、可变样本长度的随包样片，不接受外部输入。实际重封装对照见[命令行实验](../Architecture/MP4Index.py)。

## 复验

按 ⌘U 运行 [UI 测试](UITests/MP4ExplorerTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
