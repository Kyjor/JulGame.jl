module PlatformModule
    using ..JulGame

    export halt_channel, web_frame

    # Browser imports. WasmTarget lowers a @noinline ccall into a "julgame" import.
    # Desktop never calls these. The web preference deletes the SDL branch instead.

    @noinline function host_present(width::Int32, height::Int32, nbytes::Int32)::Nothing
        ccall((:present, "julgame"), Cvoid, (Int32, Int32, Int32), width, height, nbytes)
        return nothing
    end

    @noinline function host_halt_channel(channel::Int32)::Nothing
        ccall((:halt_channel, "julgame"), Cvoid, (Int32,), channel)
        return nothing
    end

    @noinline function host_halt_music()::Nothing
        ccall((:halt_music, "julgame"), Cvoid, ())
        return nothing
    end

    """Copy `pixels` into the wasm linear memory. The WasmTarget extension overlays this during compile."""
    function stage_pixels!(pixels::Vector{UInt8}, n::Int32)
        return nothing
    end

    function halt_channel(channel::Integer)
        c = Int32(channel)
        JulGame.is_wasm_target() && return host_halt_channel(c)
        SDL2.Mix_HaltChannel(c)
        return nothing
    end

    function halt_music()
        JulGame.is_wasm_target() && return host_halt_music()
        SDL2.Mix_HaltMusic()
        return nothing
    end

    """One presented frame. Desktop returns immediately. The web build fills an RGBA buffer and asks the page to draw it."""
    function web_frame(t_ms::Float64)::Int32
        JulGame.is_wasm_target() || return Int32(0)
        width = Int32(320)
        height = Int32(180)
        pixels = Vector{UInt8}(undef, Int(width) * Int(height) * 4)
        fill_frame!(pixels, t_ms)
        n = Int32(length(pixels))
        stage_pixels!(pixels, n)
        host_present(width, height, n)
        return Int32(0)
    end

    function fill_frame!(pixels::Vector{UInt8}, t_ms::Float64)
        shift = UInt8(mod(t_ms, 256.0))
        n = length(pixels)
        i = 1
        while i + 3 <= n
            pixels[i] = shift
            pixels[i + 1] = 0x20
            pixels[i + 2] = 0x30
            pixels[i + 3] = 0xff
            i += 4
        end
        return nothing
    end

    function init_backend()
        JulGame.is_wasm_target() && return
        if SDL2.SDL_Init(SDL2.SDL_INIT_EVERYTHING) != 0
            @error "Failed to initialize SDL, $(unsafe_string(SDL2.SDL_GetError()))"
        end
        if SDL2.TTF_Init() != 0
            @error "Failed to initialize TTF, $(unsafe_string(SDL2.SDL_GetError()))"
        end
        if SDL2.Mix_OpenAudio(22050, SDL2.MIX_DEFAULT_FORMAT, 2, 1024) != 0
            @error "Failed to open audio, $(unsafe_string(SDL2.SDL_GetError()))"
        end
        SDL2.SDL_ClearError()
        return nothing
    end

    function ticks_ms()::UInt32
        JulGame.is_wasm_target() && return UInt32(0)
        return SDL2.SDL_GetTicks()
    end

    function performance_counter()::UInt64
        JulGame.is_wasm_target() && return UInt64(0)
        return SDL2.SDL_GetPerformanceCounter()
    end

    function performance_frequency()::UInt64
        JulGame.is_wasm_target() && return UInt64(1)
        return SDL2.SDL_GetPerformanceFrequency()
    end

    function render_clear()
        JulGame.is_wasm_target() && return
        SDL2.SDL_RenderClear(JulGame.Renderer::Ptr{SDL2.SDL_Renderer})
        return nothing
    end

    function render_present(fps_manager)
        JulGame.is_wasm_target() && return
        SDL2.SDL_RenderPresent(JulGame.Renderer::Ptr{SDL2.SDL_Renderer})
        SDL2.SDL_framerateDelay(fps_manager)
        return nothing
    end
end
