
TOOL.Category		= "Constraints"
TOOL.Name			= "#tool.precision.name"
TOOL.Command		= nil
TOOL.ConfigName		= ""

TOOL.ClientConVar[ "mode" ]	 			= "1"
TOOL.ClientConVar[ "user" ] 			= "1"

TOOL.ClientConVar[ "freeze" ]	 		= "1"
TOOL.ClientConVar[ "nocollide" ]		= "1"
TOOL.ClientConVar[ "nocollideall" ]		= "0"
TOOL.ClientConVar[ "rotation" ] 		= "15"
TOOL.ClientConVar[ "rotate" ] 			= "1"
TOOL.ClientConVar[ "offset" ]	 		= "0"
TOOL.ClientConVar[ "forcelimit" ]		= "0"
TOOL.ClientConVar[ "torquelimit" ] 		= "0"
TOOL.ClientConVar[ "friction" ]	 		= "0"
TOOL.ClientConVar[ "width" ]	 		= "1"
TOOL.ClientConVar[ "offsetpercent" ] 	= "1"
TOOL.ClientConVar[ "removal" ]	 		= "0"
TOOL.ClientConVar[ "move" ]	 			= "1"
TOOL.ClientConVar[ "physdisable" ]		= "0"
TOOL.ClientConVar[ "ShadowDisable" ]	= "0"
TOOL.ClientConVar[ "allowphysgun" ]		= "0"
TOOL.ClientConVar[ "autorotate" ]		= "0"
TOOL.ClientConVar[ "entirecontrap" ]	= "0"
TOOL.ClientConVar[ "nudge" ]			= "25"
TOOL.ClientConVar[ "nudgepercent" ]		= "1"
TOOL.ClientConVar[ "disablesliderfix" ]	= "0"

--adv ballsocket
TOOL.ClientConVar[ "XRotMin" ]		= "-180"
TOOL.ClientConVar[ "XRotMax" ]		= "180"
TOOL.ClientConVar[ "YRotMin" ]		= "-180"
TOOL.ClientConVar[ "YRotMax" ]		= "180"
TOOL.ClientConVar[ "ZRotMin" ]		= "-180"
TOOL.ClientConVar[ "ZRotMax" ]		= "180"
TOOL.ClientConVar[ "XRotFric" ]		= "0"
TOOL.ClientConVar[ "YRotFric" ]		= "0"
TOOL.ClientConVar[ "ZRotFric" ]		= "0"
TOOL.ClientConVar[ "FreeMov" ]		= "0"

--Removal
TOOL.ClientConVar[ "removal_nocollide" ]	= "1"
TOOL.ClientConVar[ "removal_weld" ]	 		= "1"
TOOL.ClientConVar[ "removal_axis" ]	 		= "1"
TOOL.ClientConVar[ "removal_ballsocket" ]	= "1"
TOOL.ClientConVar[ "removal_advballsocket" ]= "1"
TOOL.ClientConVar[ "removal_slider" ]	 	= "1"
TOOL.ClientConVar[ "removal_parent" ]	 	= "1"
TOOL.ClientConVar[ "removal_other" ]	 	= "1"


TOOL.ClientConVar[ "enablefeedback" ]	= "1"
TOOL.ClientConVar[ "chatfeedback" ]		= "1"
TOOL.ClientConVar[ "nudgeundo" ]		= "0"
TOOL.ClientConVar[ "moveundo" ]			= "1"
TOOL.ClientConVar[ "rotateundo" ]		= "1"

local math = math
local util = util
local vector_up = vector_up
local vector_origin = vector_origin
local vector_front = Vector(0, 1, 0)

local MODE_NAMES = { "apply", "rotate", "move", "weld", "axis", "ballsocket", "adv. ballsocket", "slider", "parenting", "repair", "constraint removal" }

local MODE_APPLY    = 1
local MODE_ROTATE   = 2
local MODE_MOVE     = 3
local MODE_WELD     = 4
local MODE_AXIS     = 5
local MODE_BSOCK    = 6
local MODE_ADVBSOCK = 7
local MODE_SLIDER   = 8
local MODE_PARENT   = 9
local MODE_REPAIR   = 10
local MODE_REMOVE   = 11

local function snap45( ang )
	ang.p = math.Round( ang.p / 45 ) * 45
	ang.r = math.Round( ang.r / 45 ) * 45
	ang.y = math.Round( ang.y / 45 ) * 45
	return ang
end

function TOOL:GetFaceDepth( ent, norm )
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()
	if self:WithinABit( norm, ent:GetForward() ) then
		return math.abs( maxs.x - mins.x ) - 0.5
	elseif self:WithinABit( norm, ent:GetRight() ) then
		return math.abs( maxs.y - mins.y ) - 0.5
	end
	return math.abs( maxs.z - mins.z ) - 0.5
end

function TOOL:DoParent( Ent1, Ent2 )
	local TempEnt = Ent2
	if not (Ent1 and Ent1:IsValid() and Ent1:EntIndex() ~= 0) then
		self:SendMessage( "Oops, First Target was world or something invalid" )
		return
	end
	if not (Ent2 and Ent2:IsValid() and Ent2:EntIndex() ~= 0) then
		self:SendMessage( "Oops, Second Target was world or something invalid" )
		return
	end
	if ( Ent1 == Ent2 ) then
		self:SendMessage( "Oops, Can't parent something to itself" )
		return
	end
	Ent1:SetMoveType(MOVETYPE_NONE)
	local disablephysgun = self:GetClientNumber( "allowphysgun" ) == 0
	Ent1.PhysgunDisabled = disablephysgun
	Ent1:SetUnFreezable( disablephysgun )
	local Phys1 = Ent1:GetPhysicsObject()
	if Phys1:IsValid() then
		Phys1:EnableCollisions( false )
	end
	while true do
		if ( not TempEnt:GetParent():IsValid() ) then
			Ent1:SetParent( Ent2 )
			if self:GetClientNumber( "entirecontrap" ) == 0 then self:SendMessage( "Parent Set." ) end
			Phys1:Wake()
			break
		elseif ( TempEnt:GetParent() == Ent1 ) then
			UndoParent( TempEnt )
			timer.Simple( 0.1, function() -- break closed parent loop without crashing
				Ent1:SetParent( Ent2 )
			end)
			self:SendMessage( "Oops, Closed Parent Loop Detected; Broken loop and set parent." )
			break
		else
			TempEnt = TempEnt:GetParent()
		end
	end
	Phys1:Wake()
end

function TOOL:UndoParent( Ent1 )
	Ent1:SetParent( nil )
	Ent1:SetMoveType(MOVETYPE_VPHYSICS)
	Ent1.PhysgunDisabled = false
	Ent1:SetUnFreezable( false )
	local Phys1 = Ent1:GetPhysicsObject()
	if Phys1:IsValid() then
		Phys1:EnableCollisions( true )
		Phys1:Wake()
	end
end

function TOOL:DoApply(CurrentEnt, FirstEnt, autorotate, nocollideall, ShadowDisable, physdis, disablephysgun )
	local CurrentPhys = CurrentEnt:GetPhysicsObject()
	
	if ( autorotate ) then
		if ( CurrentEnt == FirstEnt ) then -- snap-rotate original first; rest orbits around it
			local angle = CurrentPhys:RotateAroundAxis( vector_up, 0 )
			self.anglechange = Vector( angle.p - (math.Round(angle.p/45))*45, angle.r - (math.Round(angle.r/45))*45, angle.y - (math.Round(angle.y/45))*45 )
			if ( table.Count(self.TaggedEnts) == 1 ) then
				angle.p = (math.Round(angle.p/45))*45
				angle.r = (math.Round(angle.r/45))*45--Only rotate on these axies if it's singular.
			end
			angle.y = (math.Round(angle.y/45))*45
			CurrentPhys:SetAngles( angle )
		else
			local cp = CurrentEnt:GetPos()
			local fp = FirstEnt:GetPos()
			local dx = cp.x - fp.x
			local dy = cp.y - fp.y
			local distance = math.sqrt(dx*dx + dy*dy)
			local theta = math.atan2(dy, dx) - math.rad(self.anglechange.z)
			CurrentEnt:SetPos( Vector(
				fp.x + distance * math.cos(theta),
				fp.y + distance * math.sin(theta),
				cp.z
			) )
			CurrentPhys:SetAngles( CurrentPhys:RotateAroundAxis( -vector_up, self.anglechange.z ) )
		end
	end

	CurrentPhys:EnableCollisions( not nocollideall )
	CurrentEnt:DrawShadow( not ShadowDisable )
	if physdis then
		CurrentEnt:SetMoveType(MOVETYPE_NONE)
		CurrentEnt.PhysgunDisabled = disablephysgun
		CurrentEnt:SetUnFreezable( disablephysgun )
	else
		CurrentEnt:SetMoveType(MOVETYPE_VPHYSICS)
		CurrentEnt.PhysgunDisabled = false
		CurrentEnt:SetUnFreezable( false )
	end
	CurrentPhys:Wake()
end

function TOOL:CreateUndo(constraint,undoname)
	if (constraint) then
		undo.Create(undoname)
		undo.AddEntity( constraint )
		undo.SetPlayer( self:GetOwner() )
		undo.Finish()
		self:GetOwner():AddCleanup( "constraints", constraint )
	end
end

function TOOL:UndoRepairToggle()
	for _, CurrentEnt in ipairs(self.TaggedEnts) do
		if ( CurrentEnt and CurrentEnt:IsValid() ) then
			local CurrentPhys = CurrentEnt:GetPhysicsObject()
			if ( CurrentPhys:IsValid() and not CurrentEnt:GetParent():IsValid() ) then
				if ( CurrentEnt:GetPhysicsObjectCount() < 2 ) then -- skip ragdolls
					if ( CurrentEnt:GetCollisionGroup() == COLLISION_GROUP_WORLD ) then
						CurrentEnt:SetCollisionGroup( COLLISION_GROUP_NONE )
					elseif ( CurrentEnt:GetCollisionGroup() == COLLISION_GROUP_NONE ) then
						CurrentEnt:SetCollisionGroup( COLLISION_GROUP_WORLD )
					end
					local speeddamp, angledamp = CurrentPhys:GetDamping()
					if ( speeddamp == 0 and angledamp == 0 ) then
						CurrentPhys:SetDamping( 5, 5 )
					elseif ( speeddamp == 5 and angledamp == 5 ) then
						CurrentPhys:SetDamping( 0, 0 )
					end
					CurrentPhys:Wake()
				end
			end
		end
	end
	self.RepairTodo = false
end

local function ApplySliderFix( ent1, ent2, bone1, bone2, lpos1, lpos2 )
	local c2 = constraint.AdvBallsocket( ent1, ent2, bone1, bone2, lpos1, lpos2, 0, 0, 0, -180, -180, 0, 180, 180, 50, 0, 0, 1, 0 )
	local c3 = constraint.AdvBallsocket( ent1, ent2, bone1, bone2, lpos1, lpos2, 0, 0, -180, 0, -180, 180, 0, 180, 0, 50, 0, 1, 0 )
	local c4 = constraint.AdvBallsocket( ent1, ent2, bone1, bone2, lpos1, lpos2, 0, 0, -180, -180, 0, 180, 180, 0, 0, 0, 50, 1, 0 )
	return c2, c3, c4
end

local function HandleApply( tool, ent, ctx )
	tool:DoApply( ent, ctx.ent1, ctx.autorotate, ctx.nocollideall, ctx.ShadowDisable, ctx.physdis, ctx.disablephysgun )
end

local function HandleWeld( tool, ent, ctx )
	tool:CreateUndo( constraint.Weld( ent, ctx.ent2, 0, ctx.bone2, ctx.forcelimit, ctx.nc ), "Precision_Weld" )
end

local function HandleAxis( tool, ent, ctx )
	tool:CreateUndo( constraint.Axis( ent, ctx.ent2, ctx.bone1, ctx.bone2, ctx.lpos1, ctx.lpos2, ctx.forcelimit, ctx.torquelimit, ctx.friction, ctx.nc ), "Precision_Axis" )
end

local function HandleBallsocket( tool, ent, ctx )
	tool:CreateUndo( constraint.Ballsocket( ent, ctx.ent2, 0, ctx.bone2, ctx.lpos2, ctx.forcelimit, ctx.torquelimit, ctx.nc ), "Precision_Ballsocket" )
end

local function HandleAdvBallsocket( tool, ent, ctx )
	local c = constraint.AdvBallsocket( ent, ctx.ent2, 0, ctx.bone2, ctx.lpos1, ctx.lpos2,
		ctx.forcelimit, ctx.torquelimit,
		ctx.XRotMin, ctx.YRotMin, ctx.ZRotMin,
		ctx.XRotMax, ctx.YRotMax, ctx.ZRotMax,
		ctx.XRotFric, ctx.YRotFric, ctx.ZRotFric,
		ctx.FreeMov, ctx.nc )
	tool:CreateUndo( c, "Precision_Advanced_Ballsocket" )
end

local function HandleSlider( tool, ent, ctx )
	local c0 = constraint.Slider( ent, ctx.ent2, 0, ctx.bone2, ctx.lpos1, ctx.lpos2, ctx.width )
	if not c0 then return end
	undo.Create( "Precision_Slider" )
	if ctx.sliderfix then
		local c2, c3, c4 = ApplySliderFix( ctx.ent1, ctx.ent2, ctx.bone1, ctx.bone2, ctx.lpos1, ctx.lpos2 )
		if c2 then undo.AddEntity( c2 ) end
		if c3 then undo.AddEntity( c3 ) end
		if c4 then undo.AddEntity( c4 ) end
	end
	undo.AddEntity( c0 )
	undo.SetPlayer( tool:GetOwner() )
	undo.Finish()
	tool:GetOwner():AddCleanup( "constraints", c0 )
end

local function HandleParent( tool, ent, ctx )
	tool:DoParent( ent, ctx.ent2 )
end

local function HandleRepair( tool, ent, ctx )
	if tool.RepairTodo then return end
	local phys = ent:GetPhysicsObject()
	if not phys:IsValid() then return end
	if ent:GetCollisionGroup() == COLLISION_GROUP_WORLD then
		ent:SetCollisionGroup( COLLISION_GROUP_NONE )
	elseif ent:GetCollisionGroup() == COLLISION_GROUP_NONE then
		ent:SetCollisionGroup( COLLISION_GROUP_WORLD )
	end
	local sd, ad = phys:GetDamping()
	if sd == 0 and ad == 0 then phys:SetDamping( 5, 5 )
	elseif sd == 5 and ad == 5 then phys:SetDamping( 0, 0 ) end
	phys:Wake()
end

local function HandleRemove( tool, ent, ctx )
	local phys = ent:GetPhysicsObject()
	if ctx.removal_nocollide then
		constraint.RemoveConstraints( ent, "NoCollide" )
		phys:EnableCollisions( true )
	end
	if ctx.removal_weld          then constraint.RemoveConstraints( ent, "Weld" ) end
	if ctx.removal_axis          then constraint.RemoveConstraints( ent, "Axis" ) end
	if ctx.removal_ballsocket    then constraint.RemoveConstraints( ent, "Ballsocket" ) end
	if ctx.removal_advballsocket then constraint.RemoveConstraints( ent, "AdvBallsocket" ) end
	if ctx.removal_slider        then constraint.RemoveConstraints( ent, "Slider" ) end
	if ctx.removal_parent and ent:GetParent():IsValid() then
		tool:UndoParent( ent )
	end
	if ctx.removal_other then
		for _, t in ipairs{ "Elastic","Hydraulic","Keepupright","Motor","Muscle","Pulley","Rope","Winch" } do
			constraint.RemoveConstraints( ent, t )
		end
	end
end

local MODE_HANDLERS = {
	[MODE_APPLY]    = HandleApply,
	[MODE_WELD]     = HandleWeld,
	[MODE_AXIS]     = HandleAxis,
	[MODE_BSOCK]    = HandleBallsocket,
	[MODE_ADVBSOCK] = HandleAdvBallsocket,
	[MODE_SLIDER]   = HandleSlider,
	[MODE_PARENT]   = HandleParent,
	[MODE_REPAIR]   = HandleRepair,
	[MODE_REMOVE]   = HandleRemove,
}

local function ProcessConstraintEnt( tool, ent, ctx )
	if not (ent and ent:IsValid()) then return end
	if ent == ctx.ent2 then return end
	local phys = ent:GetPhysicsObject()
	if not phys:IsValid() or ent:GetParent():IsValid() then return end
	if ent:GetPhysicsObjectCount() >= 2 then return end
	if ctx.nc and (ctx.mode == MODE_APPLY or ctx.mode == MODE_MOVE) then
		constraint.NoCollide( ent, ctx.ent2, 0, ctx.bone2 )
	end
	local handler = MODE_HANDLERS[ctx.mode]
	if handler then handler( tool, ent, ctx ) end
	if ctx.mode <= MODE_SLIDER then
		phys:EnableMotion( not ctx.freeze )
		phys:Wake()
	end
end

function TOOL:DoConstraint( mode )
	self:SetStage(0)
	local ent1, ent2 = self:GetEnt(1), self:GetEnt(2)
	if not ent1:IsValid() or CLIENT then
		self:ClearObjects()
		return false
	end
	local ctx = {
		mode          = mode,
		ent1          = ent1,
		ent2          = ent2,
		bone1         = self:GetBone(1),
		lpos1         = self:GetLocalPos(1),
		bone2         = nil,
		lpos2         = nil,
		freeze        = util.tobool( self:GetClientNumber( "freeze", 1 ) ),
		nc            = util.tobool( self:GetClientNumber( "nocollide", 0 ) ),
		nocollideall  = util.tobool( self:GetClientNumber( "nocollideall", 0 ) ),
		physdis       = util.tobool( self:GetClientNumber( "physdisable", 0 ) ),
		ShadowDisable = util.tobool( self:GetClientNumber( "ShadowDisable", 0 ) ),
		autorotate    = util.tobool( self:GetClientNumber( "autorotate", 1 ) ),
		disablephysgun = self:GetClientNumber( "allowphysgun" ) == 0,
		forcelimit    = self:GetClientNumber( "forcelimit", 0 ),
		torquelimit   = self:GetClientNumber( "torquelimit", 0 ),
		friction      = self:GetClientNumber( "friction", 0 ),
		width         = self:GetClientNumber( "width", 1 ),
		sliderfix     = self:GetClientNumber( "disablesliderfix" ) == 0,
		XRotMin = self:GetClientNumber( "XRotMin", -180 ), YRotMin = self:GetClientNumber( "YRotMin", -180 ), ZRotMin = self:GetClientNumber( "ZRotMin", -180 ),
		XRotMax = self:GetClientNumber( "XRotMax",  180 ), YRotMax = self:GetClientNumber( "YRotMax",  180 ), ZRotMax = self:GetClientNumber( "ZRotMax",  180 ),
		XRotFric = self:GetClientNumber( "XRotFric", 0 ), YRotFric = self:GetClientNumber( "YRotFric", 0 ), ZRotFric = self:GetClientNumber( "ZRotFric", 0 ),
		FreeMov  = self:GetClientNumber( "FreeMov", 0 ),
	}
	if ent2 and (ent2:IsValid() or ent2:IsWorld()) then
		ctx.bone2 = self:GetBone(2)
		ctx.lpos2 = self:GetLocalPos(2)
	end
	if mode == MODE_REMOVE then
		ctx.removal_nocollide     = util.tobool( self:GetClientNumber( "removal_nocollide", 1 ) )
		ctx.removal_weld          = util.tobool( self:GetClientNumber( "removal_weld", 1 ) )
		ctx.removal_axis          = util.tobool( self:GetClientNumber( "removal_axis", 1 ) )
		ctx.removal_ballsocket    = util.tobool( self:GetClientNumber( "removal_ballsocket", 1 ) )
		ctx.removal_advballsocket = util.tobool( self:GetClientNumber( "removal_advballsocket", 1 ) )
		ctx.removal_slider        = util.tobool( self:GetClientNumber( "removal_slider", 1 ) )
		ctx.removal_parent        = util.tobool( self:GetClientNumber( "removal_parent", 1 ) )
		ctx.removal_other         = util.tobool( self:GetClientNumber( "removal_other", 1 ) )
	end

	local NumApp = 0
	for _, CurrentEnt in ipairs( self.TaggedEnts ) do
		ProcessConstraintEnt( self, CurrentEnt, ctx )
		NumApp = NumApp + 1
	end

	if MODE_NAMES[mode] then
		self:SendMessage( NumApp .. " items targeted for " .. MODE_NAMES[mode] .. "." )
	end

	if mode == MODE_REPAIR then
		self.RepairTodo = true
		timer.Simple( 1.0, function()
			self:ClearSelection()
		end)
	else
		self:ClearSelection()
	end
	self:ClearObjects()
end

function TOOL:SendMessage( message )
	if ( self:GetClientNumber( "enablefeedback" ) == 0 ) then return end
	if ( self:GetClientNumber( "chatfeedback" ) == 1 ) then
		self:GetOwner():PrintMessage( HUD_PRINTTALK, "Tool: " .. message )
	else
		self:GetOwner():PrintMessage( HUD_PRINTCENTER, message )
	end
end

function TOOL:TargetValidity ( trace, Phys )
	if ( SERVER and (not util.IsValidPhysicsObject( trace.Entity, trace.PhysicsBone ) or not Phys:IsValid()) ) then
		if ( trace.Entity:GetParent():IsValid() ) then
			return 2
		else
			return 0
		end
	elseif ( trace.Entity:IsPlayer() ) then
		return 0
	elseif ( trace.HitWorld ) then
		return 1
	else
		return 3
	end
end

function TOOL:StartRotate()
	local Ent = self:GetEnt(1)
	local Phys = self:GetPhys(1)
	local oldposu = Ent:GetPos()
	local oldangles = Ent:GetAngles()

	local function MoveUndo( Undo, Entity, oldposu, oldangles )
		if Entity:IsValid() then
			Entity:SetAngles( oldangles )
			Entity:SetPos( oldposu )
		end
	end
	
	if ( self:GetClientNumber( "rotateundo" )) then
		if SERVER then
			undo.Create("Precision_Rotate")
				undo.SetPlayer(self:GetOwner())
				undo.AddFunction( MoveUndo, Ent, oldposu, oldangles )
			undo.Finish()
		end
	end
	
	if IsValid( Phys ) then
		Phys:EnableMotion( false ) --else it drifts
	end
	
	local rotation = self:GetClientNumber( "rotation" )
	if ( rotation < 0.02 ) then rotation = 0.02 end
	local rot = {}
	rot.axis  = self:GetNormal(1)
	rot.axisY = rot.axis:Cross(Ent:GetUp())
	if self:WithinABit( rot.axisY, vector_origin ) then
		rot.axisY = rot.axis:Cross(Ent:GetForward())
	end
	rot.axisZ = rot.axisY:Cross(rot.axis)
	rot.real  = 0;  rot.last  = -((rotation/2) % rotation)
	rot.realY = 0;  rot.lastY = -((rotation/2) % rotation)
	rot.realZ = 0;  rot.lastZ = -((rotation/2) % rotation)
	rot.oldPos = self:GetPos(1)
	self.rot = rot
end

function TOOL:DoMove()
	local mode = self:GetClientNumber( "mode" )
	local Norm1, Norm2 = self:GetNormal(1), self:GetNormal(2)
	local Phys1 = self:GetPhys(1)

	local Ang1, Ang2 = Norm1:Angle(), (Norm2 * -1):Angle()
	if self:GetClientNumber( "autorotate" ) == 1 then
		snap45( Ang2 )
		Norm2 = Ang2:Forward() * -1
	end

	local oldposu = self:GetEnt(1):GetPos()
	local oldangles = self:GetEnt(1):GetAngles()

	local function MoveUndo( Undo, Entity, oldposu, oldangles )
		if Entity:IsValid() then
			Entity:SetAngles( oldangles )
			Entity:SetPos( oldposu )
		end
	end
	if self:GetClientNumber( "moveundo" ) == 1 then
		undo.Create("Precision Move")
			undo.SetPlayer(self:GetOwner())
			undo.AddFunction( MoveUndo, self:GetEnt(1), oldposu, oldangles )
		undo.Finish()
	end

	-- axis setup (shared for both rotate and no-rotate paths)
	local rot = self.rot or {}
	rot.axis  = Norm2
	rot.axisY = rot.axis:Cross(vector_front)
	if self:WithinABit( rot.axisY, vector_origin ) then
		rot.axisY = rot.axis:Cross(vector_up)
	end
	rot.axisY:Normalize()
	rot.axisZ = rot.axisY:Cross(rot.axis)
	rot.axisZ:Normalize()
	self.rot = rot

	local rotation = self:GetClientNumber( "rotation" )
	if ( rotation < 0.02 ) then rotation = 0.02 end
	if ( (self:GetClientNumber( "rotate" ) == 1 and mode ~= 1) or mode == 2 ) then
		rot.real  = 0;  rot.last  = -((rotation/2) % rotation)
		rot.realY = 0;  rot.lastY = -((rotation/2) % rotation)
		rot.realZ = 0;  rot.lastZ = -((rotation/2) % rotation)
	end



	local TargetAngle = Phys1:AlignAngles( Ang1, Ang2 )--Get angle Phys1 would be at if difference between Ang1 and Ang2 was added


	if self:GetClientNumber( "autorotate" ) == 1 then
		snap45( TargetAngle )
	end

	Phys1:SetAngles( TargetAngle )

	local NewOffset = math.Clamp( self:GetClientNumber( "offset" ), -5000, 5000 )
	local offsetpercent = self:GetClientNumber( "offsetpercent" ) == 1
	if offsetpercent then
		NewOffset = NewOffset / 100 * self:GetFaceDepth( self:GetEnt(2), Norm2 )
	end
	Norm2 = Norm2 * (-0.0625 + NewOffset)
	local TargetPos = self:GetPos(2) + (Phys1:GetPos() - self:GetPos(1)) + Norm2
	Phys1:SetPos( TargetPos )
	Phys1:EnableMotion( false )
	Phys1:Wake()
end

local function flipchan(v) v = v - 128; return v < 0 and v + 256 or v end
function TOOL:ToggleColor( CurrentEnt )
	local color = CurrentEnt:GetColor()
	color.r = flipchan(color.r)
	color.g = flipchan(color.g)
	color.b = flipchan(color.b)
	color.a = flipchan(color.a)
	CurrentEnt:SetColor( color )
	CurrentEnt:SetRenderMode( color.a == 255 and 0 or 1 )
end

function TOOL:ClearSelection()
	if ( self.RepairTodo ) then
		self:UndoRepairToggle()
	end
	if ( self.TaggedEnts ) then
		for _, CurrentEnt in ipairs(self.TaggedEnts) do
			if ( CurrentEnt and CurrentEnt:IsValid() ) then
				local CurrentPhys = CurrentEnt:GetPhysicsObject()
				if ( CurrentPhys:IsValid() ) then
					self:ToggleColor(CurrentEnt)
				end
			end
		end
	end
	self.TaggedEnts = {}
end

function TOOL:SelectEnts(StartEnt, AllConnected)
	self:ClearSelection()
	if ( CLIENT ) then return end
	if ( AllConnected == 1 ) then
		local NumApp = 0
		local EntsTab = {}
		local ConstsTab = {}
		GetAllEnts(StartEnt, self.TaggedEnts, EntsTab, ConstsTab)
		for _, CurrentEnt in ipairs(self.TaggedEnts) do
			if ( CurrentEnt and CurrentEnt:IsValid() ) then
				local CurrentPhys = CurrentEnt:GetPhysicsObject()
				if ( CurrentPhys:IsValid() ) then
					self:ToggleColor(CurrentEnt)
				end
			end
			NumApp = NumApp + 1
		end
		self:SendMessage( NumApp .. " objects selected." )
	else
		if ( StartEnt and StartEnt:IsValid() ) then
			local CurrentPhys = StartEnt:GetPhysicsObject()
			if ( CurrentPhys:IsValid() ) then
				table.insert(self.TaggedEnts, StartEnt)
				self:ToggleColor(StartEnt)
			end
		end
	end
	
end

function TOOL:LeftClick( trace )
	local stage = self:GetStage()--0 = started, 1 = moving/second target, 2 = rotation?
	local mode = self:GetClientNumber( "mode" )
	local moving = ( mode == 3 or (self:GetClientNumber( "move" ) == 1 and mode >= 3 and mode <= 8 ) )
	local rotating = ( self:GetClientNumber( "rotate" ) == 1 )
	local Phys = trace.Entity:GetPhysicsObjectNum( trace.PhysicsBone )

	
	if ( stage == 0 ) then--first click - choose a target.
		if ( self:TargetValidity(trace, Phys) <= 1 ) then
			return false--No phys or hit world
		end
		self:SetObject( 1, trace.Entity, trace.HitPos, Phys, trace.PhysicsBone, trace.HitNormal )
		
		if (self:GetClientNumber( "entirecontrap" ) == 1 or mode == 10 ) then
			self:SelectEnts(trace.Entity,1)
		else
			self:SelectEnts(trace.Entity,0)
		end
		if mode == 1 or mode == 10 or mode == 11 then
			self:DoConstraint(mode)
		elseif mode == 9 then
			self:SetStage(1)
		elseif moving then
			self:StartGhostEntity( trace.Entity )
			self:SetStage(1)
		elseif mode == 2 then
			self:StartRotate()
			self:SetStage(2)
		else
			self:SetStage(1)
		end
	elseif ( stage == 1 ) then--Second click
		self:SetObject( 2, trace.Entity, trace.HitPos, Phys, trace.PhysicsBone, trace.HitNormal )
		
		if ( self:GetEnt(1) == self:GetEnt(2) ) then
			self.SavedPos = self:GetPos(2)
		end
		if ( mode == 9 ) then
			self:DoConstraint(mode)
		else
			if ( moving ) then
				if ( CLIENT ) then
					self:ReleaseGhostEntity()
					return true
				end
				if ( SERVER and not game.SinglePlayer() ) then
					self:ReleaseGhostEntity()
					--return true
				end
				self:DoMove()
			end
			if ( rotating ) then
				self:StartRotate()
				self:SetStage(2)
			else
				self:DoConstraint(mode)
			end
		end
	elseif ( stage == 2 ) then--Done rotate
		self:DoConstraint(mode)
	end
	return true
end

function TOOL:WithinABit( v1, v2 )
	local tol = 0.01 -- 0.1^2
	return (v1 - v2):LengthSqr() < tol or (v1 + v2):LengthSqr() < tol
end

if ( SERVER ) then
	
	function GetAllEnts( Ent, OrderedEntList, EntsTab, ConstsTab )
		if ( Ent and Ent:IsValid() ) and ( not EntsTab[ Ent:EntIndex() ] ) then
			EntsTab[ Ent:EntIndex() ] = Ent
			table.insert(OrderedEntList, Ent)
			if ( not constraint.HasConstraints( Ent ) ) then return OrderedEntList end
			for key, ConstraintEntity in pairs( Ent.Constraints ) do
				if ( not ConstsTab[ ConstraintEntity ] ) then
					ConstsTab[ ConstraintEntity ] = true
					local ConstTable = ConstraintEntity:GetTable()
					for i=1, 6 do
						local e = ConstTable[ "Ent"..i ]
						if ( e and e:IsValid() ) and ( not EntsTab[ e:EntIndex() ] ) then
							GetAllEnts( e, OrderedEntList, EntsTab, ConstsTab )
						end
					end
				end
			end
		end
		return OrderedEntList
	end
	
	function GetAllConstraints( EntsTab )
		local ConstsTab = {}
		for key, Ent in pairs( EntsTab ) do
			if ( Ent and Ent:IsValid() ) then
				local MyTable = constraint.GetTable( Ent )
				for key, Constraint in pairs( MyTable ) do
					if ( not ConstsTab[ Constraint.Constraint ] ) then
						ConstsTab[ Constraint.Constraint ] = Constraint
					end
				end
			end
		end
		return ConstsTab
	end
end

function TOOL:UpdateCustomGhost( ghost, player, offset )
	
	-- Ghost is identically buggy to that of easyweld...  welding two frozen props and two unfrozen props yields different ghosts even if identical allignment

	if (ghost == nil) then return end
	if (not ghost:IsValid()) then return end

	local tr = util.GetPlayerTrace( player, player:GetAimVector() )
	local trace = util.TraceLine( tr )
	if (not trace.Hit) then return end

	local Ang1, Ang2 = self:GetNormal(1):Angle(), (trace.HitNormal * -1):Angle()
	local TargetAngle = self:GetEnt(1):AlignAngles( Ang1, Ang2 )

	self.GhostEntity:SetPos( self:GetEnt(1):GetPos() )
	
	if self:GetClientNumber( "autorotate" ) == 1 then
		snap45( TargetAngle )
	end
	self.GhostEntity:SetAngles( TargetAngle )

	local TraceNormal = trace.HitNormal
	local offsetpercent = self:GetClientNumber( "offsetpercent" ) == 1
	local NewOffset = offsetpercent and (offset / 100 * self:GetFaceDepth( trace.Entity, TraceNormal )) or offset

	local TranslatedPos = ghost:LocalToWorld( self:GetLocalPos(1) )
	local TargetPos = trace.HitPos + (self:GetEnt(1):GetPos() - TranslatedPos) + (TraceNormal*NewOffset)

	self.GhostEntity:SetPos( TargetPos )
end


function TOOL:Think()
	local pl = self:GetOwner()
	local wep = pl:GetActiveWeapon()
	if not wep:IsValid() or wep:GetClass() ~= "gmod_tool" or pl:GetInfo("gmod_toolmode") ~= "precision" then return end

	if (self:NumObjects() < 1) then return end
	local Ent1 = self:GetEnt(1)
	if ( SERVER ) then
		if ( not Ent1:IsValid() ) then
			self:ClearObjects()
			return
		end
	end
	local mode    = self:GetClientNumber( "mode" )
	local move    = self:GetClientNumber( "move" ) == 1
	local rotate  = (self:GetClientNumber( "rotate" ) == 1 and mode ~= 1) or mode == 2
	local offset  = math.Clamp( self:GetClientNumber( "offset" ), -5000, 5000 )

	if self:NumObjects() == 1 and mode ~= 2 then
		if ( (move and mode >= 3) or mode == 3 ) then
			if ( mode <= 8 ) then
				self:UpdateCustomGhost( self.GhostEntity, self:GetOwner(), offset )
			end
		end
	else
		if ( SERVER and rotate and mode <= 8 ) then

			local Phys1 = self:GetPhys(1)

			local cmd = pl:GetCurrentCommand()

			local rotation = self:GetClientNumber( "rotation" )
			if rotation < 0.02 then rotation = 0.02 end
			local degrees = cmd:GetMouseX() * 0.02

			local rot = self.rot
			local axisKey = pl:KeyDown( IN_RELOAD ) and "Y" or (pl:KeyDown( IN_ATTACK2 ) and "Z" or "")
			local realKey, lastKey = "real" .. axisKey, "last" .. axisKey
			local real = rot[realKey] + degrees
			local newdegrees    = real - ((real + rotation/2) % rotation)
			local changedegrees = rot[lastKey] - newdegrees
			rot[realKey] = real
			rot[lastKey] = newdegrees
			Phys1:SetAngles( Phys1:RotateAroundAxis( rot["axis" .. axisKey], changedegrees ) )

			if ( ( move and mode >= 3) or mode == 3 ) then
				local WPos2 = self:GetPos(2)
				local Ent2 = self:GetEnt(2)
				-- Move so spots join up
				local Norm2 = self:GetNormal(2)

				local offsetpercent = self:GetClientNumber( "offsetpercent" ) == 1
				local NewOffset = offsetpercent and (offset / 100 * self:GetFaceDepth(Ent2, Norm2)) or offset

				Norm2 = Norm2 * (-0.0625 + NewOffset)
				local TargetPos
				if ( self:GetEnt(1) == self:GetEnt(2) ) then
	------------------------------------------
					TargetPos = self.SavedPos + (Phys1:GetPos() - self:GetPos(1)) + (Norm2)
				else
					TargetPos = WPos2 + (Phys1:GetPos() - self:GetPos(1)) + (Norm2)
				end
				Phys1:SetPos( TargetPos )
			else
				-- Move so rotating on axis

				local TargetPos = (Phys1:GetPos() - self:GetPos(1)) + self.rot.oldPos
				Phys1:SetPos( TargetPos )
			end
			Phys1:Wake()
		end
	end
end

local NUDGE_DIR = { [-1] = "pushed.", [1] = "pulled." }

function TOOL:Nudge( trace, direction )
	if not trace.Entity:IsValid() or trace.Entity:IsPlayer() then return false end
	local Phys1 = trace.Entity:GetPhysicsObjectNum( trace.PhysicsBone )
	local offsetpercent = self:GetClientNumber( "nudgepercent" ) == 1
	local offset = self:GetClientNumber( "nudge", 100 )
	local max = 8192
	local NewOffset
	if offsetpercent then
		local height = self:GetFaceDepth( trace.Entity, trace.HitNormal )
		NewOffset = math.Clamp( offset / 100, -max / height, max / height ) * height
	else
		NewOffset = math.Clamp( offset, -max, max )
	end

	if ( self:GetClientNumber( "entirecontrap" ) == 1 ) then
		local NumApp = 0
		local TargetEnts = {}
		local EntsTab = {}
		local ConstsTab = {}
		GetAllEnts(trace.Entity, TargetEnts, EntsTab, ConstsTab)
		for _, CurrentEnt in ipairs(TargetEnts) do
			if ( CurrentEnt and CurrentEnt:IsValid() ) then
				local CurrentPhys = CurrentEnt:GetPhysicsObject()
				if ( CurrentPhys:IsValid() ) then

					--[[if ( self:GetClientNumber( "nudgeundo" ) == 1 ) then
						local oldpos = CurrentPhys:GetPos()
						local function NudgeUndo( Undo, Entity, oldpos )
							if CurrentEnt:IsValid() then
								CurrentEnt:SetPos( oldpos )
							end
						end
						undo.Create("Nrecision Nudge")
							undo.SetPlayer(self:GetOwner())
							undo.AddFunction( NudgeUndo, CurrentEnt, oldpos )
						undo.Finish()
					end]]-- todo: all in 1 undo for mass nudging

					local TargetPos = CurrentPhys:GetPos() + trace.HitNormal * NewOffset * direction
					CurrentPhys:SetPos( TargetPos )
					CurrentPhys:Wake()
					if (CurrentEnt:GetMoveType() == 0 ) then --phys disabled, so move manually
						CurrentEnt:SetPos( TargetPos )
					end

				end
			end
			NumApp = NumApp + 1
		end
		self:SendMessage( NumApp .. " items " .. (NUDGE_DIR[direction] or "nudged.") )
	else
		if ( self:GetClientNumber( "nudgeundo" ) == 1 ) then
			local oldpos = Phys1:GetPos()
			local function NudgeUndo( Undo, Entity, oldpos )
				if trace.Entity:IsValid() then
					trace.Entity:SetPos( oldpos )
				end
			end
			undo.Create("Precision PushPull")
				undo.SetPlayer(self:GetOwner())
				undo.AddFunction( NudgeUndo, trace.Entity, oldpos )
			undo.Finish()
		end
		local TargetPos = Phys1:GetPos() + trace.HitNormal * NewOffset * direction
		Phys1:SetPos( TargetPos )
		Phys1:Wake()
		if ( trace.Entity:GetMoveType() == 0 ) then
			trace.Entity:SetPos( TargetPos )
		end
		self:SendMessage( "target " .. (NUDGE_DIR[direction] or "nudged.") )
	end
	return true
end

function TOOL:RightClick( trace )
	local rotate = self:GetClientNumber( "rotate" ) == 1
	local mode = self:GetClientNumber( "mode" )
	if ( (mode == 2 and self:NumObjects() == 1) or (rotate and self:NumObjects() == 2 ) ) then
		if ( CLIENT ) then return false end
	else
		if ( CLIENT ) then return true end
		return self:Nudge( trace, -1 )
	end
end

function TOOL:Reload( trace )
	local rotate = self:GetClientNumber( "rotate" ) == 1
	local mode = self:GetClientNumber( "mode" )
	if ( (mode == 2 and self:NumObjects() == 1) or (rotate and self:NumObjects() == 2 ) ) then
		if ( CLIENT ) then return false end
	else
		if ( CLIENT ) then return true end
		return self:Nudge( trace, 1 )
	end
end

if CLIENT then

	language.Add( "tool.precision.name", "Precision Tool" )
	language.Add( "Tool.precision.desc", "Accurately moves/constrains objects" )
	language.Add( "Tool.precision.0", "Primary: Move/Apply | Secondary: Push | Reload: Pull" )
	language.Add( "Tool.precision.1", "Target the second item. If enabled, this will move the first item.  (Swap weps to cancel)" )
	language.Add( "Tool.precision.2", "Rotate enabled: Turn left and right to rotate the object (Hold Reload or Secondary for other rotation directions!)" )


	language.Add("Undone.precision", "Undone Precision Constraint")
	language.Add("Undone.precision.nudge", "Undone Precision PushPull")
	language.Add("Undone.precision.rotate", "Undone Precision Rotate")
	language.Add("Undone.precision.move", "Undone Precision Move")
	language.Add("Undone.precision.weld", "Undone Precision Weld")
	language.Add("Undone.precision.axis", "Undone Precision Axis")
	language.Add("Undone.precision.ballsocket", "Undone Precision Ballsocket")
	language.Add("Undone.precision.advanced.ballsocket", "Undone Precision Advanced Ballsocket")
	language.Add("Undone.precision.slider", "Undone Precision Slider")

	local showgenmenu = 0--Seems to hide often, probably for the best

	local function AddDefControls( Panel )
		Panel:ClearControls()

		Panel:AddControl("ComboBox",
		{
			Label = "#Presets",
			MenuButton = 1,
			Folder = "precision",
			Options = {},
			CVars =
			{
				[0] = "precision_offset",
				[1] = "precision_forcelimit",
				[2] = "precision_freeze",
				[3] = "precision_nocollide",
				[4] = "precision_nocollideall",
				[5] = "precision_rotation",
				[6] = "precision_rotate",
				[7] = "precision_torquelimit",
				[8] = "precision_friction",
				[9] = "precision_mode",
				[10] = "precision_width",
				[11] = "precision_offsetpercent",
				[12] = "precision_removal",
				[13] = "precision_move",
				[14] = "precision_physdisable",
				[15] = "precision_advballsocket",
				[16] = "precision_XRotMin",
				[17] = "precision_XRotMax",
				[18] = "precision_YRotMin",
				[19] = "precision_YRotMax",
				[20] = "precision_ZRotMin",
				[21] = "precision_ZRotMax",
				[22] = "precision_XRotFric",
				[23] = "precision_YRotFric",
				[24] = "precision_ZRotFric",
				[25] = "precision_FreeMov",
				[26] = "precision_ShadowDisable",
				[27] = "precision_allowphysgun",
				[28] = "precision_autorotate",
				[29] = "precision_massmode",
				[30] = "precision_nudge",
				[31] = "precision_nudgepercent",
				[32] = "precision_disablesliderfix"
			}
		})

		--Panel:AddControl( "Label", { Text = "Secondary attack pushes, Reload pulls by this amount:", Description	= "Phx 1x is 47.45, Small tiled cube is 11.8625 and thin is 3 exact units" }  )
		Panel:AddControl( "Slider",  { Label	= "Push/Pull Amount",
					Type	= "Float",
					Min		= 1,
					Max		= 100,
					Command = "precision_nudge",
					Description = "Distance to push/pull props with altfire/reload"}	 ):SetDecimals( 4 )


		Panel:AddControl( "Checkbox", { Label = "Push/Pull as Percent (%) of target's depth", Command = "precision_nudgepercent", Description = "Unchecked = Exact units, Checked = takes % of width from target prop when pushing/pulling" } )


		local user = LocalPlayer():GetInfoNum( "precision_user", 0 )
		local mode = LocalPlayer():GetInfoNum( "precision_mode", 0 )
		--Panel:AddControl( "Label", { Text = "Primary attack uses the tool's main mode.", Description	= "Select a mode and configure the options, be sure to try new things out!" }  )

		local list = vgui.Create("DListView")

		--17 per item + 16 for title
		local height = 203 --All 11 shown
		if ( user < 2 ) then
			height = 135 --7 shown
		elseif ( user < 3 ) then
			height = 170 --9 shown
		end
		

		list:SetSize(30,height)
		--list:SizeToContents()
		list:AddColumn("Tool Mode")
		list:SetMultiSelect(false)
		function list:OnRowSelected(LineID, line)
			if not (mode == LineID) then
				RunConsoleCommand("precision_setmode", LineID)
			end
		end

		local LIST_MODES = {
			-- { id, label, description, min_user_level }
			{ 1,  "Apply",          "Directly apply settings to target",          1 },
			{ 2,  "Rotate",         "Turn an object without moving it",           1 },
			{ 3,  "Move",           "Snap objects together - Great for building!", 1 },
			{ 4,  "Weld",           "",                                            1 },
			{ 5,  "Axis",           "",                                            1 },
			{ 6,  "Ballsocket",     "",                                            1 },
			{ 7,  "Adv Ballsocket", "",                                            2 },
			{ 8,  "Slider",         "",                                            2 },
			{ 9,  "Parent",         "Like a solid weld, but without object collision", 3 },
			{ 10, "Repair",         "Attempts to fix a flailing contraption",     3 },
			{ 11, "Removal",        "Undoes constraints from target",              1 },
		}
		for _, m in ipairs(LIST_MODES) do
			if user >= m[4] then
				local num, label, desc = string.format("%2d", m[1]), m[2], m[3]
				if mode == m[1] then
					list:AddLine(num .. " ->" .. label .. "<-" .. (desc ~= "" and " (" .. desc .. ")" or ""))
				else
					list:AddLine(num .. "   " .. label .. (desc ~= "" and "   (" .. desc .. ")" or ""))
				end
			end
		end
		list:SortByColumn(1)
		Panel:AddItem(list)

		if ( mode >= 4 and mode <= 8 ) then
			Panel:AddControl( "Checkbox", { Label = "Move Target? ('Easy' constraint mode)", Command = "precision_move", Description = "Uncheck this to apply the constraint without altering positions." } )
		end
		if (  mode >= 3 and mode <= 8 ) then
			Panel:AddControl( "Checkbox", { Label = "Rotate Target? (Rotation after moving)", Command = "precision_rotate", Description = "Uncheck this to remove the extra click for rotation. Handy for speed building." } )
			--Panel:AddControl( "Label", { Text = "This is the distance from touching of the targeted props after moving:", Description	= "Use 0 mostly, % takes the second prop's width." }  )
			Panel:AddControl( "Slider",  { Label	= "Snap Distance",
					Type	= "Float",
					Min		= 0,
					Max		= 10,
					Command = "precision_offset",
					Description = "Distance offset between joined props.  Type in negative to inset when moving."}	 )
			Panel:AddControl( "Checkbox", { Label = "Snap distance as Percent (%) of target's depth", Command = "precision_offsetpercent", Description = "Unchecked = Exact units, Checked = takes % of width from second prop" } )
		end
		if ( mode >= 2 and mode <= 8 ) then
			Panel:AddControl( "Slider",  { Label	= "Rotation Snap (Degrees)",
					Type	= "Float",
					Min		= 0.02,
					Max		= 90,
					Command = "precision_rotation",
					Description = "Rotation rotates by this amount at a time. No more guesswork. Min: 0.02 degrees "}	 ):SetDecimals( 4 )
		end
		if ( mode <= 8 ) then
			Panel:AddControl( "Checkbox", { Label = "Freeze Target", Command = "precision_freeze", Description = "Freeze props when this tool is used" } )

			if ( mode >= 3 and mode <= 8 ) then
				Panel:AddControl( "Checkbox", { Label = "No Collide Targets", Command = "precision_nocollide", Description = "Nocollide pairs of props when this tool is used. Note: No current way to remove this constraint when used alone."  } )
			end
		end

		if ( user >= 2 or mode == 1 ) then
			if ( (mode >= 3 and mode <= 8) or mode == 1 ) then
				Panel:AddControl( "Checkbox", { Label = "Auto-align to world (nearest 45 degrees)", Command = "precision_autorotate", Description = "Rotates to the nearest world axis (similar to holding sprint and use with physgun)"  } )
			end

			if ( mode == 1 ) then
				Panel:AddControl( "Checkbox", { Label = "Disable target shadow", Command = "precision_ShadowDisable", Description = "Disables shadows cast from the prop"  } )
			end
		end

		if ( user >= 3 ) then
			if ( mode == 1 ) then --apply
				Panel:AddControl( "Checkbox", { Label = "Only Collide with Player", Command = "precision_nocollideall", Description = "Nocollides the first prop to everything and the world (except players collide with it). Warning: don't let it fall away through the world."  } )
				Panel:AddControl( "Checkbox", { Label = "Disable Physics on object", Command = "precision_physdisable", Description = "Disables physics on the first prop (gravity, being shot etc won't effect it)"  } )
				Panel:AddControl( "Checkbox", { Label = "Adv: Allow Physgun on PhysDisable objects", Command = "precision_allowphysgun", Description = "Disabled to stop accidents, use if you want to be able to manually move props after phyics disabling them (may break clipboxes)."  } )
				
				--Panel:AddControl( "Checkbox", { Label = "Drag", Command = "precision_drag", Description = ""  } )
			end
			if ( mode == 9 ) then --parent
				Panel:AddControl( "Checkbox", { Label = "Adv: Allow Physgun on Parented objects", Command = "precision_allowphysgun", Description = "Disabled to stop accidents, use this if you want to play with the parenting hierarchy etc."  } )
			end
		end
		if ( user >= 2 ) then
			if ( mode ~= 2 and mode ~= 3 and mode ~= 10 ) then --todo: entire contrap move/rotate support
				Panel:AddControl( "Checkbox", { Label = "Entire Contraption! (Everything connected to target)", Command = "precision_entirecontrap", Description = "For mass constraining or removal or nudging or applying of things. Yay generic."  } )
			end
		end

		if ( user >= 2 ) then
			if ( (mode >= 4 and mode <= 7) ) then --breakable constraint
				Panel:AddControl( "Slider",  { Label	= "Force Breakpoint",
						Type	= "Float",
						Min		= 0.0,
						Max		= 5000,
						Command = "precision_forcelimit",
						Description = "Applies to most constraint modes" }	 )
			end


			if ( mode == 5 or mode == 6 or mode == 7 ) then --axis or ballsocket
				Panel:AddControl( "Slider",  { Label	= "Torque Breakpoint",
						Type	= "Float",
						Min		= 0.0,
						Max		= 5000,
						Command = "precision_torquelimit",
						Description = "Breakpoint of turning/rotational force"}	 )
			end
		end

		if ( mode == 5 ) then --axis
			Panel:AddControl( "Slider",  { Label	= "Axis Friction",
					Type	= "Float",
					Min		= 0.0,
					Max		= 100,
					Command = "precision_friction",
					Description = "Turning resistance, this is best at 0 in most cases to conserve energy"}	 )
		end

		if ( mode ==7 ) then --adv ballsocket
			Panel:AddControl( "Slider",  { Label	= "X Rotation Minimum",
					Type	= "Float",
					Min		= -180,
					Max		= 180,
					Command = "precision_XRotMin",
					Description = "Rotation minimum of advanced ballsocket in X axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "X Rotation Maximum",
					Type	= "Float",
					Min		= -180,
					Max		= 180,
					Command = "precision_XRotMax",
					Description = "Rotation maximum of advanced ballsocket in X axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "Y Rotation Minimum",
					Type	= "Float",
					Min		= -180,
					Max		= 180,
					Command = "precision_YRotMin",
					Description = "Rotation minimum of advanced ballsocket in Y axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "Y Rotation Maximum",
					Type	= "Float",
					Min		= -180,
					Max		= 180,
					Command = "precision_YRotMax",
					Description = "Rotation maximum of advanced ballsocket in Y axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "Z Rotation Minimum",
					Type	= "Float",
					Min		= -180,
					Max		= 180,
					Command = "precision_ZRotMin",
					Description = "Rotation minimum of advanced ballsocket in Z axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "Z Rotation Maximum",
					Type	= "Float",
					Min		= -180,
					Max		= 180,
					Command = "precision_ZRotMax",
					Description = "Rotation maximum of advanced ballsocket in Z axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "X Rotation Friction",
					Type	= "Float",
					Min		= 0,
					Max		= 100,
					Command = "precision_XRotFric",
					Description = "Rotation friction of advanced ballsocket in X axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "Y Rotation Friction",
					Type	= "Float",
					Min		= 0,
					Max		= 100,
					Command = "precision_YRotFric",
					Description = "Rotation friction of advanced ballsocket in Y axis"}	 )

			Panel:AddControl( "Slider",  { Label	= "Z Rotation Friction",
					Type	= "Float",
					Min		= 0,
					Max		= 100,
					Command = "precision_ZRotFric",
					Description = "Rotation friction of advanced ballsocket in Z axis"}	 )

			Panel:AddControl( "Checkbox", { Label = "Free Movement", Command = "precision_FreeMov", Description = "Only lock relative rotation, not position?"  } )
		end

		if ( mode == 8 ) then --slider
			Panel:AddControl( "Slider",  { Label	= "Slider Width",
					Type	= "Float",
					Min		= 0.0,
					Max		= 10,
					Command = "precision_width",
					Description = "Width of the slider black line (0 = invisible)"}	 )

			Panel:AddControl( "Checkbox", { Label = "Turn Off Minor Slider Stabilisation", Command = "precision_disablesliderfix", Description = "Fix being separate X/Y/Z advanced ballsocket locks between the props.  This stops most spaz caused by rotation, but not spaz caused by displacement." } )
			Panel:AddControl( "Label", { Text = "Stabilisation is separate X/Y/Z adv. ballsockets; it makes it far less prone to rotation triggered spaz, but the difference is only noticeable sometimes as it's still just as prone to spaz caused by drifting.", Description	= "Due to lack of working descriptions at time of coding" }  )
		end

		if ( mode == 9 ) then --parent
			Panel:AddControl( "Label", { Text = "Parenting Notes:", Description	= "Due to lack of working descriptions at time of coding" }  )
			Panel:AddControl( "Label", { Text = "Parenting objects is most similar to a very strong weld, but it stops most interaction on the first object when you attach it to the second.  Players can walk on it, but it will fall through players.  It will not collide with objects or the world.  It will also not cause any extra physics lag/spaz.  Try it out on a test object, and decide if it's useful to you!", Description	= "Due to lack of working descriptions at time of coding" }  )

			Panel:AddControl( "Label", { Text = "Parented objects are most useful for: Adding detail to moving objects without creating extra physics lag.  Things like houses that you want to move (though you can only safely walk on parented objects when they are still.)", Description	= "Due to lack of working descriptions at time of coding" }  )

			Panel:AddControl( "Label", { Text = "Possible issues:  Remove constraints first to avoid spaz. Duplicating or such may cause the collision model to become separated.  Best to test it if in doubt.", Description	= "Why must labels cause menu flicker? D:" }  )
		end
		
		if ( mode == 10 ) then --repair
			Panel:AddControl( "Label", { Text = "Repair mode", Description	= "" }  )
			Panel:AddControl( "Label", { Text = "Usage: When a contraption is going crazy, colliding, making rubbing noises.", Description	= "" }  )
			Panel:AddControl( "Label", { Text = "What it does: Temporarily toggles collisions, allowing things that are bent out of shape to pop back.", Description	= "" }  )
			Panel:AddControl( "Label", { Text = "Warning: No guarantees.  This may turn things inside-out or make things worse depending on the situation.", Description	= "" }  )
		end
		if ( mode == 11 ) then --removal
			Panel:AddControl( "Label", { Text = "This mode will remove:", Description	= "" }  )
			Panel:AddControl( "Checkbox", { Label = "Nocollide", Command = "precision_removal_nocollide", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Weld", Command = "precision_removal_weld", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Axis", Command = "precision_removal_axis", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Ballsocket", Command = "precision_removal_ballsocket", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Adv. Ballsocket", Command = "precision_removal_advballsocket", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Slider", Command = "precision_removal_slider", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Parent", Command = "precision_removal_parent", Description = "" } )
			Panel:AddControl( "Checkbox", { Label = "Other", Command = "precision_removal_other", Description = "" } )
			Panel:AddControl( "Label", { Text = "(Other = Rope/slider variants like winch/hydraulic, also motor/keepupright)", Description	= "" }  )
			Panel:AddControl( "Button", { Label = "Select All", Command = "precision_removal_all", Description = ""  } )
			Panel:AddControl( "Button", { Label = "Select None", Command = "precision_removal_none", Description = ""  } )

		end
		if ( showgenmenu == 1 ) then
			Panel:AddControl( "Button", { Label = "\\/ General Tool Options \\/", Command = "precision_generalmenu", Description = "Collapse menu"  } )




		local params = {Label = "User Level",Description = "Shows options appropriate to user experience level", MenuButton = "0", Height = 67, Options = {}}
		if ( user == 1 ) then
			params.Options[" 1 ->Normal<-"] = { precision_setuser = "1" }
		else
			params.Options[" 1   Normal"] = { precision_setuser = "1" }
		end
		if ( user == 2 ) then
			params.Options[" 2 ->Advanced<-"] = { precision_setuser = "2" }
		else
			params.Options[" 2   Advanced"] = { precision_setuser = "2" }
		end
		if ( user == 3 ) then
			params.Options[" 3 ->Experimental<-"] = { precision_setuser = "3" }
		else
			params.Options[" 3   Experimental"] = { precision_setuser = "3" }
		end

		Panel:AddControl( "ListBox", params )

			--Panel:AddControl( "Label", { Text = "General Tool Options:", Description	= "Note: These don't save with presets." }  )
			Panel:AddControl( "Checkbox", { Label = "Enable tool feedback messages?", Command = "precision_enablefeedback", Description = "Toggle for feedback messages incase they get annoying"  } )
			Panel:AddControl( "Checkbox", { Label = "On = Feedback in Chat, Off = Centr Scrn", Command = "precision_chatfeedback", Description = "Chat too cluttered? Can have messages centre screen instead"  } )
			--Panel:AddControl( "Checkbox", { Label = "Hide Menu Tips?", Command = "precision_hidehints", Description = "Streamline the menu once you're happy with using the tool."  } )
			Panel:AddControl( "Checkbox", { Label = "Add Push/Pull to Undo List", Command = "precision_nudgeundo", Description = "For if you're in danger of nudging somthing to where you can't reach it"  } )
			Panel:AddControl( "Checkbox", { Label = "Add Movement to Undo List", Command = "precision_moveundo", Description = "So you don't have to secondary fire with nocollide to undo mistakes"  } )
			Panel:AddControl( "Checkbox", { Label = "Add Rotation to Undo List", Command = "precision_rotateundo", Description = "So you can find the exact rotation value easier"  } )
			Panel:AddControl( "Button", { Label = "Restore Current Mode Default", Command = "precision_defaultrestore", Description = "Collapse menu"  } )
		else
			Panel:AddControl( "Button", { Label = "-- General Tool Options --", Command = "precision_generalmenu", Description = "Expand menu"  } )
			if ( user == 1 ) then
				Panel:AddControl( "Label", { Text = "(Note: For more modes and options like slider, use this options button and change the user level)", Description = "" }  )
			end
		end
	end



	local MODE_DEFAULTS = {
		[1] = { freeze="1", autorotate="1", ShadowDisable="0", nocollideall="0", physdisable="0", allowphysgun="0", entirecontrap="0" },
		[2] = { rotation="15", freeze="1", entirecontrap="0" },
		[3] = { rotate="1", offset="0", offsetpercent="1", rotation="15", freeze="1", nocollide="1", autorotate="1", entirecontrap="0" },
		[4] = { move="1", rotate="1", offset="0", offsetpercent="1", rotation="15", freeze="1", nocollide="1", autorotate="0", entirecontrap="0", forcelimit="0" },
		[5] = { move="1", rotate="1", offset="0", offsetpercent="1", rotation="15", freeze="1", nocollide="1", autorotate="0", entirecontrap="0", forcelimit="0", torquelimit="0", friction="0" },
		[6] = { move="1", rotate="1", offset="0", offsetpercent="1", rotation="15", freeze="1", nocollide="1", autorotate="0", entirecontrap="0", forcelimit="0", torquelimit="0" },
		[7] = { move="0", rotate="1", offset="0", offsetpercent="1", rotation="15", freeze="1", nocollide="1", autorotate="0", entirecontrap="0", forcelimit="0", torquelimit="0",
		        XRotMin="0", XRotMax="0", YRotMin="0", YRotMax="0", ZRotMin="0", ZRotMax="0", XRotFric="0", YRotFric="0", ZRotFric="0", FreeMov="1" },
		[8] = { move="1", rotate="1", offset="0", offsetpercent="1", rotation="15", freeze="1", nocollide="0", autorotate="0", entirecontrap="0", width="1", disablesliderfix="0" },
		[9] = { allowphysgun="0", entirecontrap="0" },
	}

	local function precision_defaults()
		local d = MODE_DEFAULTS[ LocalPlayer():GetInfoNum( "precision_mode", 3 ) ]
		if d then
			for cvar, val in pairs(d) do
				RunConsoleCommand( "precision_" .. cvar, val )
			end
		end
		precision_updatecpanel()
	end
	concommand.Add( "precision_defaultrestore", precision_defaults )

	local function precision_genmenu()
		showgenmenu = 1 - showgenmenu
		precision_updatecpanel()
	end
	concommand.Add( "precision_generalmenu", precision_genmenu )
	

	local function precision_setmode( player, tool, args )
		if LocalPlayer():GetInfoNum( "precision_mode", 3 ) ~= tonumber(args[1]) then
			RunConsoleCommand("precision_mode", args[1])
			timer.Simple(0.05, function() precision_updatecpanel() end )
		end
	end
	concommand.Add( "precision_setmode", precision_setmode )


	local function precision_setuser( player, tool, args )
		if LocalPlayer():GetInfoNum( "precision_user", 3 ) ~= tonumber(args[1]) then
			RunConsoleCommand("precision_user", args[1])
			timer.Simple(0.05, function() precision_updatecpanel() end )
		end
	end
	concommand.Add( "precision_setuser", precision_setuser )


	function precision_updatecpanel()
		local Panel = controlpanel.Get( "precision" )
		if (not Panel) then return end
		--custom panel building ( wtf does Panel:AddDefaultControls() get it's defaults from? )
		AddDefControls( Panel )
	end
	concommand.Add( "precision_updatecpanel", precision_updatecpanel )

	function TOOL.BuildCPanel( Panel )
		AddDefControls( Panel )
	end

	local function precision_removalall()
		RunConsoleCommand("precision_removal_nocollide", "1")
		RunConsoleCommand("precision_removal_weld", "1")
		RunConsoleCommand("precision_removal_axis", "1")
		RunConsoleCommand("precision_removal_ballsocket", "1")
		RunConsoleCommand("precision_removal_advballsocket", "1")
		RunConsoleCommand("precision_removal_slider", "1")
		RunConsoleCommand("precision_removal_parent", "1")
		RunConsoleCommand("precision_removal_other", "1")
		precision_updatecpanel()
	end
	concommand.Add( "precision_removal_all", precision_removalall )
	local function precision_removalnone()
		RunConsoleCommand("precision_removal_nocollide", "0")
		RunConsoleCommand("precision_removal_weld", "0")
		RunConsoleCommand("precision_removal_axis", "0")
		RunConsoleCommand("precision_removal_ballsocket", "0")
		RunConsoleCommand("precision_removal_advballsocket", "0")
		RunConsoleCommand("precision_removal_slider", "0")
		RunConsoleCommand("precision_removal_parent", "0")
		RunConsoleCommand("precision_removal_other", "0")
		precision_updatecpanel()
	end
	concommand.Add( "precision_removal_none", precision_removalnone )

	function TOOL:FreezeMovement()
		local stage = self:GetStage()
		if ( stage == 2 ) then
			return true
		--elseif ( iNum > 0 and self:GetClientNumber("mode") == 2 ) then
		--	return true
		end
		return false
	end
end

function TOOL:Holster()
	self:ClearObjects()
	self:SetStage(0)
	self:ClearSelection()
end