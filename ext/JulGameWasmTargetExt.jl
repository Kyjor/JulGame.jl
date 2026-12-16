module JulGameWasmTargetExt

using JulGame
using WasmTarget

# Used only by WasmTarget.compile. Native Julia keeps PlatformModule.stage_pixels!, which does not touch linear memory.
WasmTarget.@wasm_overlay @noinline function JulGame.PlatformModule.stage_pixels!(pixels::Vector{UInt8}, n::Int32)
    WasmTarget.linear_mem_ensure!(n)
    WasmTarget.linear_mem_copy_u8!(Int32(0), pixels, n)
    return nothing
end

WasmTarget.@wasm_overlay @noinline function JulGame.PlatformModule.unstage_at!(dest::Vector{UInt8}, offset::Int32, n::Int32)
    i = Int32(0)
    while i < n
        dest[Int(i) + 1] = WasmTarget.linear_mem_load_u8(offset + i)
        i += Int32(1)
    end
    return nothing
end

end
