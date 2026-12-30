# 38 · Metal 视频管线，GPU 已经完成，为什么第四帧还申请不到缓冲？

[上一章](super-resolution-41.7.0.md)按算子估算了中间张量的存活时间。这一章换到真实的 Core Video 像素缓冲池，单独检查输入帧从 CPU 写入、变成纹理、提交给 GPU 到重新可分配的过程。

## 应用包内的两条线索

[41.7.0 构建 417015 的盘点](../evidence/texture-queue-41.7.0.json)列出 AwemeCore 的 20 个 CoreVideo 和 3 个 Metal 导入。可以按责任分为几个步骤。

| 步骤 | 值得核对的接口或键 | 所需运行证据 |
| --- | --- | --- |
| 帧分配 | CVPixelBufferPoolCreatePixelBufferWithAuxAttributes、kCVPixelBufferPoolAllocationThresholdKey | 池是否被复用，每次申请实际传了什么阈值 |
| 访问像素 | CVPixelBufferGetBytesPerRow、对应的 OfPlane 入口 | 格式、平面数、各平面行跨度 |
| 建立纹理 | CVMetalTextureCacheCreateTextureFromImage、CVMetalTextureGetTexture | 哪个像素缓冲映射到了哪个纹理视图 |
| 回收 | CVMetalTextureCacheFlush、CVPixelBufferPoolFlush | 最后一个使用者什么时候放开引用 |

另按 .metallib 后缀找到 35 个条目，展开共 3,121,015 字节，按 SHA-256 分成 33 种内容。屏幕广播扩展中的 hydra_lite.metallib、LiveStreamFrameworkScreenCapture.bundle 下的 default.metallib 分别与主应用对应文件相同。另有 ttplayer.metallib 和 videovrsr.bundle/VR.metallib。打包了这些库不能证明某一帧使用了其中哪个函数，更无法确定池容量。下面的着色器完全自写。

## 实验一，从 CPU 的一行走到 GPU 的一个线程

在有 Metal 设备的 macOS 上运行[完整 Swift 程序](../examples/Architecture/TextureQueue.swift)。本机为 Apple M3 Pro。输入为 321 × 181 的 BGRA 合成帧，选择这个尺寸是为了让行对齐和边界线程都参与测试。

```sh
swift examples/Architecture/TextureQueue.swift
```

1. 建立支持 Metal 的 CVPixelBufferPool，每次申请都显式传入分配阈值 3。池的最小缓冲数、可分配上限和同时在 GPU 执行的任务数是三个不同概念。
2. 锁定像素缓冲，按 `y × bytesPerRow + 4 × x` 填数据。本机每行有效内容 1,284 字节，实际跨度 1,344 字节。若错误地用宽度乘四定位，第 180 行起点已偏了 10,800 字节。
3. 解锁后创建 bgra8Unorm 纹理视图，读纹理的红、蓝通道。红色编码帧序号，蓝色编码坐标。计算核做逐像素异或，输出到 CPU 和 GPU 共享的缓冲。这样可以发现拿错帧或行错位。
4. 线程组是 16 × 16，共 21 × 12 组。实际派出 64,512 个线程，只有 58,101 个像素，边界判断会拦下 6,411 个多余线程。完成后逐个与 CPU 公式核对，四帧共验证 232,404 个输出。

输入通过 [Core Video 的纹理缓存接口](https://developer.apple.com/documentation/corevideo/cvmetaltexturecachecreatetexturefromimage%28_%3A_%3A_%3A_%3A_%3A_%3A_%3A_%3A_%3A%29)建立视图。这里没有在应用代码里再复制一次输入到另一个纹理，也没有测量驱动内部是否存在复制。输出缓冲另行分配。

## 实验二，分开观察命令结束与引用结束

每份 Pending 保存原像素缓冲、CVMetalTexture 包装对象、输出缓冲和命令缓冲。连续提交前三帧，先不做 CPU 等待。

| 时点 | 应用仍持有的帧 | 第四次申请实测 |
| --- | ---: | --- |
| 三次提交之后，还没主动等待 | 3 | wouldExceedAllocationThreshold |
| 确认三条命令均已完成并刷新纹理缓存 | 3 | 仍然超过阈值 |
| 离开作用域，排空自动释放池，再刷新纹理缓存 | 0 | 成功，并通过第四帧校验 |

第一行不能证明三个 GPU 任务仍同时在执行。决定性的对照是第二行，程序已经核对 command.status 为 completed，并用 withExtendedLifetime 明确保留三份对象。此时即使调用 flush，也不能要求池把仍被引用的帧交出去。第三行同时释放了一组对象，不能将恢复归因于其中某一次调用。

## 用到播放管线时怎么查

给帧分配序号，分别记下申请、提交、命令完成、展示结束和最后释放的时点。若提交到完成稳定，而完成后等待释放越来越久，检查展示队列、截图任务和回调闭包。若提交本身排队，则继续看 GPU 和 CPU 的生产速度。Apple 的[多缓冲同步示例](https://developer.apple.com/documentation/metal/synchronizing-cpu-and-gpu-work)展示了如何限制同时在途的资源。

本实验用 waitUntilCompleted 建立验证边界。实际播放可以在完成回调里归还持有权，避免每帧阻塞生产线程。若展示或编码还需要原帧，必须等最后一方结束。这里没有测量真机帧率，也没有把单平面 BGRA 的行跨度套用到多平面 YUV。
