local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local MovementSystem = ReplicatedStorage:WaitForChild("MovementSystem")
local MovementConfig = require(MovementSystem:WaitForChild("MovementConfig"))
local RemotesFolder = MovementSystem:WaitForChild("MovementRemotes")
local MovementAction = RemotesFolder:WaitForChild("MovementAction") :: RemoteEvent
local MovementVFX = RemotesFolder:WaitForChild("MovementVFX") :: RemoteEvent

local MovementModules = script.Parent:WaitForChild("MovementModules")
local MovementController = require(MovementModules:WaitForChild("MovementController"))
local MovementCameraAndFX = require(MovementModules:WaitForChild("MovementCameraAndFX"))

local activeController: any = nil

local function onCharacterAdded(character: Model)
	if activeController then activeController:Destroy(); activeController = nil end
	character:WaitForChild("Humanoid")
	character:WaitForChild("HumanoidRootPart")
	activeController = MovementController.new(character, RemotesFolder)
end

LocalPlayer.CharacterAdded:Connect(onCharacterAdded)
if LocalPlayer.Character then task.spawn(onCharacterAdded, LocalPlayer.Character) end

local function matchesKey(input: InputObject, keys: { Enum.KeyCode }): boolean
	for _, k in ipairs(keys) do
		if input.KeyCode == k then return true end
	end
	return false
end

UserInputService.InputBegan:Connect(function(input, gp)
	if gp or not activeController then return end
	if input.KeyCode == Enum.KeyCode.Space then activeController:SetJumpHeld(true) end
	if matchesKey(input, MovementConfig.Keybinds.SprintToggle) then activeController:ToggleSprint() end
	if matchesKey(input, MovementConfig.Keybinds.SlideOrFastFall) then activeController:OnSlideOrFastFallInput(true) end
	if matchesKey(input, MovementConfig.Keybinds.DashOrRoll) then activeController:OnDashOrRollInput() end
end)

UserInputService.InputEnded:Connect(function(input)
	if not activeController then return end
	if input.KeyCode == Enum.KeyCode.Space then activeController:SetJumpHeld(false) end
	if matchesKey(input, MovementConfig.Keybinds.SlideOrFastFall) then activeController:OnSlideOrFastFallInput(false) end
end)

UserInputService.JumpRequest:Connect(function()
	if activeController then activeController:OnJumpRequest() end
end)

MovementAction.OnClientEvent:Connect(function(actionName: string, payload: { [string]: any }?)
	if not activeController then return end
	if actionName == "RestoreStamina" and payload and type(payload.Amount) == "number" then
		activeController:RestoreStamina(payload.Amount)
	elseif actionName == "AirTech" then
		activeController:StartAirTechRoll()
	end
end)

MovementVFX.OnClientEvent:Connect(function(sourcePlayer: Player, actionName: string, payload: { [string]: any }?)
	if sourcePlayer == LocalPlayer then return end
	local char = sourcePlayer.Character
	if char then MovementCameraAndFX.PlayActionFX(char, actionName, payload) end
end)
