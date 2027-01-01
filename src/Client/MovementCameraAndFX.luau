local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementSystem = ReplicatedStorage:WaitForChild("MovementSystem")
local MovementConfig = require(MovementSystem:WaitForChild("MovementConfig"))
local ParkourConfig = require(MovementSystem:WaitForChild("ParkourConfig"))
local MovementStates = require(MovementSystem:WaitForChild("MovementStates"))

local S = MovementStates.State
local MovementCameraAndFX = {}
MovementCameraAndFX.__index = MovementCameraAndFX

local RENDER_STEP_NAME = "MovementCameraFX_Update"
local CALM_STATES = { [S.Idle] = true, [S.Walking] = true }
local LOOK_FADE = { Out = 0.08, In = 0.3 }

local function normalizeAssetId(rawId: any): string
	local idStr = tostring(rawId or "")
	if idStr == "" then return "" end
	return if string.match(idStr, "^%d+$") then "rbxassetid://" .. idStr else idStr
end

local function getSoundSpec(soundKey: string)
	local raw = MovementConfig.Sounds[soundKey]
	if type(raw) ~= "table" then return nil end
	local idStr = normalizeAssetId(raw.Id)
	if idStr == "" then return nil end
	return { Id = idStr, Volume = raw.Volume or 0.65, StartTime = raw.StartTime or 0, Delay = raw.Delay or 0, Looped = raw.Looped == true }
end

function MovementCameraAndFX.new(character: Model)
	local self = setmetatable({}, MovementCameraAndFX)
	self.Character = character
	self.Humanoid = character:WaitForChild("Humanoid") :: Humanoid
	self.RootPart = character:WaitForChild("HumanoidRootPart") :: BasePart
	self.Torso = character:FindFirstChild("Torso") :: BasePart?
	self.Camera = workspace.CurrentCamera

	self.RootJoint = self.RootPart:FindFirstChild("RootJoint") :: Motor6D?
	self.DefaultRootC0 = if self.RootJoint then self.RootJoint.C0 else nil
	self.CurrentBodyOffset = CFrame.new()
	self.CurrentBodyYaw = 0

	self.NeckJoint = if self.Torso then self.Torso:FindFirstChild("Neck") :: Motor6D? else nil
	self.DefaultNeckC0 = if self.NeckJoint then self.NeckJoint.C0 else nil
	self.CurrentHeadYaw = 0
	self.CurrentHeadPitch = 0
	self.HeadLookShare = 0
	self.LatestState = S.Idle
	self.HeadSteppedConn = nil

	self.CurrentFOV = MovementConfig.GetStat("BaseFOV")
	self.TargetFOV = self.CurrentFOV
	self.CurrentTilt = 0
	self.TargetTilt = 0

	self.LoadedAnimations = {} :: { [string]: AnimationTrack }
	self.SprintTrack = nil :: AnimationTrack?
	self.PreloadedSounds = {} :: { [string]: Sound }
	self.ActiveLoopTweens = {} :: { [string]: Tween }
	self.LoopTokens = {} :: { [string]: number }

	self:_SetupAnimationHooks()
	self:_PreloadAllSounds()
	self:_BindCameraLoop()
	return self
end

function MovementCameraAndFX:_PreloadAllSounds()
	local assets = {}
	for soundKey in pairs(MovementConfig.Sounds) do
		local spec = getSoundSpec(soundKey)
		if spec then
			local sfx = Instance.new("Sound")
			sfx.Name = "MoveSFX_" .. soundKey
			sfx.SoundId = spec.Id
			sfx.Volume = spec.Volume
			sfx.Looped = spec.Looped
			sfx.Parent = self.RootPart
			self.PreloadedSounds[soundKey] = sfx
			table.insert(assets, sfx)
		end
	end
	if #assets > 0 then
		task.spawn(function() pcall(function() ContentProvider:PreloadAsync(assets) end) end)
	end
end

function MovementCameraAndFX:PlayLocalSound(soundKey: string, pitchRange: { number }?)
	local spec = getSoundSpec(soundKey)
	local sfx = self.PreloadedSounds[soundKey]
	if not spec or not sfx or not sfx.Parent or spec.Looped then return end
	sfx.PlaybackSpeed = if pitchRange then pitchRange[1] + math.random() * (pitchRange[2] - pitchRange[1]) else 1
	sfx.Volume = spec.Volume
	sfx:Stop()
	sfx.TimePosition = spec.StartTime
	sfx:Play()
end

function MovementCameraAndFX:StartLoopSound(soundKey: string, fadeInTime: number?)
	local spec = getSoundSpec(soundKey)
	local sfx = self.PreloadedSounds[soundKey]
	if not spec or not sfx or not sfx.Parent then return end
	local token = (self.LoopTokens[soundKey] or 0) + 1
	self.LoopTokens[soundKey] = token
	sfx.Looped = true
	if not sfx.IsPlaying then
		sfx.TimePosition = spec.StartTime
		sfx.Volume = 0
		sfx:Play()
	end
	local tw = TweenService:Create(sfx, TweenInfo.new(fadeInTime or 0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Volume = spec.Volume })
	self.ActiveLoopTweens[soundKey] = tw
	tw:Play()
end

function MovementCameraAndFX:StopLoopSound(soundKey: string, fadeOutTime: number?)
	self.LoopTokens[soundKey] = (self.LoopTokens[soundKey] or 0) + 1
	local sfx = self.PreloadedSounds[soundKey]
	if not sfx or not sfx.Parent or not sfx.IsPlaying then return end
	local token = self.LoopTokens[soundKey]
	local tw = TweenService:Create(sfx, TweenInfo.new(fadeOutTime or 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Volume = 0 })
	self.ActiveLoopTweens[soundKey] = tw
	tw:Play()
	tw.Completed:Once(function()
		if self.LoopTokens[soundKey] == token and sfx.Parent then sfx:Stop() end
	end)
end

function MovementCameraAndFX:StopAllLoopSounds()
	for soundKey in pairs(self.PreloadedSounds) do
		local spec = getSoundSpec(soundKey)
		if spec and spec.Looped then self:StopLoopSound(soundKey, 0.05) end
	end
end

function MovementCameraAndFX:_CanHeadLook(): boolean
	if not CALM_STATES[self.LatestState] then return false end
	for _, name in ipairs({ "Ragdolled", "Stunned", "Clashing", "Blocking", "PoseBusy" }) do
		if self.Character:GetAttribute(name) == true then return false end
	end
	return true
end

function MovementCameraAndFX:_UpdateHeadLook(camera: Camera, dt: number)
	local lookCfg = MovementConfig.ProceduralLook
	if not lookCfg or not lookCfg.HeadLookEnabled or not self.NeckJoint or not self.DefaultNeckC0 or not self.Torso then return end
	local step = if self:_CanHeadLook() then dt / LOOK_FADE.In else -dt / LOOK_FADE.Out
	self.HeadLookShare = math.clamp(self.HeadLookShare + step, 0, 1)
	if self.HeadLookShare == 0 then
		self.NeckJoint.C0 = self.DefaultNeckC0
		return
	end
	local localLook = self.Torso.CFrame:VectorToObjectSpace(camera.CFrame.LookVector)
	local yawDeg = math.deg(math.atan2(-localLook.X, -localLook.Z))
	local pitchDeg = math.deg(math.atan2(localLook.Y, math.max(0.001, math.sqrt(localLook.X^2 + localLook.Z^2))))
	local targetYaw = if math.abs(yawDeg) <= lookCfg.HeadResetYaw then math.rad(math.clamp(yawDeg, -lookCfg.HeadMaxYaw, lookCfg.HeadMaxYaw)) else 0
	local targetPitch = if math.abs(pitchDeg) <= lookCfg.HeadResetPitch then math.rad(math.clamp(pitchDeg, -lookCfg.HeadMaxPitch, lookCfg.HeadMaxPitch)) else 0
	local alpha = math.clamp(dt * lookCfg.HeadTurnSpeed, 0, 1)
	self.CurrentHeadYaw += (targetYaw - self.CurrentHeadYaw) * alpha
	self.CurrentHeadPitch += (targetPitch - self.CurrentHeadPitch) * alpha
	local pos = self.DefaultNeckC0.Position
	local rot = self.DefaultNeckC0 - pos
	self.NeckJoint.C0 = CFrame.new(pos) * CFrame.Angles(0, self.CurrentHeadYaw * self.HeadLookShare, 0) * CFrame.Angles(self.CurrentHeadPitch * self.HeadLookShare, 0, 0) * rot
end

function MovementCameraAndFX:_BindCameraLoop()
	RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		local camera = workspace.CurrentCamera
		if not camera then return end
		local fovAlpha = math.clamp(dt * MovementConfig.GetStat("FOVLerpSpeed"), 0, 1)
		self.CurrentFOV += (self.TargetFOV - self.CurrentFOV) * fovAlpha
		camera.FieldOfView = self.CurrentFOV

		local tiltAlpha = math.clamp(dt * MovementConfig.GetStat("TiltLerpSpeed"), 0, 1)
		self.CurrentTilt += (self.TargetTilt - self.CurrentTilt) * tiltAlpha
		if math.abs(self.CurrentTilt) > 0.01 then
			camera.CFrame *= CFrame.Angles(0, 0, math.rad(self.CurrentTilt))
		end
	end)
	self.HeadSteppedConn = RunService.Stepped:Connect(function(_, dt)
		local camera = workspace.CurrentCamera
		if camera then self:_UpdateHeadLook(camera, dt) end
	end)
end

function MovementCameraAndFX:UpdateStateVisuals(state: string, horizontalVel: Vector3, dt: number, wallRunSide: string?)
	self.LatestState = state
	local camera = workspace.CurrentCamera
	local speed = horizontalVel.Magnitude
	self.TargetFOV = if state == S.AirDashing then ParkourConfig.AirDash.FOV
		elseif state == S.FastFalling then MovementConfig.GetStat("FastFallFOV")
		elseif state == S.Dashing then MovementConfig.GetStat("DashFOV")
		elseif state == S.WallRunning then ParkourConfig.WallRun.FOV
		elseif state == S.Sliding then MovementConfig.GetStat("SlideFOV")
		elseif state == S.Sprinting then MovementConfig.GetStat("SprintFOV")
		else MovementConfig.GetStat("BaseFOV")

	local targetTilt = 0
	if state == S.WallRunning and wallRunSide then
		targetTilt = if wallRunSide == "Right" then -ParkourConfig.WallRun.CameraTiltAngle else ParkourConfig.WallRun.CameraTiltAngle
	elseif camera and speed > 2 then
		local rightDot = horizontalVel.Unit:Dot(camera.CFrame.RightVector)
		if state == S.Sliding then targetTilt = -rightDot * MovementConfig.GetStat("SlideTiltAngle")
		elseif state == S.Dashing or state == S.AirDashing then targetTilt = -rightDot * MovementConfig.GetStat("DashTiltAngle")
		elseif state == S.Sprinting or state == S.Walking or state == S.Airborne then targetTilt = -rightDot * MovementConfig.GetStat("StrafeTiltAngle") end
	end
	self.TargetTilt = targetTilt
end

function MovementCameraAndFX:_SetupAnimationHooks()
	local animator = self.Humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", self.Humanoid)
	local sprintId = normalizeAssetId(MovementConfig.SprintAnimation and MovementConfig.SprintAnimation.Id)
	if sprintId ~= "" then
		local anim = Instance.new("Animation"); anim.AnimationId = sprintId
		local ok, track = pcall(function() return animator:LoadAnimation(anim) end)
		if ok and track then track.Priority = Enum.AnimationPriority.Movement; track.Looped = true; self.SprintTrack = track end
	end
	for key, rawId in pairs(MovementConfig.Animations) do
		local idStr = normalizeAssetId(rawId)
		if idStr ~= "" then
			local anim = Instance.new("Animation"); anim.AnimationId = idStr
			local ok, track = pcall(function() return animator:LoadAnimation(anim) end)
			if ok and track then track.Priority = Enum.AnimationPriority.Action2; self.LoadedAnimations[key] = track end
		end
	end
end

function MovementCameraAndFX:UpdateSprintBlend(isActive: boolean, speedRatio: number)
	local track = self.SprintTrack
	if not track then return end
	local clamped = math.clamp(speedRatio, 0, 1)
	if isActive and clamped > 0.04 then
		if not track.IsPlaying then track:Play(0.22, 0.02, 0.72) end
		track:AdjustWeight(math.clamp(clamped, 0.02, 1.0), 0.12)
		track:AdjustSpeed(0.72 + 0.28 * clamped)
	elseif track.IsPlaying then
		track:Stop(0.22)
	end
end

function MovementCameraAndFX:HasOwnDash(): boolean return false end
function MovementCameraAndFX:PlayAnimation(key: string, fadeTime: number?, looped: boolean?) local t = self.LoadedAnimations[key]; if t then if looped ~= nil then t.Looped = looped end; if not t.IsPlaying then t:Play(fadeTime or 0.1) end end end
function MovementCameraAndFX:StopAnimation(key: string, fadeTime: number?) local t = self.LoadedAnimations[key]; if t and t.IsPlaying then t:Stop(fadeTime or 0.12) end end
function MovementCameraAndFX:PlayDash(key: string, _direction: Vector3) self:PlayAnimation(key, 0.05, false); self:PlayLocalSound("Dash", { 0.96, 1.06 }) end
function MovementCameraAndFX:StrikeDash() end
function MovementCameraAndFX:StopDash() for k in pairs(MovementConfig.Animations) do if string.find(k, "Dash") then self:StopAnimation(k, 0.16) end end end
function MovementCameraAndFX:PlayLocalActionFX(actionName: string) local sfxMap = { Dash = "Dash", SlideJump = "SlideJump", FastFallLand = "FastFallLand", TechRoll = "TechRoll", HardLand = "HardLand", WallCling = "WallCling", WallKick = "WallKick", Vault = "Vault", AirDash = "AirDash" }; if sfxMap[actionName] then self:PlayLocalSound(sfxMap[actionName]) end end
function MovementCameraAndFX.PlayActionFX() end

function MovementCameraAndFX:Destroy()
	RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	if self.HeadSteppedConn then self.HeadSteppedConn:Disconnect() end
	self:StopAllLoopSounds()
	if self.Camera then self.Camera.FieldOfView = MovementConfig.GetStat("BaseFOV") end
	if self.NeckJoint and self.DefaultNeckC0 then self.NeckJoint.C0 = self.DefaultNeckC0 end
end

return MovementCameraAndFX
