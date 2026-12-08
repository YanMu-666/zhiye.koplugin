# 知页 · KOReader / 月读阅读助手

[![CI](https://github.com/YanMu-666/zhiye.koplugin/actions/workflows/ci.yml/badge.svg)](https://github.com/YanMu-666/zhiye.koplugin/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/YanMu-666/zhiye.koplugin)](https://github.com/YanMu-666/zhiye.koplugin/releases/latest)

知页把原文、AI 参考和自己的理解放进本地阅读卡。为中文黑白墨水屏设计，提供阅读理解、概念总结与可逐步展开的逻辑图。

**当前版本：0.5.3。需要 KOReader ≥ 2026.07、月读 Moon ≥ 0.8.10。** 这是依赖月读的独立功能扩展，不提供书源或书籍。

## 界面与宣传图

<p><a href="docs/media/v0.5.0/poster-release.png"><img src="docs/media/v0.5.0/poster-release.png" width="360" alt="知页 v0.5.0 概念宣传海报"></a></p>

上方为概念宣传海报；下方为真实设备截图，未重绘界面。截图包含发布前设备验证时的留存画面，对应功能沿用于 0.5.0。

### 阅读理解与概念总结

阅读理解卡梳理作者观点与论证过程；概念卡保留作者在此处的含义及原文引用。以下两张于 2026-12-06 从设备上打开已有阅读卡后直接截图，没有重新生成分析结果。

| 阅读理解卡 | 概念总结卡 |
| --- | --- |
| ![阅读理解卡：作者说了什么、如何说明](docs/media/v0.5.0/screenshot-reading.png) | ![概念总结卡：概念含义与原文引用](docs/media/v0.5.0/screenshot-concepts.png) |

### 选择范围与逐步逻辑图

| 阅读工具入口 | 目录勾选分析范围 |
| --- | --- |
| ![阅读工具入口](docs/media/v0.5.0/screenshot-tools.png) | ![章节多选](docs/media/v0.5.0/screenshot-range.png) |

| 完整逻辑图 | 同一张图的逐步展开 |
| --- | --- |
| ![完整逻辑图](docs/media/v0.5.0/screenshot-graph-full.png) | ![固定位置逐步展开](docs/media/v0.5.0/screenshot-graph-step.png) |

[查看全部 9 张原图与配文](docs/media/v0.5.0/README.md) · [下载宣传素材包](https://github.com/YanMu-666/zhiye.koplugin/releases/download/v0.5.0/zhiye-media-v0.5.0.zip)（非插件安装包）

## 安装

1. 先安装 [KOReader](https://github.com/koreader/koreader) 和 [月读](https://moon.ankio.net/manual/start/install)。
2. 在 [Releases](https://github.com/YanMu-666/zhiye.koplugin/releases/latest) 下载 **`zhiye.koplugin-v0.5.3.zip`**。GitHub 自动生成的 Source code 压缩包不是安装包。
3. 解压后把 `zhiye.koplugin` 整个文件夹放进 KOReader 的 `plugins/`，与 `book.koplugin` 并列，然后重启 KOReader。
4. 在月读「阅读设置 → 阅读快捷面板」中启用「知页」。也可在 KOReader 主菜单打开「知页 · 阅读卡」，或在月读首页编辑中添加知页组件。

也可以在月读远程管理网页的「插件更新」里上传 Release zip。这个包符合 Moon 的单 `.koplugin` 目录安装格式；**GitHub 发布不代表已经被 Moon 插件市场收录**。

更新前保存当前阅读卡，再关闭 KOReader、替换插件目录并重新打开。卡片存放在独立数据目录，替换插件不会删除它们；完整备份请复制 `koreader/zhiye/`。

## 使用

打开书籍 → 阅读快捷面板 → **知页**：

- **分析范围**：在同一份目录勾选需要的章节，支持跨页和非连续多选；可预览，再点一次「使用所选 N 项」。默认当前目录项，三个功能共用所选原文快照。
- **阅读理解**：作者说了什么、如何说明、逻辑推广（AI 延伸）、一个理解自查问题。
- **概念总结**：提取作者在此处使用的关键概念，解释含义并附原文引用；不显示段落编号，也不要求表达立场。
- **逻辑图**：在一张黑白画布上呈现命题与关系。支持放大、缩小、拖动、查看原文，以及固定位置的逐步展开。实体翻页键可切换推导步骤。
- **我的阅读卡**：查找已保存的卡片，记录自己的理解，并导出 Markdown。

在书中长按选择文字 → **知页**，可以从选段开始；「更多」中也可以用同一选段生成概念或逻辑图。

### 图中的关系

「支持」表示一条理由指向结论；「分别支持」表示多条理由各自提供支持；「共同支持」表示前提需要合用。支持关系不自动构成充分证明。点节点或「关系」查看原文和推断说明。

主图默认显示推断以及因果、反驳、限定关系；点「补充」展开解释和相关连线。逐步展开及补充开关不会改变节点位置。长文字会让卡片增高，缩放时重新适配字号。

### 保存

生成结果和个人想法需要点 **保存** 才会持久化，关闭页面或重启前请先保存。生成或保存失败会显示错误原因，不覆盖已有卡片。更新并保存 AI 结果会保留旧结果历史。

- 卡片：`koreader/zhiye/cards/<id>.json`
- Markdown：「更多 → 导出 Markdown」，文件位于 `koreader/zhiye/exports/`
- 逻辑图导出包含 Mermaid；可在支持 Mermaid 的 Markdown 工具中查看。

这里的 `koreader/` 指 KOReader 的数据目录，实际位置随平台和安装方式变化。

## AI、费用与隐私

复用月读的 AI 设置，不内置密钥，不需要额外账号。只有用户点生成/重新生成时才发送所选文字；没有自动生成或后台 AI 轮询。所选书名、范围标题及原文会发送给你在月读配置的服务商，请按自己的使用权限选择材料。

**费用提示：** 逻辑图采用一次模型构建。如果月读使用官方 `api.deepseek.com` 的 `deepseek-flash`，逻辑图请求会临时改用 **`deepseek-v4-pro`**；它可能比 Flash 更贵，不会改写月读的全局配置。其它服务商或模型沿用月读设置。阅读理解和概念总结沿用配置模型。月读的网络兼容/截断重试仍可能增加请求次数和费用；本地校验失败不会再次请求模型。

每次生成后进行结构、范围和精确原文引用校验；这些检查不能证明 AI 的理解与逻辑判断正确。自己的想法和立场不由 AI 填写。

最近一份校验失败的响应和所选原文快照会保存在本机 `koreader/zhiye/diagnostics/last-generation.json`，最大 512 KiB，用于离线排查。这里不包含服务商设置、密钥、个人想法或卡片历史，但可能包含书籍原文，**反馈问题时请先脱敏，不要直接上传整份数据目录**。

## 兼容范围与限制

- 已在 Android ARM64、KOReader 2026.07.1、Moon 0.8.10 的黑白墨水屏上使用并检查；纯 Lua 无架构专用二进制，其他设备尚未逐一实测。
- 月读按章 HTML：优先使用缓存，缺少的所选章节交由现有书源获取，沿用已有账号权限，不购买章节或绕过访问限制。缺章时不分析残缺范围。
- 有精确目录边界的本地 EPUB 支持范围提取；PDF 或边界不明确的格式请使用选段。图片不识别。
- 一次最多 2048 个目录项、3 MiB UTF-8 正文（约为旧上限的 26 倍）；单 HTML 文件上限 16 MiB，超限会提示缩小范围，不静默截断。
- 分卷、章及子节完整显示。分卷/章包含其子项，混选自动去重；子节边界必须精确匹配，否则提示改选所属章。
- 长范围仅显示书名、章节范围和正文大小；私有快照及模型输入仍保留完整原文。3 MiB 是设备侧字节上限，不是 token 容量承诺；服务商上下文不足仍可能拒绝请求，范围越大通常越慢、输入费用越高。概念和逻辑图仍提炼重点，不逐条穷举全书。
- 保留三段论、假言、选言、归纳、类比、因果解释等类型；**尚无大前提／小前提／中项的专属角色标注**。AI 仍可能漏掉中间命题或误判关系，不能把图当作形式证明。
- 目前是中文界面。原知页项目的完整理解问答、跨书综合和 Mac 自动同步尚未移植。

## 开发与协议

见 [开发与验证](docs/DEVELOPMENT.md)、[Moon 适配说明](docs/MOON_COMPATIBILITY.md) 和 [版本记录](CHANGELOG.md)。源码及离线测试均不需要 AI 密钥。

知页使用 **GPL-3.0-only** 许可证，见 [LICENSE](LICENSE)。它是独立第三方扩展，未与 Moon 或 KOReader 官方关联。感谢 [Moon](https://github.com/AnkioTomas/moon) 与 [KOReader](https://github.com/koreader/koreader) 提供插件接口及运行环境。
