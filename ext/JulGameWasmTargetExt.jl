module JulGameWasmTargetExt

using JulGame
using WasmTarget

# Used only by WasmTarget.compile. Native Julia keeps PlatformModule.stage_pixels!, which does not touch linear memory.
WasmTarget.@wasm_overlay @noinline function JulGame.PlatformModule.stage_pixels!(pixels::Vector{UInt8}, n::Int32)
    WasmTarget.linear_mem_ensure!(n)
    WasmTarget.linear_mem_copy_u8!(Int32(0), pixels, n)
    return nothing
end

end
