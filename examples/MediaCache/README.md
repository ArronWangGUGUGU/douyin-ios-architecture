# MediaCache · 两块缓存为什么会连续未命中？

[第 45 篇](../../docs/range-cache-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [MediaCache.xcodeproj](MediaCache.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 九次读取里，哪一块值得留？

先点「读下一块」三次。两块容量时，读 2 会淘汰 0，而下一次又需要 0。继续读完，九次全未命中，累计回源 288 KiB。切到三块重跑，前三次回源，后六次命中，累计 96 KiB。

回到两块，打开保护再读完。0 始终保留，1 和 2 轮流占另一个位置。此时只有第二轮和第三轮的 0 命中，累计 224 KiB。改变策略后重新开始，避免上一轮文件污染对比。

## 磁盘与计数

[BlockCache.step](App/Engine.swift) 从文件固定偏移读取 32 KiB，用原子写入发布缓存块。下一次先读磁盘并核对摘要，成功后移到最近使用的一端。摘要索引只保存在进程内。此实验限定为同一版本的前三块，每次启动会清理自己的临时目录。

[界面的九个格子](App/MediaCacheApp.swift)记录访问历史，下方列表表示当前驻留顺序。只计算从本地原片读取的字节，不含缓存文件读写，不能据此估计真实 HTTP 延迟。损坏修复与跨版本读取见[原实验](../Architecture/RangeCache.py)。

## 复验

按 ⌘U 运行 [UI 测试](UITests/MediaCacheTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
