# DecodeConcurrency · 优先解前台，其他两路要等多久？

[第 50 篇](../../docs/decoder-budget-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [DecodeConcurrency.xcodeproj](DecodeConcurrency.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 比较谁先完成

选择三路并运行。每组有一条前台、两条候选。绿色条表示前台排空和时间戳检查完成，橙色表示三路都完成。两条都从第一次提交前开始计时，横轴按本轮最大耗时统一缩放。再试两路，观察减少一条候选的影响。

| 提交策略 | 前台送满 225 个样本时，每条候选已送 | 剩余 |
| --- | ---: | ---: |
| 等量交错 | 225 | 0 |
| 四比一 | 56 | 169 |
| 前台优先 | 0 | 225 |

## 保持总工作量相等

[measure](App/Engine.swift) 先为各路建好真实 VideoToolbox 会话，再异步提交相同的压缩样本序列。每个会话最多 8 个在途请求。四比一时给候选的是下一个连续样本，每四次主路提交才推进一次候选游标。跳着取参考帧会破坏解码依赖。

前台排空后才补齐其余样本。每路都检查输出张数和相邻时间戳差值。任意一路失败时[界面](App/DecodeConcurrencyApp.swift)显示错误。三组分别校验 675 帧，切到两路每组为 450 帧。

模拟器允许系统选择解码器。时间包含提交等待、回调和校验，排除读取样片与创建会话。每轮顺序固定，热状态会改变绝对耗时。此处无法得到 iPhone 硬件通道数；硬解限定与交错轮次对照见[第 50 篇的 Mac 实验](../Architecture/DecoderBudget.swift)。

## 复验

按 ⌘U 运行 [UI 测试](UITests/DecodeConcurrencyTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
