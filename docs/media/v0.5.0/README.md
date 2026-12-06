# 知页 v0.5.0 宣传素材

共 9 张 PNG：2 张黑白纸感海报，7 张 1264×1680 真实设备截图。海报由内置 imagegen 生成，已明确标注概念/功能示意；真实截图保持原始像素，没有AI重绘或修改界面。

## 推荐发布顺序

1. [poster-release.png](poster-release.png)：首图，介绍知页与开源版本。
2. [screenshot-reading.png](screenshot-reading.png)：阅读理解卡，展示作者观点与论证过程。
3. [screenshot-concepts.png](screenshot-concepts.png)：概念总结卡，展示术语含义与原文引用。
4. [screenshot-tools.png](screenshot-tools.png)：三项功能入口。
5. [screenshot-range.png](screenshot-range.png)：自行勾选分析范围。
6. [screenshot-graph-full.png](screenshot-graph-full.png)：完整关系图。
7. [screenshot-graph-step.png](screenshot-graph-step.png)：同一张图的第 2/5 步，与上一张对照。
8. [poster-logic.png](poster-logic.png)：说明整体展示与逐步展开的特点。

[screenshot-graph-alternate.png](screenshot-graph-alternate.png) 是另一份实际结果，可作为独立展示；它与逐步展开截图不是同一份结果，不要组成前后对照。

## 可直接用的配文

我把自己的阅读助手「知页」做成了 KOReader / 月读插件，v0.5.0 已经开源。

在阅读时选一段文字，或者从目录勾选章节，就能使用阅读理解、概念总结和逻辑图。逻辑图放在同一张画布里，既能看全局，也能固定位置逐步展开，再点节点查看原文。自己的想法可以保存在本地阅读卡，并导出 Markdown。

黑白界面，面向墨水屏设计。需要 Moon 0.8.10 或更新版本。AI 内容作为阅读参考，请对照原文；模型调用费用以你配置的服务商为准。

仓库：https://github.com/YanMu-666/zhiye.koplugin
下载：https://github.com/YanMu-666/zhiye.koplugin/releases/tag/v0.5.0

## 截图来源与版本

`screenshot-reading.png`、`screenshot-concepts.png` 和 `screenshot-graph-alternate.png` 于2026-12-06新截取，其余4张为此前设备验证时留下的真实运行截图；相关功能界面沿用于0.5.0。`screenshot-graph-full.png` 与 `screenshot-graph-step.png` 是同一份已生成结果的全图和逐步展开状态。截图中可见《稀缺》相关的AI解读示例，不代表书籍作者或出版方背书。没有为宣传重新调用AI生成分析结果，也没有改动阅读卡。

本素材随知页 v0.5.0 在 GitHub 公开。生成提示词见 [PROMPTS.md](PROMPTS.md)，图片尺寸与 SHA-256 见 [manifest.json](manifest.json)。宣传素材包不是插件安装包。

## 图片预览

### 阅读理解卡

![阅读理解卡](screenshot-reading.png)

### 概念总结卡

![概念总结卡](screenshot-concepts.png)

### 发布封面（概念宣传图）

![发布封面（概念宣传图）](poster-release.png)

### 阅读工具入口

![阅读工具入口](screenshot-tools.png)

### 章节多选

![章节多选](screenshot-range.png)

### 完整逻辑图

![完整逻辑图](screenshot-graph-full.png)

### 固定位置逐步展开

![固定位置逐步展开](screenshot-graph-step.png)

### 另一份逻辑图示例

![另一份逻辑图示例](screenshot-graph-alternate.png)

### 逐步逻辑图海报（功能示意）

![逐步逻辑图海报（功能示意）](poster-logic.png)
