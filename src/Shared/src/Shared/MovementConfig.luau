local MovementConfig = {}

MovementConfig.DebugHUD = false

MovementConfig.BaseStats = {
	WalkSpeed = 12,
	SprintSpeed = 24,
	SprintRampAccel = 26,
	SprintRampDecel = 32,

	JumpPower = 50,
	BHopWindow = 0.16,
	BHopSpeedRetention = 0.94,
	BHopMaxSpeed = 42,

	SlideMinEntrySpeed = 17,
	SlideInitialBoost = 11,
	SlideFlatFriction = 25,
	SlideUphillFriction = 46,
	SlideSlopeAccel = 52,
	SlideMinSlopeAngle = 5,
	SlideMaxSlopeSpeed = 50,
	SlideMinExitSpeed = 10,
	SlideMaxDuration = 1.15,
	SlideSteerStrength = 2.2,

	SlideJumpWindow = 0.45,
	SlideJumpForwardBoost = 10,
	SlideJumpVerticalVel = 42,
	SlideJumpMaxSpeed = 46,
	SlideJumpEndlagDelay = 0.08,
	SlideJumpEndlagDuration = 0.28,
	SlideJumpEndlagMultiplier = 0.55,
	SlideJumpEndlagAirBrake = 65,

	DashForwardSpeed = 56,
	DashStrafeSpeed = 50,
	DashBackHopSpeed = 46,
	DashDuration = 0.22,
	DashEndSpeedCarry = 0.45,
	DashLockout = 0.14,
	DashAttackGrace = 0.12,
	DashWallJumpGravityCompensation = 0.85,

	AirDashSpeedMult = 1,

	CounterDodgeSpeed = 60,
	CounterDodgeDuration = 0.20,

	AirStrafeAccel = 28,
	AirDrag = 1.8,
	AirMaxSteerSpeed = 24,

	FastFallMinHeight = 11.5,
	FastFallSpeed = 88,
	FastFallLandWindow = 0.22,
	FastFallMomentumRatio = 0.42,
	FastFallMaxTransfer = 44,

	TechRollMinFallSpeed = 52,
	TechRollBufferWindow = 0.20,
	TechRollSpeed = 32,
	TechRollDuration = 0.34,

	MaxStamina = 100,
	StaminaRegenRate = 24,
	StaminaRegenDelay = 0.85,
	SprintStaminaDrain = 0,

	BaseFOV = 70,
	SprintFOV = 77,
	SlideFOV = 82,
	DashFOV = 84,
	FastFallFOV = 85,
	FOVLerpSpeed = 9,

	StrafeTiltAngle = 1.8,
	SlideTiltAngle = 3.5,
	DashTiltAngle = 3.0,
	TiltLerpSpeed = 10,
}

MovementConfig.Dash = {
	SideInput = 0.5,
	CooldownPad = 0.5,
	Side  = { Time = 0.4,  Count = 1, SpeedMult = 1.55, MaxSpeed = 88, EndSpeed = 0.6,  Hold = 1, Drop = 1.5, Turn = 900, EndLag = 0.02, Cooldown = 1.35 },
	Front = { Time = 0.9,  Count = 1, SpeedMult = 1.4,  MaxSpeed = 92, EndSpeed = 0.2,  Hold = 1, Drop = 1.2, Turn = 540, EndLag = 0.08 },
	Back  = { Time = 0.55, Count = 2, SpeedMult = 1.45, MaxSpeed = 80, EndSpeed = 0.12, Hold = 1, Drop = 1.1, Turn = 540, EndLag = 0.1 },
	FrontRecovery = { Time = 0.7, SpeedMult = 0.45 },
	SideRecovery  = { Time = 0.22, SpeedMult = 1 },
	BurstTurn = 720,
	BurstSpeedMult = 1.1,
}

MovementConfig.DashKeys = { DashForward = "Front", DashLeft = "Side", DashRight = "Side", DashBack = "Back" }

function MovementConfig.GetDashTime(key: string?): number
	local profile = MovementConfig.Dash[MovementConfig.DashKeys[key or ""] or ""]
	return if profile then profile.Time * profile.Count else MovementConfig.BaseStats.DashDuration
end

MovementConfig.ProceduralLook = {
	BodyTurnEnabled = true,
	BodyTurnAngle = 38,
	BodyTurnSpeed = 10,
	HeadLookEnabled = true,
	HeadMaxYaw = 58,
	HeadResetYaw = 105,
	HeadMaxPitch = 38,
	HeadResetPitch = 72,
	HeadTurnSpeed = 11,
}

MovementConfig.Keybinds = {
	SprintToggle = { Enum.KeyCode.LeftAlt },
	SlideOrFastFall = { Enum.KeyCode.C, Enum.KeyCode.LeftControl },
	DashOrRoll = { Enum.KeyCode.Q },
}

-- Placeholder IDs for public showcase (replace locally if needed)
MovementConfig.DefaultAnimations = {
	Idle = "",
	Walk = "",
	Jump = "",
	Fall = "",
	Climb = "",
}

MovementConfig.SprintAnimation = {
	Id = "",
	FadeTime = 0.22,
	MinSpeed = 0.72,
	Speed = 1.0,
}

MovementConfig.Animations = {
	Slide = "",
	DashForward = "",
	DashLeft = "",
	DashRight = "",
	DashBack = "",
	FastFall = "",
	TechRoll = "",
	SlideJump = "",
	HardLandRoll = "",
	WallRunLeft = "",
	WallRunRight = "",
	WallCling = "",
	WallClimb = "",
	WallKick = "",
	Vault = "",
	AirDash = "",
}

MovementConfig.Sounds = {
	Dash = { Id = "", Volume = 0.65, StartTime = 0, Delay = 0, Looped = false },
	SlideLoop = { Id = "", Volume = 0.55, StartTime = 0, Delay = 0, Looped = true },
	SlideJump = { Id = "", Volume = 0.65, StartTime = 0, Delay = 0, Looped = false },
	FastFallWhoosh = { Id = "", Volume = 0.55, StartTime = 0, Delay = 0, Looped = true },
	FastFallLand = { Id = "", Volume = 0.75, StartTime = 0, Delay = 0, Looped = false },
	TechRoll = { Id = "", Volume = 1.0, StartTime = 0, Delay = 0, Looped = false },
	HardLand = { Id = "", Volume = 0.75, StartTime = 0, Delay = 0, Looped = false },
	BHop = { Id = "", Volume = 0.55, StartTime = 0, Delay = 0, Looped = false },
	WallRun = { Id = "", Volume = 0.60, StartTime = 0, Delay = 0, Looped = true },
	WallCling = { Id = "", Volume = 0.65, StartTime = 0, Delay = 0, Looped = false },
	WallKick = { Id = "", Volume = 0.70, StartTime = 0, Delay = 0, Looped = false },
	Vault = { Id = "", Volume = 1.0, StartTime = 0, Delay = 0, Looped = false },
	AirDash = { Id = "", Volume = 0.70, StartTime = 0, Delay = 0, Looped = false },
}

type ModifierEntry = { Multiplier: number?, Flat: number? }
local activeModifiers: { [string]: { [string]: ModifierEntry } } = {}

function MovementConfig.SetModifier(sourceId: string, statName: string, mod: ModifierEntry?)
	if not mod then
		if activeModifiers[sourceId] then
			activeModifiers[sourceId][statName] = nil
		end
		return
	end
	activeModifiers[sourceId] = activeModifiers[sourceId] or {}
	activeModifiers[sourceId][statName] = mod
end

function MovementConfig.ClearModifier(sourceId: string, statName: string?)
	if not activeModifiers[sourceId] then
		return
	end
	if statName then
		activeModifiers[sourceId][statName] = nil
	else
		activeModifiers[sourceId] = nil
	end
end

function MovementConfig.GetStat(statName: string): number
	local baseValue = MovementConfig.BaseStats[statName]
	if type(baseValue) ~= "number" then
		return 0
	end
	local multiplier, flat = 1, 0
	for _, statMap in pairs(activeModifiers) do
		local entry = statMap[statName]
		if entry then
			if entry.Multiplier then multiplier *= entry.Multiplier end
			if entry.Flat then flat += entry.Flat end
		end
	end
	return (baseValue + flat) * multiplier
end

return MovementConfig
