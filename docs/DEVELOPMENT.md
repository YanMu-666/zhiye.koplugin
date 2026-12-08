# 开发与验证

运行时：KOReader LuaJIT；Moon 扩展 API 1。模块均放在 `zhiye.*` 命名空间，避免与其他 KOReader 插件冲突。

## 离线测试

安装 `luajit`、`libsqlite3`、Python 3、Git。测试仅使用原创合成夹具和模拟响应，不请求 AI，也不读实际书库。

```sh
git clone https://github.com/AnkioTomas/moon.git .deps/moon
git -C .deps/moon checkout 11a0e673ac8d3aa4d3ce8923b7371548a2153d29
./tests/run.sh
python3 tools/package.py
```

该提交对应 Moon v0.8.10。也可设置 `MOON_DIR=/path/to/moon`，默认测试数据目录是 `.test-data/`，不要将 `KO_HOME` 指向真实 KOReader 数据。

现有测试覆盖范围选择、精确引用、失败/取消后旧卡保留、原子保存、格式校验、图布局与步骤状态，以及阅读双视图、全书三视图、全书材料预检查、缓存失效、暂停续做和模型路由。字体测量的离线桩不能替代设备像素检查。测试通过不代表 AI 语义推断总是正确。

发布测试使用固定版本 Moon 的真实扩展注册表、市场元数据解析器与安装器，验证 ZIP 安装、更新备份和校验失败。离线安装测试用 Python ZIP 适配器代替 KOReader 原生解压库，不代表已在每个平台运行原生安装流程。

`tests/fixtures/attribution-conflict.json` 是原创短文及用于回归拒绝错误归属的固定结果；`dense-graph.json` 是匿名几何夹具。不包含用户阅读记录或商业书籍。

## 打包和发布

`python3 tools/package.py` 校验版本与 Lua 语法，生成与 `_meta.lua` 版本一致的包（当前为 `dist/zhiye.koplugin-v0.6.2.zip`）及 `.sha256`。ZIP 根目录只有 `zhiye.koplugin/`，只打包 Lua、README 和许可证；不包含测试、配置、密钥或阅读卡。

每次发布同步 `_meta.lua` 与版本记录，通过离线 CI 和真机界面检查。创建 `v<版本>` 标签后，发布工作流先执行离线测试，再打包并创建 GitHub Release。标签必须与 `_meta.lua` 的版本一致。提交格式沿用 Moon 的 `:sparkles: feat(...)` / `:bug: fix(...)` 约定。

UI 主要使用月读主题控件；逻辑图采用 KOReader 原生黑白画布，按用户操作刷新，不使用动画计时器。界面当前只提供简体中文。

## 数据边界

不修改 Moon 源码或全局 AI 设置。用户数据保存在 KOReader 数据目录下 `zhiye/`，全书任务、正文快照、摘要缓存和导出保存在 `zhiye/books/`。升级只替换 `plugins/zhiye.koplugin/`。不提交用户的 `cards/`、`books/`、`exports/`、`diagnostics/` 或截图原文。
