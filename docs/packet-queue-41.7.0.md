# 46 · 解封装、背压与 seek，队列里谁拥有这段数据？

[打开 VideoDecoder 独立工程](../examples/VideoDecoder/README.md) · [看模拟器录屏](../examples/VideoDecoder/Results/demo.mp4)

把[第 44 章](mp4-index-41.7.0.md)的 225 个视频样本送进解码器。生产者读取压缩包，消费者提交压缩包并接收帧。三个计数彼此独立，文件还剩多少包、队列还有几个槽、解码器内部还有几帧。任意一个归零都不能单独作为停止条件。

## 先对照当前 IPA

[41.7.0（417015）的 12 个接口](../evidence/packet-queue-41.7.0.json)均由 AwemeCore 导入，在 TTFFmpeg 有同名导出。包括 av_read_frame、包的分配和引用管理、解码器的 send/receive 和 seek 后的刷新入口。它们足以解释为什么值得单独研究包的所有权。没有证据显示抖音使用四槽环形队列，或内置 TTFFmpeg 与本机 FFmpeg 版本相同。

## 用真实接口运行一轮

[C 实验](../examples/Architecture/PacketQueue.c)使用本机 FFmpeg 9.1 的开发库，要求 clang、pkg-config 和相应头文件。只接受仓库里这条单视频轨 H.264 样片。下列命令放在子 shell 运行，兼容 zsh 对命令替换的参数处理。

```sh
sh -ec '
  mkdir -p .local
  clang -Wall -Wextra -Werror examples/Architecture/PacketQueue.c \
    -o .local/packet-demo $(pkg-config --cflags --libs libavformat libavcodec libavutil)
  .local/packet-demo examples/FeedPager/App/Media/9701049.mp4
'
```

本次先提交 12 包，主动跳回开头，再从头解到尾。解码线程数设为 1。为让背压可以复现，实验故意持续发送，直到接收端必须工作。队列用同一线程交错驱动，避免把线程竞争误计成解码器背压。

## 第一步，移动引用后立即复用读取槽

读包前分配一个临时 AVPacket 和四个长期存在的槽。写位置为 `(start + count) % 4`。读取成功后调用 av_packet_move_ref，将载荷交给空槽，验证临时包的 buf 已空且 size 归零。这个过程不要求把整段压缩字节复制一次。

| 时机 | 临时包 | 队首 | 可以做什么 |
| --- | --- | --- | --- |
| 刚读完一包 | 持有载荷 | 不变 | 记下大小和当前代次 |
| move_ref 后 | 空，可继续读 | 队列持有载荷 | 达到 4 包即暂停生产 |
| send 返回 EAGAIN | 不变 | 仍持有同一包 | 接收帧，再重试队首 |
| send 返回成功 | 不变 | 调用 unref | 扣除载荷字节，推进读指针 |

若录制和播放都要留住同一包，可以用 av_packet_ref 分别持有引用并各自释放。直接复制结构体会让所有权变得含混。具体语义见 [AVPacket 接口](https://ffmpeg.org/doxygen/trunk/group__lavc__packet.html)。

## 第二步，EAGAIN 为什么不能简单 sleep

按照 [FFmpeg 发送与接收约定](https://ffmpeg.org/doxygen/trunk/group__lavc__encdec.html)，发送端遇到 EAGAIN 应先从另一端接收。脚本在进入该分支前记下已收帧数，持续 receive 直到需要更多输入，确认帧数确实增加，再重试原包。若提前 pop，压缩包会遗失。若只等待而不接收，也没有推进解码状态。

从头完整解码那一轮共遇到 **111 次**发送背压，队列压缩载荷峰值 **74,141 字节**。这只是本机特定供包节奏的结果。四个 AVPacket 不是四帧固定大小的内存，峰值也没包括解码器的参考帧、像素缓冲和分配器开销。

## 第三步，跳转和自然结束采取相反动作

**跳回开头。** 第 12 个包被接受后，队列还留有 3 个包、28,918 字节。先增加代次，确认旧队首已经失效，逐包释放，再调用 avformat_seek_file 回到时间 0，最后 avcodec_flush_buffers 清掉旧解码状态。重置计数后逐帧检查 PTS 从 0 开始，每次增加 512。这里没有实现任意时间的精确定位。若跳转目标在两个关键帧间，还需从可解码点前滚到目标，见[解封装接口](https://ffmpeg.org/doxygen/trunk/group__lavf__decoding.html)。

**正常读完。** av_read_frame 返回 EOF 时先停生产，继续提交队列里的剩余包。常规接收暂时取不到更多帧时，本机只收到 223 帧。发送一次空包进入排空模式，再接收至解码器 EOF，得到最后两帧，共 225 帧。此时如果误用 flush_buffers，反而会丢掉本来应该播放的尾帧。

## 接入真正的音视频管线

真实解封装还需要按 stream_index 分流。若视频队列满而音频迫近耗尽，生产线程只等待视频槽可能导致后面的音频包也读不到。应同时记录两条队列的字节量、可播时长和等待原因。跨线程 seek 还要唤醒阻塞的读写者，已提交的旧回调在渲染前再次检查代次。单线程实验仅覆盖包生命周期和状态机。
