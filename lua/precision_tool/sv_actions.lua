--[[
	Precision Tool - server side actions.

	Everything that changes the world when the tool fires: apply, constraints,
	parenting, repair, constraint removal and push/pull.

	Keeps no state of its own; what must outlive a call (repair restore data)
	is stored on the tool object.
]]

local Util = include( "precision_tool/sh_util.lua" )
local MODE = Util.MODE
local ReadNumber, ReadBool = Util.ReadNumber, Util.ReadBool

local Actions = {}

local VECTOR_DOWN        = Vector( 0, 0, -1 )
local PARENT_CHAIN_LIMIT = 1024 -- guard against walking a (broken) parent chain forever
local REPAIR_DURATION    = 1    -- seconds before repair mode restores collisions/damping

-- Constraint types removed by the "Other" removal option.
local OTHER_CONSTRAINTS = { "Elastic", "Hydraulic", "Keepupright", "Motor", "Muscle", "Pulley", "Rope", "Winch" }
-- removal option -> constraint type
local REMOVAL_TYPES = {
	{ "weld", "Weld" },
	{ "axis", "Axis" },
	{ "ballsocket", "Ballsocket" },
	{ "advballsocket", "AdvBallsocket" },
	{ "slider", "Slider" },
}
local REMOVAL_OPTIONS = { "nocollide", "weld", "axis", "ballsocket", "advballsocket", "slider", "parent", "other" }

-- Slider stabilisation: three single-axis rotation locks (adv. ballsocket arguments
-- after force/torque limit: x/y/z min, x/y/z max, x/y/z friction, only rotation, nocollide).
local SLIDER_FIX = {
	{ 0, -180, -180, 0, 180, 180, 50, 0, 0, 1, 0 },
	{ -180, 0, -180, 180, 0, 180, 0, 50, 0, 1, 0 },
	{ -180, -180, 0, 180, 180, 0, 0, 0, 50, 1, 0 },
}

-- One undo entry per click, named after the mode.
local UNDO_FOR_MODE = {
	[MODE.MOVE]          = Util.UNDO.NOCOLLIDE,
	[MODE.WELD]          = Util.UNDO.WELD,
	[MODE.AXIS]          = Util.UNDO.AXIS,
	[MODE.BALLSOCKET]    = Util.UNDO.BALLSOCKET,
	[MODE.ADVBALLSOCKET] = Util.UNDO.ADVBALLSOCKET,
	[MODE.SLIDER]        = Util.UNDO.SLIDER,
}

------------------------------------------------------------------------
-- Undo, cleanup and limits
------------------------------------------------------------------------

local function RestoreTransform( _, ent, pos, ang )
	if IsValid( ent ) then
		ent:SetAngles( ang )
		ent:SetPos( pos )
	end
end

--- Undo entry that puts `ent` back where it is now.
function Actions.AddTransformUndo( ply, name, ent )
	if not IsValid( ent ) then return end
	undo.Create( name )
		undo.AddFunction( RestoreTransform, ent, ent:GetPos(), ent:GetAngles() )
		undo.SetPlayer( ply )
	undo.Finish()
end

local function RestorePositions( _, list )
	for _, item in ipairs( list ) do
		if IsValid( item[1] ) then
			item[1]:SetPos( item[2] )
		end
	end
end

--- Remembers a constraint made during this click.
-- `counts`: counts towards sbox_maxconstraints (no-collides don't).
local function Track( ctx, ent, cleanupType, counts )
	if not IsValid( ent ) then return end
	ctx.created[#ctx.created + 1] = { ent = ent, cleanup = cleanupType }
	if counts and ctx.countConstraints then
		ctx.ply:AddCount( "constraints", ent )
	end
end

--- Puts everything made by this click into a single undo entry.
local function FinishUndo( ctx )
	local name = UNDO_FOR_MODE[ctx.mode]
	if not name then return end

	local valid = {}
	for _, item in ipairs( ctx.created ) do
		if IsValid( item.ent ) then valid[#valid + 1] = item end
	end
	if #valid == 0 then return end

	local ply = ctx.ply
	undo.Create( name )
	for _, item in ipairs( valid ) do
		undo.AddEntity( item.ent )
		ply:AddCleanup( item.cleanup, item.ent )
	end
	undo.SetPlayer( ply )
	undo.Finish()
end

--- Respects sbox_maxconstraints when the server defines it.
-- CheckLimit tells the player; ctx.stop ends the loop so it does so only once.
local function ConstraintAllowed( ctx )
	if not ctx.countConstraints or ctx.ply:CheckLimit( "constraints" ) then
		return true
	end
	ctx.stop = true
	return false
end

------------------------------------------------------------------------
-- Parenting
------------------------------------------------------------------------

--- If `ancestor` is somewhere above `ent` in its parent chain, returns the
-- entity directly below `ancestor` on that chain.
local function ChildOnChain( ancestor, ent )
	local current = ent
	for _ = 1, PARENT_CHAIN_LIMIT do
		local parent = current:GetParent()
		if not IsValid( parent ) then return nil end
		if parent == ancestor then return current end
		current = parent
	end
	return nil
end

function Actions.Unparent( ent )
	ent:SetParent( nil )
	ent:SetMoveType( MOVETYPE_VPHYSICS )
	ent.PhysgunDisabled = false
	ent:SetUnFreezable( false )
	local phys = ent:GetPhysicsObject()
	if IsValid( phys ) then
		phys:EnableCollisions( true )
		phys:Wake()
	end
end

local function Parent( tool, ent1, phys, ctx )
	local ent2 = ctx.ent2

	-- Parenting to something that is (indirectly) our own child would make a loop.
	local loopChild = ChildOnChain( ent1, ent2 )

	ent1:SetMoveType( MOVETYPE_NONE )
	ent1.PhysgunDisabled = ctx.disablephysgun
	ent1:SetUnFreezable( ctx.disablephysgun )
	phys:EnableCollisions( false )

	if loopChild then
		Actions.Unparent( loopChild )
		-- Re-parenting in the same tick as breaking the loop can crash the game.
		timer.Simple( 0.1, function()
			if IsValid( ent1 ) and IsValid( ent2 ) and not ChildOnChain( ent1, ent2 ) then
				ent1:SetParent( ent2 )
			end
		end )
		tool:SendMessage( "Oops, Closed Parent Loop Detected; Broken loop and set parent." )
	else
		ent1:SetParent( ent2 )
		if not ctx.entire then tool:SendMessage( "Parent Set." ) end
	end

	phys:Wake()
end

------------------------------------------------------------------------
-- Apply
------------------------------------------------------------------------

local function PrepareApply( ctx, tagged )
	ctx.single = #tagged == 1
	ctx.yawDelta = 0
	if not ctx.autorotate then return end

	-- With several props selected, the rest orbit around the first one by the same
	-- yaw it is snapped by. Skip that when the first prop itself won't be touched.
	local ent1 = ctx.ent1
	local phys = ent1:GetPhysicsObject()
	if IsValid( phys ) and not IsValid( ent1:GetParent() ) and ent1:GetPhysicsObjectCount() < 2 then
		local yaw = phys:GetAngles().y
		ctx.yawDelta = yaw - Util.Round45( yaw )
		ctx.pivot = ent1:GetPos()
	end
end

local function Apply( tool, ent, phys, ctx )
	if ctx.autorotate then
		if ent == ctx.ent1 then
			local ang = phys:GetAngles()
			if ctx.single then -- pitch/roll only when the prop is on its own
				ang.p = Util.Round45( ang.p )
				ang.r = Util.Round45( ang.r )
			end
			ang.y = Util.Round45( ang.y )
			phys:SetAngles( ang )
		elseif ctx.yawDelta ~= 0 then
			local pos, pivot = ent:GetPos(), ctx.pivot
			local dx, dy = pos.x - pivot.x, pos.y - pivot.y
			local distance = math.sqrt( dx * dx + dy * dy )
			local theta = math.atan2( dy, dx ) - math.rad( ctx.yawDelta )
			ent:SetPos( Vector( pivot.x + distance * math.cos( theta ), pivot.y + distance * math.sin( theta ), pos.z ) )
			phys:SetAngles( phys:RotateAroundAxis( VECTOR_DOWN, ctx.yawDelta ) )
		end
	end

	phys:EnableCollisions( not ctx.nocollideall )
	ent:DrawShadow( not ctx.shadowDisable )

	if ctx.physdis then
		ent:SetMoveType( MOVETYPE_NONE )
		ent.PhysgunDisabled = ctx.disablephysgun
		ent:SetUnFreezable( ctx.disablephysgun )
		ent.PrecisionPhysDisabled = true
	elseif ent.PrecisionPhysDisabled then
		-- Only undo what this tool did: other entities keep their own move type
		-- (NPCs, scripted entities) and PhysgunDisabled flags (e.g. set by admins).
		ent:SetMoveType( MOVETYPE_VPHYSICS )
		ent.PhysgunDisabled = false
		ent:SetUnFreezable( false )
		ent.PrecisionPhysDisabled = nil
	end

	phys:Wake()
end

------------------------------------------------------------------------
-- Repair
------------------------------------------------------------------------

local function Repair( tool, ent, phys )
	local state = tool.RepairState
	if not state then
		state = {}
		tool.RepairState = state
	end
	if state[ent] then return end

	local group = ent:GetCollisionGroup()
	local linear, angular = phys:GetDamping()
	state[ent] = { group = group, linear = linear, angular = angular }

	if group == COLLISION_GROUP_WORLD then
		ent:SetCollisionGroup( COLLISION_GROUP_NONE )
	elseif group == COLLISION_GROUP_NONE then
		ent:SetCollisionGroup( COLLISION_GROUP_WORLD )
	end
	if linear == 0 and angular == 0 then
		phys:SetDamping( 5, 5 )
	elseif linear == 5 and angular == 5 then
		phys:SetDamping( 0, 0 )
	end
	ent:SetPos( ent:GetPos() )
	phys:Wake()
end

--- Puts back exactly what Repair changed.
function Actions.RepairRestore( tool )
	local state = tool.RepairState
	tool.RepairState, tool.RepairToken = nil, nil
	if not state then return end

	for ent, saved in pairs( state ) do
		if IsValid( ent ) then
			if ent:GetCollisionGroup() ~= saved.group then
				ent:SetCollisionGroup( saved.group )
			end
			local phys = ent:GetPhysicsObject()
			if IsValid( phys ) then
				phys:SetDamping( saved.linear, saved.angular )
				phys:Wake()
			end
		end
	end
end

local function ScheduleRepairRestore( tool )
	-- A newer selection restores the old repair itself; the token makes this timer
	-- a no-op then, instead of clearing that newer selection.
	local token = {}
	tool.RepairToken = token
	timer.Simple( REPAIR_DURATION, function()
		if tool.RepairToken == token then
			tool:ClearSelection()
		end
	end )
end

------------------------------------------------------------------------
-- Constraint removal
------------------------------------------------------------------------

local function Remove( tool, ent, phys, ctx )
	local removal = ctx.removal

	if removal.parent and IsValid( ent:GetParent() ) then
		Actions.Unparent( ent )
	end
	if removal.nocollide then
		constraint.RemoveConstraints( ent, "NoCollide" )
		-- Also undoes "only collide with player". Parented props must stay non-solid.
		if not IsValid( ent:GetParent() ) and ent:GetPhysicsObjectCount() < 2 then
			phys:EnableCollisions( true )
		end
	end
	for _, entry in ipairs( REMOVAL_TYPES ) do
		if removal[entry[1]] then
			constraint.RemoveConstraints( ent, entry[2] )
		end
	end
	if removal.other then
		for _, constraintType in ipairs( OTHER_CONSTRAINTS ) do
			constraint.RemoveConstraints( ent, constraintType )
		end
	end
end

------------------------------------------------------------------------
-- Constraints
------------------------------------------------------------------------

-- Bone of the entity being constrained: the clicked bone for the first entity,
-- 0 for the rest of a contraption (ragdolls are skipped, so that's their only bone).
local function BoneFor( ent, ctx )
	return ent == ctx.ent1 and ctx.bone1 or 0
end

-- Weld takes a boolean nocollide; Axis/Ballsocket/AdvBallsocket compare it with 1.
local HANDLERS = {}

HANDLERS[MODE.APPLY] = Apply
HANDLERS[MODE.REPAIR] = Repair

HANDLERS[MODE.PARENT] = Parent

HANDLERS[MODE.WELD] = function( tool, ent, phys, ctx )
	if not ConstraintAllowed( ctx ) then return end
	Track( ctx, constraint.Weld( ent, ctx.ent2, BoneFor( ent, ctx ), ctx.bone2, ctx.forcelimit, ctx.nocollide ), "constraints", true )
end

HANDLERS[MODE.AXIS] = function( tool, ent, phys, ctx )
	if not ConstraintAllowed( ctx ) then return end
	Track( ctx, constraint.Axis( ent, ctx.ent2, BoneFor( ent, ctx ), ctx.bone2, ctx.lpos1, ctx.lpos2,
		ctx.forcelimit, ctx.torquelimit, ctx.friction, ctx.nocollideNum ), "constraints", true )
end

HANDLERS[MODE.BALLSOCKET] = function( tool, ent, phys, ctx )
	if not ConstraintAllowed( ctx ) then return end
	Track( ctx, constraint.Ballsocket( ent, ctx.ent2, BoneFor( ent, ctx ), ctx.bone2, ctx.lpos2,
		ctx.forcelimit, ctx.torquelimit, ctx.nocollideNum ), "constraints", true )
end

HANDLERS[MODE.ADVBALLSOCKET] = function( tool, ent, phys, ctx )
	if not ConstraintAllowed( ctx ) then return end
	local a = ctx.adv
	Track( ctx, constraint.AdvBallsocket( ent, ctx.ent2, BoneFor( ent, ctx ), ctx.bone2, ctx.lpos1, ctx.lpos2,
		ctx.forcelimit, ctx.torquelimit,
		a.xmin, a.ymin, a.zmin, a.xmax, a.ymax, a.zmax, a.xfric, a.yfric, a.zfric,
		a.freemove, ctx.nocollideNum ), "constraints", true )
end

HANDLERS[MODE.SLIDER] = function( tool, ent, phys, ctx )
	if not ConstraintAllowed( ctx ) then return end
	local bone1 = BoneFor( ent, ctx )
	local slider = constraint.Slider( ent, ctx.ent2, bone1, ctx.bone2, ctx.lpos1, ctx.lpos2, ctx.width )
	if not IsValid( slider ) then return end
	Track( ctx, slider, "constraints", true )

	if ctx.sliderFix then
		-- Between this entity and the target (used to always be the first entity,
		-- which stacked duplicate locks on it in entire-contraption mode).
		for _, limits in ipairs( SLIDER_FIX ) do
			Track( ctx, constraint.AdvBallsocket( ent, ctx.ent2, bone1, ctx.bone2, ctx.lpos1, ctx.lpos2, 0, 0, unpack( limits ) ), "constraints", true )
		end
	end
end

------------------------------------------------------------------------
-- Running a mode
------------------------------------------------------------------------

local function BuildContext( tool, mode, ent1 )
	local ctx = {
		mode      = mode,
		ply       = tool:GetOwner(),
		ent1      = ent1,
		ent2      = tool:GetEnt( 2 ),
		bone1     = tool:GetBone( 1 ),
		lpos1     = tool:GetLocalPos( 1 ),
		freeze    = ReadBool( tool, "freeze", true ),
		nocollide = ReadBool( tool, "nocollide", true ),
		entire    = ReadBool( tool, "entirecontrap", false ),
		created   = {},
	}
	if tool:NumObjects() >= 2 then
		ctx.bone2 = tool:GetBone( 2 )
		ctx.lpos2 = tool:GetLocalPos( 2 )
	end

	if mode == MODE.APPLY then
		ctx.autorotate    = ReadBool( tool, "autorotate", false )
		ctx.nocollideall  = ReadBool( tool, "nocollideall", false )
		ctx.shadowDisable = ReadBool( tool, "ShadowDisable", false )
		ctx.physdis       = ReadBool( tool, "physdisable", false )
	end
	if mode == MODE.APPLY or mode == MODE.PARENT then
		ctx.disablephysgun = not ReadBool( tool, "allowphysgun", false )
	end

	if mode >= MODE.WELD and mode <= MODE.SLIDER then
		ctx.countConstraints = ConVarExists( "sbox_maxconstraints" )
		ctx.nocollideNum     = ctx.nocollide and 1 or 0
		ctx.forcelimit       = ReadNumber( tool, "forcelimit", 0, 0 )
		ctx.torquelimit      = ReadNumber( tool, "torquelimit", 0, 0 )
	end
	if mode == MODE.AXIS then
		ctx.friction = ReadNumber( tool, "friction", 0, 0 )
	elseif mode == MODE.ADVBALLSOCKET then
		ctx.adv = {
			xmin  = ReadNumber( tool, "XRotMin", -180, -180, 180 ),
			ymin  = ReadNumber( tool, "YRotMin", -180, -180, 180 ),
			zmin  = ReadNumber( tool, "ZRotMin", -180, -180, 180 ),
			xmax  = ReadNumber( tool, "XRotMax", 180, -180, 180 ),
			ymax  = ReadNumber( tool, "YRotMax", 180, -180, 180 ),
			zmax  = ReadNumber( tool, "ZRotMax", 180, -180, 180 ),
			xfric = ReadNumber( tool, "XRotFric", 0, 0 ),
			yfric = ReadNumber( tool, "YRotFric", 0, 0 ),
			zfric = ReadNumber( tool, "ZRotFric", 0, 0 ),
			freemove = ReadBool( tool, "FreeMov", false ) and 1 or 0,
		}
	elseif mode == MODE.SLIDER then
		ctx.width     = ReadNumber( tool, "width", 1, 0, Util.MAX_SLIDER_WIDTH )
		ctx.sliderFix = not ReadBool( tool, "disablesliderfix", false )
	elseif mode == MODE.REMOVE then
		ctx.removal = {}
		for _, option in ipairs( REMOVAL_OPTIONS ) do
			ctx.removal[option] = ReadBool( tool, "removal_" .. option, true )
		end
	end

	return ctx
end

local function ProcessEntity( tool, ent, ctx )
	if not IsValid( ent ) or ent == ctx.ent2 then return false end
	local phys = ent:GetPhysicsObject()
	if not IsValid( phys ) then return false end

	-- Removal works on parented props and ragdolls too (it is how you unparent).
	if ctx.mode == MODE.REMOVE then
		Remove( tool, ent, phys, ctx )
		return true
	end
	if IsValid( ent:GetParent() ) or ent:GetPhysicsObjectCount() >= 2 then
		return false
	end

	if ctx.mode == MODE.MOVE and ctx.nocollide and IsValid( ctx.ent2 ) then
		Track( ctx, constraint.NoCollide( ent, ctx.ent2, 0, ctx.bone2 ), "nocollide", false )
	end

	local handler = HANDLERS[ctx.mode]
	if handler then
		handler( tool, ent, phys, ctx )
	end
	if ctx.stop then return false end

	if ctx.mode <= MODE.SLIDER then
		phys:EnableMotion( not ctx.freeze )
		phys:Wake()
	end
	return true
end

--- Runs `mode` on the tool's selection, then resets the tool.
function Actions.Execute( tool, mode )
	tool:SetStage( 0 )

	local ent1 = tool:GetEnt( 1 )
	if not IsValid( ent1 ) then
		tool:ClearSelection()
		tool:ClearObjects()
		return false
	end

	local ctx = BuildContext( tool, mode, ent1 )
	local tagged = tool.TaggedEnts or {}
	local ok = true

	if mode == MODE.PARENT and not IsValid( ctx.ent2 ) then
		tool:SendMessage( "Oops, Second Target was world or something invalid" )
		ok = false
	elseif mode == MODE.PARENT and ctx.ent2 == ent1 and #tagged <= 1 then
		tool:SendMessage( "Oops, Can't parent something to itself" )
		ok = false
	end

	if ok then
		if mode == MODE.APPLY then
			PrepareApply( ctx, tagged )
		end

		local count = 0
		for _, ent in ipairs( tagged ) do
			if ProcessEntity( tool, ent, ctx ) then
				count = count + 1
			end
			if ctx.stop then break end
		end

		FinishUndo( ctx )
		tool:SendMessage( count .. " items targeted for " .. ( Util.MODE_NAMES[mode] or "?" ) .. "." )
	end

	if mode == MODE.REPAIR and tool.RepairState then
		ScheduleRepairRestore( tool )
	else
		tool:ClearSelection()
	end
	tool:ClearObjects()
	return ok
end

------------------------------------------------------------------------
-- Push / pull
------------------------------------------------------------------------

--- Moves the aimed-at entity (or its whole contraption) along the hit normal.
-- direction: -1 push (secondary), 1 pull (reload). button: tool gun button for CanTool.
function Actions.Nudge( tool, trace, direction, button )
	local ent = trace.Entity
	if not IsValid( ent ) or ent:IsPlayer() then return false end
	local hitPhys = ent:GetPhysicsObjectNum( trace.PhysicsBone )
	if not IsValid( hitPhys ) then return false end

	local amount = ReadNumber( tool, "nudge", 25, -Util.MAX_NUDGE, Util.MAX_NUDGE )
	if ReadBool( tool, "nudgepercent", true ) then
		amount = amount / 100 * Util.FaceDepth( ent, trace.HitNormal )
	end
	amount = math.Clamp( amount, -Util.MAX_NUDGE, Util.MAX_NUDGE )
	local delta = trace.HitNormal * ( amount * direction )

	local entire = ReadBool( tool, "entirecontrap", false )
	local targets = tool:GetTargets( ent, entire, button )

	local restore, moved = {}, 0
	for _, target in ipairs( targets ) do
		local phys = ( target == ent ) and hitPhys or ( IsValid( target ) and target:GetPhysicsObject() )
		if IsValid( phys ) then
			restore[#restore + 1] = { target, target:GetPos() }
			local pos = phys:GetPos() + delta
			phys:SetPos( pos )
			phys:Wake()
			if target:GetMoveType() == MOVETYPE_NONE then -- physics disabled: move the entity too
				target:SetPos( pos )
			end
			moved = moved + 1
		end
	end

	if moved > 0 and ReadBool( tool, "nudgeundo", false ) then
		undo.Create( Util.UNDO.NUDGE )
			undo.AddFunction( RestorePositions, restore )
			undo.SetPlayer( tool:GetOwner() )
		undo.Finish()
	end

	local verb = direction < 0 and "pushed." or "pulled."
	if entire then
		tool:SendMessage( moved .. " items " .. verb )
	else
		tool:SendMessage( "target " .. verb )
	end
	return moved > 0
end

return Actions
