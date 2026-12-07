# 音频批次续跑

在项目根目录执行。批次 JSON 放在忽略目录，包含 `flowId`、`placeId` 和 `items`。每条至少记录 `name`、ElevenLabs 的 `nodeId`、初始 `state: "not_started"`、提示词、目标时长及是否循环。SFX 可指定 `category`，已有模板使用 Studio 中实际分类。旧批次格式可直接读取，首次写入自动补上版本。示例批次为 `.cache/audio/horror-audio-resume.json`。

```powershell
$audioBatch = '.cache/audio/horror-audio-resume.json'
python Tools/Audio/resume_audio.py $audioBatch status
```

一次续跑遍历整个批次。先恢复已接受的操作，再提交明确可生成的条目，最后处理具备条件的上传、审核和 Studio 工作。候选待选、审核中、拒绝、冲突或外部队列繁忙时，继续其余具备条件的条目。输出每条的当前状态。项目执行端负责调用官方 ElevenLabs 和 Studio MCP，Python 工具负责记录、校验、Open Cloud 请求和本地合入。

## ElevenLabs 候选

- `check_generation` 用批次原 `flowId` 和记录的 `sessionId` 查询对应节点。完成后用 `record 名称 generation_ready` 保存 `{"generationId":"..."}`。生成已接受且终止失败时用 `generation_failed` 保存失败的 ID，后续补生成按用户对候选的决定执行。
- `generate` 先用 `claim 名称 ...` 持久化本次准备提交的条目。只用命令返回的 Flow 和节点 ID 调用 `creative_run_flow_nodes`，每条一个候选，每批最多 20 项。收到返回后，在下载或等待前逐项保存结果。已接受用 `generation_session` 写入 `{"sessionId":"..."}`。服务端明确说未启动时，用 `generation_not_started` 写入 `{"reason":"free_shared"}` 等实际原因。连接拥堵时结束本轮的新提交。
- `reconcile_generation` 用原 Flow 和节点查询既有生成。找到归属明确的会话后补录 `generation_session`。请求是否接受未知时保留该状态。只有确凿的未接受回执才能将条目恢复为可提交。
- `download` 只取同一 generation 的文件。过期时刷新该结果的下载地址。校准后用 `candidate` 记录工作区相对路径 `file` 和 SHA-256 `sha256`。原文件、生成提示词和音频测量记录保存在候选目录。批次记录只保留可复查 ID，不写入签名链接或凭据。
- `select` 由用户确认试听结果后登记 `{"sha256":"已选成品的 SHA-256"}`。已有的已选记录也要核对成品哈希，变动的文件需重新确认。

`record` 接受 JSON 文件路径或标准输入。例如将实际服务回执中的 session ID 写入：

```powershell
$audioReceipt = @{ sessionId = $actualSessionId } | ConvertTo-Json -Compress
$audioReceipt | python Tools/Audio/resume_audio.py $audioBatch record NightAmbience generation_session
```

## Roblox 上传与审核

首次部署使用已核实的 Creator 和目录绑定批次。以下为 DemonShop 示例，实际执行仍需核对目标归属和本次部署授权。

```powershell
python Tools/Audio/resume_audio.py $audioBatch authorize --creator-type group --creator-id 33977495 --prefix DemonShop_ --sounds-dir Assets/Sounds --manifest Assets/Sounds/audio_manifest.json
python Tools/Audio/resume_audio.py $audioBatch resume --api-key-env SIXCUBE_ROBLOX_OPENCLOUD_KEY
```

`resume` 在请求前写入待确认状态，获取操作路径后先落盘，再查询一次原操作。已取得资产 ID 时查一次审核。同名正式条目哈希一致时可复用资产。审核 pending 或 unknown 时保留 ID，下一轮复查。审核拒绝或已接受的上传操作终止失败时保留结果。

`reconcile_upload` 先查询原操作或在 Creator Dashboard 核对。确认原操作后用 `upload_operation` 登记 `{"operation":"assets/v1/operations/..."}`。确认同一选定成品和归属的资产 ID 后可用 `upload_asset` 登记 `{"assetId":"..."}`。只有确认未接受才登记 `upload_not_started` 及原因。读取超时或缺少回执时继续处理其他条目。

## Studio Edit 与正式清单

1. 按 Place 唯一选中 Studio Edit 会话，每次工具调用显式传入其会话 ID。对 `read_studio` 项运行 `studio 名称` 输出的只读 Luau，并把 MCP 返回的 JSON 原样作为 `studio_baseline` 回执。
2. 对 `apply_studio` 项执行 `studio 名称 --apply` 输出的 Luau。脚本核对 Place、Creator、Edit 模式和原模板状态，保留已有调音。此命令在输出脚本前记录部署意图。收到返回、执行超时或会话断开后，下一步都从只读核对开始。
3. 对 `verify_studio` 项重新运行 `studio 名称` 的只读脚本，登记实际 `studio_readback` JSON。读回旧值时可再走应用步骤，读回指定新 ID 与原调音时进入 `finalize`。读回其他值时暂停该项。
4. 再次执行 `resume` 合入读回通过的成品和正式清单。工具核对正式条目基线，保留旧映射历史。如果中断时本地成品或清单已经写入，下一轮可以按同一哈希和资产 ID 完成合入。

### 未过审临时挂载（`--allow-unapproved`）

当用户明确授权跳过审核等待、先在 Studio Edit 模式创建或指向模板实例以测试结构/触发时，可对处于 `check_review` 的条目执行：

```powershell
python Tools/Audio/resume_audio.py $audioBatch studio <名称> --allow-unapproved --apply
```

- 仅生成安全的临时挂载 Luau（校验 `PlaceId`、`CreatorType`/`CreatorId` 与 Edit 模式，保留已有调音），并仅写入 `provisionalStudioApplied` 标记；条目仍保持 `check_review`。
- 审核结果为 `rejected` 的条目依然禁止挂载；正式 `audio_manifest.json` 仍严格等到审核 `approved` 并完成标准 `read_studio -> apply_studio -> verify_studio -> finalize` 闭环后才写入。

在缺失目标、凭据或服务不可用时，回报涉及条目和实际状态。可用 Studio 工具只处理 Edit 实例，脚本同步继续走现有 Script Sync。
