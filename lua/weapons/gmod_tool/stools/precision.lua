--[[
	Precision Tool

	This file is the tool itself: convars, clicks, the rotation stage and the
	ghost preview. The rest lives in lua/precision_tool/:
	  sh_util.lua       constants, input sanitising, snap maths   (both realms)
	  sv_selection.lua  contraptions, prop protection, highlight  (server)
	  sv_actions.lua    apply/constraints/parent/repair/removal/push-pull (server)
	  cl_menu.lua       language, control panel, menu commands    (client)
]]

TOOL.Category   = "Constraints"
TOOL.Name       = "#tool.precision.name"
TOOL.Command    = nil
TOOL.ConfigName = ""

TOOL.ClientConVar[ "mode" ]             = "1"
TOOL.ClientConVar[ "user" ]             = "1"

TOOL.ClientConVar[ "freeze" ]           = "1"
TOOL.ClientConVar[ "nocollide" ]        = "1"
TOOL.ClientConVar[ "nocollideall" ]     = "0"
TOOL.ClientConVar[ "rotation" ]         = "15"
TOOL.ClientConVar[ "rotate" ]           = "1"
TOOL.ClientConVar[ "offset" ]           = "0"
TOOL.ClientConVar[ "forcelimit" ]       = "0"
TOOL.ClientConVar[ "torquelimit" ]      = "0"
TOOL.ClientConVar[ "friction" ]         = "0"
TOOL.ClientConVar[ "width" ]            = "1"
TOOL.ClientConVar[ "offsetpercent" ]    = "1"
TOOL.ClientConVar[ "move" ]             = "1"
TOOL.ClientConVar[ "physdisable" ]      = "0"
TOOL.ClientConVar[ "ShadowDisable" ]    = "0"
TOOL.ClientConVar[ "allowphysgun" ]     = "0"
TOOL.ClientConVar[ "autorotate" ]       = "0"
TOOL.ClientConVar[ "entirecontrap" ]    = "0"
TOOL.ClientConVar[ "nudge" ]            = "25"
TOOL.ClientConVar[ "nudgepercent" ]     = "1"
TOOL.ClientConVar[ "disablesliderfix" ] = "0"

-- Adv. ballsocket
TOOL.ClientConVar[ "XRotMin" ]          = "-180"
TOOL.ClientConVar[ "XRotMax" ]          = "180"
TOOL.ClientConVar[ "YRotMin" ]          = "-180"
TOOL.ClientConVar[ "YRotMax" ]          = "180"
TOOL.ClientConVar[ "ZRotMin" ]          = "-180"
TOOL.ClientConVar[ "ZRotMax" ]          = "180"
TOOL.ClientConVar[ "XRotFric" ]         = "0"
TOOL.ClientConVar[ "YRotFric" ]         = "0"
TOOL.ClientConVar[ "ZRotFric" ]         = "0"
TOOL.ClientConVar[ "FreeMov" ]          = "0"

-- Removal
TOOL.ClientConVar[ "removal_nocollide" ]     = "1"
TOOL.ClientConVar[ "removal_weld" ]          = "1"
TOOL.ClientConVar[ "removal_axis" ]          = "1"
TOOL.ClientConVar[ "removal_ballsocket" ]    = "1"
TOOL.ClientConVar[ "removal_advballsocket" ] = "1"
TOOL.ClientConVar[ "removal_slider" ]        = "1"
TOOL.ClientConVar[ "removal_parent" ]        = "1"
TOOL.ClientConVar[ "removal_other" ]         = "1"

-- General options (not saved in presets)
TOOL.ClientConVar[ "enablefeedback" ]   = "1"
TOOL.ClientConVar[ "chatfeedback" ]     = "1"
TOOL.ClientConVar[ "nudgeundo" ]        = "0"
TOOL.ClientConVar[ "moveundo" ]         = "1"
TOOL.ClientConVar[ "rotateundo" ]       = "1"

if SERVER then
	AddCSLuaFile( "precision_tool/sh_util.lua" )
	AddCSLuaFile( "precision_tool/cl_menu.lua" )
end

local Util = include( "precision_tool/sh_util.lua" )
local MODE = Util.MODE

local Selection, Actions
if SERVER then
	Selection = include( "precision_tool/sv_selection.lua" )
	Actions   = include( "precision_tool/sv_actions.lua" )
end

if CLIENT then
	local Menu = include( "precision_tool/cl_menu.lua" )
	local defaults = {}
	for name, value in pairs( TOOL.ClientConVar ) do
		defaults[ "precision_" .. name ] = value
	end
	Menu.SetPresetConVars( defaults )
	TOOL.BuildCPanel = Menu.BuildCPanel
end

-- Same contents mask the tool gun traces with, so the ghost previews what a click would hit.
local TOOL_TRACE_MASK = bit.bor( CONTENTS_SOLID, CONTENTS_MOVEABLE, CONTENTS_MONSTER, CONTENTS_WINDOW, CONTENTS_DEBRIS, CONTENTS_GRATE, CONTENTS_AUX )
-- Rotation stage: degrees per unit of mouse movement.
local MOUSE_DEGREES = 0.02

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

--- Settings for one operation, read once on the first click so changing
-- options halfway through (e.g. the mode) can't leave it in a mixed state.
function TOOL:ReadOperation()
	local mode = Util.ReadMode( self )
	return {
		mode     = mode,
		moving   = Util.IsMovingMode( mode, Util.ReadBool( self, "move", true ) ),
		rotating = Util.ReadBool( self, "rotate", true ),
		entire   = Util.ReadBool( self, "entirecontrap", false ),
	}
end

-- First click: something with physics that we may move. Parented and
-- physics-disabled props (MOVETYPE_NONE) only in modes that don't move them.
local function IsValidFirstTarget( trace, mode )
	local ent = trace.Entity
	if not IsValid( ent ) or ent:IsPlayer() then return false end
	if CLIENT then return true end -- physics state isn't reliable clientside; the server decides

	if not IsValid( ent:GetPhysicsObjectNum( trace.PhysicsBone ) ) then return false end
	local moveType = ent:GetMoveType()
	if moveType == MOVETYPE_VPHYSICS then return true end
	if moveType == MOVETYPE_NONE and ( IsValid( ent:GetParent() ) or ent.PrecisionPhysDisabled ) then
		return mode == MODE.APPLY or mode == MODE.REMOVE
	end
	return false
end

-- Second click: the world or any entity except players.
local function IsValidSecondTarget( trace )
	local ent = trace.Entity
	return ent:IsWorld() or ( IsValid( ent ) and not ent:IsPlayer() )
end

function TOOL:SendMessage( message )
	if self:GetClientNumber( "enablefeedback" ) == 0 then return end
	if self:GetClientNumber( "chatfeedback" ) == 1 then
		self:GetOwner():PrintMessage( HUD_PRINTTALK, "Tool: " .. message )
	else
		self:GetOwner():PrintMessage( HUD_PRINTCENTER, message )
	end
end

------------------------------------------------------------------------
-- Selection
------------------------------------------------------------------------

--- Entities an operation started on `ent` may touch: `ent` alone, or everything
-- constrained to it that prop protection lets the player use the tool on.
-- Returns the list and how many entities were left out.
function TOOL:GetTargets( ent, entire, button )
	if not entire then return { ent }, 0 end
	return Selection.FilterToolable( self:GetOwner(), Selection.GetConstrainedEntities( ent ), self, button, ent )
end

function TOOL:SelectEnts( startEnt, allConnected )
	self:ClearSelection()
	if CLIENT then return end

	local ply = self:GetOwner()
	local candidates, denied = self:GetTargets( startEnt, allConnected, 1 )
	local tagged = {}
	for _, ent in ipairs( candidates ) do
		if IsValid( ent ) and IsValid( ent:GetPhysicsObject() ) then
			tagged[#tagged + 1] = ent
			Selection.Highlight( ply, ent )
		end
	end
	self.TaggedEnts = tagged
	self.SelectionOwner = ply

	if allConnected then
		local message = #tagged .. " objects selected."
		if denied > 0 then
			message = message .. " (" .. denied .. " skipped: not yours)"
		end
		self:SendMessage( message )
	end
end

function TOOL:ClearSelection()
	if SERVER then
		Actions.RepairRestore( self )
		-- Not GetOwner(): this also runs from a timer, possibly after the weapon is gone.
		local ply = self.SelectionOwner
		for _, ent in ipairs( self.TaggedEnts or {} ) do
			Selection.Unhighlight( ply, ent )
		end
		self.SelectionOwner = nil
	end
	self.TaggedEnts = {}
end

function TOOL:Execute( mode )
	if CLIENT then
		self:ClearSelection()
		self:ClearObjects()
		return
	end
	Actions.Execute( self, mode )
end

------------------------------------------------------------------------
-- Move and rotate
------------------------------------------------------------------------

--- Snaps entity 1 onto the second click (server only).
function TOOL:DoMove()
	local ent1, phys1 = self:GetEnt( 1 ), self:GetPhys( 1 )
	if not IsValid( phys1 ) then return false end

	-- Captured before entity 1 moves: when both clicks are on the same entity
	-- the second point would otherwise move along with it.
	local ent2 = self:GetEnt( 2 )
	local pos2, norm2 = self:GetPos( 2 ), self:GetNormal( 2 )

	if Util.ReadBool( self, "moveundo", true ) then
		Actions.AddTransformUndo( self:GetOwner(), Util.UNDO.MOVE, ent1 )
	end

	local offset     = Util.ReadNumber( self, "offset", 0, -Util.MAX_OFFSET, Util.MAX_OFFSET )
	local percent    = Util.ReadBool( self, "offsetpercent", true )
	local autorotate = Util.ReadBool( self, "autorotate", false )

	local targetPos, targetAng, snappedNorm = Util.ComputeSnap( phys1, self:GetNormal( 1 ), self:GetLocalPos( 1 ),
		pos2, norm2, ent2, offset, percent, autorotate )

	phys1:SetAngles( targetAng )
	phys1:SetPos( targetPos )
	phys1:EnableMotion( false )
	phys1:Wake()

	-- For the rotation stage, which keeps the two points together.
	self.MoveTarget = {
		fixed = ent1 == ent2,
		pos = pos2,
		norm = snappedNorm,
		offset = offset,
		percent = percent,
		autorotate = autorotate,
	}
	return true
end

function TOOL:StartRotate()
	if CLIENT then return end -- rotation runs on the server only
	local ent, phys = self:GetEnt( 1 ), self:GetPhys( 1 )

	if Util.ReadBool( self, "rotateundo", true ) then
		Actions.AddTransformUndo( self:GetOwner(), Util.UNDO.ROTATE, ent )
	end
	if IsValid( phys ) then
		phys:EnableMotion( false ) -- else it drifts
	end

	local snap = Util.ReadNumber( self, "rotation", 15, Util.MIN_ROTATION_SNAP, Util.MAX_ROTATION_SNAP )

	-- Main axis: the clicked face's normal. Y/Z: two axes perpendicular to it.
	local axis = self:GetNormal( 1 )
	local axisY = axis:Cross( ent:GetUp() )
	if Util.WithinABit( axisY, vector_origin ) then
		axisY = axis:Cross( ent:GetForward() )
	end
	axisY:Normalize()
	local axisZ = axisY:Cross( axis )
	axisZ:Normalize()

	local start = -( ( snap / 2 ) % snap )
	self.Rotation = {
		snap = snap,
		pivot = self:GetPos( 1 ),
		axes = {
			{ dir = axis,  real = 0, last = start }, -- mouse only
			{ dir = axisY, real = 0, last = start }, -- holding reload
			{ dir = axisZ, real = 0, last = start }, -- holding secondary
		},
	}
end

--- One tick of the rotation stage (server).
function TOOL:ThinkRotate()
	local rot, phys1 = self.Rotation, self:GetPhys( 1 )
	if not rot or not IsValid( phys1 ) then return end

	local ply = self:GetOwner()
	local axis = rot.axes[ ply:KeyDown( IN_RELOAD ) and 2 or ( ply:KeyDown( IN_ATTACK2 ) and 3 or 1 ) ]

	-- Accumulate mouse movement, but only turn in whole snap steps.
	local real = axis.real + ply:GetCurrentCommand():GetMouseX() * MOUSE_DEGREES
	local snapped = real - ( ( real + rot.snap / 2 ) % rot.snap )
	local change = axis.last - snapped
	axis.real, axis.last = real, snapped

	local target = self.MoveTarget
	local follows = target and not target.fixed and IsValid( self:GetEnt( 2 ) )
	if change == 0 and not follows then return end

	if change ~= 0 then
		phys1:SetAngles( phys1:RotateAroundAxis( axis.dir, change ) )
	end

	-- Origin relative to the clicked point, after the rotation.
	local grip = phys1:GetPos() - self:GetPos( 1 )
	local pos
	if target then
		-- Keep the clicked points joined (the target may move if it's unfrozen).
		local anchor, norm = target.pos, target.norm
		if not target.fixed then
			anchor, norm = self:GetPos( 2 ), self:GetNormal( 2 )
			if target.autorotate then norm = Util.SnapNormal( norm ) end
		end
		pos = anchor + grip + Util.SurfaceOffset( norm, self:GetEnt( 2 ), target.offset, target.percent )
	else
		-- Turn around the clicked point.
		pos = rot.pivot + grip
	end
	phys1:SetPos( pos )
	phys1:Wake()
end

function TOOL:UpdateCustomGhost( ghost, ply )
	if not IsValid( ghost ) then return end
	local ent1 = self:GetEnt( 1 )
	if not IsValid( ent1 ) then return end

	local tr = util.GetPlayerTrace( ply )
	tr.mask = TOOL_TRACE_MASK
	local trace = util.TraceLine( tr )
	if not trace.Hit then return end

	-- Same maths as DoMove, so the preview matches where the prop ends up.
	local pos, ang = Util.ComputeSnap( ent1, self:GetNormal( 1 ), self:GetLocalPos( 1 ),
		trace.HitPos, trace.HitNormal, trace.Entity,
		Util.ReadNumber( self, "offset", 0, -Util.MAX_OFFSET, Util.MAX_OFFSET ),
		Util.ReadBool( self, "offsetpercent", true ),
		Util.ReadBool( self, "autorotate", false ) )

	ghost:SetAngles( ang )
	ghost:SetPos( pos )
end

------------------------------------------------------------------------
-- Tool hooks
------------------------------------------------------------------------

-- Stage 0: pick the target. 1: pick the second target. 2: rotating.
function TOOL:LeftClick( trace )
	local stage = self:GetStage()

	if stage == 0 then
		local op = self:ReadOperation()
		if not IsValidFirstTarget( trace, op.mode ) then return false end

		local ent = trace.Entity
		self.PrecisionOp, self.MoveTarget, self.Rotation = op, nil, nil
		self:SetObject( 1, ent, trace.HitPos, ent:GetPhysicsObjectNum( trace.PhysicsBone ), trace.PhysicsBone, trace.HitNormal )
		self:SelectEnts( ent, op.entire or op.mode == MODE.REPAIR )

		local mode = op.mode
		if mode == MODE.APPLY or mode == MODE.REPAIR or mode == MODE.REMOVE then
			self:Execute( mode )
		elseif mode == MODE.PARENT then
			self:SetStage( 1 )
		elseif op.moving then
			self:StartGhostEntity( ent )
			self:SetStage( 1 )
		elseif mode == MODE.ROTATE then
			self:StartRotate()
			self:SetStage( 2 )
		else
			self:SetStage( 1 )
		end
		return true
	end

	local op = self.PrecisionOp or self:ReadOperation()

	if stage == 1 then
		if not IsValidSecondTarget( trace ) then return false end
		self:SetObject( 2, trace.Entity, trace.HitPos, trace.Entity:GetPhysicsObjectNum( trace.PhysicsBone ), trace.PhysicsBone, trace.HitNormal )

		if op.mode == MODE.PARENT then
			self:Execute( op.mode )
			return true
		end

		if op.moving then
			self:ReleaseGhostEntity()
			if CLIENT then return true end
			self:DoMove()
		end
		if op.rotating then
			self:StartRotate()
			self:SetStage( 2 )
		else
			self:Execute( op.mode )
		end
	else -- rotation done
		self:Execute( op.mode )
	end
	return true
end

-- While rotating, secondary/reload are held to pick the rotation axis.
function TOOL:RightClick( trace )
	if self:GetStage() == 2 then return false end
	if CLIENT then return true end
	return Actions.Nudge( self, trace, -1, 2 )
end

function TOOL:Reload( trace )
	if self:GetStage() == 2 then return false end
	if CLIENT then return true end
	return Actions.Nudge( self, trace, 1, 3 )
end

function TOOL:Think()
	if self:NumObjects() < 1 then
		-- The objects can be dropped without us being told (target removed, ...):
		-- don't leave the selection highlighted. A pending repair clears itself.
		if SERVER and self.TaggedEnts and self.TaggedEnts[1] and not self.RepairToken then
			self:ClearSelection()
		end
		return
	end

	local stage = self:GetStage()
	if stage == 1 then
		-- The ghost only exists on the realm that draws it.
		if self.GhostEntity then
			self:UpdateCustomGhost( self.GhostEntity, self:GetOwner() )
		end
	elseif stage == 2 and SERVER then
		self:ThinkRotate()
	end
end

function TOOL:FreezeMovement()
	return self:GetStage() == 2 -- the mouse rotates the prop instead of the view
end

function TOOL:Holster()
	self:ClearObjects()
	self:SetStage( 0 )
	self:ClearSelection()
	self.PrecisionOp, self.MoveTarget, self.Rotation = nil, nil, nil
end
