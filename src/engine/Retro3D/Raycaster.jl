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
    sprite_buffer::Retro3DSpriteBuffer
end

function Retro3DRenderer(
    map::Retro3DMap,
    camera::Retro3DCamera,
    width::Integer,
    height::Integer;
    max_sprites::Integer=64,
)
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
        Retro3DSpriteBuffer(max_sprites),
    )
end

function add_sprite!(renderer::Retro3DRenderer, sprite::Retro3DSprite)
    return add_sprite!(renderer.sprite_buffer, sprite)
end

function clear_sprites!(renderer::Retro3DRenderer)
    return clear_sprites!(renderer.sprite_buffer)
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

function _draw_sprite!(
    renderer::Retro3DRenderer,
    sprite::Retro3DSprite,
    depth::Float32,
    sine::Float32,
    cosine::Float32,
    plane_scale::Float32,
)
    width = Int(renderer.width)
    height = Int(renderer.height)
    camera = renderer.camera
    delta_x = sprite.x - camera.x
    delta_y = sprite.y - camera.y
    lateral = -sine * delta_x + cosine * delta_y
    focal_length = Float32(width) / (2.0f0 * plane_scale)
    center_x = Float32(width) * 0.5f0 + lateral * focal_length / depth
    center_y = Float32(height) * 0.5f0
    sprite_height = sprite.scale * focal_length / depth
    if !isfinite(center_x) || !isfinite(sprite_height) || sprite_height <= 0.0f0
        return nothing
    end

    half_height = sprite_height * 0.5f0
    half_width = half_height * 0.7f0
    left_edge = center_x - half_width
    right_edge = center_x + half_width
    top_edge = center_y - half_height
    bottom_edge = center_y + half_height
    if right_edge < 0.0f0 || left_edge >= Float32(width) || bottom_edge < 0.0f0 || top_edge >= Float32(height)
        return nothing
    end

    left = left_edge <= 0.0f0 ? 0 : floor(Int, left_edge)
    right = right_edge >= Float32(width) ? width - 1 : ceil(Int, right_edge)
    top = top_edge <= 0.0f0 ? 0 : floor(Int, top_edge)
    bottom = bottom_edge >= Float32(height) ? height - 1 : ceil(Int, bottom_edge)
    framebuffer = renderer.framebuffer
    column_depth = renderer.column_depth
    @inbounds for screen_x in left:right
        if depth < column_depth[screen_x + 1]
            normalized_x = (Float32(screen_x) + 0.5f0 - center_x) / half_width
            for screen_y in top:bottom
                normalized_y = (Float32(screen_y) + 0.5f0 - center_y) / half_height
                if normalized_x * normalized_x + normalized_y * normalized_y <= 1.0f0
                    framebuffer[screen_y * width + screen_x + 1] = sprite.color
                end
            end
        end
    end
    return nothing
end

function _render_sprites!(renderer::Retro3DRenderer, sine::Float32, cosine::Float32, plane_scale::Float32)
    buffer = renderer.sprite_buffer
    sorted_indices = buffer.sorted_indices
    sorted_depths = buffer.sorted_depths
    sprite_count = 0
    camera = renderer.camera

    @inbounds for sprite_index in 1:Int(buffer.count)
        sprite = buffer.sprites[sprite_index]
        if !sprite.active
            continue
        end

        delta_x = sprite.x - camera.x
        delta_y = sprite.y - camera.y
        depth = delta_x * cosine + delta_y * sine
        if depth <= 1.0f-4 || !isfinite(depth)
            continue
        end

        sprite_count += 1
        insertion_index = sprite_count
        while insertion_index > 1 && sorted_depths[insertion_index - 1] < depth
            sorted_depths[insertion_index] = sorted_depths[insertion_index - 1]
            sorted_indices[insertion_index] = sorted_indices[insertion_index - 1]
            insertion_index -= 1
        end
        sorted_depths[insertion_index] = depth
        sorted_indices[insertion_index] = Int32(sprite_index)
    end

    @inbounds for sorted_index in 1:sprite_count
        sprite = buffer.sprites[Int(sorted_indices[sorted_index])]
        _draw_sprite!(renderer, sprite, sorted_depths[sorted_index], sine, cosine, plane_scale)
    end
    return nothing
end

"""Render active billboards into the existing framebuffer using the current wall-depth buffer."""
function render_sprites!(renderer::Retro3DRenderer)
    sine, cosine = sincos(renderer.camera.heading)
    plane_scale = tan(renderer.camera.fov * 0.5f0)
    return _render_sprites!(renderer, sine, cosine, plane_scale)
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

    _render_sprites!(renderer, sine, cosine, plane_scale)
    return nothing
end
