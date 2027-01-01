local ParkourConfig = {}

ParkourConfig.Abilities = {
	Dash = { DisplayName = "STEP DASH", Cooldown = 1, StaminaCost = 18, Color = Color3.fromRGB(95, 200, 255) },
	Slide = { DisplayName = "SLIDE", Cooldown = 0.35, StaminaCost = 0, Color = Color3.fromRGB(245, 195, 95) },
	SlideJump = { DisplayName = "SLIDE JUMP", Cooldown = 0.45, StaminaCost = 14, Color = Color3.fromRGB(130, 245, 175) },
	TechRoll = { DisplayName = "TECH ROLL", Cooldown = 0.50, StaminaCost = 8, Color = Color3.fromRGB(150, 240, 255) },
	WallRun = { DisplayName = "WALL RUN", Cooldown = 0.35, StaminaCost = 6, Color = Color3.fromRGB(120, 175, 255) },
	WallKick = { DisplayName = "WALL KICK", Cooldown = 0.30, StaminaCost = 12, Color = Color3.fromRGB(255, 155, 100) },
	Vault = { DisplayName = "VAULT", Cooldown = 0.45, StaminaCost = 8, Color = Color3.fromRGB(175, 255, 145) },
	EnemyStep = { DisplayName = "ENEMY STEP", Cooldown = 0.30, StaminaCost = 10, Color = Color3.fromRGB(255, 120, 150) },
	AirDash = { DisplayName = "AIR DASH", Cooldown = 2.20, StaminaCost = 22, Color = Color3.fromRGB(205, 130, 255) },
}

ParkourConfig.GravityEase = { Enabled = true, Duration = 0.42, InitialCompensation = 0.72 }
ParkourConfig.WallRun = { MinSpeed = 13, MinHeight = 1.6, DetectDistance = 3.1, MaxApproachDot = 0.88, MaxDuration = 1.6, SinkSpeed = 3.2, SpeedPreservation = 0.96, MinRunSpeed = 20, MaxRunSpeed = 42, SameWallReattachDelay = 0.35, MaxChainCount = 4, CameraTiltAngle = 9.5, FOV = 82 }
ParkourConfig.WallCling = { MinHeight = 2.5, DetectDistance = 2.5, MinFacingDot = 0.65, SlideSpeed = 0, SameWallReattachDelay = 0.32, FOV = 68 }
ParkourConfig.WallClimb = { Speed = 26, EndSpeedRatio = 0.4, Duration = 0.45, MinClingTime = 0.12, TopProbeHeight = 1.6, HopForwardSpeed = 14, HopUpSpeed = 24, FOV = 74 }
ParkourConfig.WallKick = { RunOutwardSpeed = 28, RunForwardCarry = 1.0, RunUpwardSpeed = 46, ClingOutwardSpeed = 32, ClingSideSteerSpeed = 14, ClingUpwardSpeed = 50, LockDuration = 0.14 }
ParkourConfig.EnemyStep = { Range = 6, MaxBelow = 7, MaxAbove = 1.5, MaxPerAir = 2, UpwardSpeed = 58, MinForwardSpeed = 18, FreshPressGap = 0.12 }
ParkourConfig.Vault = { DetectDistance = 3.6, MinWallHeight = 2.4, MaxWallHeight = 8.2, ClearanceHeight = 4.2, Duration = 0.28, ExitSpeedBoost = 6, ForwardOffset = 2.2, FOV = 79 }
ParkourConfig.AirDash = { BodyHeight = 5.0, MinHeightMultiplier = 1.7, ChordWindow = 0.16, Speed = 60, UpwardBias = 0.32, MinUpwardY = 0.18, Duration = 0.24, EndMomentumCarry = 0.72, FOV = 85 }
ParkourConfig.HeavyFall = { MinFallHeight = 22, SlowDuration = 0.65, SlowSpeedMultiplier = 0.50 }
ParkourConfig.CooldownHUD = { Enabled = true, Position = UDim2.new(0.5, 0, 1, -135), CardWidth = 148, CardHeight = 38 }

function ParkourConfig.GetAbility(name: string)
	return ParkourConfig.Abilities[name]
end

return ParkourConfig
