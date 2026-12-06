struct Retro3DMap
    width::Int32
    height::Int32
    cells::Vector{UInt8}

    function Retro3DMap(width::Integer, height::Integer, cells::Vector{UInt8})
        if width <= 0 || height <= 0 || width > typemax(Int32) || height > typemax(Int32)
            throw(ArgumentError("Retro3DMap dimensions must be positive Int32 values"))
        end

        cell_count = try
            Base.checked_mul(Int(width), Int(height))
        catch
            throw(ArgumentError("Retro3DMap dimensions overflow addressable storage"))
        end
        if length(cells) != cell_count
            throw(ArgumentError("Retro3DMap requires width * height cells"))
        end

        return new(Int32(width), Int32(height), cells)
    end
end

Retro3DMap(width::Integer, height::Integer, cells::AbstractVector{UInt8}) =
    Retro3DMap(width, height, Vector{UInt8}(cells))

@inline function map_in_bounds(map::Retro3DMap, x::Integer, y::Integer)::Bool
    return 1 <= x <= map.width && 1 <= y <= map.height
end

"""Return a one-based map cell, or zero for coordinates outside the map."""
@inline function tile_at(map::Retro3DMap, x::Integer, y::Integer)::UInt8
    map_in_bounds(map, x, y) || return 0x00
    return @inbounds map.cells[(Int(y) - 1) * Int(map.width) + Int(x)]
end

@inline function _world_tile(map::Retro3DMap, x::Int32, y::Int32)::UInt8
    if x < 0 || y < 0 || x >= map.width || y >= map.height
        return 0x01
    end
    return @inbounds map.cells[Int(y) * Int(map.width) + Int(x) + 1]
end
