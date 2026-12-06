mutable struct Retro3DSprite
    x::Float32
    y::Float32
    scale::Float32
    color::UInt32
    active::Bool

    function Retro3DSprite(x::Real, y::Real, scale::Real, color::Integer; active::Bool=true)
        x32 = Float32(x)
        y32 = Float32(y)
        scale32 = Float32(scale)
        if !isfinite(x32) || !isfinite(y32) || !isfinite(scale32) || scale32 <= 0.0f0
            throw(ArgumentError("Retro3DSprite position must be finite and scale must be finite and positive"))
        end
        if color < 0 || color > typemax(UInt32)
            throw(ArgumentError("Retro3DSprite color must fit in UInt32"))
        end
        return new(x32, y32, scale32, UInt32(color), active)
    end
end

mutable struct Retro3DSpriteBuffer
    sprites::Vector{Retro3DSprite}
    count::Int32
    sorted_indices::Vector{Int32}
    sorted_depths::Vector{Float32}

    function Retro3DSpriteBuffer(capacity::Integer)
        if capacity < 0 || capacity > typemax(Int32)
            throw(ArgumentError("Retro3DSpriteBuffer capacity must fit in nonnegative Int32"))
        end
        capacity_int = Int(capacity)
        return new(
            Vector{Retro3DSprite}(undef, capacity_int),
            Int32(0),
            Vector{Int32}(undef, capacity_int),
            Vector{Float32}(undef, capacity_int),
        )
    end
end

function add_sprite!(buffer::Retro3DSpriteBuffer, sprite::Retro3DSprite)
    next_index = Int(buffer.count) + 1
    if next_index > length(buffer.sprites)
        throw(ArgumentError("Retro3DSpriteBuffer is full; increase max_sprites when constructing the renderer"))
    end
    @inbounds buffer.sprites[next_index] = sprite
    buffer.count = Int32(next_index)
    return next_index
end

function clear_sprites!(buffer::Retro3DSpriteBuffer)
    buffer.count = 0
    return nothing
end
