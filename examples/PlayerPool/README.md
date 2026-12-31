# PlayerPool · 旧页面能否误停新视频？

[第 43 篇](../../docs/player-pool-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [PlayerPool.xcodeproj](PlayerPool.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 两条路径，只改一次校验

1. 保持「核对租约」，用瀑布 C 替换候选 B。P2 的编号不变，播放项绑定计数从 2 增到 3。
2. 让 C 接管前台。P1 清空，P2 更新租约，程序用对象身份确认 C 的播放项仍是原来的那一个。
3. 触发 B 的迟到释放。画面仍保留。改选「只看槽位」再做一次，同一释放请求会把瀑布清空。每次重置保留两个播放器，绑定计数重新统计，租约继续增长。

## 沿代码跟一次

看 [Pool.next](App/Engine.swift) 的三个分支。先重绑，再改变角色，最后手动投递旧页面保存的释放请求。比较旧序号与当前序号的动作和清空操作都在主线程上。若拆到不同队列，检查与清空之间还可能发生下一次绑定。

[两块画面](App/PlayerPoolApp.swift)始终对应两个物理槽位，接管只改变所有权。候选也静音播放以便观察，片尾停住。这里没有模拟真实页面栈或强制让网络回调乱序。

## 复验

按 ⌘U 运行 [UI 测试](UITests/PlayerPoolTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
