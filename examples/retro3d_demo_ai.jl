module Retro3DDemoAI

using JulGame

const Retro3D = JulGame.Retro3DModule

export PlayerTelemetry, record_player_telemetry!
export player_strafe_bias, player_forward_bias, player_retreat_bias, average_engagement_distance
export DemoEnemy, record_enemy_telemetry!, update_enemy!, demo_ai_can_stand
export DEMO_ENEMY_FLASH_SECONDS, DEMO_ENEMY_FLASH_COLOR, DEMO_ENEMY_RESPAWN_SECONDS
export DEMO_ENEMY_PURSUIT_COLOR, DEMO_ENEMY_FLANK_COLOR, DEMO_ENEMY_RUSH_COLOR, DEMO_ENEMY_WEAVE_COLOR

const DEMO_ENEMY_SPEED = 1.05f0
const DEMO_ENEMY_STOP_DISTANCE = 0.85f0
const DEMO_ENEMY_FLASH_SECONDS = 0.14f0
const DEMO_ENEMY_FLASH_COLOR = UInt32(0xffffffff)
const DEMO_ENEMY_RESPAWN_SECONDS = 2.0f0
const DEMO_ENEMY_DEFAULT_HEALTH = Int32(3)
const DEMO_ENEMY_PURSUIT_COLOR = UInt32(0xe94f37ff)
const DEMO_ENEMY_FLANK_COLOR = UInt32(0xff42d0ff)
const DEMO_ENEMY_RUSH_COLOR = UInt32(0xffff2bff)
const DEMO_ENEMY_WEAVE_COLOR = UInt32(0x32e6d1ff)
const DEMO_ENEMY_RUSH_BONUS = 0.65f0
const DEMO_ENEMY_FLANK_MULTIPLIER = 1.4f0
const DEMO_ENEMY_WEAVE_STRENGTH = 1.3f0
const DEMO_ENEMY_WEAVE_RATE = 4.8f0
const DEMO_AI_COLLISION_RADIUS = 0.18f0
const DEMO_TELEMETRY_WINDOW = 72
const DEMO_AI_WARMUP_SAMPLES = 12
const DEMO_AI_TAU = 2.0f0 * Float32(pi)

mutable struct PlayerTelemetry
    strafe_samples::Vector{Float32}
    forward_samples::Vector{Float32}
    distance_samples::Vector{Float32}
    next_sample::Int32
    sample_count::Int32
    strafe_sum::Float32
    forward_sum::Float32
    distance_sum::Float32

    function PlayerTelemetry(capacity::Integer=DEMO_TELEMETRY_WINDOW)
        if capacity <= 0 || capacity > typemax(Int32)
            throw(ArgumentError("PlayerTelemetry capacity must be a positive Int32 value"))
        end
        capacity_int = Int(capacity)
        return new(
            Vector{Float32}(undef, capacity_int),
            Vector{Float32}(undef, capacity_int),
            Vector{Float32}(undef, capacity_int),
            Int32(1),
            Int32(0),
            0.0f0,
            0.0f0,
            0.0f0,
        )
    end
end

@inline function record_player_telemetry!(
    telemetry::PlayerTelemetry,
    strafe::Float32,
    forward::Float32,
    engagement_distance::Float32,
)
    slot = Int(telemetry.next_sample)
    if telemetry.sample_count == length(telemetry.strafe_samples)
        telemetry.strafe_sum -= @inbounds telemetry.strafe_samples[slot]
        telemetry.forward_sum -= @inbounds telemetry.forward_samples[slot]
        telemetry.distance_sum -= @inbounds telemetry.distance_samples[slot]
    else
        telemetry.sample_count += Int32(1)
    end

    strafe_sample = clamp(strafe, -1.0f0, 1.0f0)
    forward_sample = clamp(forward, -1.0f0, 1.0f0)
    distance_sample = max(engagement_distance, 0.0f0)
    @inbounds begin
        telemetry.strafe_samples[slot] = strafe_sample
        telemetry.forward_samples[slot] = forward_sample
        telemetry.distance_samples[slot] = distance_sample
    end
    telemetry.strafe_sum += strafe_sample
    telemetry.forward_sum += forward_sample
    telemetry.distance_sum += distance_sample

    capacity = length(telemetry.strafe_samples)
    telemetry.next_sample = Int32(slot == capacity ? 1 : slot + 1)
    return nothing
end

@inline function player_strafe_bias(telemetry::PlayerTelemetry)::Float32
    count = telemetry.sample_count
    return count == 0 ? 0.0f0 : telemetry.strafe_sum / Float32(count)
end

@inline function player_forward_bias(telemetry::PlayerTelemetry)::Float32
    count = telemetry.sample_count
    return count == 0 ? 0.0f0 : telemetry.forward_sum / Float32(count)
end

@inline function player_retreat_bias(telemetry::PlayerTelemetry)::Float32
    return max(0.0f0, -player_forward_bias(telemetry))
end

@inline function average_engagement_distance(telemetry::PlayerTelemetry)::Float32
    count = telemetry.sample_count
    return count == 0 ? 0.0f0 : telemetry.distance_sum / Float32(count)
end

mutable struct DemoEnemy
    sprite::Retro3D.Retro3DSprite
    health::Int32
    max_health::Int32
    speed::Float32
    flash_remaining::Float32
    tactic_color::UInt32
    respawn_remaining::Float32
    last_engagement_distance::Float32
    profile::PlayerTelemetry
    sidestep_phase::Float32
    last_logged_mode::UInt8
end

function DemoEnemy(
    sprite::Retro3D.Retro3DSprite;
    health::Integer=DEMO_ENEMY_DEFAULT_HEALTH,
    speed::Real=DEMO_ENEMY_SPEED,
    telemetry_capacity::Integer=DEMO_TELEMETRY_WINDOW,
)
    if health <= 0 || health > typemax(Int32)
        throw(ArgumentError("DemoEnemy health must be a positive Int32 value"))
    end
    speed32 = Float32(speed)
    if !isfinite(speed32) || speed32 <= 0.0f0
        throw(ArgumentError("DemoEnemy speed must be finite and positive"))
    end
    health32 = Int32(health)
    return DemoEnemy(
        sprite,
        health32,
        health32,
        speed32,
        0.0f0,
        sprite.color,
        0.0f0,
        0.0f0,
        PlayerTelemetry(telemetry_capacity),
        0.0f0,
        0x00,
    )
end

@inline function demo_ai_walkable(map::Retro3D.Retro3DMap, x::Float32, y::Float32)::Bool
    cell_x = floor(Int32, x) + Int32(1)
    cell_y = floor(Int32, y) + Int32(1)
    return Retro3D.map_in_bounds(map, cell_x, cell_y) && Retro3D.tile_at(map, cell_x, cell_y) == 0x00
end

@inline function demo_ai_can_stand(
    map::Retro3D.Retro3DMap,
    x::Float32,
    y::Float32,
    radius::Float32=DEMO_AI_COLLISION_RADIUS,
)::Bool
    return demo_ai_walkable(map, x - radius, y - radius) &&
           demo_ai_walkable(map, x + radius, y - radius) &&
           demo_ai_walkable(map, x - radius, y + radius) &&
           demo_ai_walkable(map, x + radius, y + radius)
end

@inline function record_enemy_telemetry!(
    enemy::DemoEnemy,
    camera::Retro3D.Retro3DCamera,
    strafe::Float32,
    forward::Float32,
)
    if enemy.sprite.active
        delta_x = enemy.sprite.x - camera.x
        delta_y = enemy.sprite.y - camera.y
        enemy.last_engagement_distance = sqrt(delta_x * delta_x + delta_y * delta_y)
    end
    record_player_telemetry!(enemy.profile, strafe, forward, enemy.last_engagement_distance)
    return nothing
end

@inline function _adaptive_mode(profile::PlayerTelemetry)::UInt8
    if profile.sample_count < DEMO_AI_WARMUP_SAMPLES
        return 0x00
    end
    strafe = player_strafe_bias(profile)
    forward = player_forward_bias(profile)
    if player_retreat_bias(profile) >= 0.20f0
        return 0x03
    elseif strafe >= 0.20f0
        return 0x01
    elseif strafe <= -0.20f0
        return 0x02
    elseif abs(strafe) < 0.12f0 && abs(forward) < 0.12f0
        return 0x04
    end
    return 0x05
end

@inline function _adaptive_mode_name(mode::UInt8)
    mode == 0x01 && return "flank-right"
    mode == 0x02 && return "flank-left"
    mode == 0x03 && return "close-on-retreat"
    mode == 0x04 && return "weave"
    return "pursue"
end

@inline function _tactic_color(mode::UInt8)::UInt32
    if mode == 0x01 || mode == 0x02
        return DEMO_ENEMY_FLANK_COLOR
    elseif mode == 0x03
        return DEMO_ENEMY_RUSH_COLOR
    elseif mode == 0x04
        return DEMO_ENEMY_WEAVE_COLOR
    end
    return DEMO_ENEMY_PURSUIT_COLOR
end

@inline function _apply_tactic_color!(enemy::DemoEnemy, mode::UInt8)
    color = _tactic_color(mode)
    if color != enemy.tactic_color
        enemy.tactic_color = color
        if enemy.flash_remaining <= 0.0f0
            enemy.sprite.color = color
        end
    end
    return nothing
end

function _report_adaptation!(enemy::DemoEnemy)
    mode = _adaptive_mode(enemy.profile)
    if mode == 0x00
        return nothing
    end
    _apply_tactic_color!(enemy, mode)
    if mode == enemy.last_logged_mode
        return nothing
    end

    enemy.last_logged_mode = mode
    println(
        "AI adapt | ", _adaptive_mode_name(mode),
        " strafe=", round(player_strafe_bias(enemy.profile); digits=2),
        " retreat=", round(player_retreat_bias(enemy.profile); digits=2),
        " range=", round(average_engagement_distance(enemy.profile); digits=1),
    )
    return nothing
end

function _find_respawn_position(map::Retro3D.Retro3DMap, camera::Retro3D.Retro3DCamera)
    best_x = 0.0f0
    best_y = 0.0f0
    best_distance_squared = -1.0f0
    found = false

    @inbounds for cell_y in 1:Int(map.height), cell_x in 1:Int(map.width)
        if Retro3D.tile_at(map, cell_x, cell_y) != 0x00
            continue
        end
        x = Float32(cell_x) - 0.5f0
        y = Float32(cell_y) - 0.5f0
        if !demo_ai_can_stand(map, x, y)
            continue
        end
        delta_x = x - camera.x
        delta_y = y - camera.y
        distance_squared = delta_x * delta_x + delta_y * delta_y
        if distance_squared > best_distance_squared
            best_x = x
            best_y = y
            best_distance_squared = distance_squared
            found = true
        end
    end

    return best_x, best_y, found
end

function _respawn_enemy!(enemy::DemoEnemy, map::Retro3D.Retro3DMap, camera::Retro3D.Retro3DCamera)
    x, y, found = _find_respawn_position(map, camera)
    if !found
        enemy.respawn_remaining = 0.25f0
        return false
    end

    enemy.sprite.x = x
    enemy.sprite.y = y
    enemy.sprite.active = true
    enemy.sprite.color = enemy.tactic_color
    enemy.health = enemy.max_health
    enemy.flash_remaining = 0.0f0
    enemy.respawn_remaining = 0.0f0
    enemy.sidestep_phase = 0.0f0
    println(
        "AI respawn | hp=", enemy.health,
        " pos=", round(x; digits=1), ",", round(y; digits=1),
        " profile=", round(player_strafe_bias(enemy.profile); digits=2), "/",
        round(player_retreat_bias(enemy.profile); digits=2),
    )
    return true
end

function update_enemy!(
    enemy::DemoEnemy,
    camera::Retro3D.Retro3DCamera,
    map::Retro3D.Retro3DMap,
    dt::Float32,
)
    elapsed = max(dt, 0.0f0)
    if !enemy.sprite.active
        if enemy.respawn_remaining > 0.0f0
            enemy.respawn_remaining = max(0.0f0, enemy.respawn_remaining - elapsed)
            if enemy.respawn_remaining == 0.0f0
                _respawn_enemy!(enemy, map, camera)
            end
        end
        return nothing
    end

    if enemy.flash_remaining > 0.0f0
        enemy.flash_remaining = max(0.0f0, enemy.flash_remaining - elapsed)
        if enemy.flash_remaining == 0.0f0
            enemy.sprite.color = enemy.tactic_color
        end
    end

    _report_adaptation!(enemy)
    delta_x = camera.x - enemy.sprite.x
    delta_y = camera.y - enemy.sprite.y
    distance_squared = delta_x * delta_x + delta_y * delta_y
    if distance_squared <= 1.0f-6
        return nothing
    end
    distance = sqrt(distance_squared)

    profile = enemy.profile
    learned_range = average_engagement_distance(profile)
    desired_range = clamp(learned_range * 0.55f0, 1.2f0, 2.2f0)
    range_pressure = clamp((distance - desired_range) / desired_range, -0.35f0, 1.0f0)
    retreat_bias = player_retreat_bias(profile)
    speed_multiplier = 1.0f0 + DEMO_ENEMY_RUSH_BONUS * retreat_bias

    strafe_bias = player_strafe_bias(profile)
    forward_bias = player_forward_bias(profile)
    is_holding_position = abs(strafe_bias) < 0.12f0 && abs(forward_bias) < 0.12f0
    if is_holding_position && 1.35f0 <= distance <= 4.5f0
        enemy.sidestep_phase = mod(enemy.sidestep_phase + elapsed * DEMO_ENEMY_WEAVE_RATE, DEMO_AI_TAU)
        strafe_bias = DEMO_ENEMY_WEAVE_STRENGTH * sin(enemy.sidestep_phase)
    end

    sine, cosine = sincos(camera.heading)
    right_x = -sine
    right_y = cosine
    move_x = delta_x / distance * range_pressure + right_x * strafe_bias * DEMO_ENEMY_FLANK_MULTIPLIER
    move_y = delta_y / distance * range_pressure + right_y * strafe_bias * DEMO_ENEMY_FLANK_MULTIPLIER
    move_length_squared = move_x * move_x + move_y * move_y
    if move_length_squared <= 1.0f-6
        return nothing
    end
    move_length = sqrt(move_length_squared)
    if move_length > Float32(1)
        move_x /= move_length
        move_y /= move_length
    end

    step = min(enemy.speed * speed_multiplier * elapsed, 0.25f0)
    candidate_x = enemy.sprite.x + move_x * step
    if demo_ai_can_stand(map, candidate_x, enemy.sprite.y)
        enemy.sprite.x = candidate_x
    end
    candidate_y = enemy.sprite.y + move_y * step
    if demo_ai_can_stand(map, enemy.sprite.x, candidate_y)
        enemy.sprite.y = candidate_y
    end
    return nothing
end

end

if abspath(PROGRAM_FILE) == abspath(@__FILE__)
    println("Retro3D demo AI helper loaded. Run julia --project=. examples/retro3d_demo.jl to launch the demo.")
end
