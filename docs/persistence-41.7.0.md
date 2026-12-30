# 18 · 本地持久化，为什么刷新后下一页多了一条旧记录？

[第 12 章](interaction-41.7.0.md)处理消息乱序。即使每条消息只写一次，列表也可能重复。要解释它，得同时看写入路径、读事务何时开始，以及第二页从哪里继续。

## 从二进制分清两种线索

对 41.7.0（417015）的 30 个二进制，按导入名精确匹配 `_OBJC_CLASS_$_MMKV` 和前缀 `_sqlite3_`。[逐文件计数及来源](../evidence/persistence-41.7.0.json)里只有两行命中。

* AWESearchFramework 从 AwemeCore 引用了 MMKV 类，导出偏移为 `0x3B5D3A70`。[MMKV 公开实现](https://github.com/Tencent/MMKV)描述了 mmap 和键值编码。这里看不到搜索历史、播放位置或配置究竟哪些落在这个类里。
* AWEExtensionsFramework 向 libsqlite3 导入 59 个名称。能串出 `open_v2 → prepare_v2 → bind_* → step → column_* → reset/finalize` 的接口集合。还看得到 `busy_handler`、`interrupt` 和 `wal_checkpoint_v2`。这些分别提供处理锁竞争、打断查询和做检查点的可能性，无法证明哪个扩展执行了这条链或启用了 WAL。

AwemeCore 本身没有匹配到这组 SQLite 导入。静态编入、经其他库间接访问以及不同存储实现都可能产生这样的结果。不能把扩展库的观察直接搬到主 App，也无法推出两个进程打开了同一路径。

## 用两个连接复现一次刷新

[实验](../examples/Architecture/Persistence.py)在临时目录建库，一条连接写入，另一条读取。每行只保留账号、ID、排序时间。假设排序时间稳定，ID 在账号内唯一且非空，按时间再按 ID 倒序排列。另一个账号插入时间更新的记录，检查查询有没有串号。

```sh
python3 examples/Architecture/Persistence.py
```

本机 SQLite 3.51.0 的第一次读取拿到 8、7。写端随后在头部插入 9 并提交。读端在原事务内仍然看到 8、7，结束事务后重读变成 9、8。这和 [WAL 快照隔离](https://www.sqlite.org/isolation.html)一致。收到刷新通知后若在原事务里查，仍会读到旧值。

此时列表依次为 `9@100, 8@99, 7@98, 6@98, 5@97`。用户手上第一页的末项是 `7@98`。用三个独立查询取第二页，结果如下。

| 下一页条件 | 本机返回的 ID | 为什么 |
| --- | --- | --- |
| OFFSET 2 | 7、6 | 插入导致旧边界后移，又展示了 7 |
| stamp < 98 | 5 | 6 和 7 同时到达，被时间条件误删 |
| (stamp, id) < (98, 7) | 6、5 | 在时间相等时继续比较 ID |

```sql
CREATE INDEX timeline ON item(account, stamp DESC, id DESC);
SELECT id, stamp FROM item
 WHERE account = ? AND (stamp,id) < (?,?)
 ORDER BY stamp DESC, id DESC LIMIT 2;
```

[行值比较](https://www.sqlite.org/rowvalue.html)让索引顺序与页边界一致。实测查询计划出现 `SEARCH item USING COVERING INDEX timeline`。只选两个索引列时可以由索引覆盖，若再取消息正文，需重新看计划。小样本没有测出线上耗时收益。

## 把上一页的数据改一下

最后把已显示的 8 从时间 99 改到 96。越过第二页末尾的 `5@97` 后，第三页又出现了 8。复合游标解决了同时间并列，依然依赖排序键稳定。业务若按最后互动时间重排，应该选择稳定的分页序号，或在刷新时替换旧窗口，并按实体 ID 合并变更。单纯保存“上次翻到哪一页”无法修复这种错位。
