# 08 · 搜索结果里的视频，和首页共享了什么？

查预渲染时有个意外发现。搜索模块不但引用了播放器和预加载器，还引用了 Feed 单元管理、评论面板参数、直播流地址和 Lynx 视图。沿着这些类型看，可以把首页播放研究扩展到其他场景。

## 同一份搜索框架，两个问题得出两组数字

在抖音 iOS 41.7.0 构建 417015 中，[加载命令摘要](../evidence/aweme-41.7.0.json)显示搜索框架直接链接了 **11 个随包框架**。但按 [dyld 导入来源统计](../evidence/search-41.7.0.json)，只在其中 **1 个**框架名下找到了明确归属的导入符号。

| 观察对象 | 结果 | 解释 |
| --- | ---: | --- |
| 搜索框架中声明加载的随包框架 | 11 | 包括 AwemeCore、TTFFmpeg、StreamCore、libvcn 等 |
| 标为来自 AwemeCore 的不同导入名 | 2,897 | 按完整名称反查，全部匹配 AwemeCore 的导出 |
| 上述名称中以 `_OBJC_CLASS_$_` 开头的类符号 | 1,137 | 不计元类、函数或常量 |
| 明确标为来自其余 10 个随包框架的导入名 | 各 0 | 仅表示这张导入表中没有以这些框架为来源的条目 |

因此，仅凭搜索框架链接了 TTFFmpeg，不能断定结果卡片自行调用 FFmpeg 解码。反过来，也不能据此建议删除这十条链接。框架加载时的初始化、间接使用或运行时查找，都需要另外验证。统计排除了系统库，不能理解为搜索模块只调用了 AwemeCore。

## 从一次搜索到打开视频

假设你搜到一条视频，点击结果、打开评论、回到列表。逐步核对哪些类型跨了模块边界。

| 要追的问题 | 搜索框架向核心库引用的类型 | 能区分不同实现的下一项观察 |
| --- | --- | --- |
| 谁承接搜索场景下的播放？ | `AWEDPlayerSearchSceneManager`、`AWEDPlayerFeedPlayerViewController`、`AWEPlayVideoStatusChecker` | 从卡片进详情，实例、播放位置和播放源 ID 分别是否连续 |
| 回退时谁保留列表位置和评论状态？ | `AWEModernFeedCellManager`、`AWECommentPanelParams` | 列表插入新结果后，能否仍定位原作品，评论计数是否同步 |
| 同屏结果怎样混排？ | `LynxView`、`LynxTemplateData`、`AWELiveStreamURLModel` | 分别观察模板卡片、原生视频、直播预览的挂载和回收时点 |
| 搜索如何把上下文交给创作入口？ | `APCDTOCameraComposer`、`APCDTOPublishComposer` | 记录跨页面传递的数据及取消返回时的状态恢复 |

表中列的是同一模块的引用关系，各行没有被证明处于同一条调用链。视频从相同进度继续播放，也可能是新播放器按记录的时间重新定位。验证复用时，应同时追踪源 ID、播放器实例和图层。可先在[预渲染实验](prerender-41.7.0.md)中观察这三者怎样变化。

**架构判断。** 独立交付搜索框架与共享大量核心类型可以同时成立。这样有机会复用跨场景的播放能力，但核心接口调整时要关注搜索入口。评估影响应按变化的类型挑回归用例。例如播放器配置变动，先看搜索预览、进入详情和回退。纯评论面板参数变动，则先核对入口和回写。符号数无法直接量化运行成本或改动风险。

## 复核这组数字

在同一构建解包后的 `Payload/Aweme.app` 目录运行。脚本只读取导入导出名称。声明依赖另见[第 01 章](ipa-41.7.0.md)。

```sh
python3 - <<'PY'
import re
import subprocess

def symbols(name, mode):
    path = f'Frameworks/{name}.framework/{name}'
    text = subprocess.check_output(['xcrun', 'dyld_info', mode, path], text=True)
    return re.findall(r'^\s+0x\w+\s+(\S+)(.*)$', text, re.M)

imports = symbols('AWESearchFramework', '-imports')
core = {s for s, source in imports if '(from AwemeCore)' in source}
exports = {s for s, _ in symbols('AwemeCore', '-exports')}
classes = {s for s in core if s.startswith('_OBJC_CLASS_$_')}
print(len(core), len(core & exports), len(classes))
for name in ('Player', 'Feed', 'Lynx', 'Video', 'Comment', 'Camera', 'Live', 'Publish'):
    print(name, sum(name in s for s in classes))
PY
```

按类名片段区分大小写统计，得到 Player 20、Feed 34、Lynx 32、Video 41、Comment 25、Camera 5、Live 14、Publish 4。一个类名可同时含多个片段，不能相加当成模块数量。

[上一章 · 首帧预渲染](prerender-41.7.0.md) · [原始数字与选取的符号](../evidence/search-41.7.0.json) · [下一章 · 冷启动到首条视频](startup-41.7.0.md) · [返回目录](../README.md)
