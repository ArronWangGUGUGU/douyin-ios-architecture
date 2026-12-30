# 27 · 编译优化与二进制组件管理，改一行代码要重编谁？

搜索框架依赖 AwemeCore。核心库改了播放器内部的一个常量，搜索界面需要重编吗？再把同一个常量移到公共头文件里，答案可能就变了。先看这份安装包能告诉我们什么，再用可控工程测一次。

## 同一份 IPA 中有几种构建记录

[41.7.0 构建 417015 的 30 份 Mach-O 摘要](../evidence/build-41.7.0.json)显示，19 个文件使用 LC_BUILD_VERSION，另外 11 个使用 LC_VERSION_MIN_IPHONEOS。只搜前一种命令会漏掉 TTFFmpeg 等文件。归一化两类记录后共看到 8 种 SDK 版本，13 个文件同时标记最低系统 15.0 和 SDK 27.0。

| 文件 | 最低系统 | SDK | __swift5_types 段内节大小，字节 |
| --- | ---: | ---: | ---: |
| Aweme | 15.0 | 27.0 | 100 |
| AwemeCore | 15.0 | 27.0 | 135,800 |
| AWESearchFramework | 15.0 | 27.0 | 196 |
| AWEExtensionsFramework | 15.0 | 27.0 | 696 |
| RTCLive | 12.0 | 17.4 | 未找到 |
| TTFFmpeg | 9.0 | 17.2 | 未找到 |

21 个框架都有 LC_ID_DYLIB 安装名，7 个文件能读到 __swift5_types 节。这个节的大小不能直接换算成 Swift 源码占比、编译耗时或业务类总数。安装名标识动态库，无法说明它是现场源码编译还是取自构建缓存。各库的最低系统版本也不能降低主 App 的系统要求。

在同一构建解包后的 Aweme.app 目录，可以抽查两种格式。搜索框架的节大小为十六进制 c4，即 196。

```sh
for name in AWESearchFramework TTFFmpeg; do
  xcrun otool -l "Frameworks/$name.framework/$name" |
    grep -A6 -E 'cmd LC_(BUILD_VERSION|VERSION_MIN_IPHONEOS|ID_DYLIB)|sectname __swift5_types'
done
```

## 让编译器自己列出依赖

[本地实验](../examples/Architecture/IncrementalBuild.py)在 macOS 临时目录创建一个 C 静态库和两个调用方。用 Clang 的 `-MMD` 生成头文件依赖，再交给 Make 并发构建。每条编译、归档、链接命令成功后都会留下标记，脚本核对完整集合并运行生成的程序。没有使用抖音的构建系统。

* play.c 同时包含 private.h 和 play.h，函数返回私有常量 COST。
* search.c 与 feed.c 只包含 play.h，各自返回 `play() + EXTRA`。EXTRA 是公共头里的宏。
* main.c 只调用两个业务入口并输出结果之和，不直接包含 play.h。

```sh
python3 examples/Architecture/IncrementalBuild.py
```

| 本机执行的变化 | 重新编译的文件 | 其他客户端动作 | 输出 |
| --- | --- | --- | ---: |
| 干净构建 | main、search、feed、play | 归档、链接 | 8 |
| 无变化 | 无 | 无 | 8 |
| 私有 COST 从 3 改为 5 | play | 归档、链接 | 12 |
| 公共 EXTRA 从 1 改为 2 | play、search、feed | 归档、链接 | 14 |
| 换成返回 6 的兼容预编译库 | 无 | 链接 | 16 |
| 再次无变化 | 无 | 无 | 16 |

第三次变更发生在独立的供应方目录，供应方确实编译并归档了新库。客户端接收兼容产物后只做重链接。把这部分工作移到供应方能减少客户端编译次数，同时增加产物管理成本。脚本刻意让文件修改时间有清晰先后，只统计执行过的构建动作，没有比较秒数。这里用静态库观察增量依赖，不能据此外推动态框架必需相同的重链接步骤。

## 给组件负责人一份可以验证的改动方案

若播放策略频繁变化，可以先把不需要暴露给调用方的实现细节移出公共头。再用真实工程的编译记录检查搜索和 Feed 是否还在重复编译。公共宏已被编进调用方，若只替换库，旧调用方仍可能带着旧值。模块化也不能消除真实依赖，参见 [Apple 对 Xcode 构建依赖与并行度的说明](https://developer.apple.com/videos/play/wwdc2022/110364/)。

分发预编译组件时，建议同时记录接口版本、架构、平台与最低系统、工具链、构建选项、产物摘要和配套符号身份。复用前验证输入兼容，发布后能依据[第 26 章的 UUID](stability-41.7.0.md)找回对应符号。第 16 章的[导入矩阵](components-41.7.0.md)适合缩小行为回归范围，实际重编范围应以构建系统的输入依赖为准。
