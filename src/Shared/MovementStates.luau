local MovementStates = {}

MovementStates.State = table.freeze({
	Idle = "Idle",
	Walking = "Walking",
	Sprinting = "Sprinting",
	Sliding = "Sliding",
	Dashing = "Dashing",
	Airborne = "Airborne",
	FastFalling = "FastFalling",
	Rolling = "Rolling",
	HardLanding = "HardLanding",

	Vaulting = "Vaulting",
	WallKicking = "WallKicking",
	WallRunning = "WallRunning",
	WallSliding = "WallSliding",
	WallClimbing = "WallClimbing",
	LedgeMantling = "LedgeMantling",
	AirDashing = "AirDashing",
})

local S = MovementStates.State

MovementStates.AllowedTransitions = {
	[S.Idle] = { [S.Walking] = true, [S.Sprinting] = true, [S.Dashing] = true, [S.Airborne] = true, [S.Rolling] = true, [S.Vaulting] = true, [S.HardLanding] = true },
	[S.Walking] = { [S.Idle] = true, [S.Sprinting] = true, [S.Sliding] = true, [S.Dashing] = true, [S.Airborne] = true, [S.Rolling] = true, [S.Vaulting] = true, [S.HardLanding] = true },
	[S.Sprinting] = { [S.Idle] = true, [S.Walking] = true, [S.Sliding] = true, [S.Dashing] = true, [S.Airborne] = true, [S.Rolling] = true, [S.Vaulting] = true, [S.HardLanding] = true },
	[S.Sliding] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Airborne] = true, [S.Dashing] = true, [S.Rolling] = true, [S.Vaulting] = true },
	[S.Dashing] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Airborne] = true, [S.Sliding] = true, [S.Rolling] = true, [S.Dashing] = true, [S.WallRunning] = true, [S.WallSliding] = true, [S.Vaulting] = true },
	[S.Airborne] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Sliding] = true, [S.Dashing] = true, [S.AirDashing] = true, [S.FastFalling] = true, [S.Rolling] = true, [S.HardLanding] = true, [S.Vaulting] = true, [S.WallKicking] = true, [S.WallRunning] = true, [S.WallSliding] = true, [S.LedgeMantling] = true },
	[S.FastFalling] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Sliding] = true, [S.Airborne] = true, [S.Rolling] = true, [S.HardLanding] = true, [S.AirDashing] = true },
	[S.Rolling] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Airborne] = true, [S.Sliding] = true, [S.Dashing] = true },
	[S.HardLanding] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Airborne] = true },
	[S.Vaulting] = { [S.Sprinting] = true, [S.Walking] = true, [S.Airborne] = true, [S.Idle] = true, [S.WallRunning] = true },
	[S.WallKicking] = { [S.Airborne] = true, [S.WallRunning] = true, [S.WallSliding] = true, [S.LedgeMantling] = true, [S.Vaulting] = true, [S.FastFalling] = true, [S.AirDashing] = true, [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true },
	[S.WallRunning] = { [S.Airborne] = true, [S.WallKicking] = true, [S.WallSliding] = true, [S.LedgeMantling] = true, [S.Vaulting] = true, [S.AirDashing] = true, [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true },
	[S.WallClimbing] = { [S.Airborne] = true, [S.WallSliding] = true, [S.Vaulting] = true, [S.AirDashing] = true, [S.Idle] = true },
	[S.WallSliding] = { [S.WallClimbing] = true, [S.Airborne] = true, [S.WallKicking] = true, [S.WallRunning] = true, [S.LedgeMantling] = true, [S.Vaulting] = true, [S.AirDashing] = true, [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Rolling] = true },
	[S.LedgeMantling] = { [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Airborne] = true },
	[S.AirDashing] = { [S.Airborne] = true, [S.WallRunning] = true, [S.WallSliding] = true, [S.Vaulting] = true, [S.FastFalling] = true, [S.Idle] = true, [S.Walking] = true, [S.Sprinting] = true, [S.Sliding] = true },
}

function MovementStates.CanTransition(fromState: string, toState: string): boolean
	if fromState == toState then
		return false
	end
	local rules = MovementStates.AllowedTransitions[fromState]
	return rules ~= nil and rules[toState] == true
end

function MovementStates.IsAirState(state: string): boolean
	return state == S.Airborne or state == S.FastFalling or state == S.WallKicking or state == S.AirDashing
end

function MovementStates.IsWallState(state: string): boolean
	return state == S.WallRunning or state == S.WallSliding or state == S.WallClimbing
end

function MovementStates.IsGroundedState(state: string): boolean
	return state == S.Idle or state == S.Walking or state == S.Sprinting or state == S.Sliding or state == S.Rolling or state == S.HardLanding
end

return MovementStates
