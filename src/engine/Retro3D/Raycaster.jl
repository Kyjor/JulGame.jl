struct RayHit
    distance::Float32
    tile::UInt8
    side::UInt8
end

mutable struct Retro3DRenderer
    map::Retro3DMap
    camera::Retro3DCamera
    width::Int32
    height::Int32
    framebuffer::Vector{UInt32}
    column_depth::Vector{Float32}
end

function Retro3DRenderer(map::Retro3DMap, camera::Retro3DCamera, width::Integer, height::Integer)
    if width <= 0 || height <= 0 || width > typemax(Int32) || height > typemax(Int32)
        throw(ArgumentError("Retro3DRenderer dimensions must be positive Int32 values"))
    end

    pixel_count = try
        Base.checked_mul(Int(width), Int(height))
    catch
        throw(ArgumentError("Retro3DRenderer dimensions overflow addressable storage"))
    end

    return Retro3DRenderer(
        map,
        camera,
        Int32(width),
        Int32(height),
        Vector{UInt32}(undef, pixel_count),
        Vector{Float32}(undef, Int(width)),
    )
end

@inline function _cast_ray(
    map::Retro3DMap,
    origin_x::Float32,
    origin_y::Float32,
    ray_x::Float32,
    ray_y::Float32,
)::RayHit
    map_x = floor(Int32, origin_x)
    map_y = floor(Int32, origin_y)

    if ray_x > 0.0f0
        step_x = Int32(1)
        delta_x = abs(1.0f0 / ray_x)
        side_x = (Float32(map_x + 1) - origin_x) * delta_x
    elseif ray_x < 0.0f0
        step_x = Int32(-1)
        delta_x = abs(1.0f0 / ray_x)
        side_x = (origin_x - Float32(map_x)) * delta_x
    else
        step_x = Int32(0)
        delta_x = Inf32
        side_x = Inf32
    end

    if ray_y > 0.0f0
        step_y = Int32(1)
        delta_y = abs(1.0f0 / ray_y)
        side_y = (Float32(map_y + 1) - origin_y) * delta_y
    elseif ray_y < 0.0f0
        step_y = Int32(-1)
        delta_y = abs(1.0f0 / ray_y)
        side_y = (origin_y - Float32(map_y)) * delta_y
    else
        step_y = Int32(0)
        delta_y = Inf32
        side_y = Inf32
    end

    for _ in 1:(Int(map.width) + Int(map.height) + 2)
        if side_x < side_y
            side_x += delta_x
            map_x += step_x
            side = 0x00
        else
            side_y += delta_y
            map_y += step_y
            side = 0x01
        end

        tile = _world_tile(map, map_x, map_y)
        if tile != 0x00
            distance = if side == 0x00
                (Float32(map_x) - origin_x + (1.0f0 - Float32(step_x)) * 0.5f0) / ray_x
            else
                (Float32(map_y) - origin_y + (1.0f0 - Float32(step_y)) * 0.5f0) / ray_y
            end
            return RayHit(max(distance, 1.0f-4), tile, side)
        end
    end

    return RayHit(Inf32, 0x00, 0x00)
end

"""Cast a ray where `camera_x` ranges from -1 (left) to 1 (right)."""
function cast_ray(map::Retro3DMap, camera::Retro3DCamera, camera_x::Real=0.0f0)::RayHit
    sine, cosine = sincos(camera.heading)
    plane_scale = tan(camera.fov * 0.5f0)
    camera_x32 = Float32(camera_x)
    ray_x = cosine - sine * plane_scale * camera_x32
    ray_y = sine + cosine * plane_scale * camera_x32
    return _cast_ray(map, camera.x, camera.y, ray_x, ray_y)
end

@inline function _rgba8888(r::UInt8, g::UInt8, b::UInt8, a::UInt8)::UInt32
    return (UInt32(r) << 24) | (UInt32(g) << 16) | (UInt32(b) << 8) | UInt32(a)
end

@inline function _wall_color(tile::UInt8, side::UInt8)::UInt32
    tile_value = Int(tile)
    red = UInt8(48 + (tile_value * 53) % 176)
    green = UInt8(48 + (tile_value * 97) % 176)
    blue = UInt8(48 + (tile_value * 29) % 176)
    if side != 0x00
        red = red >> 1
        green = green >> 1
        blue = blue >> 1
    end
    return _rgba8888(red, green, blue, 0xff)
end

const _RETRO3D_SKY_COLOR = UInt32(0x263d5cff)
const _RETRO3D_FLOOR_COLOR = UInt32(0x322b24ff)

"""Render the map into the renderer's preallocated framebuffer and depth buffer."""
function render_frame!(renderer::Retro3DRenderer)
    width = Int(renderer.width)
    height = Int(renderer.height)
    framebuffer = renderer.framebuffer
    sky_pixels = (height ÷ 2) * width

    @inbounds for index in eachindex(framebuffer)
        framebuffer[index] = index <= sky_pixels ? _RETRO3D_SKY_COLOR : _RETRO3D_FLOOR_COLOR
    end

    camera = renderer.camera
    sine, cosine = sincos(camera.heading)
    plane_scale = tan(camera.fov * 0.5f0)
    width_f = Float32(width)
    height_f = Float32(height)

    @inbounds for x in 1:width
        camera_x = 2.0f0 * ((Float32(x) - 0.5f0) / width_f) - 1.0f0
        ray_x = cosine - sine * plane_scale * camera_x
        ray_y = sine + cosine * plane_scale * camera_x
        hit = _cast_ray(renderer.map, camera.x, camera.y, ray_x, ray_y)
        renderer.column_depth[x] = hit.distance

        if hit.tile == 0x00
            continue
        end

        line_height = max(1, Int(floor(height_f / hit.distance)))
        draw_start = max(0, (height - line_height) ÷ 2)
        draw_end = min(height - 1, (height + line_height) ÷ 2)
        wall_color = _wall_color(hit.tile, hit.side)
        for y in draw_start:draw_end
            framebuffer[y * width + x] = wall_color
        end
    end

    return nothing
end
