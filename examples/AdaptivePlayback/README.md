# AdaptivePlayback · 断流后换画质，下一帧能接上吗？

[第 52 篇](../../docs/stall-recovery-41.7.0.md) · [模拟器录屏](Results/demo.mp4) · [界面截图](Results/screen.png)

在完整仓库中打开 [AdaptivePlayback.xcodeproj](AdaptivePlayback.xcodeproj)，选择同名 Scheme 和 iPhone 模拟器，按 ⌘R。最低 iOS 17。无需安装第三方库或准备 IPA。工程独立编译，沿用[样片及其素材许可](../FeedPager/MEDIA.md)。

## 分开回答两个问题

保持 450 kbit/s 和 1200 ms 余量，先从「降档重取」切到「原档重取」。两份候选都能接住 3000 ms，但原档更大，橙色部分表示超过现有缓冲的时间。回到降档，把余量改成 500 ms，预计仍需等 600 ms。拖动速率滑块，观察何时橙色消失。

再选「错取下段」。这份数据可以单独出画，但第一张已到 4000 ms。无论调多大余量都该拒绝。画面是待检查分片的第一张预览，没有把错误画面接进播放器。

## 真实字节和模拟网络

[读取器](App/Engine.swift)从随工程的两个 MP4 中提取压缩样本，按一秒 25 帧分组。用同步样本标记、每帧输出 PTS 检查接点，按实际样本长度求和。首帧由 AVAssetImageGenerator 在精确时刻生成。[界面](App/AdaptivePlaybackApp.swift)里的速率与可播余量决定了估算结果。

这组文件来自[海岸样片 9701049](../FeedPager/MEDIA.md)，截取前五秒，分别重编码为 540 和 180 像素宽。每秒一个关键帧，关闭 B 帧。复现素材时从当前目录运行以下命令，输出到临时目录并保留工程中的原文件。

```sh
work=$(mktemp -d)
for width in 540 180; do
  ffmpeg -i ../FeedPager/App/Media/9701049.mp4 -an -t 5 -vf "fps=25,scale=$width:-2" \
    -c:v libx264 -threads 1 -preset veryfast -crf 24 -g 25 -keyint_min 25 \
    -sc_threshold 0 -bf 0 "$work/coast$width.mp4"
done
```

第 75 至 99 帧的高档负载为 127880 B，低档为 21820 B。模型先用 1000 kbit/s 收高档的一半，再以滑块速率重取完整候选。另加两次首包各 50 ms、故障检测 80 ms、解码准备 20 ms。低档合计约 1099.43 ms，减去 500 ms 后向上取整得到 600 ms。

这里计算的是压缩样本负载，不包含封装及协议开销。与文章中 TS 实验的字节数不同。App 不请求外网，也没有实测无缝上屏。需要观察真实 HTTP 断流和跨档解码时运行[第 52 篇配套脚本](../Architecture/StallRecovery.py)。

## 复验

按 ⌘U 运行 [UI 测试](UITests/AdaptivePlaybackTests.swift)。本次在 Xcode 27.2、iOS 27.2 的 iPhone 18 Pro Max 模拟器上运行。截图与录屏来自这次实验，数值只用于说明本地行为。抖音 41.7.0 的静态证据见文章，无法据此确定线上参数。

![实验画面](Results/screen.png)
