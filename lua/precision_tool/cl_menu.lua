--[[
	Precision Tool - client side.

	Language phrases, the tool's control panel and the console commands the
	panel uses. Included once, by the tool file.
]]

local Util = include( "precision_tool/sh_util.lua" )
local MODE = Util.MODE

local Menu = {}

------------------------------------------------------------------------
-- Language
------------------------------------------------------------------------

language.Add( "tool.precision.name", "Precision Tool" )
language.Add( "tool.precision.desc", "Accurately moves/constrains objects" )
language.Add( "tool.precision.0", "Primary: Move/Apply | Secondary: Push | Reload: Pull" )
language.Add( "tool.precision.1", "Target the second item. If enabled, this will move the first item.  (Swap weps to cancel)" )
language.Add( "tool.precision.2", "Rotate enabled: Turn left and right to rotate the object (Hold Reload or Secondary for other rotation directions!)" )

-- The undo list shows "#<name>", the undo notification "#Undone_<name>".
for name, text in pairs( Util.UNDO_TEXT ) do
	language.Add( name, text )
	language.Add( "Undone_" .. name, "Undone " .. text )
end

------------------------------------------------------------------------
-- Data
------------------------------------------------------------------------

-- { mode, label, description, minimum user level }
local MODE_LIST = {
	{ MODE.APPLY,         "Apply",          "Directly apply settings to target",                1 },
	{ MODE.ROTATE,        "Rotate",         "Turn an object without moving it",                 1 },
	{ MODE.MOVE,          "Move",           "Snap objects together - Great for building!",      1 },
	{ MODE.WELD,          "Weld",           "",                                                 1 },
	{ MODE.AXIS,          "Axis",           "",                                                 1 },
	{ MODE.BALLSOCKET,    "Ballsocket",     "",                                                 1 },
	{ MODE.ADVBALLSOCKET, "Adv Ballsocket", "",                                                 2 },
	{ MODE.SLIDER,        "Slider",         "",                                                 2 },
	{ MODE.PARENT,        "Parent",         "Like a solid weld, but without object collision",  3 },
	{ MODE.REPAIR,        "Repair",         "Attempts to fix a flailing contraption",           3 },
	{ MODE.REMOVE,        "Removal",        "Undoes constraints from target",                   1 },
}

local USER_LEVELS = { "Normal", "Advanced", "Experimental" }

-- "Restore Current Mode Default" button
local MODE_DEFAULTS = {
	[MODE.APPLY]         = { freeze = "1", autorotate = "1", ShadowDisable = "0", nocollideall = "0", physdisable = "0", allowphysgun = "0", entirecontrap = "0" },
	[MODE.ROTATE]        = { rotation = "15", freeze = "1", entirecontrap = "0" },
	[MODE.MOVE]          = { rotate = "1", offset = "0", offsetpercent = "1", rotation = "15", freeze = "1", nocollide = "1", autorotate = "1", entirecontrap = "0" },
	[MODE.WELD]          = { move = "1", rotate = "1", offset = "0", offsetpercent = "1", rotation = "15", freeze = "1", nocollide = "1", autorotate = "0", entirecontrap = "0", forcelimit = "0" },
	[MODE.AXIS]          = { move = "1", rotate = "1", offset = "0", offsetpercent = "1", rotation = "15", freeze = "1", nocollide = "1", autorotate = "0", entirecontrap = "0", forcelimit = "0", torquelimit = "0", friction = "0" },
	[MODE.BALLSOCKET]    = { move = "1", rotate = "1", offset = "0", offsetpercent = "1", rotation = "15", freeze = "1", nocollide = "1", autorotate = "0", entirecontrap = "0", forcelimit = "0", torquelimit = "0" },
	[MODE.ADVBALLSOCKET] = { move = "0", rotate = "1", offset = "0", offsetpercent = "1", rotation = "15", freeze = "1", nocollide = "1", autorotate = "0", entirecontrap = "0", forcelimit = "0", torquelimit = "0",
	                         XRotMin = "0", XRotMax = "0", YRotMin = "0", YRotMax = "0", ZRotMin = "0", ZRotMax = "0", XRotFric = "0", YRotFric = "0", ZRotFric = "0", FreeMov = "1" },
	[MODE.SLIDER]        = { move = "1", rotate = "1", offset = "0", offsetpercent = "1", rotation = "15", freeze = "1", nocollide = "0", autorotate = "0", entirecontrap = "0", width = "1", disablesliderfix = "0" },
	[MODE.PARENT]        = { allowphysgun = "0", entirecontrap = "0" },
}

local REMOVAL_OPTIONS = {
	{ "Nocollide", "nocollide" },
	{ "Weld", "weld" },
	{ "Axis", "axis" },
	{ "Ballsocket", "ballsocket" },
	{ "Adv. Ballsocket", "advballsocket" },
	{ "Slider", "slider" },
	{ "Parent", "parent" },
	{ "Other", "other" },
}

-- Personal preferences: not saved in presets.
local NOT_IN_PRESETS = {
	precision_user = true,
	precision_enablefeedback = true,
	precision_chatfeedback = true,
	precision_nudgeundo = true,
	precision_moveundo = true,
	precision_rotateundo = true,
}

local presetConVars = {}

--- `defaults`: { ["precision_<name>"] = default } for every client convar of the tool.
function Menu.SetPresetConVars( defaults )
	presetConVars = {}
	for name, value in pairs( defaults ) do
		if not NOT_IN_PRESETS[name] then
			presetConVars[name] = value
		end
	end
end

------------------------------------------------------------------------
-- Panel helpers
------------------------------------------------------------------------

-- The convars are created after this file runs, so look them up when needed.
local function CvarInt( name, default )
	local cvar = GetConVar( name )
	return cvar and cvar:GetInt() or default
end

local function CheckBox( panel, label, cvar, tooltip )
	local ctrl = panel:CheckBox( label, "precision_" .. cvar )
	if tooltip and tooltip ~= "" then ctrl:SetTooltip( tooltip ) end
	return ctrl
end

local function Slider( panel, label, cvar, min, max, decimals, tooltip )
	local ctrl = panel:NumSlider( label, "precision_" .. cvar, min, max, decimals or 2 )
	if tooltip and tooltip ~= "" then ctrl:SetTooltip( tooltip ) end
	return ctrl
end

local function ModeLine( id, label, desc, current )
	if id == current then
		return string.format( "%2d ->%s<-", id, label ) .. ( desc ~= "" and ( " (" .. desc .. ")" ) or "" )
	end
	return string.format( "%2d   %s", id, label ) .. ( desc ~= "" and ( "   (" .. desc .. ")" ) or "" )
end

local function AddModeList( panel, mode, user )
	local list = vgui.Create( "DListView" )
	list:SetMultiSelect( false )
	list:AddColumn( "Tool Mode" )

	local shown = 0
	for _, entry in ipairs( MODE_LIST ) do
		local id, label, desc, level = entry[1], entry[2], entry[3], entry[4]
		if user >= level then
			local line = list:AddLine( ModeLine( id, label, desc, mode ) )
			-- The line ID is just the row number; with some modes hidden it is not the mode.
			line.ModeID = id
			shown = shown + 1
		end
	end
	list:SetTall( 17 + 17 * shown )

	function list:OnRowSelected( _, line )
		if line.ModeID and line.ModeID ~= mode then
			RunConsoleCommand( "precision_setmode", tostring( line.ModeID ) )
		end
	end

	panel:AddItem( list )
end

------------------------------------------------------------------------
-- Panel
------------------------------------------------------------------------

local showGeneralMenu = false

local function BuildPanel( panel )
	panel:ClearControls()

	local user = CvarInt( "precision_user", 1 )
	local mode = CvarInt( "precision_mode", MODE.APPLY )
	local isConstraint = mode >= MODE.WELD and mode <= MODE.SLIDER
	local isMoveLike = mode >= MODE.MOVE and mode <= MODE.SLIDER

	panel:AddControl( "ComboBox", {
		MenuButton = 1,
		Folder = "precision",
		Options = { ["#preset.default"] = presetConVars },
		CVars = table.GetKeys( presetConVars ),
	} )

	Slider( panel, "Push/Pull Amount", "nudge", 1, 100, 4, "Distance to push/pull props with altfire/reload" )
	CheckBox( panel, "Push/Pull as Percent (%) of target's depth", "nudgepercent", "Unchecked = Exact units, Checked = takes % of width from target prop when pushing/pulling" )

	AddModeList( panel, mode, user )

	if isConstraint then
		CheckBox( panel, "Move Target? ('Easy' constraint mode)", "move", "Uncheck this to apply the constraint without altering positions." )
	end
	if isMoveLike then
		CheckBox( panel, "Rotate Target? (Rotation after moving)", "rotate", "Uncheck this to remove the extra click for rotation. Handy for speed building." )
		Slider( panel, "Snap Distance", "offset", 0, 10, 2, "Distance offset between joined props. Type in negative to inset when moving." )
		CheckBox( panel, "Snap distance as Percent (%) of target's depth", "offsetpercent", "Unchecked = Exact units, Checked = takes % of width from second prop" )
	end
	if mode >= MODE.ROTATE and mode <= MODE.SLIDER then
		Slider( panel, "Rotation Snap (Degrees)", "rotation", Util.MIN_ROTATION_SNAP, 90, 4, "Rotation rotates by this amount at a time. No more guesswork. Min: 0.02 degrees" )
	end
	if mode <= MODE.SLIDER then
		CheckBox( panel, "Freeze Target", "freeze", "Freeze props when this tool is used" )
		if isMoveLike then
			CheckBox( panel, "No Collide Targets", "nocollide", "Nocollide pairs of props when this tool is used." )
		end
	end

	if user >= 2 or mode == MODE.APPLY then
		if isMoveLike or mode == MODE.APPLY then
			CheckBox( panel, "Auto-align to world (nearest 45 degrees)", "autorotate", "Rotates to the nearest world axis (similar to holding sprint and use with physgun)" )
		end
		if mode == MODE.APPLY then
			CheckBox( panel, "Disable target shadow", "ShadowDisable", "Disables shadows cast from the prop" )
		end
	end

	if user >= 3 then
		if mode == MODE.APPLY then
			CheckBox( panel, "Only Collide with Player", "nocollideall", "Nocollides the first prop to everything and the world (except players collide with it). Warning: don't let it fall away through the world." )
			CheckBox( panel, "Disable Physics on object", "physdisable", "Disables physics on the first prop (gravity, being shot etc won't effect it)" )
			CheckBox( panel, "Adv: Allow Physgun on PhysDisable objects", "allowphysgun", "Disabled to stop accidents, use if you want to be able to manually move props after physics disabling them (may break clipboxes)." )
		elseif mode == MODE.PARENT then
			CheckBox( panel, "Adv: Allow Physgun on Parented objects", "allowphysgun", "Disabled to stop accidents, use this if you want to play with the parenting hierarchy etc." )
		end
	end

	if user >= 2 then
		if mode ~= MODE.ROTATE and mode ~= MODE.MOVE and mode ~= MODE.REPAIR then
			CheckBox( panel, "Entire Contraption! (Everything connected to target)", "entirecontrap", "For mass constraining or removal or nudging or applying of things. Yay generic." )
		end
		if mode >= MODE.WELD and mode <= MODE.ADVBALLSOCKET then
			Slider( panel, "Force Breakpoint", "forcelimit", 0, 5000, 2, "Applies to most constraint modes" )
		end
		if mode == MODE.AXIS or mode == MODE.BALLSOCKET or mode == MODE.ADVBALLSOCKET then
			Slider( panel, "Torque Breakpoint", "torquelimit", 0, 5000, 2, "Breakpoint of turning/rotational force" )
		end
	end

	if mode == MODE.AXIS then
		Slider( panel, "Axis Friction", "friction", 0, 100, 2, "Turning resistance, this is best at 0 in most cases to conserve energy" )
	end

	if mode == MODE.ADVBALLSOCKET then
		for _, axis in ipairs( { "X", "Y", "Z" } ) do
			Slider( panel, axis .. " Rotation Minimum", axis .. "RotMin", -180, 180, 2, "Rotation minimum of advanced ballsocket in " .. axis .. " axis" )
			Slider( panel, axis .. " Rotation Maximum", axis .. "RotMax", -180, 180, 2, "Rotation maximum of advanced ballsocket in " .. axis .. " axis" )
		end
		for _, axis in ipairs( { "X", "Y", "Z" } ) do
			Slider( panel, axis .. " Rotation Friction", axis .. "RotFric", 0, 100, 2, "Rotation friction of advanced ballsocket in " .. axis .. " axis" )
		end
		CheckBox( panel, "Free Movement", "FreeMov", "Only lock relative rotation, not position?" )
	end

	if mode == MODE.SLIDER then
		Slider( panel, "Slider Width", "width", 0, 10, 2, "Width of the slider black line (0 = invisible)" )
		CheckBox( panel, "Turn Off Minor Slider Stabilisation", "disablesliderfix", "Fix being separate X/Y/Z advanced ballsocket locks between the props.  This stops most spaz caused by rotation, but not spaz caused by displacement." )
		panel:Help( "Stabilisation is separate X/Y/Z adv. ballsockets; it makes it far less prone to rotation triggered spaz, but the difference is only noticeable sometimes as it's still just as prone to spaz caused by drifting." )
	end

	if mode == MODE.PARENT then
		panel:Help( "Parenting Notes:" )
		panel:Help( "Parenting objects is most similar to a very strong weld, but it stops most interaction on the first object when you attach it to the second.  Players can walk on it, but it will fall through players.  It will not collide with objects or the world.  It will also not cause any extra physics lag/spaz.  Try it out on a test object, and decide if it's useful to you!" )
		panel:Help( "Parented objects are most useful for: Adding detail to moving objects without creating extra physics lag.  Things like houses that you want to move (though you can only safely walk on parented objects when they are still.)" )
		panel:Help( "Possible issues:  Remove constraints first to avoid spaz. Duplicating or such may cause the collision model to become separated.  Best to test it if in doubt." )
	end

	if mode == MODE.REPAIR then
		panel:Help( "Repair mode" )
		panel:Help( "Usage: When a contraption is going crazy, colliding, making rubbing noises." )
		panel:Help( "What it does: Temporarily toggles collisions, allowing things that are bent out of shape to pop back." )
		panel:Help( "Warning: No guarantees.  This may turn things inside-out or make things worse depending on the situation." )
	end

	if mode == MODE.REMOVE then
		panel:Help( "This mode will remove:" )
		for _, option in ipairs( REMOVAL_OPTIONS ) do
			CheckBox( panel, option[1], "removal_" .. option[2] )
		end
		panel:Help( "(Other = Rope/slider variants like winch/hydraulic, also motor/keepupright)" )
		panel:Button( "Select All", "precision_removal_all" )
		panel:Button( "Select None", "precision_removal_none" )
	end

	if showGeneralMenu then
		panel:Button( "\\/ General Tool Options \\/", "precision_generalmenu" )

		local options = {}
		for level, name in ipairs( USER_LEVELS ) do
			local label = ( level == user ) and string.format( " %d ->%s<-", level, name ) or string.format( " %d   %s", level, name )
			options[label] = { precision_setuser = tostring( level ) }
		end
		panel:AddControl( "ListBox", { Label = "User Level", Description = "Shows options appropriate to user experience level", MenuButton = "0", Height = 67, Options = options } )

		CheckBox( panel, "Enable tool feedback messages?", "enablefeedback", "Toggle for feedback messages incase they get annoying" )
		CheckBox( panel, "On = Feedback in Chat, Off = Centre Screen", "chatfeedback", "Chat too cluttered? Can have messages centre screen instead" )
		CheckBox( panel, "Add Push/Pull to Undo List", "nudgeundo", "For if you're in danger of nudging something to where you can't reach it" )
		CheckBox( panel, "Add Movement to Undo List", "moveundo", "So you don't have to secondary fire with nocollide to undo mistakes" )
		CheckBox( panel, "Add Rotation to Undo List", "rotateundo", "So you can find the exact rotation value easier" )
		panel:Button( "Restore Current Mode Default", "precision_defaultrestore" )
	else
		panel:Button( "-- General Tool Options --", "precision_generalmenu" )
		if user == 1 then
			panel:Help( "(Note: For more modes and options like slider, use this options button and change the user level)" )
		end
	end
end

function Menu.BuildCPanel( panel )
	BuildPanel( panel )
end

local function RebuildPanel()
	local panel = controlpanel.Get( "precision" )
	if IsValid( panel ) then
		BuildPanel( panel )
	end
end

-- Coalesces several requests (e.g. a preset changing many convars) into one rebuild.
local function RequestRebuild( delay )
	timer.Create( "PrecisionTool_RebuildPanel", delay or 0.05, 1, RebuildPanel )
end

------------------------------------------------------------------------
-- Console commands (client only, they only change the player's own convars)
------------------------------------------------------------------------

concommand.Add( "precision_updatecpanel", RebuildPanel )

concommand.Add( "precision_generalmenu", function()
	showGeneralMenu = not showGeneralMenu
	RebuildPanel()
end )

concommand.Add( "precision_defaultrestore", function()
	local defaults = MODE_DEFAULTS[CvarInt( "precision_mode", MODE.MOVE )]
	if defaults then
		for cvar, value in pairs( defaults ) do
			RunConsoleCommand( "precision_" .. cvar, value )
		end
	end
	RequestRebuild()
end )

local function SetLevelCommand( cvar, min, max )
	return function( _, _, args )
		local value = Util.SafeNumber( args and args[1], nil, min, max )
		if not value then return end
		value = math.floor( value )
		if CvarInt( cvar, -1 ) ~= value then
			RunConsoleCommand( cvar, tostring( value ) )
			RequestRebuild()
		end
	end
end
concommand.Add( "precision_setmode", SetLevelCommand( "precision_mode", Util.MODE_FIRST, Util.MODE_LAST ) )
concommand.Add( "precision_setuser", SetLevelCommand( "precision_user", 1, #USER_LEVELS ) )

local function SetRemovalOptions( value )
	for _, option in ipairs( REMOVAL_OPTIONS ) do
		RunConsoleCommand( "precision_removal_" .. option[2], value )
	end
	RequestRebuild()
end
concommand.Add( "precision_removal_all", function() SetRemovalOptions( "1" ) end )
concommand.Add( "precision_removal_none", function() SetRemovalOptions( "0" ) end )

-- Also rebuild when mode/user level change some other way (preset, console).
cvars.AddChangeCallback( "precision_mode", function() RequestRebuild() end, "PrecisionTool_Panel" )
cvars.AddChangeCallback( "precision_user", function() RequestRebuild() end, "PrecisionTool_Panel" )

return Menu
