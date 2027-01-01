--[[
	MovementController
	Modular R6 Movement & Parkour Engine (Standalone Showcase)
	External combat/visual modules are safely guarded with optional checks.
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementSystem = ReplicatedStorage:WaitForChild("MovementSystem")
local MovementConfig = require(MovementSystem:WaitForChild("MovementConfig"))
local ParkourConfig = require(MovementSystem:WaitForChild("ParkourConfig"))
local MovementStates = require(MovementSystem:WaitForChild("MovementStates"))
local MovementCombatAPI = require(MovementSystem:WaitForChild("MovementCombatAPI"))

local MovementCameraAndFX = require(script.Parent:WaitForChild("MovementCameraAndFX"))

-- Optional external modules (safe fallbacks for standalone usage)
local weaponConfigMod = ReplicatedStorage:FindFirstChild("WeaponConfig")
local WeaponConfig = if weaponConfigMod and weaponConfigMod:IsA("ModuleScript") then require(weaponConfigMod) else nil

local passThroughMod = ReplicatedStorage:FindFirstChild("PassThrough")
local PassThrough = if passThroughMod and passThroughMod:IsA("ModuleScript") then require(passThroughMod) else nil

local shapeFXMod = ReplicatedStorage:FindFirstChild("ShapeFX")
local ShapeFX = if shapeFXMod and shapeFXMod:IsA("ModuleScript") then require(shapeFXMod) else nil

local S = MovementStates.State

local FLY_LEVEL = math.rad(28)
local FLY_MAX_PITCH = math.rad(65)
local FLY_END_RISE = 32
local FREE_FLY = { Speed = 60, Sprint = 120, Grip = 9 }
local FOLLOW_ALIGN_TIME = 0.25
local FOLLOW_HOLD_TIME = 0.8
local FOLLOW_ALIGN_MAX = 12
local AIR_HOLD = { Catch = 0.4, Lost = 4, Pull = 110, Damp = 21, MaxPull = 420 }
local DASH_STATS = { Front = "DashForwardSpeed", Side = "DashStrafeSpeed", Back = "DashBackHopSpeed" }

local MovementController = {}
MovementController.__index = MovementController

local function flattenXZ(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function moveTowards(current: number, target: number, maxDelta: number): number
	if math.abs(target - current) <= maxDelta then return target end
	return current + math.sign(target - current) * maxDelta
end

local function moveTowardsVector(current: Vector3, target: Vector3, maxDelta: number): Vector3
	local diff = target - current
	local dist = diff.Magnitude
	if dist <= maxDelta or dist < 1e-5 then return target end
	return current + (diff / dist) * maxDelta
end

local function emitDust(pos: Vector3, count: number, color: Color3)
	if ShapeFX and ShapeFX.Dust then
		ShapeFX.Dust(pos, count, color)
	end
end

local function getCharacterModel(part: Instance): Model?
	local model = part:FindFirstAncestorOfClass("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then return model end
		model = model:FindFirstAncestorOfClass("Model")
	end
	return nil
end

function MovementController.new(character: Model, remotesFolder: Folder, cooldownHUD: any?)
	local self = setmetatable({}, MovementController)

	self.Character = character
	self.Humanoid = character:WaitForChild("Humanoid") :: Humanoid
	self.Humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	self.RootPart = character:WaitForChild("HumanoidRootPart") :: BasePart
	self.ActionRemote = remotesFolder:WaitForChild("MovementAction") :: RemoteEvent
	self.CooldownHUD = cooldownHUD

	self.CameraFX = MovementCameraAndFX.new(character)

	local rootAtt = self.RootPart:FindFirstChild("RootAttachment") :: Attachment?
	if not rootAtt then
		rootAtt = Instance.new("Attachment")
		rootAtt.Name = "RootAttachment"
		rootAtt.Parent = self.RootPart
	end
	self.RootAttachment = rootAtt

	local linearVel = Instance.new("LinearVelocity")
	linearVel.Name = "MovementLinearVelocity"
	linearVel.Attachment0 = rootAtt
	linearVel.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVel.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	linearVel.PrimaryTangentAxis = Vector3.new(1, 0, 0)
	linearVel.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	linearVel.MaxForce = math.max(25000, self.RootPart.AssemblyMass * 175)
	linearVel.PlaneVelocity = Vector2.zero
	linearVel.Enabled = false
	linearVel.Parent = self.RootPart
	self.LinearVelocity = linearVel

	local gravForce = Instance.new("VectorForce")
	gravForce.Name = "ParkourGravityEase"
	gravForce.Attachment0 = rootAtt
	gravForce.ApplyAtCenterOfMass = true
	gravForce.RelativeTo = Enum.ActuatorRelativeTo.World
	gravForce.Force = Vector3.zero
	gravForce.Enabled = false
	gravForce.Parent = self.RootPart
	self.GravityEaseForce = gravForce

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { character }
	rayParams.RespectCanCollide = true
	self.RayParams = rayParams

	local wallRayParams = RaycastParams.new()
	wallRayParams.FilterType = Enum.RaycastFilterType.Exclude
	wallRayParams.FilterDescendantsInstances = { character }
	self.WallRayParams = wallRayParams

	self.State = S.Idle
	self.StateEnterTime = os.clock()
	self.SprintToggled = true
	self.SlideHeld = false
	self.JumpHeld = false
	self.LastJumpPressTime = 0
	self.LastDashPressTime = 0
	self.LastTechRollPressTime = 0

	self.CurrentGroundWalkSpeed = MovementConfig.GetStat("WalkSpeed")
	self.CurrentVelocityXZ = Vector3.zero
	self.HasAirMomentum = false
	self.IsGrounded = true
	self.GroundNormal = Vector3.yAxis
	self.GroundSlopeAngle = 0
	self.LastLandTime = 0
	self.LandHorizontalSpeed = 0
	self.PeakFallSpeed = 0
	self.FallStartY = self.RootPart.Position.Y

	self.GravityEaseStartTime = 0
	self.GravityEaseEndTime = 0

	self.SlideDirection = Vector3.new(0, 0, -1)
	self.SlideStartTime = 0
	self.SlideDustTimer = 0
	self.SlideJumpActive = false
	self.SlideJumpEndlagStartTime = 0
	self.SlideJumpEndlagEndTime = 0

	self.DashDirection = Vector3.new(0, 0, -1)
	self.DashSpeed = 0
	self.DashEndTime = 0
	self.DashLockoutEndTime = 0
	self.InDashLockout = false
	self.CanUseWallJumpDashGravity = false
	self.IsWallJumpDash = false
	self.CombatCooldowns = {}
	self.DashAttackUntil = 0
	self.IsDashAttacking = false
	self.DashSteer = 0
	self.DashFly = false
	self.DashPitch = 0
	self.DashProfile = nil
	self.DashKey = ""
	self.DashOffset = 0
	self.DashTopSpeed = 0
	self.IsFrontDash = false
	self.DashRecoveryUntil = 0
	self.DashRecovery = MovementConfig.Dash.FrontRecovery
	self.DashStartTime = 0
	self.DashPush = 0
	self.DashTarget = nil
	self.DashStopDistance = 0
	self.InSkillAir = false

	self.FastFallLandExpireTime = 0
	self.StoredFastFallSpeed = 0
	self.RollDirection = Vector3.new(0, 0, -1)
	self.RollEndTime = 0
	self.HardLandEndTime = 0

	self.CurrentWallInstance = nil :: Instance?
	self.CurrentWallNormal = Vector3.new(0, 0, 1)
	self.WallRunSide = nil :: string?
	self.WallRunTangent = Vector3.new(0, 0, -1)
	self.WallRunSpeed = 0
	self.WallRunEndTime = 0
	self.WallRunChainCount = 0
	self.WallDustTimer = 0
	self.LastWallInstance = nil :: Instance?
	self.SameWallCooldownEnd = 0
	self.WallKickLockEndTime = 0
	self.WallClimbEndTime = 0

	self.AirHangCount = 0
	self.AirHangEndTime = 0
	self.AirHangGravity = 0
	self.AirHoldY = nil :: number?
	self.AirHoldEndTime = 0
	self.IsAirHeld = false
	self.FollowAlignPos = nil
	self.FollowAlignEndTime = 0
	self.FollowHoldEndTime = 0

	self.EnemyStepCount = 0
	self.JumpHeldSince = 0
	self.JumpLockUntil = 0
	self.UngroundUntil = 0
	self.FreeFlyVelocity = nil :: Vector3?

	self.VaultStartPos = Vector3.zero
	self.VaultTargetPos = Vector3.zero
	self.VaultForwardDir = Vector3.new(0, 0, -1)
	self.VaultStartTime = 0
	self.VaultDuration = 0.28
	self.AirDashVelocity = Vector3.zero
	self.AirDashEndTime = 0

	self.Stamina = MovementConfig.GetStat("MaxStamina")
	self.LastStaminaSpendTime = 0
	self.Cooldowns = {}
	self.LastBonusText = ""
	self.LastBonusExpire = 0

	self.Humanoid.UseJumpPower = true
	self.Humanoid.JumpPower = MovementConfig.GetStat("JumpPower")
	self.Humanoid.WalkSpeed = self.CurrentGroundWalkSpeed

	MovementCombatAPI._BindController(self)

	self.Connections = {}
	local function applyAbilitySpeed()
		local mult = character:GetAttribute("SpeedMult")
		local entry = if type(mult) == "number" then { Multiplier = mult } else nil
		for _, statName in ipairs({ "WalkSpeed", "SprintSpeed" }) do
			MovementConfig.SetModifier("AbilitySpeed", statName, entry :: any)
		end
	end
	table.insert(self.Connections, character:GetAttributeChangedSignal("SpeedMult"):Connect(applyAbilitySpeed))
	applyAbilitySpeed()

	table.insert(self.Connections, RunService.Heartbeat:Connect(function(dt) self:_Step(dt) end))
	table.insert(self.Connections, self.Humanoid.Died:Connect(function() self.CameraFX:StopAllLoopSounds() end))

	return self
end

function MovementController:SetState(newState: string, force: boolean?): boolean
	if self.State == newState and not force then return false end
	if not force and not MovementStates.CanTransition(self.State, newState) then return false end

	local oldState = self.State
	self:_OnExitState(oldState, newState)
	self.State = newState
	if newState ~= S.Airborne then self.FollowAlignPos = nil end
	self.StateEnterTime = os.clock()
	self:_OnEnterState(newState, oldState)

	MovementCombatAPI._FireStateChanged(oldState, newState)
	self.ActionRemote:FireServer("StateSync", { State = newState })
	return true
end

function MovementController:_OnExitState(oldState: string, newState: string)
	if oldState == S.Dashing then
		if self.IsFrontDash then
			self.IsFrontDash = false
			self:_StartDashRecovery(MovementConfig.Dash.FrontRecovery)
		elseif self.DashProfile == MovementConfig.Dash.Side and newState ~= S.Dashing and not MovementStates.IsWallState(newState) then
			self:_StartDashRecovery(MovementConfig.Dash.SideRecovery)
		end
		self.IsDashAttacking = false
		self.DashSteer = 0
		if self.DashProfile then
			self.DashProfile = nil
			self.Humanoid.AutoRotate = true
			self.CameraFX:StopDash()
		end
		self.DashFly, self.DashPitch = false, 0
		self.DashTarget = nil
		self.DashFloat = false
	end
	if oldState == S.Sliding then
		self.CameraFX:StopAnimation("Slide")
		self.CameraFX:StopLoopSound("SlideLoop", 0.12)
	elseif oldState == S.Sprinting then
		self.CameraFX:UpdateSprintBlend(false, 0)
	elseif oldState == S.FastFalling then
		self.CameraFX:StopAnimation("FastFall")
		self.CameraFX:StopLoopSound("FastFallWhoosh", 0.08)
	elseif oldState == S.Rolling then
		self.CameraFX:StopAnimation("TechRoll")
	elseif oldState == S.HardLanding then
		self.CameraFX:StopAnimation("HardLandRoll")
	elseif oldState == S.WallRunning then
		self.CameraFX:StopAnimation("WallRunLeft")
		self.CameraFX:StopAnimation("WallRunRight")
		self.CameraFX:StopLoopSound("WallRun", 0.10)
		self.WallRunSide = nil
		self.Humanoid.AutoRotate = true
		self:_SetVelocityModePlane()
	elseif oldState == S.WallSliding then
		self.CameraFX:StopAnimation("WallCling")
		self.Humanoid.AutoRotate = true
		self:_SetVelocityModePlane()
	elseif oldState == S.WallClimbing then
		self.CameraFX:StopAnimation("WallClimb")
		self.Humanoid.AutoRotate = true
		self:_SetVelocityModePlane()
	elseif oldState == S.Vaulting then
		self.CameraFX:StopAnimation("Vault")
		self.Humanoid.AutoRotate = true
		self:_SetVelocityModePlane()
	elseif oldState == S.AirDashing then
		self.CameraFX:StopAnimation("AirDash")
		self:_SetVelocityModePlane()
	end
end

function MovementController:_OnEnterState(newState: string, _oldState: string)
	if MovementStates.IsWallState(newState) then
		self.EnemyStepCount = 0
		self.AirHangCount = 0
		self:_StopAirHang()
	end
	if newState == S.Sliding then
		self.CameraFX:PlayAnimation("Slide", 0.08, true)
		self.CameraFX:StartLoopSound("SlideLoop", 0.06)
	elseif newState == S.FastFalling then
		self.CameraFX:PlayAnimation("FastFall", 0.08, true)
		self.CameraFX:StartLoopSound("FastFallWhoosh", 0.06)
	elseif newState == S.Rolling then
		self.CameraFX:PlayAnimation("TechRoll", 0.05, false)
	elseif newState == S.HardLanding then
		self.CameraFX:PlayAnimation("HardLandRoll", 0.05, false)
	elseif newState == S.WallRunning then
		self.Humanoid.AutoRotate = false
		self.CameraFX:PlayAnimation(if self.WallRunSide == "Left" then "WallRunLeft" else "WallRunRight", 0.08, true)
		self.CameraFX:StartLoopSound("WallRun", 0.06)
	elseif newState == S.WallSliding then
		self.Humanoid.AutoRotate = false
		self.CameraFX:PlayAnimation("WallCling", 0.08, true)
	elseif newState == S.WallClimbing then
		self.Humanoid.AutoRotate = false
		self.CameraFX:PlayAnimation("WallClimb", 0.08, true)
	elseif newState == S.Vaulting then
		self.Humanoid.AutoRotate = false
		self.CameraFX:PlayAnimation("Vault", 0.05, false)
	elseif newState == S.AirDashing and not self.CameraFX:HasOwnDash() then
		self.CameraFX:PlayAnimation("AirDash", 0.05, false)
	end
end

function MovementController:_SetVelocityModePlane()
	if self.LinearVelocity.VelocityConstraintMode ~= Enum.VelocityConstraintMode.Plane then
		self.LinearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
		self.LinearVelocity.PrimaryTangentAxis = Vector3.new(1, 0, 0)
		self.LinearVelocity.SecondaryTangentAxis = Vector3.new(0, 0, 1)
	end
end

function MovementController:_SetVelocityModeVector()
	if self.LinearVelocity.VelocityConstraintMode ~= Enum.VelocityConstraintMode.Vector then
		self.LinearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	end
end

function MovementController:_DisableMomentumControl()
	if self.LinearVelocity.Enabled then self.LinearVelocity.Enabled = false end
end

function MovementController:_TriggerGravityReset(preserveUpward: boolean?)
	self.PeakFallSpeed = 0
	self.FallStartY = self.RootPart.Position.Y
	local vel = self.RootPart.AssemblyLinearVelocity
	self.RootPart.AssemblyLinearVelocity = Vector3.new(vel.X, if preserveUpward then math.max(0, vel.Y) else 0, vel.Z)
	if ParkourConfig.GravityEase.Enabled then
		local now = os.clock()
		self.GravityEaseStartTime = now
		self.GravityEaseEndTime = now + ParkourConfig.GravityEase.Duration
	end
end

function MovementController:_StopAirHang()
	self.AirHangEndTime = 0
	self.AirHoldY = nil
end

function MovementController:_HoldAirHeight(now: number): boolean
	if not self.AirHoldY or self.IsGrounded then return false end
	local offset = self.AirHoldY - self.RootPart.Position.Y
	if now > self.AirHoldEndTime or (self.State ~= S.Airborne and self.State ~= S.WallKicking) or (self.IsAirHeld and math.abs(offset) > AIR_HOLD.Lost) then
		self.AirHoldY = nil
		return false
	end
	local speed = self.RootPart.AssemblyLinearVelocity.Y
	if not self.IsAirHeld then
		if speed > 2 and offset > AIR_HOLD.Catch then return false end
		self.IsAirHeld = true
	end
	local pull = math.clamp(offset * AIR_HOLD.Pull - speed * AIR_HOLD.Damp, -AIR_HOLD.MaxPull, AIR_HOLD.MaxPull)
	self.GravityEaseForce.Force = Vector3.new(0, self.RootPart.AssemblyMass * (workspace.Gravity + pull), 0)
	self.GravityEaseForce.Enabled = true
	self.PeakFallSpeed = 0
	self.FallStartY = self.RootPart.Position.Y
	return true
end

function MovementController:_StartAirHold(height: number, duration: number)
	self.AirHoldY = height
	self.AirHoldEndTime = os.clock() + duration
	self.IsAirHeld = false
end

function MovementController:_UpdateGravityEase(now: number)
	if self:_HoldAirHeight(now) then return end
	if self.State == S.Dashing then
		if self.Character:GetAttribute("Flying") == true then
			self.GravityEaseForce.Force = Vector3.new(0, self.RootPart.AssemblyMass * workspace.Gravity, 0)
			self.GravityEaseForce.Enabled = true
			return
		end
		if self.IsWallJumpDash and not self.IsGrounded then
			local comp = math.clamp(MovementConfig.GetStat("DashWallJumpGravityCompensation"), 0, 0.98)
			if comp > 0.01 then
				self.GravityEaseForce.Force = Vector3.new(0, self.RootPart.AssemblyMass * workspace.Gravity * comp, 0)
				self.GravityEaseForce.Enabled = true
				return
			end
		end
		if self.GravityEaseForce.Enabled then
			self.GravityEaseForce.Enabled = false
			self.GravityEaseForce.Force = Vector3.zero
		end
		return
	end
	if now < self.AirHangEndTime and not self.IsGrounded and (self.State == S.Airborne or self.State == S.WallKicking) then
		self.GravityEaseForce.Force = Vector3.new(0, self.RootPart.AssemblyMass * workspace.Gravity * (1 - self.AirHangGravity), 0)
		self.GravityEaseForce.Enabled = true
		return
	end
	if self.IsGrounded or self.State == S.FastFalling or MovementStates.IsWallState(self.State) or self.State == S.Vaulting or self.State == S.AirDashing or now >= self.GravityEaseEndTime then
		if self.GravityEaseForce.Enabled then
			self.GravityEaseForce.Enabled = false
			self.GravityEaseForce.Force = Vector3.zero
		end
		return
	end
	local alpha = math.clamp((now - self.GravityEaseStartTime) / math.max(0.01, self.GravityEaseEndTime - self.GravityEaseStartTime), 0, 1)
	self.GravityEaseForce.Force = Vector3.new(0, self.RootPart.AssemblyMass * workspace.Gravity * ParkourConfig.GravityEase.InitialCompensation * (1 - alpha), 0)
	self.GravityEaseForce.Enabled = true
end

function MovementController:_IsOnCooldown(abilityKey: string): boolean
	local expire = self.Cooldowns[abilityKey]
	return expire ~= nil and os.clock() < expire and not self:_HasNoCooldown()
end

function MovementController:_HasNoCooldown(): boolean
	return self.Character:GetAttribute("NoCooldown") == true
end

function MovementController:_IsCrippled(): boolean
	return self.Character:GetAttribute("Flag_Crippled") == true
end

function MovementController:_TryUseAbility(abilityKey: string): boolean
	if self:_IsCrippled() or self:_IsOnCooldown(abilityKey) then return false end
	if self:_HasNoCooldown() then return true end
	local info = ParkourConfig.GetAbility(abilityKey)
	local cost = if info and info.StaminaCost then info.StaminaCost else 0
	local cd = if info and info.Cooldown then info.Cooldown else 0
	if cost > 0 and self.Stamina < cost then
		self:_SetBonusLabel("NOT ENOUGH STAMINA")
		self.StaminaDeniedAt = os.clock()
		return false
	end
	if cost > 0 then
		self.Stamina = math.max(0, self.Stamina - cost)
		self.LastStaminaSpendTime = os.clock()
	end
	if cd > 0 then
		self.Cooldowns[abilityKey] = os.clock() + cd
		if self.CooldownHUD then self.CooldownHUD:Trigger(abilityKey, cd) end
	end
	return true
end

function MovementController:_UpdateStamina(dt: number)
	local now = os.clock()
	local maxStam = MovementConfig.GetStat("MaxStamina")
	if self:_HasNoCooldown() then self.Stamina = maxStam; return end
	local drain = MovementConfig.GetStat("SprintStaminaDrain")
	if self.State == S.Sprinting and drain > 0 then
		self.Stamina = math.max(0, self.Stamina - drain * dt)
		self.LastStaminaSpendTime = now
		if self.Stamina <= 0 then self.SprintToggled = false end
		return
	end
	if (now - self.LastStaminaSpendTime) >= MovementConfig.GetStat("StaminaRegenDelay") then
		self.Stamina = math.min(maxStam, self.Stamina + MovementConfig.GetStat("StaminaRegenRate") * dt)
	end
end

function MovementController:_SetBonusLabel(text: string)
	self.LastBonusText = text
	self.LastBonusExpire = os.clock() + 1.25
end

function MovementController:_GetCombatSpeedMult(): number
	local mult = self.Character:GetAttribute("CombatSpeedMult")
	return if type(mult) == "number" then math.max(0, mult) else 1
end

function MovementController:_IsCombatStunned(): boolean
	return self.Character:GetAttribute("Stunned") == true or self.Character:GetAttribute("Clashing") == true or self.Character:GetAttribute("Ragdolled") == true
end

function MovementController:_IsCombatJumpLocked(): boolean
	return self.Character:GetAttribute("CombatJumpLocked") == true or self.Character:GetAttribute("Clashing") == true or os.clock() < self.JumpLockUntil or self:IsDashRecovering()
end

function MovementController:_StartDashRecovery(recovery)
	self.DashRecovery = recovery
	self.DashRecoveryUntil = os.clock() + recovery.Time
end

function MovementController:IsDashRecovering(): boolean
	return os.clock() < self.DashRecoveryUntil
end

function MovementController:LockJump(duration: number)
	self.JumpLockUntil = math.max(self.JumpLockUntil, os.clock() + duration)
	self:_ApplyJumpLock()
end

function MovementController:_ApplyJumpLock()
	local blocked = self:_IsCombatJumpLocked() or self.State == S.HardLanding
	local power = if blocked then 0 else MovementConfig.GetStat("JumpPower")
	if self.Humanoid.JumpPower ~= power then
		self.Humanoid.JumpPower = power
		self.Humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, not blocked)
	end
end

function MovementController:_CanCombatDash(): boolean
	if self.Character:GetAttribute("Blocking") == true or self.Character:GetAttribute("BlockBroken") == true or self.Character:GetAttribute("Clashing") == true or self.Character:GetAttribute("Flag_NoDash") == true or self:IsDashRecovering() then
		return false
	end
	if self.Character:GetAttribute("Stunned") == true and self.Character:GetAttribute("StunAllowDash") ~= true then return false end
	return true
end

function MovementController:_RaycastWall(origin: Vector3, direction: Vector3): RaycastResult?
	for _ = 1, 8 do
		local hit = workspace:Raycast(origin, direction, self.WallRayParams)
		if not hit then return nil end
		local owner = if hit.Instance:HasTag("NoWall") then hit.Instance else getCharacterModel(hit.Instance)
		if not owner then return hit end
		self.WallRayParams:AddToFilter(owner)
	end
	return nil
end

function MovementController:_ProbeGround()
	local origin = self.RootPart.Position
	local scale = self.Character:GetScale()
	local result = workspace:Spherecast(origin, 0.75 * scale, Vector3.new(0, -2.75 * scale, 0), self.RayParams)
	if result and result.Normal.Y <= 0.45 then
		result = workspace:Raycast(origin, Vector3.new(0, -3.5 * scale, 0), self.RayParams)
	end
	local wasGrounded = self.IsGrounded
	if result and result.Normal.Y > 0.45 and os.clock() >= self.UngroundUntil then
		self.IsGrounded = true
		self.GroundNormal = result.Normal
		self.GroundSlopeAngle = math.deg(math.acos(math.clamp(result.Normal:Dot(Vector3.yAxis), -1, 1)))
	else
		self.IsGrounded = false
		self.GroundNormal = Vector3.yAxis
		self.GroundSlopeAngle = 0
	end
	if wasGrounded and not self.IsGrounded then
		self.FallStartY = self.RootPart.Position.Y
	elseif not wasGrounded and self.IsGrounded then
		self:_OnLanded()
	elseif not self.IsGrounded then
		self.FallStartY = math.max(self.FallStartY, self.RootPart.Position.Y)
	end
end

function MovementController:_GetHeightAboveGround(): number
	local result = workspace:Raycast(self.RootPart.Position, Vector3.new(0, -60, 0), self.RayParams)
	if result then return math.max(0, (self.RootPart.Position.Y - result.Position.Y) - 3.0 * self.Character:GetScale()) end
	return 60
end

function MovementController:_OnLanded()
	local now = os.clock()
	self.LastLandTime = now
	self.LandHorizontalSpeed = self.CurrentVelocityXZ.Magnitude
	self.HasAirMomentum = false
	self.WallRunChainCount = 0
	self.EnemyStepCount = 0
	self.AirHangCount = 0
	self:_StopAirHang()
	self.LastWallInstance = nil
	self.CanUseWallJumpDashGravity = false
	if self.SlideJumpActive and now >= self.SlideJumpEndlagEndTime then self.SlideJumpActive = false end

	local fallSpeed = self.PeakFallSpeed
	local fallDistance = math.max(0, self.FallStartY - self.RootPart.Position.Y)
	self.PeakFallSpeed = 0
	self.FallStartY = self.RootPart.Position.Y

	local heavyCfg = ParkourConfig.HeavyFall
	local isHeavyFall = fallDistance >= heavyCfg.MinFallHeight and not self.InSkillAir
	if self.InSkillAir then
		self.InSkillAir = false
		MovementCombatAPI._FireSkillLanded()
	end

	if self.State == S.FastFalling then
		self.StoredFastFallSpeed = fallSpeed
		self.FastFallLandExpireTime = now + MovementConfig.GetStat("FastFallLandWindow")
		self.CameraFX:PlayLocalActionFX("FastFallLand")
		self.ActionRemote:FireServer("FastFallLand", { FallSpeed = fallSpeed })
		if self.SlideHeld and not isHeavyFall then self:_StartFastFallTransferSlide(); return end
	end

	if (fallSpeed >= MovementConfig.GetStat("TechRollMinFallSpeed") or isHeavyFall) and (now - self.LastTechRollPressTime) <= MovementConfig.GetStat("TechRollBufferWindow") then
		if self:_TryStartTechRoll(fallSpeed) then return end
	end

	if isHeavyFall then
		self.FastFallLandExpireTime = 0
		self.StoredFastFallSpeed = 0
		self.HardLandEndTime = now + heavyCfg.SlowDuration
		self:SetState(S.HardLanding, true)
		self.CameraFX:PlayLocalActionFX("HardLand")
		self.ActionRemote:FireServer("HardLand", { FallDistance = fallDistance })
		self:_SetBonusLabel("HEAVY LAND")
		return
	end

	if self.State == S.Airborne or self.State == S.FastFalling or self.State == S.WallKicking or self.State == S.AirDashing then
		self:SetState(if self.Humanoid.MoveDirection.Magnitude > 0.1 then (if self.SprintToggled then S.Sprinting else S.Walking) else S.Idle)
	end
end

function MovementController:ToggleSprint()
	self.SprintToggled = not self.SprintToggled
	self:_SetBonusLabel(if self.SprintToggled then "SPRINT: ON" else "SPRINT: OFF")
end

function MovementController:SetJumpHeld(isHeld: boolean)
	if isHeld and not self.JumpHeld then self.JumpHeldSince = os.clock() end
	self.JumpHeld = isHeld
end

function MovementController:OnSlideOrFastFallInput(isPressed: boolean)
	self.SlideHeld = isPressed
	if self.FreeFlyVelocity then return end
	if not isPressed then
		if self.State == S.Sliding and self.GroundSlopeAngle < MovementConfig.GetStat("SlideMinSlopeAngle") then self:_ExitSlide() end
		return
	end
	if MovementStates.IsWallState(self.State) then
		self.LastWallInstance = self.CurrentWallInstance
		self.SameWallCooldownEnd = os.clock() + ParkourConfig.WallCling.SameWallReattachDelay
		self.HasAirMomentum = false
		self:SetState(S.Airborne, true)
		self:_TriggerGravityReset(false)
		return
	end
	if self.State == S.HardLanding or self:_IsCombatStunned() or self:_IsCrippled() or self:IsDashRecovering() or self.Character:GetAttribute("Blocking") == true then return end
	if self.IsGrounded then
		if os.clock() <= self.FastFallLandExpireTime then self:_StartFastFallTransferSlide(); return end
		if self.State == S.Sprinting or self.State == S.Walking then self:_TryStartSlide() end
		return
	end
	if self.State == S.Airborne and self:_GetHeightAboveGround() >= MovementConfig.GetStat("FastFallMinHeight") then
		if self:SetState(S.FastFalling) then
			local vel = self.RootPart.AssemblyLinearVelocity
			self.RootPart.AssemblyLinearVelocity = Vector3.new(vel.X, -MovementConfig.GetStat("FastFallSpeed"), vel.Z)
			self.ActionRemote:FireServer("FastFall", {})
			self:_SetBonusLabel("FAST-FALL")
		end
	end
end

function MovementController:OnDashOrRollInput()
	local now = os.clock()
	self.LastDashPressTime = now
	self.LastTechRollPressTime = now
	if self.Character:GetAttribute("Juggled") == true or self.Character:GetAttribute("Ragdolled") == true then
		local roll = ParkourConfig.GetAbility("TechRoll")
		if self.Stamina >= roll.StaminaCost and not self:_IsOnCooldown("TechRoll") then
			self.ActionRemote:FireServer("AirTech", {})
		end
		return
	end
	if self.State == S.HardLanding or not self:_CanCombatDash() then return end
	if not self.IsGrounded then
		if self.JumpHeld or (now - self.LastJumpPressTime) <= ParkourConfig.AirDash.ChordWindow then
			if self:_TryStartAirDash() then return end
		end
		if self.PeakFallSpeed >= MovementConfig.GetStat("TechRollMinFallSpeed") then return end
	end
	if self.IsGrounded and (now - self.LastLandTime) <= MovementConfig.GetStat("TechRollBufferWindow") and self.StoredFastFallSpeed >= MovementConfig.GetStat("TechRollMinFallSpeed") then
		if self:_TryStartTechRoll(self.StoredFastFallSpeed) then return end
	end
	self:_TryStartDash()
end

function MovementController:OnJumpRequest()
	local now = os.clock()
	local pressGap = ParkourConfig.EnemyStep.FreshPressGap
	local isFreshPress = now - self.LastJumpPressTime > pressGap and not (self.JumpHeld and now - self.JumpHeldSince > pressGap)
	self.LastJumpPressTime = now
	if self.FreeFlyVelocity or self.State == S.HardLanding or self.State == S.Vaulting then return end
	if self:_IsCombatJumpLocked() and (self:_IsCombatStunned() or not MovementStates.IsWallState(self.State)) then return end
	if not self.IsGrounded and (now - self.LastDashPressTime) <= ParkourConfig.AirDash.ChordWindow and self:_TryStartAirDash() then return end
	if self.State == S.WallSliding then
		if now - self.StateEnterTime < ParkourConfig.WallClimb.MinClingTime then return end
		if not self:_TryStartVault(-self.CurrentWallNormal, true) then self:_StartWallClimb() end
		return
	end
	if self.State == S.WallClimbing then return end
	if self.State == S.WallRunning then self:_TryWallKick(); return end
	if isFreshPress and self:_TryEnemyStep() then return end
	if self:_TryStartVault() then return end
	if self.State == S.Sliding then self:_TrySlideJump(); return end
	if self.IsGrounded and now <= self.FastFallLandExpireTime then
		local bonus = self.StoredFastFallSpeed * MovementConfig.GetStat("FastFallMomentumRatio")
		local dir = self:_GetDesiredMoveDirection()
		if dir.Magnitude < 0.1 then dir = flattenXZ(self.RootPart.CFrame.LookVector).Unit end
		self.CurrentVelocityXZ = dir * math.min(MovementConfig.GetStat("FastFallMaxTransfer"), math.max(self.CurrentVelocityXZ.Magnitude, MovementConfig.GetStat("SprintSpeed")) + bonus)
		self.FastFallLandExpireTime = 0
		self.HasAirMomentum = true
		self:_PerformJumpVelocity(MovementConfig.GetStat("JumpPower") * 1.05)
		self:_SetBonusLabel("SLAM-JUMP BOOST")
		return
	end
	local inSlideJumpEndlag = self.SlideJumpActive and now >= self.SlideJumpEndlagStartTime and now < self.SlideJumpEndlagEndTime
	if not inSlideJumpEndlag and self.IsGrounded and (now - self.LastLandTime) <= MovementConfig.GetStat("BHopWindow") and self.LandHorizontalSpeed > MovementConfig.GetStat("SprintSpeed") + 1.5 then
		local retained = math.min(MovementConfig.GetStat("BHopMaxSpeed"), self.LandHorizontalSpeed * MovementConfig.GetStat("BHopSpeedRetention"))
		local dir = self:_GetDesiredMoveDirection()
		if dir.Magnitude < 0.1 then dir = if self.CurrentVelocityXZ.Magnitude > 1 then self.CurrentVelocityXZ.Unit else flattenXZ(self.RootPart.CFrame.LookVector).Unit end
		self.CurrentVelocityXZ = dir * retained
		self.HasAirMomentum = true
		self.CameraFX:PlayLocalActionFX("BHop")
		self.ActionRemote:FireServer("BHop", { Speed = retained })
		self:_SetBonusLabel(string.format("SOFT B-HOP (%.0f)", retained))
	end
end

function MovementController:_GetDesiredMoveDirection(): Vector3
	local moveDir = flattenXZ(self.Humanoid.MoveDirection)
	return if moveDir.Magnitude > 0.05 then moveDir.Unit else Vector3.zero
end

function MovementController:_PerformJumpVelocity(verticalSpeed: number)
	self.RootPart.AssemblyLinearVelocity = Vector3.new(self.CurrentVelocityXZ.X, verticalSpeed, self.CurrentVelocityXZ.Z)
	self.IsGrounded = false
	self.UngroundUntil = os.clock() + 0.1
	self:SetState(S.Airborne, true)
end

function MovementController:_GetCameraLook(): Vector3
	local camera = workspace.CurrentCamera
	local look = if camera then flattenXZ(camera.CFrame.LookVector) else Vector3.zero
	return if look.Magnitude > 0.05 then look.Unit else flattenXZ(self.RootPart.CFrame.LookVector).Unit
end

function MovementController:ResolveDash(): (string, number, boolean)
	local look = self:_GetCameraLook()
	local moveDir = self:_GetDesiredMoveDirection()
	if moveDir.Magnitude > 0.1 then
		moveDir = moveDir.Unit
		local rightDot = moveDir:Dot(Vector3.new(-look.Z, 0, look.X))
		if math.abs(rightDot) >= MovementConfig.Dash.SideInput then
			return if rightDot > 0 then "DashRight" else "DashLeft", look:Angle(moveDir, Vector3.yAxis), false
		elseif moveDir:Dot(look) < 0 then
			return "DashBack", math.pi, false
		end
	end
	if WeaponConfig then
		local tool = self.Character:FindFirstChildOfClass("Tool")
		local attack = tool and WeaponConfig.Get(tool).Variants.DashAttack
		if attack and attack.Manual then return "DashBurst", 0, false end
		return "DashForward", 0, attack ~= nil
	end
	return "DashForward", 0, false
end

function MovementController:_TryStartSlide()
	local currentSpeed = flattenXZ(self.RootPart.AssemblyLinearVelocity).Magnitude
	if currentSpeed < MovementConfig.GetStat("SlideMinEntrySpeed") or not self:_TryUseAbility("Slide") or not self:SetState(S.Sliding) then return end
	local dir = self:_GetDesiredMoveDirection()
	if dir.Magnitude < 0.1 then dir = flattenXZ(self.RootPart.CFrame.LookVector).Unit end
	self.SlideDirection = dir
	self.SlideStartTime = os.clock()
	self.SlideDustTimer = 0
	self.CurrentVelocityXZ = dir * math.min(MovementConfig.GetStat("SlideMaxSlopeSpeed"), currentSpeed + MovementConfig.GetStat("SlideInitialBoost"))
	self.CameraFX:PlayLocalActionFX("Slide")
	self.ActionRemote:FireServer("Slide", { Direction = dir })
end

function MovementController:_StartFastFallTransferSlide()
	local bonus = self.StoredFastFallSpeed * MovementConfig.GetStat("FastFallMomentumRatio")
	self.FastFallLandExpireTime = 0
	local dir = self:_GetDesiredMoveDirection()
	if dir.Magnitude < 0.1 then dir = flattenXZ(self.RootPart.CFrame.LookVector).Unit end
	local targetSpeed = math.min(MovementConfig.GetStat("FastFallMaxTransfer"), math.max(self.CurrentVelocityXZ.Magnitude, MovementConfig.GetStat("SprintSpeed")) + bonus)
	self:_TryUseAbility("Slide")
	self.SlideDirection = dir
	self.SlideStartTime = os.clock()
	self.CurrentVelocityXZ = dir * targetSpeed
	self:SetState(S.Sliding, true)
	self.CameraFX:PlayLocalActionFX("Slide")
	self.ActionRemote:FireServer("Slide", { Direction = dir, FromFastFall = true })
	self:_SetBonusLabel(string.format("SLAM-SLIDE (%.0f)", targetSpeed))
end

function MovementController:_ExitSlide()
	if self.State ~= S.Sliding then return end
	if not self.IsGrounded then
		self.HasAirMomentum = true
		self:SetState(S.Airborne)
	else
		self:SetState(if self.Humanoid.MoveDirection.Magnitude > 0.1 then (if self.SprintToggled then S.Sprinting else S.Walking) else S.Idle)
	end
end

function MovementController:_TrySlideJump()
	if not self:_TryUseAbility("SlideJump") then return end
	local elapsed = os.clock() - self.SlideStartTime
	local inBoostWindow = elapsed <= MovementConfig.GetStat("SlideJumpWindow")
	local launchSpeed = math.min(MovementConfig.GetStat("SlideJumpMaxSpeed"), self.CurrentVelocityXZ.Magnitude + (if inBoostWindow then MovementConfig.GetStat("SlideJumpForwardBoost") else 4))
	local dir = if self.CurrentVelocityXZ.Magnitude > 1 then self.CurrentVelocityXZ.Unit else self.SlideDirection
	local now = os.clock()
	self.SlideJumpActive = MovementConfig.GetStat("SlideJumpEndlagDuration") > 0
	self.SlideJumpEndlagStartTime = now + MovementConfig.GetStat("SlideJumpEndlagDelay")
	self.SlideJumpEndlagEndTime = self.SlideJumpEndlagStartTime + MovementConfig.GetStat("SlideJumpEndlagDuration")
	self.CurrentVelocityXZ = dir * launchSpeed
	self.HasAirMomentum = true
	self:_PerformJumpVelocity(MovementConfig.GetStat("SlideJumpVerticalVel"))
	self.CameraFX:PlayAnimation("SlideJump", 0.05, false)
	self.CameraFX:PlayLocalActionFX("SlideJump", dir)
	self.ActionRemote:FireServer("SlideJump", { Speed = launchSpeed })
end

function MovementController:_TryStartDash()
	if self.State == S.Dashing or self.State == S.Rolling or self.State == S.AirDashing or self.State == S.Vaulting then return end
	if not MovementStates.CanTransition(self.State, S.Dashing) then return end
	local key, offset, isAttack = self:ResolveDash()
	if isAttack and self:GetCooldown("DashAttack") > 0 then return end
	if not self:_TryUseAbility("Dash") or not self:SetState(S.Dashing) then return end

	local now = os.clock()
	local dir = CFrame.Angles(0, offset, 0) * self:_GetCameraLook()
	local kind = MovementConfig.DashKeys[key]
	local profile = kind and MovementConfig.Dash[kind]
	local duration = MovementConfig.GetDashTime(key)

	self.DashKey = key
	self.DashProfile = profile
	self.DashDirection = dir
	self.InDashLockout = false
	if profile then
		self.DashOffset = offset
		self.DashStartTime = now
		self.DashPush = 0
		self.DashTopSpeed = math.min(MovementConfig.GetStat(DASH_STATS[kind]) * profile.SpeedMult, profile.MaxSpeed)
		self.DashSpeed = self.DashTopSpeed
		self.DashEndTime = now + duration
		self.DashLockoutEndTime = self.DashEndTime + profile.EndLag
		self.DashAttackUntil = if isAttack then self.DashEndTime else 0
		self.Humanoid.AutoRotate = false
		self.Cooldowns.Dash = math.max(self.Cooldowns.Dash or 0, self.DashEndTime + MovementConfig.Dash.CooldownPad, now + (profile.Cooldown or 0))
		self.CombatCooldowns.Dash = self.Cooldowns.Dash - now
	else
		self.DashSpeed = MovementConfig.GetStat("DashForwardSpeed") * MovementConfig.Dash.BurstSpeedMult
		self.DashSteer = math.rad(MovementConfig.Dash.BurstTurn)
		self.DashSteerStart = now
		self.DashEndTime = now + duration
		self.DashLockoutEndTime = self.DashEndTime + MovementConfig.GetStat("DashLockout")
		self.DashAttackUntil = self.DashLockoutEndTime + MovementConfig.GetStat("DashAttackGrace")
	end
	self.CurrentVelocityXZ = dir * self.DashSpeed
	self.SlideJumpActive = false
	self.IsWallJumpDash = (not self.IsGrounded) and self.CanUseWallJumpDashGravity
	if self.IsWallJumpDash then
		self.CanUseWallJumpDashGravity = false
		local vel = self.RootPart.AssemblyLinearVelocity
		self.RootPart.AssemblyLinearVelocity = Vector3.new(vel.X, math.max(vel.Y, -3), vel.Z)
		self.PeakFallSpeed = 0
		self.FallStartY = self.RootPart.Position.Y
	end
	self.CameraFX:PlayDash(key, dir)
	self.ActionRemote:FireServer("Dash", { Direction = dir, Type = key })
	MovementCombatAPI._FireDashStarted(dir, duration, key)
end

function MovementController:_TryStartTechRoll(fallSpeed: number): boolean
	if not self:_TryUseAbility("TechRoll") then return false end
	local dir = self:_GetDesiredMoveDirection()
	if dir.Magnitude < 0.1 then dir = flattenXZ(self.RootPart.CFrame.LookVector).Unit end
	self.RollDirection = dir
	self.RollEndTime = os.clock() + MovementConfig.GetStat("TechRollDuration")
	self.CurrentVelocityXZ = dir * math.max(MovementConfig.GetStat("TechRollSpeed"), self.CurrentVelocityXZ.Magnitude)
	self:SetState(S.Rolling, true)
	self.CameraFX:PlayLocalActionFX("TechRoll")
	self.ActionRemote:FireServer("TechRoll", { Direction = dir })
	MovementCombatAPI._FireTechRoll(fallSpeed)
	return true
end

function MovementController:StartAirTechRoll()
	local deadline = os.clock() + 0.5
	while self:_IsCombatStunned() do
		if os.clock() > deadline or not self.Character.Parent then return end
		task.wait()
	end
	self:_TryStartTechRoll(0)
end

function MovementController:_CheckWallInteractions(now: number)
	if self.IsGrounded or now < self.WallKickLockEndTime or self:_IsCrippled() then return end
	local height = self:_GetHeightAboveGround()
	local horizVel = flattenXZ(self.RootPart.AssemblyLinearVelocity)
	if self.CurrentVelocityXZ.Magnitude > horizVel.Magnitude then horizVel = self.CurrentVelocityXZ end
	local horizSpeed = horizVel.Magnitude
	local lookXZ = flattenXZ(self.RootPart.CFrame.LookVector)
	lookXZ = if lookXZ.Magnitude < 0.05 then Vector3.new(0, 0, -1) else lookXZ.Unit
	local rightXZ = Vector3.new(-lookXZ.Z, 0, lookXZ.X)

	local wrCfg = ParkourConfig.WallRun
	if (wrCfg.MaxChainCount <= 0 or self.WallRunChainCount < wrCfg.MaxChainCount) and height >= wrCfg.MinHeight and horizSpeed >= wrCfg.MinSpeed and not self:_IsOnCooldown("WallRun") then
		for _, probeDir in ipairs({ rightXZ, -rightXZ, (rightXZ + lookXZ).Unit, (-rightXZ + lookXZ).Unit }) do
			local hit = self:_RaycastWall(self.RootPart.Position, probeDir * wrCfg.DetectDistance)
			if hit and math.abs(hit.Normal.Y) < 0.25 and not (hit.Instance == self.LastWallInstance and now < self.SameWallCooldownEnd) then
				local wallNormal = flattenXZ(hit.Normal).Unit
				if math.abs(horizVel.Unit:Dot(wallNormal)) <= wrCfg.MaxApproachDot and self:_TryUseAbility("WallRun") then
					local tangent = Vector3.new(-wallNormal.Z, 0, wallNormal.X)
					if tangent:Dot(horizVel) < 0 then tangent = -tangent end
					self.CurrentWallInstance = hit.Instance
					self.CurrentWallNormal = wallNormal
					self.WallRunSide = if wallNormal:Dot(rightXZ) < 0 then "Right" else "Left"
					self.WallRunTangent = tangent
					self.WallRunSpeed = math.clamp(horizSpeed * wrCfg.SpeedPreservation, wrCfg.MinRunSpeed, wrCfg.MaxRunSpeed)
					self.WallRunEndTime = now + wrCfg.MaxDuration
					self.WallRunChainCount += 1
					self.WallDustTimer = 0
					self.PeakFallSpeed = 0
					self.FallStartY = self.RootPart.Position.Y
					self:SetState(S.WallRunning, true)
					self.ActionRemote:FireServer("WallRun", { Side = self.WallRunSide })
					return
				end
			end
		end
	end

	local wcCfg = ParkourConfig.WallCling
	if height >= wcCfg.MinHeight then
		local moveDir = self:_GetDesiredMoveDirection()
		local probeDir = if moveDir.Magnitude > 0.1 then moveDir else lookXZ
		local hit = self:_RaycastWall(self.RootPart.Position, probeDir * wcCfg.DetectDistance)
		if hit and math.abs(hit.Normal.Y) < 0.25 and not (hit.Instance == self.LastWallInstance and now < self.SameWallCooldownEnd) then
			local wallNormal = flattenXZ(hit.Normal).Unit
			local facingDot = probeDir:Dot(-wallNormal)
			if facingDot > wrCfg.MaxApproachDot or (horizSpeed < wrCfg.MinSpeed and facingDot >= wcCfg.MinFacingDot) then
				self.CurrentWallInstance = hit.Instance
				self.CurrentWallNormal = wallNormal
				self.PeakFallSpeed = 0
				self.FallStartY = self.RootPart.Position.Y
				self.CurrentVelocityXZ = Vector3.zero
				self:SetState(S.WallSliding, true)
				self.CameraFX:PlayLocalActionFX("WallCling")
				self.ActionRemote:FireServer("WallCling", {})
			end
		end
	end
end

function MovementController:_TryWallKick()
	if not self:_TryUseAbility("WallKick") then return end
	local wkCfg = ParkourConfig.WallKick
	local wallNormal = self.CurrentWallNormal
	local now = os.clock()
	self.LastWallInstance = self.CurrentWallInstance
	self.SameWallCooldownEnd = now + ParkourConfig.WallRun.SameWallReattachDelay
	self.WallKickLockEndTime = now + wkCfg.LockDuration
	local kickHoriz = if self.State == S.WallRunning then (wallNormal * wkCfg.RunOutwardSpeed) + (self.WallRunTangent * (self.WallRunSpeed * wkCfg.RunForwardCarry)) else wallNormal * wkCfg.ClingOutwardSpeed
	local kickUp = if self.State == S.WallRunning then wkCfg.RunUpwardSpeed else wkCfg.ClingUpwardSpeed
	self.CurrentVelocityXZ = kickHoriz
	self.HasAirMomentum = true
	self.CanUseWallJumpDashGravity = true
	self:SetState(S.WallKicking, true)
	self:_SetVelocityModePlane()
	self.RootPart.AssemblyLinearVelocity = Vector3.new(kickHoriz.X, kickUp, kickHoriz.Z)
	self:_TriggerGravityReset(true)
	if kickHoriz.Magnitude > 1 then self.RootPart.CFrame = CFrame.lookAt(self.RootPart.Position, self.RootPart.Position + kickHoriz) end
	self.CameraFX:PlayLocalActionFX("WallKick")
	self.ActionRemote:FireServer("WallKick", { Normal = wallNormal })
end

function MovementController:_StartWallClimb()
	self.WallClimbEndTime = os.clock() + ParkourConfig.WallClimb.Duration
	self:SetState(S.WallClimbing, true)
	self.CameraFX:PlayLocalActionFX("WallClimb")
	self.ActionRemote:FireServer("WallClimb", {})
end

function MovementController:_TryStartVault(forcedDir: Vector3?, fromWallCling: boolean?): boolean
	local vCfg = ParkourConfig.Vault
	local dir = if forcedDir and flattenXZ(forcedDir).Magnitude > 0.05 then flattenXZ(forcedDir).Unit else self:_GetDesiredMoveDirection()
	if dir.Magnitude < 0.1 then dir = flattenXZ(self.RootPart.CFrame.LookVector) end
	if dir.Magnitude < 0.1 then return false end
	dir = dir.Unit

	local wallHit = self:_RaycastWall(self.RootPart.Position, dir * (if fromWallCling then vCfg.DetectDistance + 0.8 else vCfg.DetectDistance))
	if not wallHit or math.abs(wallHit.Normal.Y) > 0.3 then return false end
	local intoWall = -flattenXZ(wallHit.Normal).Unit
	local feetY = self.RootPart.Position.Y - 3.0
	local topHit = self:_RaycastWall(Vector3.new(wallHit.Position.X + intoWall.X * 1.4, feetY + vCfg.MaxWallHeight + 1.0, wallHit.Position.Z + intoWall.Z * 1.4), Vector3.new(0, -(vCfg.MaxWallHeight + 2.0), 0))
	if not topHit then return false end
	local wallHeight = topHit.Position.Y - feetY
	if wallHeight < (if fromWallCling then 0.5 else vCfg.MinWallHeight) or wallHeight > vCfg.MaxWallHeight then return false end
	if self:_RaycastWall(topHit.Position + Vector3.new(0, 0.25, 0), Vector3.new(0, vCfg.ClearanceHeight, 0)) then return false end
	if not self:_TryUseAbility("Vault") then return false end

	self.VaultStartPos = self.RootPart.Position
	self.VaultForwardDir = intoWall
	self.VaultTargetPos = topHit.Position + Vector3.new(0, 3.3, 0) + intoWall * vCfg.ForwardOffset
	self.VaultStartTime = os.clock()
	self.VaultDuration = vCfg.Duration
	self.LastWallInstance = wallHit.Instance
	self.SameWallCooldownEnd = os.clock() + 0.35
	self:SetState(S.Vaulting, true)
	self.RootPart.CFrame = CFrame.lookAt(self.RootPart.Position, self.RootPart.Position + intoWall)
	self.CameraFX:PlayLocalActionFX("Vault")
	self.ActionRemote:FireServer("Vault", { Height = wallHeight })
	return true
end

function MovementController:_FindStepTarget(): BasePart?
	local cfg = ParkourConfig.EnemyStep
	local origin = self.RootPart.Position
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { self.Character }
	local best: BasePart?, bestDist = nil, math.huge
	for _, part in ipairs(workspace:GetPartBoundsInRadius(origin, math.max(cfg.Range, cfg.MaxBelow) + 2, params)) do
		local model = getCharacterModel(part)
		local root = model and model:FindFirstChild("HumanoidRootPart")
		local hum = model and model:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and hum and hum.Health > 0 then
			local offset = root.Position - origin
			local dist = flattenXZ(offset).Magnitude
			if dist <= cfg.Range and dist < bestDist and offset.Y <= cfg.MaxAbove and offset.Y >= -cfg.MaxBelow then
				best, bestDist = root, dist
			end
		end
	end
	return best
end

function MovementController:_TryEnemyStep(): boolean
	local cfg = ParkourConfig.EnemyStep
	if self.IsGrounded or self.EnemyStepCount >= cfg.MaxPerAir or self:_IsCombatStunned() then return false end
	if self.State ~= S.Airborne and self.State ~= S.WallKicking and self.State ~= S.FastFalling then return false end
	if not self:_FindStepTarget() or not self:_TryUseAbility("EnemyStep") then return false end
	self.EnemyStepCount += 1
	self.AirHangCount = 0
	self:_StopAirHang()
	self.PeakFallSpeed = 0
	self.FallStartY = self.RootPart.Position.Y
	self.HasAirMomentum = true
	local dir = self:_GetDesiredMoveDirection()
	self.CurrentVelocityXZ = if dir.Magnitude > 0.1 then dir * math.max(self.CurrentVelocityXZ.Magnitude, cfg.MinForwardSpeed) else self.CurrentVelocityXZ * 0.5
	self:_PerformJumpVelocity(cfg.UpwardSpeed)
	self.CameraFX:PlayLocalActionFX("EnemyStep")
	self.ActionRemote:FireServer("EnemyStep", {})
	return true
end

function MovementController:_TryStartAirDash(): boolean
	local adCfg = ParkourConfig.AirDash
	if self:_GetHeightAboveGround() < adCfg.BodyHeight * adCfg.MinHeightMultiplier or self.State == S.AirDashing or self.State == S.Vaulting then return false end
	if not self:_TryUseAbility("AirDash") then return false end
	local look = if workspace.CurrentCamera then workspace.CurrentCamera.CFrame.LookVector else self.RootPart.CFrame.LookVector
	local dashDir = Vector3.new(look.X, math.max(look.Y, adCfg.MinUpwardY) + adCfg.UpwardBias, look.Z).Unit
	self.AirDashVelocity = dashDir * (adCfg.Speed * MovementConfig.GetStat("AirDashSpeedMult"))
	self.AirDashEndTime = os.clock() + adCfg.Duration
	self.CurrentVelocityXZ = flattenXZ(self.AirDashVelocity)
	self.HasAirMomentum = true
	self.PeakFallSpeed = 0
	self.FallStartY = self.RootPart.Position.Y
	self:SetState(S.AirDashing, true)
	self.CameraFX:PlayLocalActionFX("AirDash", dashDir)
	self.ActionRemote:FireServer("AirDash", { Direction = dashDir })
	return true
end

function MovementController:_Step(dt: number)
	if not self.Character.Parent or self.Humanoid.Health <= 0 then return end
	if self.Character:GetAttribute("Juggled") == true or self.Character:GetAttribute("Ragdolled") == true then
		self:_DisableMomentumControl()
		self.GravityEaseForce.Enabled = false
		self.HasAirMomentum = false
		self:_StopAirHang()
		self.PeakFallSpeed = 0
		self.FallStartY = self.RootPart.Position.Y
		return
	end

	local now = os.clock()
	self:_UpdateStamina(dt)
	self:_ProbeGround()
	self:_ApplyJumpLock()

	local actualVel = self.RootPart.AssemblyLinearVelocity
	if not self.IsGrounded and actualVel.Y < 0 then
		self.PeakFallSpeed = math.max(self.PeakFallSpeed, -actualVel.Y)
	end

	local usePlaneVelocity = false
	if self.State == S.Vaulting then
		local alpha = math.clamp((now - self.VaultStartTime) / math.max(0.05, self.VaultDuration), 0, 1)
		local desiredPos = self.VaultStartPos:Lerp(self.VaultTargetPos, alpha) + Vector3.new(0, math.sin(alpha * math.pi) * 2.2, 0)
		self:_SetVelocityModeVector()
		self.LinearVelocity.MaxForce = math.max(45000, self.RootPart.AssemblyMass * 280)
		self.LinearVelocity.VectorVelocity = (desiredPos - self.RootPart.Position) * 18
		self.LinearVelocity.Enabled = true
		if alpha >= 1 then
			self.CurrentVelocityXZ = self.VaultForwardDir * (math.max(MovementConfig.GetStat("SprintSpeed"), self.CurrentVelocityXZ.Magnitude) + ParkourConfig.Vault.ExitSpeedBoost)
			self.HasAirMomentum = true
			self:SetState(S.Airborne, true)
			self:_TriggerGravityReset(false)
		end
	elseif self.State == S.AirDashing then
		if now < self.AirDashEndTime then
			self:_SetVelocityModeVector()
			self.LinearVelocity.MaxForce = math.max(40000, self.RootPart.AssemblyMass * 250)
			self.LinearVelocity.VectorVelocity = self.AirDashVelocity
			self.LinearVelocity.Enabled = true
		else
			self.CurrentVelocityXZ = flattenXZ(self.AirDashVelocity) * ParkourConfig.AirDash.EndMomentumCarry
			self.HasAirMomentum = true
			self:SetState(S.Airborne, true)
			self:_TriggerGravityReset(true)
		end
	elseif self.State == S.WallRunning then
		local hit = self:_RaycastWall(self.RootPart.Position, -self.CurrentWallNormal * (ParkourConfig.WallRun.DetectDistance + 0.6))
		if self.IsGrounded or not hit or now >= self.WallRunEndTime then
			self.LastWallInstance = self.CurrentWallInstance
			self.SameWallCooldownEnd = now + ParkourConfig.WallRun.SameWallReattachDelay
			self.HasAirMomentum = true
			self:SetState(S.Airborne, true)
			self:_TriggerGravityReset(false)
		else
			local newNormal = flattenXZ(hit.Normal).Unit
			self.CurrentWallNormal = newNormal
			local tangent = Vector3.new(-newNormal.Z, 0, newNormal.X)
			if tangent:Dot(self.WallRunTangent) < 0 then tangent = -tangent end
			self.WallRunTangent = tangent
			local horizVel = tangent * self.WallRunSpeed
			self.CurrentVelocityXZ = horizVel
			self:_SetVelocityModeVector()
			self.LinearVelocity.MaxForce = math.max(35000, self.RootPart.AssemblyMass * 220)
			self.LinearVelocity.VectorVelocity = Vector3.new(horizVel.X - newNormal.X * 5, -ParkourConfig.WallRun.SinkSpeed, horizVel.Z - newNormal.Z * 5)
			self.LinearVelocity.Enabled = true
			self.RootPart.CFrame = CFrame.lookAt(self.RootPart.Position, self.RootPart.Position + tangent)
			self.WallDustTimer += dt
			if self.WallDustTimer >= 0.16 then
				self.WallDustTimer = 0
				emitDust(hit.Position, 3, Color3.fromRGB(200, 220, 245))
			end
		end
	elseif self.State == S.WallSliding then
		local hit = self:_RaycastWall(self.RootPart.Position, -self.CurrentWallNormal * (ParkourConfig.WallCling.DetectDistance + 0.6))
		if self.IsGrounded or not hit then
			self.HasAirMomentum = false
			self:SetState(S.Airborne, true)
			self:_TriggerGravityReset(false)
		else
			self.CurrentVelocityXZ = Vector3.zero
			self:_SetVelocityModeVector()
			self.LinearVelocity.MaxForce = math.max(35000, self.RootPart.AssemblyMass * 220)
			self.LinearVelocity.VectorVelocity = Vector3.new(0, -ParkourConfig.WallCling.SlideSpeed, 0)
			self.LinearVelocity.Enabled = true
			self.RootPart.CFrame = CFrame.lookAt(self.RootPart.Position, self.RootPart.Position - self.CurrentWallNormal)
		end
	elseif self.State == S.WallClimbing then
		local intoWall = -self.CurrentWallNormal
		local probe = intoWall * (ParkourConfig.WallCling.DetectDistance + 0.6)
		if not self:_RaycastWall(self.RootPart.Position, probe) then
			self.CurrentVelocityXZ = intoWall * ParkourConfig.WallClimb.HopForwardSpeed
			self.HasAirMomentum = true
			self:SetState(S.Airborne, true)
			self.RootPart.AssemblyLinearVelocity = Vector3.new(self.CurrentVelocityXZ.X, ParkourConfig.WallClimb.HopUpSpeed, self.CurrentVelocityXZ.Z)
		elseif now >= self.WallClimbEndTime then
			self:SetState(S.WallSliding, true)
		else
			local alpha = 1 - math.clamp((self.WallClimbEndTime - now) / ParkourConfig.WallClimb.Duration, 0, 1)
			self:_SetVelocityModeVector()
			self.LinearVelocity.MaxForce = math.max(35000, self.RootPart.AssemblyMass * 220)
			self.LinearVelocity.VectorVelocity = Vector3.new(0, ParkourConfig.WallClimb.Speed * (1 + (ParkourConfig.WallClimb.EndSpeedRatio - 1) * alpha), 0)
			self.LinearVelocity.Enabled = true
		end
	elseif self.State == S.Dashing then
		if now < self.DashEndTime then
			if self.DashProfile then
				local p = self.DashProfile
				local u = math.clamp(((now - self.DashStartTime) % p.Time) / p.Time, 0, 1)
				local goal = CFrame.Angles(0, self.DashOffset, 0) * self:_GetCameraLook()
				local step = math.rad(p.Turn) * dt
				self.DashDirection = (CFrame.Angles(0, math.clamp(self.DashDirection:Angle(goal, Vector3.yAxis), -step, step), 0) * self.DashDirection).Unit
				self.RootPart.CFrame = CFrame.lookAt(self.RootPart.Position, self.RootPart.Position + CFrame.Angles(0, -self.DashOffset, 0) * self.DashDirection)
				self.DashSpeed = self.DashTopSpeed * (p.EndSpeed + (1 - p.EndSpeed) * (1 - u ^ p.Hold) ^ p.Drop)
			end
			self.CurrentVelocityXZ = self.DashDirection * (self.DashSpeed * math.cos(self.DashPitch))
		elseif now < self.DashLockoutEndTime then
			if not self.InDashLockout then
				self.InDashLockout = true
				self.CurrentVelocityXZ = self.DashDirection * (self.DashSpeed * (if self.DashProfile then 1 else MovementConfig.GetStat("DashEndSpeedCarry")))
			end
			self.CurrentVelocityXZ = moveTowardsVector(self.CurrentVelocityXZ, Vector3.zero, 90 * dt)
		else
			self.InDashLockout = false
			self:SetState(if not self.IsGrounded then S.Airborne elseif self.Humanoid.MoveDirection.Magnitude > 0.1 then (if self.SprintToggled then S.Sprinting else S.Walking) else S.Idle)
		end
		usePlaneVelocity = true
	elseif self.State == S.Rolling then
		if now < self.RollEndTime then
			self.CurrentVelocityXZ = self.RollDirection * math.max(MovementConfig.GetStat("SprintSpeed"), self.CurrentVelocityXZ.Magnitude)
		else
			self:SetState(if not self.IsGrounded then S.Airborne elseif self.Humanoid.MoveDirection.Magnitude > 0.1 then (if self.SprintToggled then S.Sprinting else S.Walking) else S.Idle)
		end
		usePlaneVelocity = true
	elseif self.State == S.HardLanding then
		self.Humanoid.WalkSpeed = MovementConfig.GetStat("WalkSpeed") * ParkourConfig.HeavyFall.SlowSpeedMultiplier
		if now >= self.HardLandEndTime then self:SetState(if self.Humanoid.MoveDirection.Magnitude > 0.1 then (if self.SprintToggled then S.Sprinting else S.Walking) else S.Idle) end
		self:_DisableMomentumControl()
	elseif self.State == S.Sliding then
		local speed = self.CurrentVelocityXZ.Magnitude
		local dir = if speed > 0.5 then self.CurrentVelocityXZ.Unit else self.SlideDirection
		local inputDir = self:_GetDesiredMoveDirection()
		if inputDir.Magnitude > 0.1 then dir = (dir + inputDir * (MovementConfig.GetStat("SlideSteerStrength") * dt)).Unit end
		speed = math.max(0, speed - MovementConfig.GetStat("SlideFlatFriction") * dt)
		self.CurrentVelocityXZ = dir * speed
		self.SlideDirection = dir
		self.SlideDustTimer += dt
		if self.SlideDustTimer >= 0.14 then
			self.SlideDustTimer = 0
			emitDust(self.RootPart.Position - Vector3.new(0, 2.8, 0), 3, Color3.fromRGB(220, 220, 220))
		end
		if speed <= MovementConfig.GetStat("SlideMinExitSpeed") or (now - self.SlideStartTime) >= MovementConfig.GetStat("SlideMaxDuration") then
			self:_ExitSlide()
		end
		usePlaneVelocity = true
	elseif self.State == S.FastFalling then
		local vel = self.RootPart.AssemblyLinearVelocity
		if vel.Y > -MovementConfig.GetStat("FastFallSpeed") then
			self.RootPart.AssemblyLinearVelocity = Vector3.new(vel.X, -MovementConfig.GetStat("FastFallSpeed"), vel.Z)
		end
		self.CurrentVelocityXZ = flattenXZ(vel)
		self:_DisableMomentumControl()
	elseif not self.IsGrounded then
		if self.State == S.WallKicking and now >= self.WallKickLockEndTime then self:SetState(S.Airborne) end
		if self.HasAirMomentum then
			usePlaneVelocity = true
		else
			self:_DisableMomentumControl()
			self.CurrentVelocityXZ = flattenXZ(actualVel)
		end
		self:_CheckWallInteractions(now)
	else
		local moveDir = self:_GetDesiredMoveDirection()
		local hasInput = moveDir.Magnitude > 0.05
		local walkSpeed = MovementConfig.GetStat("WalkSpeed")
		local sprintSpeed = MovementConfig.GetStat("SprintSpeed")
		if hasInput and self.SprintToggled then
			self.CurrentGroundWalkSpeed = moveTowards(self.CurrentGroundWalkSpeed, sprintSpeed, MovementConfig.GetStat("SprintRampAccel") * dt)
			self.Humanoid.WalkSpeed = self.CurrentGroundWalkSpeed
			self:SetState(S.Sprinting)
			self.CameraFX:UpdateSprintBlend(true, math.clamp((self.CurrentGroundWalkSpeed - walkSpeed) / math.max(1, sprintSpeed - walkSpeed), 0, 1))
		elseif hasInput then
			self.CurrentGroundWalkSpeed = moveTowards(self.CurrentGroundWalkSpeed, walkSpeed, MovementConfig.GetStat("SprintRampDecel") * dt)
			self.Humanoid.WalkSpeed = self.CurrentGroundWalkSpeed
			self:SetState(S.Walking)
			self.CameraFX:UpdateSprintBlend(false, 0)
		else
			self.CurrentGroundWalkSpeed = walkSpeed
			self.Humanoid.WalkSpeed = walkSpeed
			self:SetState(S.Idle)
			self.CameraFX:UpdateSprintBlend(false, 0)
		end
		self.CurrentVelocityXZ = flattenXZ(actualVel)
		self:_DisableMomentumControl()
	end

	self:_UpdateGravityEase(now)
	if usePlaneVelocity then
		self:_SetVelocityModePlane()
		self.LinearVelocity.MaxForce = math.max(25000, self.RootPart.AssemblyMass * 175)
		self.LinearVelocity.PlaneVelocity = Vector2.new(self.CurrentVelocityXZ.X, self.CurrentVelocityXZ.Z)
		self.LinearVelocity.Enabled = true
	end
	self.CameraFX:UpdateStateVisuals(self.State, self.CurrentVelocityXZ, dt, self.WallRunSide)
end

-- Public combat/integration hooks
function MovementController:RestoreStamina(amount: number): number
	if type(amount) ~= "number" or amount <= 0 then return self.Stamina end
	self.Stamina = math.min(MovementConfig.GetStat("MaxStamina"), self.Stamina + amount)
	return self.Stamina
end
function MovementController:CancelDashIntoDodge(direction: Vector3?): boolean return false end
function MovementController:StartAirHang(baseDuration: number, cfg: any): boolean return false end
function MovementController:StartLaunchFollow(height: number, standPos: Vector3?, holdTime: number, fromAir: boolean?): boolean return false end
function MovementController:GetCurrentMomentum(): number return self.CurrentVelocityXZ.Magnitude end
function MovementController:CanDashAttack(): boolean return os.clock() <= self.DashAttackUntil and not self:_IsCombatStunned() end
function MovementController:CanUseSkill(): boolean return not self:_IsCombatStunned() and not MovementStates.IsWallState(self.State) end
function MovementController:StartSkillLunge(speed: number, duration: number, steer: number?, options: any?): Vector3?
	if options and options.PassThrough and PassThrough then PassThrough(self.Character, speed * duration + 10, duration + 0.2) end
	return self:FaceCamera()
end
function MovementController:StartHoming(_target: BasePart, _speed: number, _duration: number, _stopDistance: number): boolean return false end
function MovementController:FaceCamera(): Vector3
	local dir = self:_GetCameraLook()
	self.RootPart.CFrame = CFrame.lookAt(self.RootPart.Position, self.RootPart.Position + dir)
	return dir
end
function MovementController:StartLeap(forward: number, up: number): Vector3
	local dir = self:_GetDesiredMoveDirection()
	if dir.Magnitude < 0.1 then dir = self:FaceCamera() end
	self.CurrentVelocityXZ = dir * forward
	self.HasAirMomentum = true
	self:_PerformJumpVelocity(up)
	self.InSkillAir = true
	return dir
end
function MovementController:StartSkillSlam(): boolean return false end
function MovementController:StartDashAttack(_speed: number, _duration: number) end
function MovementController:MarkDashAttack() end
function MovementController:IsSideDashing(): boolean return self.State == S.Dashing and self.DashProfile == MovementConfig.Dash.Side end
function MovementController:ReleaseDashPose() self.CameraFX:StopAnimation(self.DashKey, 0.08) end
function MovementController:StopDashAttack() end
function MovementController:IsAirborne(): boolean return MovementStates.IsAirState(self.State) or not self.IsGrounded end
function MovementController:IsSliding(): boolean return self.State == S.Sliding end
function MovementController:GetCurrentState(): string return self.State end
function MovementController:GetStamina(): (number, number, number) return self.Stamina, MovementConfig.GetStat("MaxStamina"), self.StaminaDeniedAt or 0 end
function MovementController:GetCooldown(abilityKey: string): (number, number)
	local info = ParkourConfig.GetAbility(abilityKey)
	local left = if self:_HasNoCooldown() then 0 else math.max(0, (self.Cooldowns[abilityKey] or 0) - os.clock())
	return left, math.max(left, self.CombatCooldowns[abilityKey] or (info and info.Cooldown) or 0)
end
function MovementController:StartCooldown(name: string, duration: number)
	self.Cooldowns[name] = os.clock() + duration
	self.CombatCooldowns[name] = duration
end

function MovementController:Destroy()
	MovementCombatAPI._UnbindController(self)
	MovementConfig.ClearModifier("AbilitySpeed")
	for _, conn in ipairs(self.Connections) do conn:Disconnect() end
	table.clear(self.Connections)
	if self.LinearVelocity and self.LinearVelocity.Parent then self.LinearVelocity:Destroy() end
	if self.GravityEaseForce and self.GravityEaseForce.Parent then self.GravityEaseForce:Destroy() end
	if self.CameraFX then self.CameraFX:Destroy() end
end

return MovementController
