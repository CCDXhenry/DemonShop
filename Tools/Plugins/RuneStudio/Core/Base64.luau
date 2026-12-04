-- 纯 Luau Base64 编解码工具：与游戏端 RuneStudioStore 字节对齐
--!strict

local Base64 = {}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local ENCODE_MAP: { [number]: string } = {}
local DECODE_MAP: { [number]: number } = {}

for i = 1, #ALPHABET do
	local ch = string.sub(ALPHABET, i, i)
	ENCODE_MAP[i - 1] = ch
	DECODE_MAP[string.byte(ch)] = i - 1
end

function Base64.Encode(buf: buffer): string
	local len = buffer.len(buf)
	if len == 0 then
		return ""
	end
	local chunks: { string } = {}
	local i = 0
	while i < len do
		local b1 = buffer.readu8(buf, i)
		local hasB2 = (i + 1) < len
		local hasB3 = (i + 2) < len
		local b2 = if hasB2 then buffer.readu8(buf, i + 1) else 0
		local b3 = if hasB3 then buffer.readu8(buf, i + 2) else 0

		local n = bit32.bor(bit32.lshift(b1, 16), bit32.lshift(b2, 8), b3)
		local c1 = ENCODE_MAP[bit32.band(bit32.rshift(n, 18), 63)]
		local c2 = ENCODE_MAP[bit32.band(bit32.rshift(n, 12), 63)]
		local c3 = if hasB2 then ENCODE_MAP[bit32.band(bit32.rshift(n, 6), 63)] else "="
		local c4 = if hasB3 then ENCODE_MAP[bit32.band(n, 63)] else "="
		table.insert(chunks, c1 .. c2 .. c3 .. c4)
		i += 3
	end
	return table.concat(chunks)
end

function Base64.Decode(text: string, expectedBytes: number): buffer
	local out = buffer.create(expectedBytes)
	local write = 0
	local length = #text
	local i = 1
	while i <= length and write < expectedBytes do
		local c1 = DECODE_MAP[string.byte(text, i)] or 0
		local c2 = DECODE_MAP[string.byte(text, i + 1)] or 0
		local b3 = string.byte(text, i + 2)
		local b4 = string.byte(text, i + 3)
		local c3 = if b3 then DECODE_MAP[b3] else nil
		local c4 = if b4 then DECODE_MAP[b4] else nil
		local n = bit32.bor(bit32.lshift(c1, 18), bit32.lshift(c2, 12), bit32.lshift(c3 or 0, 6), c4 or 0)
		buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 16), 255))
		write += 1
		if c3 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(bit32.rshift(n, 8), 255))
			write += 1
		end
		if c4 ~= nil and write < expectedBytes then
			buffer.writeu8(out, write, bit32.band(n, 255))
			write += 1
		end
		i += 4
	end
	return out
end

return Base64
