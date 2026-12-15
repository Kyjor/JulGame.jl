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

    @noinline function host_axis_x()::Float64
        ccall((:axis_x, "julgame"), Float64, ())
    end

    @noinline function host_axis_y()::Float64
        ccall((:axis_y, "julgame"), Float64, ())
    end

    @noinline function host_pointer_x()::Float64
        ccall((:pointer_x, "julgame"), Float64, ())
    end

    @noinline function host_pointer_y()::Float64
        ccall((:pointer_y, "julgame"), Float64, ())
    end

    @noinline function host_pointer_down()::Int32
        ccall((:pointer_down, "julgame"), Int32, ())
    end

    """Copy `pixels` into the wasm linear memory. The WasmTarget extension overlays this during compile."""
    function stage_pixels!(pixels::Vector{UInt8}, n::Int32)
        return nothing
    end

    const FB = UInt8[]
    const FB_W = Ref(Int32(0))
    const FB_H = Ref(Int32(0))
    const ACTOR_X = Ref(48.0)
    const ACTOR_Y = Ref(96.0)
    const LAST_T = Ref(0.0)
    const WEB_NOW = Ref(UInt32(0))

    struct RgbaImage
        width::Int32
        height::Int32
        pixels::Vector{UInt8}
    end

    const IMAGES = Dict{String, RgbaImage}()

    function builtin_sprite()::Vector{UInt8}
        pixels = zeros(UInt8, 16 * 16 * 4)
        for y in 0:15, x in 0:15
            i = (y * 16 + x) * 4 + 1
            edge = x == 0 || y == 0 || x == 15 || y == 15
            body = x >= 2 && x <= 13 && y >= 2 && y <= 13
            eye = (x == 5 || x == 10) && (y == 5 || y == 6)
            pixels[i] = edge ? 0x3a : body ? 0xe8 : 0x00
            pixels[i + 1] = edge ? 0x2a : body ? 0xc4 : 0x00
            pixels[i + 2] = edge ? 0x22 : body ? 0x4a : 0x00
            pixels[i + 3] = (edge || body) ? 0xff : 0x00
            if eye
                pixels[i] = 0x1a
                pixels[i + 1] = 0x14
                pixels[i + 2] = 0x10
                pixels[i + 3] = 0xff
            end
        end
        return pixels
    end

    const BUILTIN = builtin_sprite()

    function ensure!(w::Int32, h::Int32)
        n = Int(w) * Int(h) * 4
        if FB_W[] == w && FB_H[] == h && length(FB) == n
            return nothing
        end
        FB_W[] = w
        FB_H[] = h
        resize!(FB, n)
        return nothing
    end

    function clear!(r::UInt8, g::UInt8, b::UInt8, a::UInt8)
        n = length(FB)
        i = 1
        while i + 3 <= n
            FB[i] = r
            FB[i + 1] = g
            FB[i + 2] = b
            FB[i + 3] = a
            i += 4
        end
        return nothing
    end

    function fill_rect!(x::Int32, y::Int32, w::Int32, h::Int32, r::UInt8, g::UInt8, b::UInt8, a::UInt8)
        dst_w = FB_W[]
        dst_h = FB_H[]
        x1 = max(x, Int32(0))
        y1 = max(y, Int32(0))
        x2 = min(x + w, dst_w)
        y2 = min(y + h, dst_h)
        yy = y1
        while yy < y2
            xx = x1
            while xx < x2
                i = (Int(yy) * Int(dst_w) + Int(xx)) * 4 + 1
                FB[i] = r
                FB[i + 1] = g
                FB[i + 2] = b
                FB[i + 3] = a
                xx += Int32(1)
            end
            yy += Int32(1)
        end
        return nothing
    end

    function blit!(src::Vector{UInt8}, src_w::Int32, src_h::Int32, x::Int32, y::Int32, w::Int32, h::Int32, flip::Bool)
        dst_w = FB_W[]
        dst_h = FB_H[]
        (w <= 0 || h <= 0 || src_w <= 0 || src_h <= 0) && return nothing
        yy = Int32(0)
        while yy < h
            sy = Int32((Int(yy) * Int(src_h)) ÷ Int(h))
            dy = y + yy
            if dy >= 0 && dy < dst_h
                xx = Int32(0)
                while xx < w
                    sx = Int32((Int(xx) * Int(src_w)) ÷ Int(w))
                    flip && (sx = src_w - Int32(1) - sx)
                    dx = x + xx
                    if dx >= 0 && dx < dst_w
                        si = (Int(sy) * Int(src_w) + Int(sx)) * 4 + 1
                        if src[si + 3] != 0x00
                            di = (Int(dy) * Int(dst_w) + Int(dx)) * 4 + 1
                            FB[di] = src[si]
                            FB[di + 1] = src[si + 1]
                            FB[di + 2] = src[si + 2]
                            FB[di + 3] = src[si + 3]
                        end
                    end
                    xx += Int32(1)
                end
            end
            yy += Int32(1)
        end
        return nothing
    end

    function draw_sprite(sprite, camera)
        position = sprite.parent.transform.position
        scale = sprite.parent.transform.scale
        S = camera === nothing ? Float64(JulGame.SCALE_UNITS) : Float64(JulGame.pixels_per_world_unit(camera))
        camx = camera === nothing ? 0.0 : Float64(camera.position.x + camera.offset.x)
        camy = camera === nothing ? 0.0 : Float64(camera.position.y + camera.offset.y)
        x = Int32(round((Float64(position.x) + Float64(sprite.offset.x) - camx) * S))
        y = Int32(round((Float64(position.y) + Float64(sprite.offset.y) - camy) * S))
        w = Int32(max(1, round(Float64(sprite.size.x) * Float64(scale.x) * S / 64.0)))
        h = Int32(max(1, round(Float64(sprite.size.y) * Float64(scale.y) * S / 64.0)))
        image = get(IMAGES, sprite.imagePath, nothing)
        if image === nothing
            blit!(BUILTIN, Int32(16), Int32(16), x, y, w, h, sprite.isFlipped)
        else
            blit!(image.pixels, image.width, image.height, x, y, w, h, sprite.isFlipped)
        end
        sprite.lastRenderedScreenPosition = Math.Vector2f(Float64(x), Float64(y))
        sprite.lastRenderedScreenSize = Math.Vector2f(Float64(w), Float64(h))
        return nothing
    end

    function draw_shape(shape, camera)
        position = shape.isWorldEntity ? shape.parent.transform.position : shape.position
        scale = shape.parent.transform.scale
        S = (shape.isWorldEntity && camera !== nothing) ? Float64(JulGame.pixels_per_world_unit(camera)) : Float64(JulGame.SCALE_UNITS)
        camx = shape.isWorldEntity && camera !== nothing ? Float64(camera.position.x + camera.offset.x) : 0.0
        camy = shape.isWorldEntity && camera !== nothing ? Float64(camera.position.y + camera.offset.y) : 0.0
        x = Int32(round((Float64(position.x) + Float64(shape.offset.x) - camx) * S))
        y = Int32(round((Float64(position.y) + Float64(shape.offset.y) - camy) * S))
        w = Int32(max(1, round(Float64(scale.x) * S)))
        h = Int32(max(1, round(Float64(scale.y) * S)))
        r = UInt8(clamp(round(Int, shape.color.x), 0, 255))
        g = UInt8(clamp(round(Int, shape.color.y), 0, 255))
        b = UInt8(clamp(round(Int, shape.color.z), 0, 255))
        a = UInt8(clamp(shape.alpha, 0, 255))
        fill_rect!(x, y, w, h, r, g, b, a)
        return nothing
    end

    function present!()
        n = Int32(length(FB))
        stage_pixels!(FB, n)
        host_present(FB_W[], FB_H[], n)
        return nothing
    end

    function web_frame(t_ms::Float64)::Int32
        JulGame.is_wasm_target() || return Int32(0)
        width = Int32(320)
        height = Int32(180)
        ensure!(width, height)
        WEB_NOW[] = UInt32(mod(t_ms, Float64(typemax(UInt32))))
        dt = t_ms - LAST_T[]
        LAST_T[] = t_ms
        if dt <= 0.0 || dt > 100.0
            dt = 16.0
        end
        ACTOR_X[] = clamp(ACTOR_X[] + host_axis_x() * dt * 0.12, 0.0, 304.0)
        ACTOR_Y[] = clamp(ACTOR_Y[] + host_axis_y() * dt * 0.12, 0.0, 164.0)
        clear!(0x14, 0x12, 0x18, 0xff)
        fill_rect!(Int32(0), Int32(140), width, Int32(40), 0x2a, 0x24, 0x1c, 0xff)
        blit!(BUILTIN, Int32(16), Int32(16), Int32(round(ACTOR_X[])), Int32(round(ACTOR_Y[])), Int32(16), Int32(16), false)
        if host_pointer_down() != 0
            px = Int32(round(host_pointer_x()))
            py = Int32(round(host_pointer_y()))
            fill_rect!(px - Int32(2), py - Int32(2), Int32(4), Int32(4), 0xff, 0xcc, 0x44, 0xff)
        end
        present!()
        return Int32(0)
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
        JulGame.is_wasm_target() && return WEB_NOW[]
        return SDL2.SDL_GetTicks()
    end

    function performance_counter()::UInt64
        JulGame.is_wasm_target() && return UInt64(WEB_NOW[])
        return SDL2.SDL_GetPerformanceCounter()
    end

    function performance_frequency()::UInt64
        JulGame.is_wasm_target() && return UInt64(1000)
        return SDL2.SDL_GetPerformanceFrequency()
    end

    function render_clear()
        JulGame.is_wasm_target() && return clear!(0x00, 0x00, 0x00, 0xff)
        SDL2.SDL_RenderClear(JulGame.Renderer::Ptr{SDL2.SDL_Renderer})
        return nothing
    end

    function render_present(fps_manager)
        JulGame.is_wasm_target() && return present!()
        SDL2.SDL_RenderPresent(JulGame.Renderer::Ptr{SDL2.SDL_Renderer})
        SDL2.SDL_framerateDelay(fps_manager)
        return nothing
    end
end
