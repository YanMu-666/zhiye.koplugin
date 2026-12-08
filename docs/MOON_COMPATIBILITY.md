# Moon 适配说明

依据（核对于 2026-12-06）：

- [扩展插件](https://moon.ankio.net/develop/extend/plugin)
- [功能挂点](https://moon.ankio.net/develop/extend/feature)
- [提交与发布](https://moon.ankio.net/develop/start/release)
- [插件市场](https://moon.ankio.net/manual/device/marketplace)

Moon 自身的发布脚本、bookversion.lua 和内置多语言要求面向其主仓库；知页使用独立插件的 `_meta.lua` 元数据及专用打包脚本，不复制 Moon 核心目录。

| 接口 | 本插件约定 |
| --- | --- |
| 插件目录 | `zhiye.koplugin`，与 `book.koplugin` 并列 |
| 扩展描述 | `moon_source.lua`，API 1，最低 Moon 0.8.10 |
| 扩展标识 | `ext.zhiye`，发布后保持不变 |
| 能力 | `provides.source=false`；home_widgets、setting、panel、hooks、lookup |
| 首页组件 | `ext.zhiye.cards` |
| 快捷面板 | `ext.zhiye.cards`（桌面）、`ext.zhiye.reader_cards`（阅读） |
| 查词动作 | `ext.zhiye.capture`；仅对真实划选的相同文本可用 |
| 划词入口 | `04_zhiye`；在 onReaderReady 挂到当前 ReaderHighlight |
| 模块 | `zhiye.*`；描述文件不在顶层载入 Moon UI 或会话 |
| 数据 | 独立本地 JSON 与 Markdown；普通卡片和全书任务分别存储，不改 Moon 书库与配置分区 |
| 网络 | 复用 Moon AI 与当前书源；连通性判断使用 isConnected；所有分析跟随 Moon 模型，无模型升级覆盖 |
| 阅读视图 | 基于 Moon TextViewer 增加标签、独立分页状态，HTML 失败时沿用纯文本回退 |
| 全书总结 | 0.6.1 默认完整目录＋引言及章首尾片段的一次概览；保留旧全文任务与缓存；Moon 内部兼容重试可能增加实际请求数 |
| 安装包 | 单一 .koplugin 根目录，版本与 v 标签一致，附 SHA-256 |

`reader.session`、`ai` 和 `utils.paths` 等宿主门面用于当前阅读身份、所选章节缓存及 AI 请求；不是对私有书源文件的直接依赖。Moon 后续重大接口变化仍需要重新验证，不能承诺所有未来版本自动兼容。

此前版本已在 Android ARM64 / KOReader 2026.07.1 / Moon 0.8.10、1264×1680 黑白屏上检查阅读入口、保存、范围选择及逻辑画布。2026-12-08 对 0.6.0 使用原创离线结果完成真实设备双/三视图、分页、切换页码恢复、保存重读和 Markdown 导出验证；网络模型调用为零，没有用这些测试宣称真实 AI 的理解质量。证据见同日实现计划和 `docs/media/v0.6.0/`。其他架构尚未逐台实测。

GitHub Release 可手动安装或用 Moon 远程管理安装。Moon 市场使用独立目录服务；本仓库发布不表示官方收录或认可。
