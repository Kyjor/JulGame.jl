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

    # kind 1: text file. kind 2: RGBA image with an 8-byte width/height header.
    # The path is staged at byte 0. The host writes the payload at byte 1048576.
    @noinline function host_fetch(kind::Int32, path_len::Int32)::Int32
        ccall((:fetch, "julgame"), Int32, (Int32, Int32), kind, path_len)
    end

    # kind 9: a diagnostic string staged at byte 0. The host logs it and returns 0.
    function host_log(message::String)
        raw = Vector{UInt8}(codeunits(message))
        n = length(raw)
        n > 2000 && (n = 2000)
        stage_pixels!(raw, Int32(n))
        host_fetch(Int32(9), Int32(n))
        return nothing
    end

    """Copy `pixels` into the wasm linear memory. The WasmTarget extension overlays this during compile."""
    function stage_pixels!(pixels::Vector{UInt8}, n::Int32)
        return nothing
    end

    function unstage_at!(dest::Vector{UInt8}, offset::Int32, n::Int32)
        return nothing
    end

    const PAYLOAD = Int32(1048576)
    const PLAYING = Ref(false)

    function read_bytes(path::String)::Vector{UInt8}
        @static if JulGame.WASM_BUILD
            raw = Vector{UInt8}(codeunits(path))
            stage_pixels!(raw, Int32(length(raw)))
            n = host_fetch(Int32(1), Int32(length(raw)))
            n <= 0 && return UInt8[]
            out = Vector{UInt8}(undef, n)
            unstage_at!(out, PAYLOAD, Int32(n))
            return out
        else
            return Vector{UInt8}(read(path))
        end
    end

    function load_rgba(path::String)
        raw = Vector{UInt8}(codeunits(path))
        stage_pixels!(raw, Int32(length(raw)))
        n = host_fetch(Int32(2), Int32(length(raw)))
        n <= 8 && return nothing
        header = Vector{UInt8}(undef, 8)
        unstage_at!(header, PAYLOAD, Int32(8))
        width = Int32(header[1]) | (Int32(header[2]) << 8) | (Int32(header[3]) << 16) | (Int32(header[4]) << 24)
        height = Int32(header[5]) | (Int32(header[6]) << 8) | (Int32(header[7]) << 16) | (Int32(header[8]) << 24)
        (width <= 0 || height <= 0) && return nothing
        count = Int(n) - 8
        pixels = Vector{UInt8}(undef, count)
        unstage_at!(pixels, PAYLOAD + Int32(8), Int32(count))
        host_log("rgba " * string(width) * "x" * string(height))
        return RgbaImage(width, height, pixels)
    end

    function store_image!(name::String, image)
        IMAGES[name] = image
        return nothing
    end

    function glyph_rows(c::Char)::NTuple{7, UInt8}
        upper = uppercase(c)
        haskey(GLYPHS, upper) && return GLYPHS[upper]
        code = UInt8(UInt(c) & 0x7f)
        return (
            UInt8(0x1f),
            UInt8((code * 3) & 0x1f),
            UInt8((code * 5) & 0x1f),
            UInt8((code * 7) & 0x1f),
            UInt8((code * 11) & 0x1f),
            UInt8((code * 13) & 0x1f),
            UInt8(0x1f),
        )
    end

    const GLYPHS = Dict{Char, NTuple{7, UInt8}}(
        ' ' => (0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00),
        '-' => (0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00),
        '.' => (0x00, 0x00, 0x00, 0x00, 0x00, 0x0c, 0x0c),
        '0' => (0x0e, 0x11, 0x13, 0x15, 0x19, 0x11, 0x0e),
        '1' => (0x04, 0x0c, 0x04, 0x04, 0x04, 0x04, 0x0e),
        '2' => (0x0e, 0x11, 0x01, 0x06, 0x08, 0x10, 0x1f),
        '3' => (0x0e, 0x11, 0x01, 0x06, 0x01, 0x11, 0x0e),
        '4' => (0x02, 0x06, 0x0a, 0x12, 0x1f, 0x02, 0x02),
        '5' => (0x1f, 0x10, 0x1e, 0x01, 0x01, 0x11, 0x0e),
        '6' => (0x06, 0x08, 0x10, 0x1e, 0x11, 0x11, 0x0e),
        '7' => (0x1f, 0x01, 0x02, 0x04, 0x08, 0x08, 0x08),
        '8' => (0x0e, 0x11, 0x11, 0x0e, 0x11, 0x11, 0x0e),
        '9' => (0x0e, 0x11, 0x11, 0x0f, 0x01, 0x02, 0x0c),
        'A' => (0x0e, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11),
        'B' => (0x1e, 0x11, 0x11, 0x1e, 0x11, 0x11, 0x1e),
        'C' => (0x0e, 0x11, 0x10, 0x10, 0x10, 0x11, 0x0e),
        'D' => (0x1e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x1e),
        'E' => (0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x1f),
        'F' => (0x1f, 0x10, 0x10, 0x1e, 0x10, 0x10, 0x10),
        'G' => (0x0e, 0x11, 0x10, 0x17, 0x11, 0x11, 0x0f),
        'H' => (0x11, 0x11, 0x11, 0x1f, 0x11, 0x11, 0x11),
        'I' => (0x0e, 0x04, 0x04, 0x04, 0x04, 0x04, 0x0e),
        'J' => (0x01, 0x01, 0x01, 0x01, 0x11, 0x11, 0x0e),
        'K' => (0x11, 0x12, 0x14, 0x18, 0x14, 0x12, 0x11),
        'L' => (0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x1f),
        'M' => (0x11, 0x1b, 0x15, 0x11, 0x11, 0x11, 0x11),
        'N' => (0x11, 0x19, 0x15, 0x13, 0x11, 0x11, 0x11),
        'O' => (0x0e, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e),
        'P' => (0x1e, 0x11, 0x11, 0x1e, 0x10, 0x10, 0x10),
        'R' => (0x1e, 0x11, 0x11, 0x1e, 0x14, 0x12, 0x11),
        'S' => (0x0e, 0x11, 0x10, 0x0e, 0x01, 0x11, 0x0e),
        'T' => (0x1f, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04),
        'U' => (0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x0e),
        'V' => (0x11, 0x11, 0x11, 0x11, 0x11, 0x0a, 0x04),
        'W' => (0x11, 0x11, 0x11, 0x15, 0x15, 0x1b, 0x11),
        'X' => (0x11, 0x11, 0x0a, 0x04, 0x0a, 0x11, 0x11),
        'Y' => (0x11, 0x11, 0x0a, 0x04, 0x04, 0x04, 0x04),
        'Z' => (0x1f, 0x01, 0x02, 0x04, 0x08, 0x10, 0x1f),
    )

    function draw_text!(text::String, position, font_size::Int, color::NTuple{4, Int})
        scale = Int32(max(1, font_size ÷ 8))
        x = Int32(round(Float64(position.x)))
        y = Int32(round(Float64(position.y)))
        r = UInt8(clamp(color[1], 0, 255))
        g = UInt8(clamp(color[2], 0, 255))
        b = UInt8(clamp(color[3], 0, 255))
        a = UInt8(clamp(color[4], 0, 255))
        cursor = x
        for c in text
            rows = glyph_rows(c)
            for row in 1:7
                bits = rows[row]
                for col in 0:4
                    if (Int(bits) >> (4 - col)) & 1 == 1
                        fill_rect!(cursor + Int32(col) * scale, y + Int32(row - 1) * scale, scale, scale, r, g, b, a)
                    end
                end
            end
            cursor += Int32(6) * scale
        end
        return nothing
    end

    function draw_panel!(position, size, color::NTuple{4, Int})
        fill_rect!(
            Int32(round(Float64(position.x))),
            Int32(round(Float64(position.y))),
            Int32(max(1, round(Float64(size.x)))),
            Int32(max(1, round(Float64(size.y)))),
            UInt8(clamp(color[1], 0, 255)),
            UInt8(clamp(color[2], 0, 255)),
            UInt8(clamp(color[3], 0, 255)),
            UInt8(clamp(color[4], 0, 255)),
        )
        return nothing
    end

    function screen_px(value)::Int32
        f = Float64(value)
        isfinite(f) || return Int32(0)
        return Int32(round(clamp(f, -1000000.0, 1000000.0)))
    end

    function draw_ui_image!(name::String, position, size)
        image = get(IMAGES, name, nothing)
        image isa RgbaImage || return nothing
        blit!(
            image.pixels, image.width, image.height,
            screen_px(position.x), screen_px(position.y),
            max(Int32(1), screen_px(size.x)), max(Int32(1), screen_px(size.y)),
            false,
        )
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
            dy = Int(y) + Int(yy)
            if dy >= 0 && dy < Int(dst_h)
                xx = Int32(0)
                while xx < w
                    sx = Int32((Int(xx) * Int(src_w)) ÷ Int(w))
                    flip && (sx = src_w - Int32(1) - sx)
                    dx = Int(x) + Int(xx)
                    if dx >= 0 && dx < Int(dst_w) && sx >= 0 && sy >= 0
                        si = (Int(sy) * Int(src_w) + Int(sx)) * 4 + 1
                        if si >= 1 && si + 3 <= length(src) && src[si + 3] != 0x00
                            di = (dy * Int(dst_w) + dx) * 4 + 1
                            if di >= 1 && di + 3 <= length(FB)
                                FB[di] = src[si]
                                FB[di + 1] = src[si + 1]
                                FB[di + 2] = src[si + 2]
                                FB[di + 3] = src[si + 3]
                            end
                        end
                    end
                    xx += Int32(1)
                end
            end
            yy += Int32(1)
        end
        return nothing
    end

    function paint_sprite_image(image::RgbaImage, x::Int32, y::Int32, w::Int32, h::Int32, flip::Bool)
        blit!(getfield(image, :pixels), getfield(image, :width), getfield(image, :height), x, y, w, h, flip)
        return nothing
    end

    function draw_sprite(sprite, camera)
        position = sprite.parent.transform.position
        scale = sprite.parent.transform.scale
        S = camera === nothing ? Float64(JulGame.SCALE_UNITS) : Float64(JulGame.pixels_per_world_unit(camera))
        camx = camera === nothing ? 0.0 : Float64(camera.position.x + camera.offset.x) * S
        camy = camera === nothing ? 0.0 : Float64(camera.position.y + camera.offset.y) * S
        ax = (Float64(position.x) + Float64(sprite.offset.x)) * S - camx
        ay = (Float64(position.y) + Float64(sprite.offset.y)) * S - camy
        ppu = sprite.pixelsPerUnit
        scale_div = ppu == 0 ? 64.0 : Float64(ppu)
        sw = Float64(sprite.size.x) * Float64(scale.x) * S / scale_div
        sh = Float64(sprite.size.y) * Float64(scale.y) * S / scale_div
        anchor = sprite.anchor
        if anchor == :center || anchor == :top || anchor == :bottom
            ax -= (sw - S * Float64(scale.x)) / 2
        elseif anchor == :right || anchor == :topright || anchor == :bottomright
            ax -= sw - S * Float64(scale.x)
        end
        if anchor == :center || anchor == :left || anchor == :right
            ay -= (sh - S * Float64(scale.y)) / 2
        elseif anchor == :bottom || anchor == :bottomleft || anchor == :bottomright
            ay -= sh - S * Float64(scale.y)
        end
        x = screen_px(ax)
        y = screen_px(ay)
        w = max(Int32(1), screen_px(sw))
        h = max(Int32(1), screen_px(sh))
        image = get(IMAGES, sprite.imagePath, nothing)
        if image isa RgbaImage
            paint_sprite_image(image::RgbaImage, x, y, w, h, sprite.isFlipped)
        else
            blit!(BUILTIN, Int32(16), Int32(16), x, y, w, h, sprite.isFlipped)
        end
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
        WEB_NOW[] = UInt32(trunc(mod(t_ms, Float64(typemax(UInt32)))))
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
        @static if JulGame.WASM_BUILD
            return host_halt_channel(c)
        else
            SDL2.Mix_HaltChannel(c)
            return nothing
        end
    end

    function halt_music()
        @static if JulGame.WASM_BUILD
            return host_halt_music()
        else
            SDL2.Mix_HaltMusic()
            return nothing
        end
    end

    function init_backend()
        @static if JulGame.WASM_BUILD
            return nothing
        else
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
    end

    function ticks_ms()::UInt32
        @static if JulGame.WASM_BUILD
            return WEB_NOW[]
        else
            return SDL2.SDL_GetTicks()
        end
    end

    function performance_counter()::UInt64
        @static if JulGame.WASM_BUILD
            return UInt64(WEB_NOW[])
        else
            return SDL2.SDL_GetPerformanceCounter()
        end
    end

    function performance_frequency()::UInt64
        @static if JulGame.WASM_BUILD
            return UInt64(1000)
        else
            return SDL2.SDL_GetPerformanceFrequency()
        end
    end

    function render_clear()
        @static if JulGame.WASM_BUILD
            return clear!(0x00, 0x00, 0x00, 0xff)
        else
            SDL2.SDL_RenderClear(JulGame.Renderer::Ptr{SDL2.SDL_Renderer})
            return nothing
        end
    end

    function render_present(fps_manager)
        @static if JulGame.WASM_BUILD
            return present!()
        else
            SDL2.SDL_RenderPresent(JulGame.Renderer::Ptr{SDL2.SDL_Renderer})
            SDL2.SDL_framerateDelay(fps_manager)
            return nothing
        end
    end

    function web_play(t_ms::Float64)::Int32
        JulGame.is_wasm_target() || return Int32(0)
        if !PLAYING[]
            PLAYING[] = true
            try
                JulGame.set_base_path!("Battler")
                scene = JulGame.SceneBuilderModule.Scene("title_scene.json", "Battler", "Web")
                JulGame.SceneBuilderModule.load_and_prepare_scene(scene; windowName = "Necro-Matcher")
                host_log("loaded")
            catch e
                JulGame.log_exception("web load", e)
            end
        end
        WEB_NOW[] = UInt32(trunc(mod(t_ms, Float64(typemax(UInt32)))))
        ensure!(Int32(1920), Int32(1080))
        clear!(0x14, 0x12, 0x18, 0xff)
        try
            main = JulGame.main_loop()
            JulGame.MainLoopModule.game_loop(main)
            host_log("framed")
        catch e
            JulGame.log_exception("web frame", e)
        end
        fill_rect!(Int32(8), Int32(8), Int32(24), Int32(24), 0xff, 0x22, 0x22, 0xff)
        present!()
        return Int32(0)
    end
end
