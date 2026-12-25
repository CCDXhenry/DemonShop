-- 曲面栅格化离线边界：替换引擎图像（含合成 RGBA 彩色图腾纹理）、纹理绑定和可控时钟。
local R = require('@lune/roblox')
local Data = require('./BodySurfaceData')
local Curve = require('./CurvedSurface')

local Boundary = { images = {}, time = 0, step = 0, clockReads = 0, binds = 0, failNext = false }
Boundary.workspace = { CurrentCamera = nil }
Boundary.Content = {
	none = 'none',
	fromObject = function(image) return image end,
	fromUri = function(uri) return uri end,
}

local MASK_SIZE = 256
local maskCache: { [string]: buffer } = {}

local function BuildSyntheticTotemMask(headOnly: boolean): buffer
	local key = if Boundary.legAndFootMask then 'LegFoot' elseif Boundary.legOnlyMask then 'Leg' elseif headOnly then 'Head' else 'Torso'
	if maskCache[key] then
		return maskCache[key]
	end
	local buf = buffer.create(MASK_SIZE * MASK_SIZE * 4)
	for _, partName in (if Boundary.legAndFootMask then { 'LeftUpperLeg', 'LeftLowerLeg', 'LeftFoot' } elseif Boundary.legOnlyMask then { 'LeftLowerLeg', 'LeftUpperLeg' } elseif headOnly then { 'Head' } else { 'UpperTorso', 'LowerTorso' }) do
		local source = Data.Parts[partName]
		if not source then
			continue
		end
		local sx, sy, sz = source.size.X, source.size.Y, source.size.Z
		local ox, oy = source.restOffset.X, source.restOffset.Y
		local verts = source.vertices
		local uvs = source.uvs
		for _, face in source.triangles do
			local va, vb, vc = verts[face[1]], verts[face[2]], verts[face[3]]
			local pax, pay, paz = va.X * sx + ox, va.Y * sy + oy, va.Z * sz
			local pbx, pby, pbz = vb.X * sx + ox, vb.Y * sy + oy, vb.Z * sz
			local pcx, pcy, pcz = vc.X * sx + ox, vc.Y * sy + oy, vc.Z * sz
			local ab3x, ab3y, ab3z = pbx - pax, pby - pay, pbz - paz
			local ac3x, ac3y, ac3z = pcx - pax, pcy - pay, pcz - paz
			local nz = ab3x * ac3y - ab3y * ac3x
			local nx = ab3y * ac3z - ab3z * ac3y
			local ny = ab3z * ac3x - ab3x * ac3z
			local nLen = math.sqrt(nx * nx + ny * ny + nz * nz)
			if nLen <= 1e-8 or nz / nLen < 0.08 then
				continue
			end
			local uva, uvb, uvc = uvs[face[1]], uvs[face[2]], uvs[face[3]]
			local ax, ay = uva.X * MASK_SIZE, (1 - uva.Y) * MASK_SIZE
			local bx, by = uvb.X * MASK_SIZE, (1 - uvb.Y) * MASK_SIZE
			local cx, cy = uvc.X * MASK_SIZE, (1 - uvc.Y) * MASK_SIZE
			local abx, aby = bx - ax, by - ay
			local acx, acy = cx - ax, cy - ay
			local det = abx * acy - aby * acx
			if math.abs(det) < 1e-8 then
				continue
			end
			local x0 = math.max(0, math.floor(math.min(ax, bx, cx)))
			local x1 = math.min(MASK_SIZE - 1, math.ceil(math.max(ax, bx, cx)))
			local y0 = math.max(0, math.floor(math.min(ay, by, cy)))
			local y1 = math.min(MASK_SIZE - 1, math.ceil(math.max(ay, by, cy)))
			for py = y0, y1 do
				local dy = py + 0.5 - ay
				local rowBase = py * MASK_SIZE
				for px = x0, x1 do
					local dx = px + 0.5 - ax
					local u = (dx * acy - dy * acx) / det
					local v = (abx * dy - aby * dx) / det
					if u >= -0.01 and v >= -0.01 and u + v <= 1.01 then
						local cu = math.clamp(u, 0, 1)
						local cv = math.clamp(v, 0, 1 - cu)
						local cw = 1 - cu - cv
						local rx = cw * pax + cu * pbx + cv * pcx
						local ry = cw * pay + cu * pby + cv * pcy
						local dx, dy = if headOnly then rx - ox else rx, if headOnly then ry - oy else ry
						local dist = math.sqrt(dx * dx + dy * dy)
						local inLine = Boundary.legAndFootMask or Boundary.legOnlyMask or dist <= 0.16 or (dist >= 0.36 and dist <= 0.56 and math.abs(ry) <= 0.65)
						local inEdge = (not inLine) and dist > 0.56 and dist <= 0.59 and math.abs(ry) <= 0.65
						local off = (rowBase + px) * 4
						if inLine or inEdge then
							local rCol = 210
							local gCol = 20
							local bCol = math.clamp(math.floor(195 + ry * 35), 140, 240)
							buffer.writeu8(buf, off, rCol)
							buffer.writeu8(buf, off + 1, gCol)
							buffer.writeu8(buf, off + 2, bCol)
							buffer.writeu8(buf, off + 3, if inLine then 255 else 140)
						end
					end
				end
			end
		end
	end
	maskCache[key] = buf
	return buf
end

local function MakeImage(size)
	local image = { Size = size, size = size, pixels = buffer.create(size.X * size.Y * 4), writes = {}, destroyed = false }
	function image:WritePixelsBuffer(position, dimensions, pixels)
		assert(not self.destroyed, 'write to destroyed image')
		assert(buffer.len(pixels) == dimensions.X * dimensions.Y * 4, 'packed dirty region length')
		table.insert(self.writes, { position = position, size = dimensions })
		for row = 0, dimensions.Y - 1 do
			buffer.copy(self.pixels, ((position.Y + row) * self.size.X + position.X) * 4, pixels, row * dimensions.X * 4, dimensions.X * 4)
		end
	end
	function image:ReadPixelsBuffer(position, dimensions)
		assert(not self.destroyed, 'read from destroyed image')
		local out = buffer.create(dimensions.X * dimensions.Y * 4)
		for row = 0, dimensions.Y - 1 do
			buffer.copy(out, row * dimensions.X * 4, self.pixels, ((position.Y + row) * self.size.X + position.X) * 4, dimensions.X * 4)
		end
		return out
	end
	function image:Destroy()
		self.destroyed = true
	end
	return image
end

Boundary.AssetService = {
	CreateEditableImage = function(_, options)
		if Boundary.failNext then
			Boundary.failNext = false
			return nil
		end
		local image = MakeImage(options.Size)
		table.insert(Boundary.images, image)
		return image
	end,
	CreateEditableImageAsync = function(_, _content)
		local image = MakeImage(R.Vector2.new(MASK_SIZE, MASK_SIZE))
		buffer.copy(image.pixels, 0, BuildSyntheticTotemMask(Boundary.headOnlyMask == true), 0, MASK_SIZE * MASK_SIZE * 4)
		return image
	end,
}

Boundary.os = {
	clock = function()
		Boundary.clockReads += 1
		Boundary.time += Boundary.step
		return Boundary.time
	end,
}

function Boundary.Model(parts)
	local meshes = {}
	for _, part in parts do
		local content = 'none'
		table.insert(meshes, setmetatable({
			Name = part.Name,
			Size = part.Size,
			IsA = function(_, kind) return kind == 'MeshPart' or kind == 'BasePart' end,
			GetAttribute = function(_, key) return part:GetAttribute(key) end,
		}, {
			__index = function(_, key)
				if key == 'TextureContent' then
					return content
				end
			end,
			__newindex = function(target, key, value)
				if key == 'TextureContent' then
					content = value
					Boundary.binds += 1
				else
					rawset(target, key, value)
				end
			end,
		}))
	end
	return {
		Parent = true,
		meshes = meshes,
		GetAttribute = function(_, key)
			if key == 'SurfaceVersion' then
				return Curve.Version
			end
			return nil
		end,
		GetChildren = function() return meshes end,
		GetPivot = function() return R.CFrame.identity end,
		FindFirstChild = function(_, name)
			for _, part in parts do
				if part.Name == name then
					return part
				end
			end
			return nil
		end,
	}
end

return Boundary
