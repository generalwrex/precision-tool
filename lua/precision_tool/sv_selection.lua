--[[
	Precision Tool - server side selection.

	* Walking a contraption (everything constrained to an entity).
	* Asking prop protection about every extra entity an operation would touch.
	* The "selected" highlight. Each entity's real colour and render mode are
	  remembered, so they are restored exactly, also when the player dies or
	  leaves in the middle of an operation.

	Holds state (the highlights), so it must be included only once: by the tool file.
]]

local Selection = {}

------------------------------------------------------------------------
-- Contraptions
------------------------------------------------------------------------

local ENT_KEYS = { "Ent1", "Ent2", "Ent3", "Ent4", "Ent5", "Ent6" }

--- Every valid entity connected to `start` through constraints, `start` first.
-- Breadth-first with an explicit queue: the old recursive walk could overflow
-- the Lua stack on long chains.
function Selection.GetConstrainedEntities( start )
	local result = {}
	if not IsValid( start ) then return result end

	local seenEnt, seenConstraint = { [start] = true }, {}
	local queue, head, tail = { start }, 1, 1

	while head <= tail do
		local ent = queue[head]
		head = head + 1
		result[#result + 1] = ent

		-- HasConstraints also drops removed constraints from ent.Constraints.
		if constraint.HasConstraints( ent ) then
			for _, con in pairs( ent.Constraints ) do
				if not seenConstraint[con] and IsValid( con ) then
					seenConstraint[con] = true
					local data = con:GetTable()
					for i = 1, #ENT_KEYS do
						local other = data[ENT_KEYS[i]]
						if other and not seenEnt[other] and IsValid( other ) then
							seenEnt[other] = true
							tail = tail + 1
							queue[tail] = other
						end
					end
				end
			end
		end
	end

	return result
end

------------------------------------------------------------------------
-- Prop protection
------------------------------------------------------------------------

local function DummyTrace( ply, ent )
	local pos = ent:GetPos()
	return {
		Entity = ent,
		Hit = true, HitNonWorld = true, HitWorld = false, HitSky = false, HitNoDraw = false,
		StartSolid = false, AllSolid = false,
		Fraction = 0, FractionLeftSolid = 0,
		HitPos = pos,
		StartPos = IsValid( ply ) and ply:GetShootPos() or pos,
		HitNormal = Vector( 0, 0, 1 ),
		Normal = Vector( 0, 0, -1 ),
		HitBox = 0, HitGroup = 0, HitTexture = "", MatType = 0,
		PhysicsBone = 0, SurfaceProps = 0,
	}
end

--- Same question the tool gun asks for the entity you aim at (gamemode, prop
-- protection, the entity's own CanTool), asked for an entity you don't aim at.
function Selection.CanTool( ply, ent, tool, button )
	if not IsValid( ent ) or ent:IsPlayer() then return false end
	return hook.Run( "CanTool", ply, DummyTrace( ply, ent ), "precision", tool, button or 1 ) and true or false
end

--- Keeps only the entities `ply` may use the tool on.
-- `trusted` (the entity that was clicked) was already checked by the tool gun.
-- Returns the allowed list and how many were left out.
function Selection.FilterToolable( ply, list, tool, button, trusted )
	local allowed, denied = {}, 0
	for _, ent in ipairs( list ) do
		if ent == trusted or Selection.CanTool( ply, ent, tool, button ) then
			allowed[#allowed + 1] = ent
		else
			denied = denied + 1
		end
	end
	return allowed, denied
end

------------------------------------------------------------------------
-- Highlight
------------------------------------------------------------------------

-- [ent] = { color = Color, mode = render mode, holders = { [ply] = true } }
local highlighted = {}
-- [ply] = { [ent] = true }
local heldBy = {}

local function Flip( value )
	value = value - 128
	if value < 0 then value = value + 256 end
	return value
end

function Selection.Highlight( ply, ent )
	local state = highlighted[ent]
	if not state then
		local c = ent:GetColor()
		state = { color = Color( c.r, c.g, c.b, c.a ), mode = ent:GetRenderMode(), holders = {} }
		highlighted[ent] = state

		local alpha = Flip( c.a )
		ent:SetColor( Color( Flip( c.r ), Flip( c.g ), Flip( c.b ), alpha ) )
		ent:SetRenderMode( alpha == 255 and RENDERMODE_NORMAL or RENDERMODE_TRANSCOLOR )
	end
	state.holders[ply] = true

	local mine = heldBy[ply]
	if not mine then
		mine = {}
		heldBy[ply] = mine
	end
	mine[ent] = true
end

-- Restores the entity once nobody has it selected any more.
local function Release( ply, ent )
	local state = highlighted[ent]
	if not state then return end
	state.holders[ply] = nil
	if next( state.holders ) ~= nil then return end

	highlighted[ent] = nil
	if IsValid( ent ) then
		ent:SetColor( state.color )
		ent:SetRenderMode( state.mode )
	end
end

function Selection.Unhighlight( ply, ent )
	local mine = heldBy[ply]
	if mine then
		mine[ent] = nil
		if next( mine ) == nil then heldBy[ply] = nil end
	end
	Release( ply, ent )
end

function Selection.UnhighlightAll( ply )
	local mine = heldBy[ply]
	if not mine then return end
	heldBy[ply] = nil
	for ent in pairs( mine ) do
		Release( ply, ent )
	end
end

-- The tool's Holster is not called when the weapon is simply removed.
hook.Add( "PlayerDisconnected", "PrecisionTool_ClearHighlights", Selection.UnhighlightAll )
hook.Add( "PostPlayerDeath", "PrecisionTool_ClearHighlights", Selection.UnhighlightAll )

return Selection
