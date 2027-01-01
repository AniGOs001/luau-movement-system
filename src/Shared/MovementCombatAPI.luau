local MovementCombatAPI = {}

local boundController: any = nil

local stateChangedEvent = Instance.new("BindableEvent")
local techRollEvent = Instance.new("BindableEvent")
local dashStartedEvent = Instance.new("BindableEvent")
local skillLandedEvent = Instance.new("BindableEvent")

MovementCombatAPI.OnStateChanged = stateChangedEvent.Event
MovementCombatAPI.OnTechRollTriggered = techRollEvent.Event
MovementCombatAPI.OnDashStarted = dashStartedEvent.Event
MovementCombatAPI.OnSkillLanded = skillLandedEvent.Event

function MovementCombatAPI._BindController(controller: any) boundController = controller end
function MovementCombatAPI._UnbindController(controller: any) if boundController == controller then boundController = nil end end
function MovementCombatAPI._FireStateChanged(oldState: string, newState: string) stateChangedEvent:Fire(oldState, newState) end
function MovementCombatAPI._FireTechRoll(fallSpeed: number) techRollEvent:Fire(fallSpeed) end
function MovementCombatAPI._FireDashStarted(direction: Vector3, duration: number, key: string) dashStartedEvent:Fire(direction, duration, key) end
function MovementCombatAPI._FireSkillLanded() skillLandedEvent:Fire() end

function MovementCombatAPI.RestoreStamina(amount: number): number return if boundController then boundController:RestoreStamina(amount) else 0 end
function MovementCombatAPI.CancelDashIntoDodge(direction: Vector3?): boolean return if boundController then boundController:CancelDashIntoDodge(direction) else false end
function MovementCombatAPI.GetCurrentMomentum(): number return if boundController then boundController:GetCurrentMomentum() else 0 end
function MovementCombatAPI.IsAirborne(): boolean return boundController ~= nil and boundController:IsAirborne() end
function MovementCombatAPI.IsSliding(): boolean return boundController ~= nil and boundController:IsSliding() end
function MovementCombatAPI.ExitSlide() if boundController and boundController:IsSliding() then boundController:_ExitSlide() end end
function MovementCombatAPI.StartAirHang(baseDuration: number, cfg: any): boolean return boundController ~= nil and boundController:StartAirHang(baseDuration, cfg) end
function MovementCombatAPI.StartLaunchFollow(height: number, standPos: Vector3?, holdTime: number, fromAir: boolean?): boolean return boundController ~= nil and boundController:StartLaunchFollow(height, standPos, holdTime, fromAir) end
function MovementCombatAPI.LockJump(duration: number) if boundController then boundController:LockJump(duration) end end
function MovementCombatAPI.CanDashAttack(): boolean return boundController ~= nil and boundController:CanDashAttack() end
function MovementCombatAPI.StartDashAttack(speed: number, duration: number) if boundController then boundController:StartDashAttack(speed, duration) end end
function MovementCombatAPI.MarkDashAttack() if boundController then boundController:MarkDashAttack() end end
function MovementCombatAPI.ResolveDash(): (string, boolean)
	if not boundController then return "DashForward", false end
	local key, _, isAttack = boundController:ResolveDash()
	return key, isAttack
end
function MovementCombatAPI.IsSideDashing(): boolean return boundController ~= nil and boundController:IsSideDashing() end
function MovementCombatAPI.ReleaseDashPose() if boundController then boundController:ReleaseDashPose() end end
function MovementCombatAPI.IsDashRecovering(): boolean return boundController ~= nil and boundController:IsDashRecovering() end
function MovementCombatAPI.CanUseSkill(): boolean return boundController ~= nil and boundController:CanUseSkill() end
function MovementCombatAPI.StartSkillLunge(speed: number, duration: number, steer: number?, options: any?): Vector3? return boundController and boundController:StartSkillLunge(speed, duration, steer, options) end
function MovementCombatAPI.StartHoming(target: BasePart, speed: number, duration: number, stopDistance: number): boolean return boundController ~= nil and boundController:StartHoming(target, speed, duration, stopDistance) end
function MovementCombatAPI.FaceCamera(): Vector3? return boundController and boundController:FaceCamera() end
function MovementCombatAPI.StartLeap(forward: number, up: number): Vector3? return boundController and boundController:StartLeap(forward, up) end
function MovementCombatAPI.StartSkillSlam(): boolean return boundController ~= nil and boundController:StartSkillSlam() end
function MovementCombatAPI.StopDashAttack() if boundController then boundController:StopDashAttack() end end
function MovementCombatAPI.GetCurrentState(): string return if boundController then boundController:GetCurrentState() else "Idle" end
function MovementCombatAPI.GetStamina(): (number, number, number) return if boundController then boundController:GetStamina() else (0, 100, 0) end
function MovementCombatAPI.GetCooldown(abilityKey: string): (number, number) return if boundController then boundController:GetCooldown(abilityKey) else (0, 0) end
function MovementCombatAPI.StartCooldown(name: string, duration: number) if boundController then boundController:StartCooldown(name, duration) end end

return MovementCombatAPI
