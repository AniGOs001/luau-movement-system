local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local MovementSystem = ReplicatedStorage:WaitForChild("MovementSystem")
local MovementConfig = require(MovementSystem:WaitForChild("MovementConfig"))
local ParkourConfig = require(MovementSystem:WaitForChild("ParkourConfig"))

-- Optional external rate limiter fallback
local rateLimitModule = ServerScriptService:FindFirstChild("RateLimit")
local RateLimit = if rateLimitModule and rateLimitModule:IsA("ModuleScript") then require(rateLimitModule) else nil

local function createFallbackLimiter(maxPerSec: number, burst: number)
	local buckets: { [Player]: { tokens: number, last: number } } = {}
	return function(player: Player): boolean
		local now = os.clock()
		local b = buckets[player]
		if not b then
			b = { tokens = burst, last = now }
			buckets[player] = b
		end
		b.tokens = math.min(burst, b.tokens + (now - b.last) * maxPerSec)
		b.last = now
		if b.tokens < 1 then return false end
		b.tokens -= 1
		return true
	end
end

local allowAction = if RateLimit and RateLimit.new then RateLimit.new(25, 50) else createFallbackLimiter(25, 50)

local remotesFolder = MovementSystem:FindFirstChild("MovementRemotes")
if not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "MovementRemotes"
	remotesFolder.Parent = MovementSystem
end

local function getOrCreateRemote(name: string): RemoteEvent
	local existing = remotesFolder:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then return existing end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = remotesFolder
	return remote
end

local MovementAction = getOrCreateRemote("MovementAction")
local MovementVFX = getOrCreateRemote("MovementVFX")

local MovementSensor = ServerStorage:FindFirstChild("MovementSensor")
if not MovementSensor then
	MovementSensor = Instance.new("BindableEvent")
	MovementSensor.Name = "MovementSensor"
	MovementSensor.Parent = ServerStorage
end

type PlayerTrack = {
	Stamina: number,
	LastStaminaUpdate: number,
	LastSpendTime: number,
	LastActionTimes: { [string]: number },
	LastState: string,
	SpeedViolationCount: number,
}

local playerTracks: { [Player]: PlayerTrack } = {}

local function initPlayer(player: Player)
	playerTracks[player] = {
		Stamina = MovementConfig.BaseStats.MaxStamina,
		LastStaminaUpdate = os.clock(),
		LastSpendTime = 0,
		LastActionTimes = {},
		LastState = "Idle",
		SpeedViolationCount = 0,
	}
end

local function updateServerStamina(track: PlayerTrack)
	local now = os.clock()
	local dt = now - track.LastStaminaUpdate
	track.LastStaminaUpdate = now
	if (now - track.LastSpendTime) >= MovementConfig.BaseStats.StaminaRegenDelay then
		track.Stamina = math.min(MovementConfig.BaseStats.MaxStamina, track.Stamina + MovementConfig.BaseStats.StaminaRegenRate * dt)
	end
end

local COOLDOWN_TOLERANCE = 0.10
local STAMINA_TOLERANCE = 10
local MAX_ALLOWED_HORIZONTAL_SPEED = 100

local ALLOWED_ACTIONS = {
	Dash = "Dash", Slide = "Slide", SlideJump = "SlideJump", TechRoll = "TechRoll",
	WallRun = "WallRun", WallKick = "WallKick", Vault = "Vault", AirDash = "AirDash", EnemyStep = "EnemyStep",
	WallCling = false, WallClimb = false, FastFall = false, FastFallLand = false,
	HardLand = false, AirTech = false, BHop = false, CounterDodge = false, StateSync = false,
}

local function cleanPayload(payload: any): { [string]: any }
	local clean = {}
	if type(payload) ~= "table" then return clean end
	if typeof(payload.Direction) == "Vector3" and payload.Direction.Magnitude > 0.01 and payload.Direction.Magnitude < 1e4 then
		clean.Direction = payload.Direction.Unit
	end
	if type(payload.State) == "string" and #payload.State <= 32 then clean.State = payload.State end
	if type(payload.Type) == "string" and MovementConfig.DashKeys[payload.Type] then clean.Type = payload.Type end
	return clean
end

MovementAction.OnServerEvent:Connect(function(player: Player, actionName: any, payload: any)
	if type(actionName) ~= "string" or not allowAction(player) then return end
	local abilityKey = ALLOWED_ACTIONS[actionName]
	if abilityKey == nil then return end

	local track = playerTracks[player]
	if not track then initPlayer(player); track = playerTracks[player] end

	local now = os.clock()
	updateServerStamina(track)

	local character = player.Character
	if type(abilityKey) == "string" and not (character and character:GetAttribute("NoCooldown")) then
		local ability = ParkourConfig.GetAbility(abilityKey)
		if ability then
			if ability.Cooldown and ability.Cooldown > 0 and (now - (track.LastActionTimes[actionName] or 0)) < math.max(0, ability.Cooldown - COOLDOWN_TOLERANCE) then
				return
			end
			if ability.StaminaCost and ability.StaminaCost > 0 then
				if (track.Stamina + STAMINA_TOLERANCE) < ability.StaminaCost then return end
				track.Stamina = math.max(0, track.Stamina - ability.StaminaCost)
				track.LastSpendTime = now
			end
		end
	end

	track.LastActionTimes[actionName] = now

	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") and not character:GetAttribute("Flying") then
		local vel = rootPart.AssemblyLinearVelocity
		local horizSpeed = Vector3.new(vel.X, 0, vel.Z).Magnitude
		if horizSpeed > MAX_ALLOWED_HORIZONTAL_SPEED then
			track.SpeedViolationCount += 1
			if track.SpeedViolationCount >= 5 then
				local clamped = Vector3.new(vel.X, 0, vel.Z).Unit * MAX_ALLOWED_HORIZONTAL_SPEED
				rootPart.AssemblyLinearVelocity = Vector3.new(clamped.X, vel.Y, clamped.Z)
				track.SpeedViolationCount = 0
			end
		else
			track.SpeedViolationCount = math.max(0, track.SpeedViolationCount - 1)
		end
	end

	local safePayload = cleanPayload(payload)
	if actionName == "StateSync" and safePayload.State then
		track.LastState = safePayload.State
	elseif actionName == "HardLand" and character then
		MovementSensor:Fire("HardLand", character)
	elseif actionName == "AirDash" and character then
		MovementSensor:Fire("AirDash", character)
	elseif actionName == "AirTech" then
		if character then MovementSensor:Fire("AirTech", character) end
		return
	end

	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		if otherPlayer ~= player then
			MovementVFX:FireClient(otherPlayer, player, actionName, safePayload)
		end
	end
end)

Players.PlayerAdded:Connect(initPlayer)
Players.PlayerRemoving:Connect(function(player) playerTracks[player] = nil end)
for _, player in ipairs(Players:GetPlayers()) do initPlayer(player) end
