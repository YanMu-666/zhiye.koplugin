# 部分逻辑图独立审查

## 第一轮：固定候选 0b8614d4ef72ea6f7bd39e0b2180746d708c4cdd

审查对象为冻结方案 `docs/plans/2026-12-08-partial-graph.md` v3。审查者只读取源码、公开合成夹具并执行本地离线测试，未修改产品代码或仓库测试。结论：**发现一项展示回归，修复后须重新审查；当前不能进入无阻断交付。** 此为独立技术审查，不是最终验收签字。

### 固定输入摘要

| 文件 | SHA-256 |
| --- | --- |
| docs/plans/2026-12-08-partial-graph.md | 1a1b09463580eec4f424013b94aa4e4e7f0328a71e0f540767939b96290ea15b |
| tests/partial_graph_spec.lua | f3ba798cbf325c329cde53b74cad8685945c54e3de267e32a6968815c3b59552 |
| tests/partial_flow_spec.lua | 289efc8541bff196c443ae821a0061fc700c5cc9e76c1f84b26b384be5c2986b |
| tests/canvas_spec.lua | 8684a1ba47525776b3884ea5a75553d31871490dce0fff8fc9a6cedcc30cdda6 |
| tests/run.sh | b9eb771ff1a161d5bb68f27968d890985ce1b3a1613bd330824420e6f0a5ad48 |

### 实际执行

执行 `bash tests/run.sh`，退出码 0：**328 cases，5183 assertions，12 passed / 0 skipped / 0 failed**。包括新增 23 个分区用例、15 个流程用例以及画布 C70/C71；旧用例仍通过。没有使用这些结构回归数字充当模型语义正确率。

另创建纯合成组合探针 `/tmp/zhiye-partial-canvas-independent.lua`，基于现有画布桩追加一个完整合法的部分结果场景：8 个有合法引用的节点，5 个保留的推导，1 个自环组隔离，8 条补充关系。先检查 `partialGraph` 返回及 `M.valid` 成功，再调用实际 `Canvas:draw` 收集绘制文字。此探针执行失败是产品展示回归的预期证据，不可算成通过。先前 71 个画布案例均输出 PASS，组合断言失败使运行器最终报告 `0 passed, 0 skipped, 1 failed (0 assertions)`；零断言是运行器对失败 suite 的汇总口径，不能误称未执行检查。

探针 SHA-256：`360079ebd75494d6a8b605bfd50f0014616cb2baf6b0a8c9b75c41e16940edef`。执行日志保留于 `/tmp/zhiye-partial-canvas-independent.log`。

### 发现 R1：部分结果覆盖了拥挤关键连线的风险提示（P2，中优先级，交付前修复）

位置：`zhiye.koplugin/zhiye/graph_canvas.lua:134–139`，特别是 `label_notice=nil`。

当部分结果中保留的推导含「作者批评／有缺口」，而拥挤布局把该连线标签移到关系详情时，`labelNotice()` 原本提供显式提醒。本候选在部分状态分支清空这一提醒，因此画布只显示未绘制组数；按钮的「关系 !」不能说明保留连线本身存在批评或缺口。它把“被隔离的组”和“仍在图上但标签移到详情的组”混成同一入口，回归了已有 C66 对关键关系的提示保护。

独立探针输出：

```text
REVIEW computed notice: 1 条连线标签见「关系」 · 含批评/缺口
REVIEW rendered fallback notice: false
REVIEW rendered partial marker: true
```

预期同时展示部分结果／隔离数量以及关键连线标签回退提示，且逐步展开时继续保留部分状态。建议新增“partial + 拥挤关键连线”的实际 draw 组合断言。原 C66 仅验证非部分图的 `labelNotice()`，C71 仅验证简单部分图，二者分别通过不能覆盖该组合。

### 其他观察

`ui.lua:125,166` 两个范围加载回调也加入了 `generations[c]~=generation`，但局部 `generation` 仅在 `U.analyze` 内声明，此处读取的是未声明全局。当前正常范围加载返回新卡片，两个值均为 nil，因此本轮未复现用户可见故障；不另列发布阻断，但建议撤销这两个无关改动，使请求代次防护只作用于其设计范围。

`validatePartial` 注释中的“rejects a removed marker”只适用于传入 metadata 的校验；若外部直接删除整个 `analysis_partial` 字段，普通图没有独立证明能辨认其来源。正常 UI 的生成/保存路径保留标记，本轮冻结要求没有要求外部文件篡改防护，因此不凭此扩大阻断范围。

### P1–P12 逐项结论

- P1：严格 prepare/validate/recoverEvidence 未改变；完整合法图无 partial 标记，离线回归通过。
- P2：preflight 校验全部基本字段、节点/关系、引用、ID、归属；各组单独 strict 校验，未发现白名单掩盖非白名单基础错误的绕过。形式组合按冻结 v2 的依赖顺序处理。
- P3：只隔离白名单整组，不改保留字段或添加关系；合成不可变与逐字段测试通过。
- P4：原始组（去直接自环）跨组循环检查与候选最终 strict 校验通过边界测试。
- P5：全删且无 links 拒绝；links-only 部分结果说明“无可展示推导”。
- P6：审计原始输入、索引/原因/计数和分区重算校验通过，伪造分区拒绝。
- P7：文本、卡片、Markdown、画布和关系入口标识部分状态，原 note 不作已验证主线，隔离箭头不绘制；但存在 R1 的关键风险提示组合回归，需修复。
- P8：既有结果先确认，保留旧图和查看草稿分开；首次部分结果不自动落盘。
- P9：保存/重开/历史审计、完整再生成清标记、失败/取消保留旧图与笔记通过；待选弹窗过期不能覆盖新一代结果。
- P10：单次模型请求的桩调用计数通过；适配在本机，不额外发模型请求。
- P11：root 报告私有实际失败输出逐字段复放通过（824 assertions），其最初 JSON 对象键序比较以及漏计数断言的执行器失败已另记并保留。**审查者没有读取该私有样本，也没有独立复放，不能把 root 结果写成独立证据。**
- P12：设备验证、备份、部署由 root 执行；本轮未操作设备，root 报告 USB 断开且尚未安装。本报告不宣称实机通过或已部署。

### 模型与费用边界

本轮没有调用任何模型 API、DSH 或 DeepSeek；仅 GPT 静态审查和本地 Lua 测试。历史 S09 语义失败保持未关闭，没有新模型生成、语义质量评分或失败率提升估计。结构及引用可验证不意味着推断语义正确。


## 第二轮：固定候选 5d58651a41da569ee4e495a9876511dc3b2f4542

冻结方案 v4。先核对 HEAD 与提交差异：相对第一轮仅增加部分状态后原 `label_notice` 的换行提示、C72 组合回归以及方案 v4 补充。没有修改分区算法、模型路由、提示词或历史语义案例预期。

### 新固定输入摘要

| 文件 | SHA-256 |
| --- | --- |
| docs/plans/2026-12-08-partial-graph.md | 7b49ef3af04a643fdbb7b2b52a119ffbb191820ac70bd341f1366c46e3e73498 |
| tests/canvas_spec.lua | ab8fe78da98869f759209ef9a352f285b50d7b08db1712f8fa387353303465d7 |
| zhiye.koplugin/zhiye/graph_canvas.lua | a624993443ec00d063a327ea89a2f7161a534da19b579eff196420103ae26429 |

其余首轮列出的新增分区/流程测试与 runner 未变。

### 独立复测结果

重新实际执行 `bash tests/run.sh`，退出码 0：**329 cases，5191 assertions，12 passed / 0 skipped / 0 failed**。完整日志：`/tmp/zhiye-partial-independent-r2.log`。

另外原样重跑首轮 `/tmp/zhiye-partial-canvas-independent.lua`，未修改其断言或夹具。结果 **1 passed / 0 skipped / 0 failed，970 assertions**（原 71 个画布用例与追加探针）；日志：`/tmp/zhiye-partial-canvas-independent-r2.log`。输出确认原故障转绿：

```text
REVIEW computed notice: 1 条连线标签见「关系」 · 含批评/缺口
REVIEW rendered fallback notice: true
REVIEW rendered partial marker: true
PASS REVIEW partial still exposes critical fallback warning
```

C72 同时断言实际 draw 文字包含连线标签回退说明、批评/缺口、隔离组数；C71 继续覆盖逐步展开的部分标记。换行交由现有 `graph_text.paint` 完整文本测量并缩放至边界，未新增截断；实际墨水屏可读性仍需 P12 实机观察，离线绘制桩不代替像素检查。

### 第二轮结论

**R1 已修复；在此固定候选及本轮离线审查范围内，未发现剩余发布阻断。** 第一轮失败记录与证据保留，不以最终通过覆盖首轮失败。未声明全局 `generation` 的非阻断观察仍在，尚未更改。

P1–P10 的代码及本地测试审查可交由 root 继续 P12；P11 私有复放仍仅是 root 证据。没有设备操作、模型调用、付费调试或语义质量重评，S09 未关闭。设备验证、安装、发布和最终验收仍由 root 负责，**本报告不是最终验收签字，也不表示设备已经安装**。


## 第三轮：最终固定候选 f676d85fb564320ed6c4fea1129c86fdc83bdc09

再次核对 HEAD。相对第二轮唯一产品变化为撤销 `U.selectRange` 和 `U.loadRange` 中的两个无关代次判断，恢复其原取消逻辑；`U.analyze` 内部局部 generation 和过期弹窗保护保留。首轮非阻断观察因此关闭。方案 v4、C72、partial 分区及流程测试均未变化。

最终 `zhiye.koplugin/zhiye/ui.lua` SHA-256：`2385d5581c47cb2440d58e059310902870cbf087560b7391f5917c407c8af5c2`。重新核对方案、画布、partial_graph 和 partial_flow 哈希与上两轮一致。

在最终固定候选上重新实际执行 `bash tests/run.sh`，退出码 0：**329 cases，5191 assertions，12 passed / 0 skipped / 0 failed**。日志：`/tmp/zhiye-partial-independent-r3.log`。包含 C72 的实际 draw 组合断言和 PF15 的过期选择保护；没有降低预期、删案例或修改原独立探针。

**最终离线审查结论：无剩余阻断，可交由 root 继续 P12 实机验证。** 首轮 R1 已修复，非阻断范围回调观察已关闭。首轮失败和第二轮复测证据全部保留。此结论仅针对上述固定候选，不代替实机像素检查、安装验证或最终验收签字。

P11 仍仅引用 root 私有复放证据。全三轮未操作设备、未调用 DeepSeek／DSH 或任何模型 API；未重新评估模型语义质量，S09 仍保持原失败状态。
