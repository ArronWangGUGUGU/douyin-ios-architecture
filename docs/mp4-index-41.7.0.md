# 44 · MP4 首帧定位，播放器要先读哪几段字节？

[打开 MP4Explorer 独立工程](../examples/MP4Explorer/README.md) · [看模拟器录屏](../examples/MP4Explorer/Results/demo.mp4)

拿到文件头后，最先要回答的是视频轨在哪里、从哪个样本开始解码、该样本占用哪些字节。为了拆开这三个问题，这次用[海浪样片](../examples/FeedPager/App/Media/9701049.mp4)做两次只改封装的实验，保留每一包视频数据。

## 抖音包里能追到哪些读取接口

[41.7.0（417015）的十个导入](../evidence/mp4-index-41.7.0.json)全部由 AwemeCore 指向 TTFFmpeg，均在提供方导出表找到同名记录。按要解决的问题分组，avformat_open_input、avformat_find_stream_info 处理输入与流信息，avio_size、avio_seek 和两种大端整数读取入口提供字节访问，av_index_search_timestamp、av_seek_frame、avformat_seek_file 涉及时间定位。还单独看到了 av_read_fragment_info。

压缩字典中 moov_pos 首次出现在偏移 102033。这个名称提示可以关注索引布局，无法推导初始请求大小或真实测量值。分片流、普通 MP4、直播都可能走不同路径。下面只处理单视频轨、非碎片化 MP4。

## 从文件起点走到第一个样本

[解析器](../examples/Architecture/MP4Index.py)从父容器边界逐个读取长度和类型。普通头部占 8 字节，长度字段为 1 时继续读 64 位长度，为 0 时延伸到当前父容器末尾。若声明长度小于头部或越过父容器，立即拒绝。直接在整个文件中搜索四个字母 moov 会误认媒体载荷里的普通字节。

原文件的顶层布局如下。所有区间统一用左闭右开，单位为字节。

| 盒子 | 起点 | 长度 | 下一位置 |
| --- | ---: | ---: | ---: |
| ftyp | 0 | 32 | 32 |
| moov | 32 | 3,590 | 3,622 |
| free | 3,622 | 8 | 3,630 |
| mdat | 3,630 | 2,287,536 | 2,291,166 |

沿 moov → trak → mdia → minf → [stbl 样本表](https://developer.apple.com/documentation/quicktime-file-format/sample_table_atom) 下钻。mdat 里没有供本实验直接查表的帧目录。

1. [stss 同步样本表](https://developer.apple.com/documentation/quicktime-file-format/sync_sample_atom)仅列出 1，样本编号从 1 开始。整段 9 秒视频虽然有 225 帧，索引只标出一个同步样本。
2. [stsc 表](https://developer.apple.com/documentation/quicktime-file-format/sample-to-chunk_atom)按块编号划分区间。这个样本恰有 3 块，每块依次包含 114、92、19 个样本。第 115 个样本是第二块的第一个，不能把样本号直接当块号。
3. stco 或 co64 提供块的绝对文件偏移。块内第 k 个样本的位置等于块起点加上它前面各样本的长度。stsz 有固定长度时可以直接乘，否则逐项累加。
4. 第一块起点 3,638，第一个样本长 45,547。它占用 [3638, 49185)，写成 HTTP Range 应是 `bytes=3638-49184`。若错误地让尾端等于 49185，就会多读一个字节。

## 为什么时间也要查两张表

stts 以重复次数和时间增量表示解码时间，ctts 记录显示偏移。脚本先展开两张表，再用 ffprobe 第一包的 DTS 标定整条轨道的常数偏移。这个样本的时间基是 1/12800 秒，标定值为 −1024。首个显示偏移为 +1024，两者相抵，第一包 PTS 为 0。

这一步只用首个 DTS 对齐，后续所有包的 DTS 与 PTS 都逐项核对。它没有完整解析编辑列表。若剪辑文件含多个不连续时间段，不能假设一次平移足够。关于解码和显示的顺序差异，参见[第 29 章](av-sync-41.7.0.md)。

## 把同样的数据放到文件尾索引结构中

```sh
python3 examples/Architecture/MP4Index.py
```

运行需要 ffmpeg 与 ffprobe。脚本生成普通重封装与 faststart 两份副本，检查每个样本的偏移、长度、同步标记、时间戳和原始载荷，另用短头和越界长度做负例。

| 本机产物 | moov 起点 | 首个视频样本起点 | 读取前 65,536 字节 |
| --- | ---: | ---: | --- |
| 原文件 | 32 | 3,638 | 完整索引与首个样本都在 |
| 普通重封装 | 2,287,576 | 48 | 首个样本在，完整索引缺失 |
| faststart | 32 | 3,638 | 两者都在 |

三份文件的 225 个视频样本逐包内容一致。对普通重封装，若传输层允许范围读取，可以跳到文件尾补索引，无需顺序下载整个文件。取得第一个同步样本也只说明能开始尝试解码，参数集、帧重排、显示提交仍可能延后真正出画。
