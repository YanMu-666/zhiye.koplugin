# 月读市场更新兼容修复：独立发布审查

固定候选：`6a7b49c7ccafb6ba21f46a6406d25b93b8779297`。冻结方案：`docs/plans/2026-12-08-marketplace-update.md` M1–M6。

**最终结论：阻断，不发布候选 6a7b49c。** root 后续原生设备证据推翻了修复依赖的解压时间假设；先前离线通过结论撤回。下文保留离线实际执行结果及当时判断，均受末尾纠正说明约束。未操作设备、未调用付费 AI／DeepSeek／DSH，也未提交上游 issue/PR。

## 固定输入

| 文件 | SHA-256 |
| --- | --- |
| docs/plans/2026-12-08-marketplace-update.md | b30d2fc6fd423856a185bd66178ac79bad7fc8d499ca81470a1df22e7d2951f9 |
| tools/package.py | fc9d2decaf24d444725a1ae2714bf3327072717f885623378fa3dd12d0fbdfaf |
| tests/package_spec.lua | 63b51552584a8f5dbb9a436db3ee641e361723d47779db18d669f10510600efb |
| tests/zip_adapter.py | 38319cebd41fda97f4e3fa373312cd9d564b25c4d4d4002b4e42cf5b474fd302 |
| dist/zhiye.koplugin-v0.5.4.zip | b78f552a7fa52e20133a3f6764a0a2aa5881360c7005a540ed62a819227f3ea6 |

## 实际执行结果

1. 在上述 HEAD 实际执行 `bash tests/run.sh`，退出码 0：**330 cases，5198 assertions，12 passed / 0 skipped / 0 failed**。日志：`/tmp/zhiye-marketplace-independent.log`。旧 329 例保留；新增市场缓存案例使用真实 Moon Installed/Catalog/Install 模块，只以 Python 替换本机缺失的 native ZIP reader。
2. 同一固定源码分别使用 `TZ=UTC`、`TZ=Asia/Shanghai` 重复打包，ZIP 逐字节一致，均为上述 SHA-256；校验文件与真实包一致。
3. `git show -s --format=%ct HEAD` 为 **1796731825**，即 **2026-12-08 12:10:25 UTC**。16 个条目的 ZIP date_time 均为 **2026-12-08 12:10:24**，符合两秒粒度；14 个 Lua 条目的内容均逐字节等于候选源码。
4. 把源码、打包器、README/LICENSE 复制到独立的非 Git 临时目录，设置 `SOURCE_DATE_EPOCH=1796731825`，产物与候选包逐字节一致。
5. 非 Git 副本不设置 SOURCE_DATE_EPOCH 时明确拒绝；非法文本、1970 年和超范围巨大 epoch 也拒绝，未回退到不确定的当前时间。
6. 独立负对照：仅在临时副本设置 `SOURCE_DATE_EPOCH=1577836800`，恢复旧包的 2020 ZIP 时间，运行**原样新增 package_spec**。新缓存断言按预期失败：`market cache must refresh without restarting: "0.0.0" ~= "0.5.4"`。日志：`/tmp/zhiye-marketplace-independent-negative.log`。这证实新案例能捕获原失效条件；该失败保留为负对照证据，不计为候选失败或测试通过。运行器失败 suite 汇总的 `0 assertions` 不代表断言没有执行。

副本及负对照均未修改仓库产品/测试；随后再次确认候选 dist 包仍为上述正确 SHA-256。

## 机制与范围核查（首轮判断，已被末尾原生证据纠正）

Moon `features/marketplace/installed.lua` 实际按 metadata 路径、mtime 和 size 缓存静态解析版本；安装器原子替换同名目录后，该路径不变。当旧、新 `_meta.lua` 长度相同且解压恢复相同的 2020 mtime，缓存确实不会重读。更新包改用固定源提交时间会让本次升级 mtime 与旧包不同，触发真实扫描重读，既不依赖重启，也不修改 Moon 内核。

测试 adapter 新增 `time.mktime`/`os.utime` 恢复 ZIP 的本地墙钟字段，和测试里 `os.time` 的 2020 基准一致。ZIP 不携带时区，包内字段来自 UTC，解压器按本地解释并不影响“不同发行包的时间不同”这一缓存失效条件。独立负对照验证了这层语义，避免普通文件写入时间让测试误绿。

比较固定提交与父提交：`zhiye.koplugin` 内**只有 `_meta.lua` 从 0.5.3 改为 0.5.4**，其余运行 Lua 未变化。AI 路由、保存卡片、partial 图和范围交互均未改。现有安装、备份、主插件不变、用户卡片字节保留、checksum 拒绝案例继续通过。

M1–M4 的本地证据成立。M5–M6 的原生设备安装、实际市场 UI、临时补丁清理和真实卡片对照由 root 执行，独立审查者不把 root 的先前实机描述冒称为自行复现。服务端索引仍展示旧版本的问题是独立同步延迟；此候选不修复服务端索引，也没有证据可以宣布索引已同步。

## 可靠性边界（首轮判断，已被末尾原生证据纠正）

本次源时间与旧包 2020 时间显著不同，当前修复成立。未来若人为复用相同 SOURCE_DATE_EPOCH，或两个不同发行提交恰好落在同一个 ZIP 两秒时间桶且 metadata 大小也相同，仍可能撞到 Moon 的 mtime+size 缓存条件；这是本方案边界，不应宣称上游缓存已彻底修正。当前发布没有该冲突，不构成此候选阻断。

本机重复打包及显式 epoch 的产物已验证一致；不同 Python/zlib 版本的 deflate 实现是否生成完全相同字节未在本轮跨平台执行，CI Release 应照常保留其产物校验值。发布 tag 必须指向本报告固定候选：若随后提交文档并让 tag 指向新 HEAD，默认提交时间改变，包哈希也可能改变。M6 已明确固定 tag 要求。

失败清单：候选完整回归无失败；独立 2020 时间负对照有且仅有上述预期缓存断言失败。没有模型效果或语义正确率结论，既有 S09 状态不因本打包修复改变。


## 阻断更新：原生解压行为与离线 adapter 不同

root 在本报告写作后报告原生实机固定 ZIP 升级仍失败：同进程读取版本仍为 0.5.1，磁盘 metadata 已为 0.5.4。`adb stat` 显示旧、新 `_meta.lua` 的实际 mtime 都为安装当时同一秒 **1796731869**，不是各 ZIP 条目时间。root 读取 Core `Reader:extractToPath` 后确认只设置 `SECURE_NODOTDOT`，没有设置 `ARCHIVE_EXTRACT_TIME`。审查者未操作设备；此处严格引用 root 新证据，不冒称自行实机复现。

这一证据直接推翻本候选的行为前提：改 ZIP 时间不能影响不恢复该时间的 native 提取器，也无法解决当前复现的同秒、同大小缓存碰撞。原“固定 2020 ZIP 时间导致 native 缓存旧版本”的根因叙述不成立；此前原生 old→new 快速安装只能证明同秒碰撞，不能证明用户普通升级的失败由 ZIP 时间触发。

Python adapter 恢复 ZIP 时间是本次新增行为，与真实 native 提取语义不符。因而 330/5198 的离线通过以及 2020 负对照虽是真实执行结果，却仅验证**错误环境模型**，不能作为 M2 原生缓存修复证据。本报告首轮“解压恢复相同 2020 mtime”的说明及“M1–M4 证据成立”中的 M2 修复判断撤回；打包可重复性检查本身仍有效，但与用户 bug 是否解决无关。

**发布阻断 R1：候选未解决原生复现，回归桩偏离真实解压器。禁止基于该候选宣布已修复或发布为问题解法。** root 已明确不发布本候选；独立审查同意停止通过结论。

只读调查建议：

- 先核对 native extractor 的实际文件时间语义，并让 adapter 与其一致，保留此次错误 adapter 正负对照记录。
- 把同秒立即连续安装和间隔跨秒安装分开复现；同时记录 metadata 字节数、内容版本、mtime、扫描结果，避免把沙箱快速连续安装问题直接等同于用户日常升级故障。
- 用户真实更新路径分别核对市场索引版本、下载资产版本/校验值、磁盘版本及同进程显示版本。索引尚为 0.5.2 而 GitHub 为 0.5.3 的同步延迟必须独立解释。
- 若确认需要修复上游缓存，安装完成后明确失效 metadata 缓存或使用内容签名才直接对应机制；当前插件改 ZIP 时间不对应实际读取条件。本轮未改上游代码，也未发 issue/PR。

最终状态：**候选阻断；M5 未通过，M2 的离线替代环境不可信，M6 不进入发布。** 原执行日志、哈希及本报告错误前提均保留，不能用后续说明抹掉此前判断失误。最终审查仍无设备操作和付费模型调用。
