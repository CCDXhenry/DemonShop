---
name: roblox-audio-workflow
description: >-
  Roblox 音效与 BGM 的生成、裁切校准、触发条件排查、对象池接入、Open Cloud 上传及 Studio 模板部署。
  用户反馈音效过长、错播、重复播放或需要新增、替换音频资产时使用。
---

# Roblox 音频工作流

先区分素材、业务触发、播放实例和同步状态，按任务读取 reference；修正几个音效不自动扩展到全部 SFX 或 BGM。

商业发布、云端排队或来源待核时，优先执行[商业音效生成与验收](references/commercial-sfx.md)。新增或批量替换游戏音频时，优先复用公共资产库 RDK `audio-commercial-ai-pipeline`（`../Roblox-Development-Kit/Assets/Audio/CommercialAiAudioPipeline/`）提供的 **Stable Audio 3 Small (`small-sfx` / `small-music`) + FFmpeg + 声学 QA** 免费商用流水线。

## 入口与边界

- 角色台词生成使用公共库 [voxcpm2-voice](../voxcpm2-voice/SKILL.md)。龙头声线读取[项目复现参数](references/demon-voice.md)，选定台词按下方上传与部署流程接入。

- 时长、起音、尾音、密集叠响或触发前置条件异常：先读 [校准与触发验收](references/audio-calibration.md)。
- 新增或合成音频：读 [素材设计与生成](references/audio-generation.md)。
- 在 Codex 中生成、选定或继续部署 SFX：读 [SFX 自动化](references/sfx-automation.md)。
- 续跑跨生成、上传、审核与 Studio 的 SFX／BGM 批次：读 [音频批次续跑](references/audio-resume.md)。
- 上传、替换云端音频：读 [增量上传与回退](references/opencloud-upload.md)。
- 部署模板、核对源码同步：读 [Studio 部署与同步验收](references/studio-deployment.md)。
- 播放工具、业务接入、对象池：读 [运行时架构](references/audio-runtime-architecture.md)。

项目专属配置、工具路径、归属者 ID、声音名称和时长目标由项目规范维护。本 skill 中的 `ProjectSoundTool` 等名称仅作示例，先复用项目既有实现。

## 始终遵守

- 项目声音逻辑位于应用层，不因音效任务修改共享 `Core/`。
- SFX 以 Studio Edit 中的 `ReplicatedStorage.Sounds` 为唯一模板源，BGM 使用 `SoundService.BGM`；运行时克隆或复用模板，不裸建 Sound 并拼装资产 ID。
- 高频播放复用 Sound 与空间 Attachment，结束或停止时回池。每次取出恢复模板音量、速度及播放位置，避免倍率污染后续播放。
- 新增或维护的业务 Luau 首行为中文作用注释，第 2 行 `--!strict`；运行项目严格类型检查。
- 只编辑本地源码，沿用既有 Script Sync。通过 MCP 部署实例属性不等于允许覆写脚本、提交草稿或发布游戏。
- 上传与部署按用户授权的范围进行；普通排查不隐含批量替换资产。保留素材授权依据、原文件和原映射，密钥只从既有凭据来源读取。
- 凭证防泄露硬约束：核验凭据存在性只允许输出布尔状态，严禁在命令、脚本输出或日志中打印环境变量全集、API Key、Cookie、`~/.cache/huggingface/token`、HTTP 请求头或带签名的临时下载 URL。

## 工作顺序

1. 列出受影响音效：素材有效时长、编码时长、动作冷却、动画时间、播放端、前置条件、事件来源和重复路径。
2. 修复素材时保留音色与原始输入，修复触发时选定事件来源；保留用户选择的即时预测或服务端确认策略。
3. 离线验证有效时长、边界、峰值、连续播放和回收；数值检查与生成试听文件不能代替实际听感验收。
4. 需要换资产时只上传指定且内容变化的音效，成功后更新清单并保留旧映射；失败不切换模板。
5. 在指定 Studio Edit 会话部署对应模板，保留未涉及的调音属性，随后只读核对。
6. 分别报告本地验证、Script Sync 编辑草稿、已提交源码、模板部署、云端审核和 Play 验证状态。未获要求不主动启动 Play。

## 按任务交付

- 素材：目标与实测时长、首尾平滑、解码后峰值、重复生成是否稳定；主观试听实际做了哪些。
- 触发：成功、拒绝、空目标、重复通知、批量事件、动画缺失和生命周期结束的结果。
- 上传：仅指定范围发生变更；哈希未变不重复上传；失败返回非零并保留可用映射。
- Studio：目标场景和 Edit 模式正确；ID、速度、循环属性符合本次要求；其他模板与调音属性未被重置。
- 代码：严格检查与相关回归通过，Core 无本次新增改动；说明包同步是否适用及实际状态。
