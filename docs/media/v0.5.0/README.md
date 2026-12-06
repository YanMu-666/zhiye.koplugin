# 知页 v0.5.0 宣传素材

共 7 张 PNG：2 张黑白纸感海报，5 张 1264×1680 真实设备截图。海报由内置 imagegen 生成，已明确标注概念/功能示意；真实截图保持原始像素，没有AI重绘或修改界面。

## 推荐发布顺序

1. [poster-release.png](poster-release.png)：首图，介绍知页与开源版本。
2. [screenshot-tools.png](screenshot-tools.png)：展示阅读理解、概念总结、逻辑图入口。
3. [screenshot-range.png](screenshot-range.png)：展示自行勾选分析范围。
4. [screenshot-graph-full.png](screenshot-graph-full.png)：先看完整关系图。
5. [screenshot-graph-step.png](screenshot-graph-step.png)：同一张图的第 2/5 步，与上一张对照。
6. [poster-logic.png](poster-logic.png)：说明整体展示与逐步展开的特点。

[screenshot-graph-alternate.png](screenshot-graph-alternate.png) 是2026-12-06采集的另一份实际结果，可替换第4张作为独立展示；它与 `screenshot-graph-step.png` 不是同一份结果，不要组成前后对照。

## 可直接用的配文

我把自己的阅读助手「知页」做成了 KOReader / 月读插件，v0.5.0 已经开源。

在阅读时选一段文字，或者从目录勾选章节，就能使用阅读理解、概念总结和逻辑图。逻辑图放在同一张画布里，既能看全局，也能固定位置逐步展开，再点节点查看原文。自己的想法可以保存在本地阅读卡，并导出 Markdown。

黑白界面，面向墨水屏设计。需要 Moon 0.8.10 或更新版本。AI 内容作为阅读参考，请对照原文；模型调用费用以你配置的服务商为准。

仓库：https://github.com/YanMu-666/zhiye.koplugin
下载：https://github.com/YanMu-666/zhiye.koplugin/releases/tag/v0.5.0

## 截图来源与版本

`screenshot-graph-alternate.png` 于2026-12-06新截取，其余4张为此前设备验证时留下的真实运行截图；相关功能界面沿用于0.5.0。`screenshot-graph-full.png` 与 `screenshot-graph-step.png` 是同一份已生成结果的全图和逐步展开状态。截图中可见《稀缺》相关的AI解读示例，不代表书籍作者或出版方背书。没有为宣传重新调用AI生成分析结果，也没有改动阅读卡。

本素材随知页 v0.5.0 在 GitHub 公开。生成提示词见 [PROMPTS.md](PROMPTS.md)，图片尺寸与 SHA-256 见 [manifest.json](manifest.json)。宣传素材包不是插件安装包。

## 图片预览

### poster-release.png

![知页宣传素材](poster-release.png)

### poster-logic.png

![知页宣传素材](poster-logic.png)

### screenshot-graph-alternate.png

![知页宣传素材](screenshot-graph-alternate.png)

### screenshot-graph-full.png

![知页宣传素材](screenshot-graph-full.png)

### screenshot-graph-step.png

![知页宣传素材](screenshot-graph-step.png)

### screenshot-range.png

![知页宣传素材](screenshot-range.png)

### screenshot-tools.png

![知页宣传素材](screenshot-tools.png)
