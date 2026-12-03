--[[
	Precision Tool - shared helpers.

	Constants, sanitising of client-supplied numbers and the snap/offset maths
	that the server (moving the prop) and the client (ghost preview) must agree on.

	Stateless, so every file that needs it simply includes it.
]]

local Util = {}

local MODE = {
	APPLY         = 1,
	ROTATE        = 2,
	MOVE          = 3,
	WELD          = 4,
	AXIS          = 5,
	BALLSOCKET    = 6,
	ADVBALLSOCKET = 7,
	SLIDER        = 8,
	PARENT        = 9,
	REPAIR        = 10,
	REMOVE        = 11,
}
Util.MODE       = MODE
Util.MODE_FIRST = MODE.APPLY
Util.MODE_LAST  = MODE.REMOVE

-- Used in the "N items targeted for <name>." feedback message.
Util.MODE_NAMES = {
	[MODE.APPLY]         = "apply",
	[MODE.ROTATE]        = "rotate",
	[MODE.MOVE]          = "move",
	[MODE.WELD]          = "weld",
	[MODE.AXIS]          = "axis",
	[MODE.BALLSOCKET]    = "ballsocket",
	[MODE.ADVBALLSOCKET] = "adv. ballsocket",
	[MODE.SLIDER]        = "slider",
	[MODE.PARENT]        = "parenting",
	[MODE.REPAIR]        = "repair",
	[MODE.REMOVE]        = "constraint removal",
}

-- Undo entry names (server) and their display text (client language phrases).
Util.UNDO = {
	MOVE          = "Precision_Move",
	ROTATE        = "Precision_Rotate",
	NUDGE         = "Precision_Nudge",
	NOCOLLIDE     = "Precision_NoCollide",
	WELD          = "Precision_Weld",
	AXIS          = "Precision_Axis",
	BALLSOCKET    = "Precision_Ballsocket",
	ADVBALLSOCKET = "Precision_Advanced_Ballsocket",
	SLIDER        = "Precision_Slider",
}
Util.UNDO_TEXT = {
	[Util.UNDO.MOVE]          = "Precision Move",
	[Util.UNDO.ROTATE]        = "Precision Rotate",
	[Util.UNDO.NUDGE]         = "Precision Push/Pull",
	[Util.UNDO.NOCOLLIDE]     = "Precision No-Collide",
	[Util.UNDO.WELD]          = "Precision Weld",
	[Util.UNDO.AXIS]          = "Precision Axis",
	[Util.UNDO.BALLSOCKET]    = "Precision Ballsocket",
	[Util.UNDO.ADVBALLSOCKET] = "Precision Advanced Ballsocket",
	[Util.UNDO.SLIDER]        = "Precision Slider",
}

-- Limits for numbers that come from client convars.
Util.MAX_OFFSET        = 5000
Util.MAX_NUDGE         = 8192
Util.MIN_ROTATION_SNAP = 0.02
Util.MAX_ROTATION_SNAP = 360
Util.MAX_SLIDER_WIDTH  = 100
-- Snapped props are left this far apart so the faces don't overlap.
Util.SURFACE_GAP       = 0.0625

------------------------------------------------------------------------
-- Client input
------------------------------------------------------------------------

local huge = math.huge

--- Turns anything into a finite number inside [min, max] (bounds optional).
-- Client convars are just strings: "nan", "inf" and "1e999" all parse in LuaJIT
-- and would otherwise end up as NaN/inf positions or angles on the server.
function Util.SafeNumber( value, default, min, max )
	value = tonumber( value )
	if value == nil or value ~= value or value == huge or value == -huge then
		return default
	end
	if min and value < min then return min end
	if max and value > max then return max end
	return value
end

function Util.ReadNumber( tool, name, default, min, max )
	return Util.SafeNumber( tool:GetClientNumber( name, default ), default, min, max )
end

function Util.ReadBool( tool, name, default )
	return tool:GetClientNumber( name, default and 1 or 0 ) ~= 0
end

--- The tool mode as a whole number in the valid range (APPLY if garbage).
function Util.ReadMode( tool )
	local mode = Util.SafeNumber( tool:GetClientNumber( "mode", MODE.APPLY ), MODE.APPLY, Util.MODE_FIRST, Util.MODE_LAST )
	return math.floor( mode )
end

function Util.IsMovingMode( mode, moveEnabled )
	return mode == MODE.MOVE or ( moveEnabled and mode >= MODE.MOVE and mode <= MODE.SLIDER )
end

------------------------------------------------------------------------
-- Maths
------------------------------------------------------------------------

local function Round45( value )
	return math.Round( value / 45 ) * 45
end
Util.Round45 = Round45

--- Snaps an angle (in place) to the nearest 45 degrees on every axis.
function Util.SnapAngle45( ang )
	ang.p = Round45( ang.p )
	ang.y = Round45( ang.y )
	ang.r = Round45( ang.r )
	return ang
end

--- Snaps a surface normal to the nearest 45 degree direction.
function Util.SnapNormal( norm )
	local ang = Util.SnapAngle45( ( norm * -1 ):Angle() )
	return ang:Forward() * -1
end

local TOLERANCE_SQR = 0.01 -- 0.1 ^ 2

--- True when the two vectors are (anti)parallel within a small tolerance.
function Util.WithinABit( v1, v2 )
	return ( v1 - v2 ):LengthSqr() < TOLERANCE_SQR or ( v1 + v2 ):LengthSqr() < TOLERANCE_SQR
end

--- Thickness of `ent` along `norm`, used for the "% of depth" options.
-- 0 for the world (its bounds are the whole map) and for anything invalid.
function Util.FaceDepth( ent, norm )
	if not IsValid( ent ) then return 0 end
	local size = ent:OBBMaxs() - ent:OBBMins()
	local depth
	if Util.WithinABit( norm, ent:GetForward() ) then
		depth = size.x
	elseif Util.WithinABit( norm, ent:GetRight() ) then
		depth = size.y
	else
		depth = size.z
	end
	-- Never negative: very thin props used to flip the direction of push/pull.
	return math.max( math.abs( depth ) - 0.5, 0 )
end

--- World-space vector separating the moved prop from the target surface.
function Util.SurfaceOffset( norm2, ent2, offset, percent )
	if percent then
		offset = offset / 100 * Util.FaceDepth( ent2, norm2 )
	end
	return norm2 * ( offset - Util.SURFACE_GAP )
end

--- Where entity 1 has to go so the point it was clicked on (localPos1, surface
-- normal norm1) sits flush against hitPos2 / norm2.
-- `aligner` is the physics object (server) or entity (ghost) being moved.
-- Returns position, angles and the (possibly snapped) target normal.
function Util.ComputeSnap( aligner, norm1, localPos1, hitPos2, norm2, ent2, offset, percent, autorotate )
	local ang2 = ( norm2 * -1 ):Angle()
	if autorotate then
		Util.SnapAngle45( ang2 )
		norm2 = ang2:Forward() * -1
	end

	local targetAng = aligner:AlignAngles( norm1:Angle(), ang2 )
	if autorotate then
		Util.SnapAngle45( targetAng )
	end

	-- Clicked point relative to the origin once the new angles are applied.
	local rotatedLocal = LocalToWorld( localPos1, angle_zero, vector_origin, targetAng )
	local targetPos = hitPos2 - rotatedLocal + Util.SurfaceOffset( norm2, ent2, offset, percent )
	return targetPos, targetAng, norm2
end

return Util
