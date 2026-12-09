-- 自动符文台图腾波纹生成：单条完成标记与 2.0s 中心向外波纹进度计算
--!strict
local Config = require(script.Parent.GameConfig)
local Types = require(script.Parent.GameTypes)
local Surface = require(script.Parent.PaintSurface)
local Curve = require(script.Parent.CurvedSurface)
local VisualRules = require(script.Parent.VisualRules)
local TotemConfig = require(script.Parent.RuneTotemConfig)

local Pattern = {}

function Pattern.WaveProgress(now: number, autoRuneEnds: number, durationSeconds: number?, intakeSeconds: number?): number
	local duration = math.max(durationSeconds or Config.Automation.Line.RuneSeconds, 1e-3)
	if autoRuneEnds <= 0 then
		return 0
	end
	if now >= autoRuneEnds then
		return 1
	end
	local startedAt = autoRuneEnds - duration
	local intakeDelay = math.min(intakeSeconds or Config.Automation.Line.RuneIntakeSeconds or 0, duration * 0.5)
	local paintStart = startedAt + intakeDelay
	if now < paintStart then
		return 0
	end
	local paintWindow = math.max(duration - intakeDelay, 1e-3)
	return math.clamp((now - paintStart) / paintWindow, 0, 1)
end

function Pattern.Build(model: Model, totemId: string?): { Types.VisualSegment }
	local resolvedTotem = if totemId and totemId ~= "" then totemId else TotemConfig.GetDefaultId()
	local hasCurved = false
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") and Surface.IsBody(child) and Curve.IsPart(child) then
			hasCurved = true
			break
		end
	end
	if hasCurved or model:GetAttribute("SurfaceVersion") == Curve.Version then
		local segment: Types.VisualSegment = {
			key = "auto:totem",
			version = 1,
			gesture = 1,
			part = "UpperTorso",
			face = 1,
			u = 0,
			v = 0,
			glyph = 1,
			angle = 0,
			scale = 1,
			surfaceVersion = Curve.Version,
			mode = "Wave",
			waveProgress = 1,
			totemId = resolvedTotem,
		}
		if VisualRules.Validate(segment) then
			return { segment }
		end
		return {}
	end
	local fallback: Types.VisualSegment = {
		key = "auto:UpperTorso:f1:1",
		version = 1,
		gesture = 1,
		part = "UpperTorso",
		face = 1,
		u = 0.5,
		v = 0.5,
		glyph = 1,
		angle = 0,
		scale = 1,
	}
	return if VisualRules.Validate(fallback) then { fallback } else {}
end

return Pattern
