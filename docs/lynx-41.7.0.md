# 13 · Lynx 搜索卡片从哪里拿到模板？

一次搜索可能同时出现原生播放器、动态卡片和跳转入口。调试一张空白卡片时，先确认客户端到底拿到了哪个文件，再看模板能否渲染。41.7.0 里有一个特别适合做对照的样本，同一个搜索转场渠道在两个资源包里各出现一次。

## 先找资源，再看引擎

[官方 iOS 集成示例](https://lynxjs.org/zh/guide/start/integrate-with-existing-apps?platform=ios)展示宿主为 LynxView 提供资源加载能力的方式。[模板加载接口](https://lynxjs.org/next/zh/api/lynx-native-api/lynx-view/load-template.html)说明模板可以连同相关加载信息传给视图。这能解释资源交付与界面渲染为何可以分开实现。具体到抖音，用搜索框架的导入名与核心库导出逐一核对，得到[这组对应关系](../evidence/lynx-41.7.0.json)。

| 检查点 | 41.7.0 名称 | 一张空白卡片要查什么 |
| --- | --- | --- |
| 资源选择 | `AWESearchGurdTool`、`AWEEcommerceSearchGeckoResourcesHelper` | 业务、资源命名空间、渠道、条目和包版本是否一致 |
| 取资源 | `LynxResourceRequest`、`BDXForestLynxResourceProvider` | 本次走内置、本地更新还是联网？实际返回了多少字节？ |
| 模板与数据 | `LynxView`、`LynxTemplateData`、`AWEEcomSearchSugLynxCellDataProvider` | 模板是否兼容当前引擎，数据是否仍属于这行结果？ |
| 交互与失败 | `AWELynxBridge`、`LynxErrorCodeLoadTemplate`、`LynxErrorCodeJavaScript` | 卡片未出画、脚本执行错误和点击无响应应分别定位 |

这是按职责整理的检查顺序。导入表无法证明每张卡片都经过这些类，更无法给出远端和内置包的优先级。

## 14 份清单中的两个反例

[第 01 章](ipa-41.7.0.md)检查了 StaticBuiltIn.bundle 的 93 份资源。这次遍历整个主包内所有 `gecko_internal_packages.json`，将每条清单键相对其目录解析，再读目标文件头，得到[完整盘点](../evidence/gecko-41.7.0.json)。

- 14 份清单、118 行、109 个不同的 channel。105 个目标是 Zstandard 文件头，11 个是 ZIP 文件头，2 个没有同路径文件。Gecko 也管理其他类型的资源，这 118 行不能当成 Lynx 页面数。
- 搜索的 `fe_lynx_main_user_card_vertical` 和动态资源的 `revenue_rank_list_douyin` 在全包均未找到清单所写的同名文件。后者在另一个目录有同渠道候选，包 ID 不同。现有证据不足以判断是否缺包、按需下载或有替代路径。

**第一组，同渠道，内容不同。** 对三组同时来自 StaticBuiltIn.bundle 和 AWESearch-Main.bundle 的同名渠道，将前者用 Zstandard 解压到内存中的 ZIP，再比较非目录成员的完整相对路径和解压后的 SHA-256。未运行任何模板。

| channel | 前者文件数 | 后者文件数 | 相同路径数 | 同路径且内容相同 |
| --- | ---: | ---: | ---: | ---: |
| fe_lynx_main_v2_normal | 19 | 6 | 0 | 0 |
| fe_lynx_main_search_transfer_v2 | 9 | 7 | 2 | 0 |
| morphling_high | 235 | 9 | 1 | 0 |

三组各自的两个条目都处于相同资源命名空间，包 ID 各异。即便命名空间和 channel 都相同，仍要知道选中了哪个包。仅凭 ID 大小也推不出线上优先级。

**第二组，不同命名空间，字节相同。** AWEEcomSearchImpl.bundle 中 `ec_search_slice_sug` 有 6 条声明，命名空间有 6 个，包 ID 只有 1 个。去掉外层压缩后六个 ZIP 均为 4,231 字节，SHA-256 一致，内部两个文件也分别一致。这里可以讨论磁盘内容去重，但各环境的版本选择和失效规则仍需独立。

## 复用时为什么只检查作品 ID 还不够？

假设搜索词从“咖啡”变成“咖啡机”，同一作品仍在第 2 行，模板却从普通卡片变为商品卡片。如果普通卡片的旧请求最后才结束，只按作品 ID 验证，它会误写新卡片。

一个教学实现可以在绑定时保存四项信息，分别是查询代次、行 ID、选定的包版本与入口路径。回调先核对四项。模板未变且只更新业务数据时沿用视图。模板换版时重新装载，失败后保留上一个兼容版本或原生占位，并限制重试。页面仍在展示旧版时不要删除它依赖的资源。此处是从样本推导的设计建议，未在抖音线上验证。

## 本地复核

从仓库根目录执行以下命令。[清单脚本](../examples/Architecture/GeckoInventory.py)使用标准库，只输出计数、格式和重复渠道，不导出资源密钥。第二条应无差异。

```sh
python3 examples/Architecture/GeckoInventory.py .local/Douyin.ipa > .local/gecko-check.json
diff -u evidence/gecko-41.7.0.json .local/gecko-check.json
```

[归档比较记录](../evidence/lynx-41.7.0.json)另列出解压外层之后的 ZIP 摘要和路径交集。清单扫描本身不解压这些内层归档。复核归档时须先统一压缩层级，直接比较一个 Zstandard 文件与另一个 ZIP 的摘要无法判断成员内容是否一致。

[上一章 · 互动同步](interaction-41.7.0.md) · [回到目录](../README.md)
