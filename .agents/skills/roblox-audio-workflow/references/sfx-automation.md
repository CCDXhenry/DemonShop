# Codex SFX 自动化

用于生成、校准、选择、上传和部署指定 SFX，也用于继续此前待审核的部署。BGM 走原有流程。项目目录、凭据名称和 Studio 入口以项目约定为准。

同一批次包含生成到部署的多个阶段时（SFX 和 BGM 均适用），用 [音频批次续跑](audio-resume.md) 把进度持久化。用户要求「续跑」时，从所指批次的 `status` 开始，在本次任务中继续可推进的条目。

## 本地 Stable Audio 3 自动化流水线（首选，免费商用 < $1M）

当使用本地隔离环境 `.cache/audio/venv-ai` 生成免费商用 SFX / BGM（参见 RDK `audio-commercial-ai-pipeline`）时：

1. **单候选自动质检与断点续跑**：运行 `python Tools/Audio/generate_ai_sfx.py --pilot`（或 `--all --output-dir <dir> --skip-existing --tone-preset kid_warm`）。脚本自动以 `>= 6s`（循环 `>= 10s`）生成、执行 FFmpeg 裁切/无缝循环母带，并在 QA 门禁拦截电流/白噪/坏循环时自动递增 Seed 重试；每条完成即增量写入 `generation_report.json`。
2. **报告核验与正式合入**：先跑 `python Tools/Audio/commercial_sfx.py --verify-report <dir>/generation_report.json`，试听确认后用 `--promote-report` 合入 `Assets/Sounds/Commercial/` 并更新 `provenance.json`。
3. **分批上传、审核隔离与只部署 Approved**：
   - 上传全部指定项后执行 `check_roblox_audio_moderation.py`；**只把 `status == "approved"` 的条目传给 `setup_sounds_in_studio.py --emit-code`**，保持 `Reviewing`/`Rejected` 条目沿用 Studio 原有可用映射。
   - 若某条 BGM（如 48s 循环）被 Roblox 误拒（`Rejected`），可改为 `24s` 极简低频旋律并更换 Seed 重生成，并将新审核结果写入独立 `--status-file`（避免与旧拒绝记录哈希冲突）。

## 候选与试听（外部云端 Flow 模式）

1. 在目标项目确定 Sound 名、触发位置、目标时长和用途。用户明确要生成新音效时，用 ElevenLabs 官方插件的 Flow 工具，每条默认生成一个候选。先查询可用节点和模型参数。需要指定时长时，配置 SFX 节点后以 `generations_count=1` 运行一次。等待时按原 Flow 和 session 查询状态。用户要求再出一版时才重新生成。
2. 下载同一 generation 已生成的文件。下载不额外扣积分。链接过期时查询同一 generation 的新链接，禁止为取文件重跑节点。若插件不可用，报告连接问题。用户要求更换素材来源时再用已有授权素材或本地合成。
3. 在项目的忽略目录保存原件（DemonShop 使用 `.cache/audio/<SoundName>/<generationId>/`）、Flow ID、generation ID、模型、提示词和素材来源。按触发时机裁切并处理首尾，在适用时选用 3D 单声道。保留原件、目标和实测时长、峰值、处理参数及源文件和成品的 SHA-256。给用户试听链接及候选信息。保留发布用途所需的授权依据，不将限时下载链接或凭据写入版本库。
4. 用户选定成品后，把选定的成品哈希、音效名称、目标 Place 和实际归属写入本次记录。若当前请求已经授权部署这些音效，选择后直接续跑。

## 上传、审核与续跑

1. 用独立候选目录暂存成品，复制正式清单为暂存清单，并保留正式条目的基线与旧音频。以相同文件名存放选定的成品，供既有上传工具校验。先核对选定哈希和实际 Creator，再用暂存路径调用项目上传工具，只处理已选名称。相同哈希沿用已有 ID。上传状态不明时查原操作或 Creator Dashboard，避免重新创建资产。
2. 上传拿到 ID 后，调用项目审核工具查询一次。分别记录每个名称的资产 ID、成品哈希、Place、归属及审核结果。审核通过的项目进入部署。待审核、拒绝或无法查询的项目保留暂存记录和正式映射，报告当前状态。
3. 用户说「继续部署」时，从候选记录和暂存清单定位同一 Place、名称、哈希和资产 ID。对尚未完成的音效查一次审核，沿用已有资产 ID。若存在多个待续跑的候选且目标不明确，先确认候选。没有选定记录时先请用户选择。

在 DemonShop 中，审核工具用法如下。调整路径、Place、归属和凭据环境变量以匹配已验证的目标。

```powershell
python Tools/Audio/check_roblox_audio_moderation.py --names AltarComplete --sounds-dir $stage --staged-manifest "$stage/manifest.staged.json" --status-file "$stage/review.json" --place-id 110812537538556 --creator-type group --creator-id 33977495 --api-key-env SIXCUBE_ROBLOX_OPENCLOUD_KEY
```

## Studio 部署与读回

1. 逐条核对暂存清单、选定哈希、审核记录和审批通过的 asset ID。用 Studio MCP 找到唯一匹配的 Edit 会话，明确指定会话 ID。读回 Place、Creator 和目标 Sound 的原 ID 及现有调音。目标冲突时暂停相应项目。
2. 用相同的暂存目录、暂存清单、归属和已通过的音效名称调用项目部署脚本生成 Luau。在 DemonShop 传入 `--place-id`，让生成的 Luau 在同一次调用内断言 PlaceId、Edit 模式和 Creator。更新指定模板后，另行只读核对 ID、调音、播放速度及循环属性。
3. 读回成功后，只合入本次确认部署的成品和清单条目，保留其上传历史。合入前重新核对同名正式条目的基线，保留其他条目。如果 Studio 已切换而本地合入中断，续跑时先读回并补齐本地记录。交付时分别报告生成、校准、审核、部署与读回的结果。听感与 Play 验证按实际发生情况报告。
