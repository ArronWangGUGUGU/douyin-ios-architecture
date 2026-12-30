# 05 · 抖音 iOS 41.7.0，下一条视频为什么能很快播起来？

看 B 时，C 的标题和封面已经出现，视频仍可能转圈。这里有两笔不同的网络开销。第一笔用来取得视频列表，第二笔用来取得播放器真正能消费的媒体数据。**决定切页后要等多久的是，切到 C 时，距离第一帧呈现还有多少工作没完成。** 还要单独看第一帧之后，数据供应能否跟上播放。

本文核对了中国区 iPhone 版 41.7.0，构建 417015。[证据文件](../evidence/network-41.7.0.json)列出二进制摘要、导入与导出符号、配置原值和字典偏移。没有运行抖音、抓取用户流量或解密程序。以下分别标出可核实的包内事实、公开技术方案和算例。

## 1. 先把列表请求和视频取数分开

**包内证据。** `AwemeCore` 导出 `TTNetworkManager`、`TTNetRequestLevelController` 和 `IESVideoPreloader`。在 `AWENetworkBusiness.bundle/douyin_tnc.json` 中，`data.ttnet_dispatch_actions` 共 12 项。第 7 项（下标 6）同时列出了普通 Feed、关注 Feed 和附近 Feed 的路径匹配规则，包含主机匹配组和替换目标。

| 包内字段 | 原值 | 能解释什么 |
| --- | --- | --- |
| `ttnet_url_dispatcher_enabled` | 1 | 包内有按请求特征调度的配置，Feed 路径出现在规则里 |
| `ttnet_http_dns_enabled`、`ttnet_http_dns_prefer` | 1、1 | 存在 HTTP DNS 开关与优先选项，实际解析结果未知 |
| `ttnet_h2_enabled`、`ttnet_enable_br` | 1、1 | 存在 HTTP/2 和 Brotli 配置，无法据此认定视频字节也走同一路径或压缩方式 |
| `chromium_open` | 1 | 可以与后面的 Cronet 接口交叉核对，但没有证据表明所有媒体请求都交给 Cronet |

这里有个容易看错的数字。Feed 规则的 `act_priority` 为 1000，这一项没有 `set_req_priority`，而文件中其他规则单独出现了后者。因此不能把 1000 当成视频下载的网络优先级。类似地，文件里两个 DNS 超时字段的原值是 2 和 120，缺少单位和执行逻辑，无法比较谁先超时。

**架构判断。** 当一批 Feed 结果已经到达，B 滑向 C 不必天然伴随一次新的列表请求。此时最值得查的是 C 对应清晰度的可用字节、连接状态和解码准备。只看列表接口耗时会漏掉这些等待。

## 2. 媒体网络和播放器之间，能查到哪些真实接口？

这次把 `AwemeCore` 的每个相关导入符号与提供方的导出表逐一比对。来自 `libvcn` 的 77 项全部匹配，来自 `TTFFmpeg` 的 302 项也全部匹配。下面是**链接关系**，箭头指向符号提供方。

```text
AwemeCore
  ├── libvcn      连接复用判断、HTTP 范围响应解析、异步读取
  ├── TTFFmpeg    协议注册、下载偏移、解复用、解码接口
  └── VideoToolbox 系统解码会话接口，弱导入
```

| 提供方 | 核到的符号，部分省去 C++ 参数 | 对起播有何意义 |
| --- | --- | --- |
| libvcn | `VCNSocketInfo::isAllowReuse`、`compareByIdleStartTAndUsedState` | 有判断连接能否复用、比较空闲时间及使用状态的接口。若连接仍可用，可减少重新建连的等待 |
| libvcn | `vcnConfigSetCronetEngine`、`vcn_url_socket_tcp_connect`、`vcn_url_socket_ssl_connect` | 同时存在配置 Cronet 引擎和建立连接的接口。选择条件未知 |
| libvcn | `httpParserParseContentRange`、`httpParserGetShortSeek`、`vcn_url_read_async` | 可以识别服务端返回的是哪一段数据，并有短距离定位及异步读接口 |
| TTFFmpeg | `tt_register_3rd_protocol`、`tt_register_dnsparser` | 存在注册外部协议和 DNS 解析器的接入点 |
| TTFFmpeg | `avio_get_download_offset`、`avio_read_partial`、`av_set_demux_buffer_cb` | 下载进度、局部读取和解复用缓冲有各自接口 |
| TTFFmpeg 与系统框架 | `av_read_frame`、`avcodec_send_packet`、`avcodec_receive_frame`、`VTDecompressionSessionDecodeFrame` | 收到数据后还涉及解复用、解码。某一条视频实际选用的解码路径未知 |

特别值得注意的是，两个媒体框架的导入表里没有查到彼此直接导入的符号。包里能证明 `AwemeCore` 同时依赖两方，无法画出“TTFFmpeg 必定直接调用 libvcn”的调用栈。注册接口让回调接入成为一种可能，但静态表没有给出回调的实际对象。

## 3. 当前播 B，下一条 C 准备到哪一步？

**包内证据。** `AWEPerformanceReversal.json` 里的 `video_feed_optimize_config` 把初次刷新后预加载、追加数据后预加载、完成后禁止取消、完成后禁止预加载分别列成四个字段。四项原值均为 0。另有 `bitrate_select_safe_rw = 1` 和独立的 `enable_player_range = 0`。这是名为 Reversal 的文件，无法直接当作线上生效值。尤其是存在范围响应解析接口，并不能证明首页每条视频都分段请求。

**公开方案。** 火山引擎在[首帧优化复盘](https://developer.volcengine.com/articles/7034471690427957262)里描述了连接复用、节点选择、预加载和预渲染的取舍。[点播成本复盘](https://developer.volcengine.com/articles/7316453205591162930)进一步解释了如何根据缓冲目标调整请求范围。结合这两篇资料，可以把同一次上滑拆成四种情况，具体命中哪一种需要运行记录。

| 切换到 C 时已经完成的工作 | 还需要等待什么 |
| --- | --- |
| 只有列表信息和封面 | 找到可用连接、拿到可解码数据、解码并显示 |
| 有可复用连接，尚无 C 的数据 | 仍要等请求响应和媒体字节，但可能省掉新建连接 |
| 已缓存 C 的开头，覆盖所选版本的起播所需数据 | 仍需处理媒体结构、解码和显示。若只缓存了另一档清晰度，未必能直接用 |
| 已经解码并准备好第一帧 | 切换时可优先显示，后续仍取决于缓冲是否足够 |

按字节分段的价值在于控制“多拿多少”。例如 C 只预取了开头，用户立即跳到 D，就有机会不再发起 C 的后续请求。如果用户停在 C，可以接着补齐后面的范围。分得太细会增加等待下一次响应的机会，分得太粗又可能在快划时下载大量看不到的内容。[HTTP 对 Content-Range 的定义](https://www.rfc-editor.org/rfc/rfc9110.html#section-14.4)说明它描述的是响应范围。实际是否分段、分多大，需要看请求与响应。

## 4. 为什么弱网下多预取一条，反而可能让当前视频卡住？

用一个简化算例看带宽争抢。以下数字均为假设，忽略协议开销、码率波动和解码延迟。

B 的码率为 2.4 Mbps，已经缓存了可播的 1.2 秒，网络总吞吐为 3 Mbps。C 要提前取 384 KiB。

| 分配方式 | B 的缓冲每秒变化 | C 拿到这段数据的时间 |
| --- | ---: | ---: |
| B 独占 3 Mbps | 增加 0.25 秒 | 暂不取 C |
| B 占 2.4 Mbps，C 占 0.6 Mbps | 保持不变 | 约 5.24 秒 |
| B、C 各占 1.5 Mbps | 减少 0.375 秒 | 约 2.10 秒 |

计算方法是用 B 实得吞吐除以 B 的媒体码率，再减去每秒正常播放消耗的 1 秒。最后一种分配持续 2.10 秒后，B 的缓冲只剩约 0.41 秒。若 C 的任务到此停止，B 可以恢复。如果继续以同样的比例预取其他视频，B 的初始缓冲会在约 3.2 秒时耗尽。

这解释了为什么要同时看**当前还够播几秒、最近网络能给多少、下一条准备到什么程度**。如果 B 已经完整缓存在本地，抢带宽的矛盾就小得多。如果刚切到 C 就遇到吞吐下降，优先补 C 比继续给 D 下载更有价值。降一档码率也能减轻压力，但要考虑新档位能否利用现有缓存以及切换代价。

## 5. 怎样识别究竟是哪一段慢？

包内压缩字典 `AWETrackerAssets-zstd.bundle/vdouyin_20260721.dict` 有以下词项。[字节偏移](../evidence/network-41.7.0.json)可供复核。字典混有多个平台、直播和点播的片段，无法用来证明这些字段同时出现在 iOS 推荐页的某一次播放中。

| 观察到的现象 | 包内词项 | 应优先验证的假设 |
| --- | --- | --- |
| 第一条慢，后面快 | `dns_reuse`、`socket_reuse`、`first_range_speed` | 首次建连耗时，还是第一段传输慢？ |
| 慢滑快，连续快划慢 | `feed_preload_task_statistics`、`startup_cache`、`startup_buf_dur_nonpreloaded_max` | 停留时间是否足够让候选视频命中起播缓存？ |
| 首帧快，紧接着卡住 | `st_remaining_buf_dur`、`rebuf_dur_max`、`short_speed`、`long_speed` | 短期吞吐是否下降，缓冲是否被迅速耗尽？ |
| 数据下载很快，画面仍慢 | `first_video_frame_decode_end`、`first_frame_render_end` | 解码前等待与解码后显示各占多少？ |
| 同样的网络，有时更糊 | `bitrate_select_records`、`bandwidth_danger_factor` | 是否选择了不同档位？缺少算法和阈值，不能从词项推算降档条件 |

字典还出现 `quic_protocol_downgraded` 和 `quic_fallback_reason`。它们不足以证明抖音首页视频默认使用 QUIC，也不能算出降级比例。

**本次判断。** 在包内证据中，最扎实的是 Feed 请求调度规则、媒体连接复用判断、范围响应解析和播放器读数据的接口。结合公开方案，最能解释“滑到就播”的机制是让下一条所需的部分工作与当前播放重叠，同时保护当前视频的缓冲。要量化实际收益，需要在同一条视频上对齐选中时刻、已缓存范围、首个可解码数据到达、首帧显示和首次卡顿。直接把 DNS、下载、解码各段总时长相加会把切页前已完成的工作也算进用户等待。

## 在本机复核

在有权分析的同一构建解包目录 `Payload/Aweme.app` 内执行。第一条看引用方，接下来两条看提供方。对照符号名即可，导入序号与导出偏移含义不同。

```sh
xcrun dyld_info -imports Frameworks/AwemeCore.framework/AwemeCore | grep -E 'isAllowReuse|httpParserParseContentRange|vcn_url_read_async|avio_get_download_offset|tt_register_3rd_protocol'
xcrun dyld_info -exports Frameworks/libvcn.framework/libvcn | grep -E 'isAllowReuse|httpParserParseContentRange|vcn_url_read_async'
xcrun dyld_info -exports Frameworks/TTFFmpeg.framework/TTFFmpeg | grep -E 'avio_get_download_offset|tt_register_3rd_protocol'
```

[上一章 · 从 IPA 查首页滑动](feed-ipa-41.7.0.md) · [网络与播放证据](../evidence/network-41.7.0.json) · [下一章 · 视频预加载策略与两个 Demo](preload-41.7.0.md) · [返回目录](../README.md)
