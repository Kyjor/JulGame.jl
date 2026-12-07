"""Return the nearest active sprite hit by the camera's center ray, or `0`.

The DDA wall distance is evaluated first, so sprites behind the first wall are
never considered hit. `radius_scale` controls each billboard's half-width in
world units relative to its `scale`.
"""
function cast_hitscan(
    map::Retro3DMap,
    camera::Retro3DCamera,
    sprites::Retro3DSpriteBuffer;
    max_distance::Real=Inf32,
    radius_scale::Real=0.35f0,
)::Int32
    distance_limit = Float32(max_distance)
    sprite_radius_scale = Float32(radius_scale)
    if isnan(distance_limit) || distance_limit < 0.0f0
        throw(ArgumentError("Hitscan max_distance must be nonnegative"))
    end
    if !isfinite(sprite_radius_scale) || sprite_radius_scale < 0.0f0
        throw(ArgumentError("Hitscan radius_scale must be finite and nonnegative"))
    end
    if distance_limit == 0.0f0
        return Int32(0)
    end

    sine, cosine = sincos(camera.heading)
    wall_hit = _cast_ray(map, camera.x, camera.y, cosine, sine)
    nearest_distance = min(distance_limit, wall_hit.distance)
    if nearest_distance <= 1.0f-4
        return Int32(0)
    end

    nearest_index = Int32(0)
    @inbounds for sprite_index in 1:Int(sprites.count)
        sprite = sprites.sprites[sprite_index]
        if !sprite.active
            continue
        end

        delta_x = sprite.x - camera.x
        delta_y = sprite.y - camera.y
        depth = delta_x * cosine + delta_y * sine
        if depth <= 1.0f-4 || depth >= nearest_distance
            continue
        end

        lateral = -sine * delta_x + cosine * delta_y
        if abs(lateral) <= sprite.scale * sprite_radius_scale
            nearest_distance = depth
            nearest_index = Int32(sprite_index)
        end
    end

    return nearest_index
end
