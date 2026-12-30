# 33 · 电商与本地生活，同一个 product_id 能复用到哪一层？

直播间、搜索结果和门店服务按钮都能遇到商品标识。假设用户从同一团购商品的北店切到南店，又切回北店。南店已打烊，北店仍营业。卡片如果只拿商品号查缓存，很容易把正确的信息展示在错误的门店。

## 从包内映射查同一个字段

在 41.7.0 构建 417015 中，逐个读取 AWEBaseModel.bundle 中的四份模型资源，检查属性对应的 keyPath。[证据文件](../evidence/commerce-41.7.0.json)保存了路径、文件摘要及所选映射。

| 模型 | 属性 | keyPath |
| --- | --- | --- |
| AWELiveAnnouncementProductInfo | productId | product_id |
| AWESearchLiveGoodModel | productID | product_id |
| AWEPOIServiceButtonModel | productID | product_id |
| AWEPOIDouDiscountItemCard | poiID | poi_id |

前三份模型在字段名上有交集，属性拼写却有 Id 和 ID 两种。第四份保留地点标识。这里无法确认三个场景共享同一个商品编号空间、价格、库存或交易系统。相同 keyPath 只说明这几份映射能按相同键取值。

## 再沿搜索框架查业务边界

搜索模块对 AwemeCore 的 21 个选定引用可以按三组理解。

1. **卡片上下文**。NearbyC2Feed 前缀下面能分别找到 CardType、PoiId、ProductId、RoomId。结合上表，建模时有理由分开保存地点、商品和房间。并未证明每张卡同时携带这四个值。
2. **结果分类**。三个 Ecom 结果名分别涉及内容、即时和直播，六个 LifeService 结果名涉及美食、酒店、直播、游玩、旅游和视频。仅凭名字无法确定分类是否互斥。
3. **展示和预取**。引用中同时出现 `AWESearchLifeServiceVideoPlayRule`、`AWESearchPOIFilterPatchModel`、`BDXBridgeGetPoiPatchDataMethodResultModel` 等，适合继续查视频播放规则和筛选更新。尚无证据证明它们通过同一个桥接方法协作。

另对四个类对象核对了父类字段。AWEEcomSearchViewModel、AWEEcomSearchSugLynxCellDataProvider、AWEPOIPrefetchModel、AWESearchPreLayoutProductCache 均直接继承 NSObject。能排除它们本身就是 UIKit 列表单元的猜测，实际渲染入口和对象持有关系仍待确认。模板加载机制可对照[第 13 章](lynx-41.7.0.md)。

## 离线回放一次门店切换

[实验](../examples/Architecture/Commerce.py)从上表的 keyPath 构造四份合成展示上下文。商品字符串统一取 `007`，房间、查询、门店标识由脚本指定。只用商品号会合并成一个键，改用场景、商品号与当前上下文的组合后，得到四个独立键。

| 操作 | 回放结果 |
| --- | --- |
| 搜索和直播分别绑定同一商品号 | 两份展示状态独立 |
| 先绑定北店，切到南店后收到“已打烊” | 仅写南店 |
| 再切回北店，第一次北店请求携带版本 9 才到 | 绑定代次已变，拒绝旧回调 |
| 当前北店请求先返回版本 2，再返回版本 1 | 保留版本 2 的“营业中”，南店仍是“已打烊” |
| 地点缺失、空字符串或数字 0 | 按本实验的非空字符串约定拒绝，不写入公共空键 |

只比较当前门店无法识别北店 → 南店 → 北店的旧回调。只比较数字版本也不行，因为版本号可能来自不同请求上下文。脚本先校验绑定令牌，再在同一上下文内比较修订号。实验没有接入实际门店或交易接口，状态、版本及标识类型均为教学设定。

```sh
python3 examples/Architecture/Commerce.py
# 可选，使用同构建的本地原包，再核对四份文件的摘要和字段
python3 examples/Architecture/Commerce.py .local/Douyin.ipa
```

可以考虑共享按内容版本标识的图片等静态资源。门店状态、可用券与成交条件则要先确认各自的适用范围和时效。即使图片完全一致，用户看到的也可能是两份不同的交易条件。
