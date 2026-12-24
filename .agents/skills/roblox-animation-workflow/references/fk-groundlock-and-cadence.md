# R15 关节符号、Ground-Lock 贴地与防滑步 `cadence` 测算

本参考用于编写程序化 `KeyframeSequence` 与执行全帧 FK（Forward Kinematics）硬校验，确保生成动作方向正确、双脚贴地且实机移动无平移滑步。

## 1. R15 坐标系与 `Pose.CFrame` 旋转符号表
（基于标准 R15 / `WhiteR15` 右手坐标系：角色面朝 **`-Z`**，右侧 **`+X`**，上方 **`+Y`**）

| 关节（`Pose.Name` / `Motor6D.Part1`） | 绕 X 轴 (`Angles(x, 0, 0)`) | 绕 Y 轴 (`Angles(0, y, 0)`) | 绕 Z 轴 (`Angles(0, 0, z)`) |
| --- | --- | --- | --- |
| `LowerTorso` / `UpperTorso` | **`-X` 向前俯身/驼背**，`+X` 后仰 | `+Y` 向左转，`-Y` 向右转 | `+Z` 向左倾，`-Z` 向右倾 |
| `Head` | **`+X` 抬头**，`-X` 低头 | `+Y` 向左看，`-Y` 向右看 | `+Z` 左耳靠肩，`-Z` 右耳靠肩 |
| `LeftUpperArm` / `RightUpperArm` | **`+X` 向前抬/摆**，`-X` 向后摆 | 沿臂轴扭转 | **左肩 `-Z` 外展抬起**；**右肩 `+Z` 外展抬起** |
| `LeftLowerArm` / `RightLowerArm` | **`+X` 屈肘向前折** | — | — |
| `LeftHand` / `RightHand` | `-X` 手腕自然下垂 | — | — |
| `LeftUpperLeg` / `RightUpperLeg` | **`+X` 向前抬腿**，`-X` 向后蹬腿 | 沿腿轴内外旋 | 左腿 `-Z` 外展；右腿 `+Z` 外展 |
| `LeftLowerLeg` / `RightLowerLeg` | **`-X` 屈膝向后折** | — | — |
| `LeftFoot` / `RightFoot` | `+X` 脚尖上勾，`-X` 踮脚压尖 | — | — |

> **关键核查**：部分自定义/外部导入的 R15 `Head` 部件本身可能存在 180° `C0`/`C1` 翻转；校验“面部实际朝向”时必须使用 `FaceShell.CFrame.LookVector`（或 `Head.CFrame * headToFaceOffset`），不要盲信 `Head.CFrame.LookVector`。

## 2. 防滑步核心力学：交替支撑 + 匀速后蹬

产生“平移滑步”的三大常见原因：
1. **双腿脉冲重叠**：左右腿用不同步的脉冲函数独立驱动，出现双腿同时向前/向后或中段停滞。
2. **支撑脚非匀速后蹬**：正弦曲线在起止两端速度接近 0，导致地面相对滑动。
3. **播速与移速脱节**：实机 `cadence` 写死统一数值，与不同步态的真实步距不匹配。

### 匀速后蹬角度函数（推荐）
在支撑相 `u ∈ [0, 1]` 内，用 `asin` 对水平投影做线性插值，使脚掌相对骨盆保持近似恒定的向后线速度：

```luau
local function LerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function ConstSpeedAngleDeg(startDeg: number, endDeg: number, u: number): number
	local s0 = math.sin(math.rad(startDeg))
	local s1 = math.sin(math.rad(endDeg))
	return math.deg(math.asin(math.clamp(LerpNum(s0, s1, math.clamp(u, 0, 1)), -0.99, 0.99)))
end
```

### 相位切分经验（以跛行/常规步态为例）
- **对称步行**：左腿支撑 `0.00 ~ 0.52`，右腿支撑 `0.48 ~ 1.00`（留 `4%` 双支撑重叠过渡）。
- **非对称跛行**（参考 `ZombieWalk2`）：
  - 健康腿：`0.00 ~ 0.56`（强力大步匀速后蹬）+ `0.56 ~ 1.00`（高抬膝大步前摆）。
  - 患侧腿：`0.50 ~ 0.98`（短步僵硬承重，配合骨盆/躯干向患侧下沉）+ 其余（外展绕行前跟，抬高幅度必须高于支撑脚以免刮地）。
  - **速度匹配原则**：两腿的 `(sin(startDeg) - sin(endDeg)) / stanceFraction` 应尽量接近，确保左右支撑相的地面速度一致。

## 3. 全帧 FK Ground-Lock 贴地求解

在采样生成 `KeyframeSequence` 时，对每一帧构建 FK 树并计算左右脚底最低世界高度：

```luau
local function FootBottomY(cfPart: CFrame, part: BasePart): number
	return cfPart.Position.Y
		- math.abs(cfPart.UpVector.Y) * part.Size.Y * 0.5
		- math.abs(cfPart.LookVector.Y) * part.Size.Z * 0.5
end

-- 每帧自动补偿 LowerTorso.Y，使最低支撑脚严格贴合 restFootY（0.000 误差）
local minBot = math.min(FootBottomY(fk.LeftFoot, leftFoot), FootBottomY(fk.RightFoot, rightFoot))
local shiftY = restFootY - minBot
poses.LowerTorso = CFrame.new(0, shiftY, 0) * poses.LowerTorso
```

- 适用于 `Walk` 与 `Idle`（若为腾空 `Run` 则仅在支撑帧下压，保留起跳腾空帧）。
- 使用后需确认首尾帧闭合（`t = 0` 与 `t = duration` 均经过同一求解函数）。

## 4. 步频 `cadence` 实测与运行态接线

在 FK 扫描中，统计相邻帧支撑脚（`lBot <= rBot + 0.08` 判定着地）沿 **`+Z`（后方）** 的正向位移累计值：

- `leftPushDist` = 左腿支撑相 `+Z` 后蹬总位移（studs）
- `rightPushDist` = 右腿支撑相 `+Z` 后蹬总位移（studs）
- `stridePerCycle = leftPushDist + rightPushDist`
- **`recommendedCadence = stridePerCycle / duration`**（单位：`studs/s`）

同时校验连续性指标：
- `bestBackV = math.max(dl, dr) / dt`
- 合格基线：`stallFrames == 0`、`reverseFrames == 0`（任意时刻至少有一只脚稳定向后蹬地）。

运行态播放接线：

```luau
local rate = math.clamp(actualSpeed / math.max(cadence, 0.5), minRate, maxRate)
track:AdjustSpeed(rate)
```

> **提示**：对于慢节奏大步幅动画（`cadence < 2.0`），确保 `maxRate` 足够宽（如 `2.0 ~ 2.4`），否则 NPC 稍快移动时播速会被截断，重新产生滑步。
