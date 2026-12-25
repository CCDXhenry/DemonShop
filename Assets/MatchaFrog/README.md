# 抹茶青蛙 · Matcha Frog

**优先使用 MatchaFrog.rbxm**。在 Studio 编辑模式用“从文件插入”导入。校验对象为 MatchaFrog_v3。为保留送审结构，模型未锚定。导入其他场景后请重新放置。模型引用 Roblox 的网格和纹理 ID，换账号或体验后需核对资产访问权限。未验证跨账号可用性。

## 验收

- Studio 编辑场景 72800180534599 中，修正副本与磁盘 RBXM 读回后的完整身体校验均为 PASSED。详情见 StudioValidation.txt。商城审核、上架和跨体验实测尚未进行。
- 角色高 4.10 studs，头高 2.213 studs，约 1.85 头身。R15 骨架，17 个基础表情。导入器提示表情数量仅为基础集。近看腰部仍有一条分段线。
- FrogFinal.jpg、FrogSpots.jpg 和 FrogWink.jpg 为第三版 Studio 正面、背面和表情实拍。为看清表面，截图使用移除关节显示的临时展示副本。StudioWalk.jpg、StudioRun.jpg 和 StudioJump.jpg 是早期导入版本的姿势检查，仅供动作参考。
- 账号归属、实际扣费金额和售价在发布前另行确认。每笔费用必须单独获得同意。

## 编辑和重建

MatchaFrog_v3.blend 内含贴图。时间轴第 0 帧为默认表情，第 1 至 17 帧为表情映射。MatchaFrog_v3.fbx 是中间文件，直接导入时挂点可能位于原点。若重建，在独立空白场景导入为 R15，单位为 Stud，比例 1，启用包裹网格，关闭上传。检查导入名为 MatchaFrog_v3，再在 Studio 编辑命令栏运行 FitAttachments.luau 内容。它创建带正确挂点及 BodyColors 的副本。改动模型或导入设置后应重新验证。

build_v3.py 使用 Blender 5.4，在解压后的资产目录运行会重新生成同名工程、贴图和 FBX，建议在副本中使用。包裹网格参考 [Roblox 官方 ClassicMannequin_With-Cages](https://github.com/Roblox/creator-docs/blob/main/content/en-us/assets/art/reference-files/ClassicMannequin_With-Cages.fbx)。
