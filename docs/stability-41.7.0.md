# 26 · 崩溃监控，拿到一个地址，怎样知道该查哪次构建？

同一版 App 里，搜索框架和核心库都有可能出现在一条堆栈上。若只给符号服务一个版本号和一个地址，它连该先加载哪个文件都无法确定。

## 41.7.0 暴露了哪些线索

[构建 417015 的证据](../evidence/stability-41.7.0.json)分为业务引用、系统导入和镜像身份三部分。这里的镜像指进程中加载的可执行文件或动态库。

* 搜索模块从 AwemeCore 引入了 `AWESearchCustomCrashInfoHelper`、`AWESearchABTestServiceStabilityObjc`、`HMDUserExceptionTracker`、`HMDAppleBacktracesLog` 等类。业务异常、上下文与堆栈分别有对应的名称，不能把一次主动上报直接计为进程崩溃。
* AwemeCore 导入了 Foundation 未捕获异常处理器的读写接口、信号相关接口、Mach 异常端口接口以及 backtrace。它们可能服务于不同工具。仅凭链接记录看不出实际安装了哪些处理器、谁先接管或是否上报成功。
* 从 30 个 arm64 文件的 LC_UUID 读出 30 个不同值。即便框架随同一个安装包交付，也需要分别匹配调试符号。

| 镜像 | 此样本的 UUID |
| --- | --- |
| Aweme | `082F9395-BD54-347A-9648-4D57EC4DF7EA` |
| AWESearchFramework | `4BB2FCFB-2F17-318D-9938-E198B5101E2E` |
| AwemeCore | `C9A94C09-0D4E-3DEE-B133-6DBED33AE6F9` |

可在解包后的应用目录对单个文件运行 `xcrun dwarfdump --uuid Frameworks/AwemeCore.framework/AwemeCore` 复核。没有抖音对应的 dSYM 和原始崩溃报告，以上内容不能还原其内部源码行。

## 同名的 Card，谁能解释这次地址？

[本地实验](../examples/Architecture/Symbolicate.py)把同一份 C 源码编译两次，只改变一个计算常量。两个可执行文件都叫 Card，函数都叫 render_card，分别生成 dSYM。只运行第一份，从它自己的进程取得镜像加载基址和函数入口地址，正常退出。

```sh
python3 examples/Architecture/Symbolicate.py
```

| 输入 | 本地结果 |
| --- | --- |
| 路径缺失 | 返回 missing，保留未解析状态 |
| 第二份同名 dSYM | UUID 不匹配，脚本在调用 atos 之前拒绝 |
| 第一份 dSYM、正确架构与运行时基址 | `render_card (in Card) (card.c:3)` |

行号指向函数入口。这个实验没有触发崩溃，也没有验证真实设备上的异常拦截、报告持久化或上传。实际报告必须先由镜像地址范围确定归属，再校验架构与 UUID，最后把该镜像的加载地址及帧地址交给符号化工具。仅比较两个进程里的绝对地址会受到加载位置变化的影响。参见 [Apple 的符号化说明](https://developer.apple.com/documentation/xcode/adding-identifiable-symbol-names-to-a-crash-report)与[构建 UUID 排查](https://developer.apple.com/documentation/technotes/tn3178-checking-for-and-resolving-build-uuid-problems)。

## 如何判断一个版本是否更稳定

假设两个版本各有 100 次启动，均有 4 次崩溃。第一次发布 4 份都解析成功，第二次发布漏存了一份框架的 dSYM，只有 2 份解析成功。按已解析报告算，崩溃率会从 4% 降到 2%，变化实际来自符号覆盖率。

工程上应分别保存启动或会话分母、已知崩溃数、成功解析数和缺失符号的镜像清单。对未解析记录，可先按镜像 UUID、架构、相对偏移和异常类别临时归组，补齐符号后重新聚合。跨版本若地址变动，再按解析后的业务栈判断是否为同一问题。系统终止、卡死和主动上报也应各自保留口径，避免与[性能监控](apm-41.7.0.md)混算。
