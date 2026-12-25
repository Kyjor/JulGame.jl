module WindowManagerModule
    using ..JulGame
    export WindowManager
    
    """
        WindowManager

    Handles the creation, management, and destruction of the game window.
    """
    mutable struct WindowManager
        window::Ptr{SDL2.SDL_Window}
        windowName::String
        windowSize::Math.Vector2
        screenSize::Math.Vector2
        isWindowFocused::Bool
        isFullscreen::Bool
        isResizable::Bool
        isBorderless::Bool
        isVsyncEnabled::Bool
        displayMode::SDL2.SDL_DisplayMode
        renderScale::Math.Vector2f
        targetFrameRate::Int
        allowHighDPI::Bool
        position::Math.Vector2
        fpsManager::Base.RefValue{SDL2.LibSDL2.FPSmanager}
        baseResolution::Math.Vector2
        windowedMonitor::NTuple{4, Int}

        function WindowManager()
            this = new()
            
            this.window = C_NULL
            this.windowName = ""
            this.windowSize = Math.Vector2(0, 0)
            this.screenSize = Math.Vector2(0, 0)
            this.isWindowFocused = false
            this.isFullscreen = false
            this.isResizable = false
            this.isBorderless = false
            this.isVsyncEnabled = false
            this.renderScale = Math.Vector2f(1.0, 1.0)
            this.targetFrameRate = 60
            this.allowHighDPI = false
            this.position = Math.Vector2(SDL2.SDL_WINDOWPOS_CENTERED, SDL2.SDL_WINDOWPOS_CENTERED)
            this.fpsManager = Ref(SDL2.LibSDL2.FPSmanager(UInt32(0), Cfloat(0.0), UInt32(0), UInt32(0), UInt32(0)))
            SDL2.SDL_initFramerate(this.fpsManager)
			SDL2.SDL_setFramerate(this.fpsManager, UInt32(this.targetFrameRate))
            this.baseResolution = Math.Vector2(1280, 720)
            this.windowedMonitor = (0, 0, 0, 0)
            
            return this
        end
    end

    """
        create_window(this::WindowManager, windowName::String, size::Math.Vector2, isFullscreen::Bool=false, isResizable::Bool=false)

    Creates and initializes the game window with the specified parameters.
    """
    function create_window(this::WindowManager, windowName::String, size::Math.Vector2, isFullscreen::Bool=false, isResizable::Bool=false)
        @debug "Creating window"
        this.windowName = windowName
        this.windowSize = size
        this.screenSize = size
        this.isFullscreen = isFullscreen
        this.isResizable = isResizable

        # Determine window flags based on settings
        flags = SDL2.SDL_WINDOW_SHOWN
        if isResizable
            flags |= SDL2.SDL_WINDOW_RESIZABLE
        end
        if isFullscreen
            flags |= SDL2.SDL_WINDOW_FULLSCREEN_DESKTOP
        end
        if this.isBorderless
            flags |= SDL2.SDL_WINDOW_BORDERLESS
        end
        if this.allowHighDPI
            flags |= SDL2.SDL_WINDOW_ALLOW_HIGHDPI
        end

        # SDL on X11 can report both monitors as one desktop. Center on a real
        # monitor so the window does not open across the gap between screens.
        monitor = primary_monitor()
        this.windowedMonitor = monitor
        if !isFullscreen
            fitted = fit_windowed_size(Int(this.screenSize.x), Int(this.screenSize.y), monitor)
            this.screenSize = Math.Vector2(fitted[1], fitted[2])
            this.windowSize = this.screenSize
            this.position = centered_position(monitor, fitted[1], fitted[2])
        end

        # Create the window
        this.window = SDL2.SDL_CreateWindow(
            this.windowName, 
            this.position.x, 
            this.position.y, 
            this.screenSize.x, 
            this.screenSize.y, 
            flags
        )
        
        if this.window == C_NULL
            @error "Failed to create window with name $(this.windowName), size $(this.screenSize), flags $(flags), $(unsafe_string(SDL2.SDL_GetError()))"
            return false
        end

        # Get and store the current display mode
        display_index = SDL2.SDL_GetWindowDisplayIndex(this.window)
        current_mode = Ref{SDL2.SDL_DisplayMode}()
        if SDL2.SDL_GetCurrentDisplayMode(display_index, current_mode) == 0
            this.displayMode = current_mode[]
        else
            @warn "Failed to get current display mode: $(unsafe_string(SDL2.SDL_GetError()))"
        end
        
        return true
    end

    function create_window(windowName::String, size::Math.Vector2, isFullscreen::Bool=false, isResizable::Bool=false)
        return create_window(JulGame.main_loop().windowManager, windowName, size, isFullscreen, isResizable)
    end

    """
        resize_window(this::WindowManager, width::Int, height::Int)

    Resizes the window to the specified dimensions.
    """
    function resize_window(this::WindowManager, width::Int, height::Int)
        if this.window == C_NULL
            @error "Cannot resize window: Window has not been created"
            return
        end
        
        monitor = this.isFullscreen ? this.windowedMonitor : monitor_for_window(this)
        monitor[3] <= 0 && (monitor = primary_monitor())
        fitted = fit_windowed_size(width, height, monitor)
        this.windowSize = Math.Vector2(fitted[1], fitted[2])
        this.windowedMonitor = monitor
        if this.isFullscreen
            # Keep the fullscreen window alone. The chosen size is restored on exit.
            return
        end
        SDL2.SDL_SetWindowSize(this.window, Math.TypeConversions.safe_int32_convert(fitted[1]), Math.TypeConversions.safe_int32_convert(fitted[2]))
        center_window_on_monitor(this, monitor)
    end

    """Clamp a windowed size to one monitor so it cannot spill onto the next screen."""
    function fit_windowed_size(width::Integer, height::Integer, monitor::NTuple{4, Int})::Tuple{Int, Int}
        width = Int(width)
        height = Int(height)
        max_w = max(1, monitor[3])
        max_h = max(1, monitor[4])
        return (clamp(width, 1, max_w), clamp(height, 1, max_h))
    end

    function fit_windowed_size(width::Int, height::Int, display_index::Integer)::Tuple{Int, Int}
        monitors = monitor_rects()
        if 1 <= display_index + 1 <= length(monitors)
            return fit_windowed_size(width, height, monitors[display_index + 1])
        end
        return fit_windowed_size(width, height, primary_monitor())
    end

    function centered_position(monitor::NTuple{4, Int}, width::Integer, height::Integer)::Math.Vector2
        width = Int(width)
        height = Int(height)
        x = monitor[1] + max(0, (monitor[3] - width) ÷ 2)
        y = monitor[2] + max(0, (monitor[4] - height) ÷ 2)
        return Math.Vector2(x, y)
    end

    function center_window_on_monitor(this::WindowManager, monitor::NTuple{4, Int})
        pos = centered_position(monitor, Int(this.windowSize.x), Int(this.windowSize.y))
        SDL2.SDL_SetWindowPosition(this.window, Int32(pos.x), Int32(pos.y))
        this.position = pos
        this.windowedMonitor = monitor
    end

    function center_window_on_display(this::WindowManager, display_index::Integer)
        monitors = monitor_rects()
        monitor = (1 <= display_index + 1 <= length(monitors)) ? monitors[display_index + 1] : primary_monitor()
        center_window_on_monitor(this, monitor)
    end

    """Monitor rectangles as (x, y, w, h). X11 often exposes both screens as one SDL display."""
    function monitor_rects()::Vector{NTuple{4, Int}}
        sdl_rects = NTuple{4, Int}[]
        nd = SDL2.SDL_GetNumVideoDisplays()
        for i in 0:(nd - 1)
            rect = Ref{SDL2.SDL_Rect}()
            if SDL2.SDL_GetDisplayUsableBounds(Int32(i), rect) == 0 || SDL2.SDL_GetDisplayBounds(Int32(i), rect) == 0
                push!(sdl_rects, (Int(rect[].x), Int(rect[].y), Int(rect[].w), Int(rect[].h)))
            end
        end
        length(sdl_rects) > 1 && return sdl_rects

        linux_rects = linux_monitor_rects()
        length(linux_rects) > 1 && return linux_rects
        !isempty(sdl_rects) && return sdl_rects
        !isempty(linux_rects) && return linux_rects
        return [(0, 0, 1280, 720)]
    end

    function linux_monitor_rects()::Vector{NTuple{4, Int}}
        Sys.islinux() || return NTuple{4, Int}[]
        # `read(::Cmd)` is not trim-safe. Trimmed builds use the SDL display bounds.
        JulGame.TRIM_BUILD && return NTuple{4, Int}[]
        try
            out = read(`xrandr --listmonitors`, String)
            rects = NTuple{4, Int}[]
            for line in split(out, '\n')
                matched = match(r"(\d+)/\d+x(\d+)/\d+\+(-?\d+)\+(-?\d+)", line)
                matched === nothing && continue
                push!(rects, (
                    parse(Int, matched.captures[3]),
                    parse(Int, matched.captures[4]),
                    parse(Int, matched.captures[1]),
                    parse(Int, matched.captures[2]),
                ))
            end
            return rects
        catch
            return NTuple{4, Int}[]
        end
    end

    function primary_monitor()::NTuple{4, Int}
        monitors = monitor_rects()
        Sys.islinux() && !JulGame.TRIM_BUILD && try
            out = read(`xrandr --listmonitors`, String)
            for line in split(out, '\n')
                occursin('*', line) || continue
                matched = match(r"(\d+)/\d+x(\d+)/\d+\+(-?\d+)\+(-?\d+)", line)
                matched === nothing && continue
                return (
                    parse(Int, matched.captures[3]),
                    parse(Int, matched.captures[4]),
                    parse(Int, matched.captures[1]),
                    parse(Int, matched.captures[2]),
                )
            end
        catch
        end
        for monitor in monitors
            monitor[1] == 0 && monitor[2] == 0 && return monitor
        end
        return monitors[1]
    end

    function monitor_for_window(this::WindowManager)::NTuple{4, Int}
        monitors = monitor_rects()
        x = Ref{Cint}(0)
        y = Ref{Cint}(0)
        w = Ref{Cint}(0)
        h = Ref{Cint}(0)
        SDL2.SDL_GetWindowPosition(this.window, x, y)
        SDL2.SDL_GetWindowSize(this.window, w, h)
        best = primary_monitor()
        best_overlap = -1
        for monitor in monitors
            overlap_w = min(Int(x[]) + Int(w[]), monitor[1] + monitor[3]) - max(Int(x[]), monitor[1])
            overlap_h = min(Int(y[]) + Int(h[]), monitor[2] + monitor[4]) - max(Int(y[]), monitor[2])
            overlap = max(0, overlap_w) * max(0, overlap_h)
            if overlap > best_overlap
                best_overlap = overlap
                best = monitor
            end
        end
        return best
    end

    function remember_windowed_geometry!(this::WindowManager)
        this.isFullscreen && return
        w = Ref{Cint}(0)
        h = Ref{Cint}(0)
        x = Ref{Cint}(0)
        y = Ref{Cint}(0)
        SDL2.SDL_GetWindowSize(this.window, w, h)
        SDL2.SDL_GetWindowPosition(this.window, x, y)
        if w[] > 0 && h[] > 0
            this.windowSize = Math.Vector2(Int(w[]), Int(h[]))
            this.position = Math.Vector2(Int(x[]), Int(y[]))
        end
        this.windowedMonitor = monitor_for_window(this)
    end

    function restore_windowed_geometry!(this::WindowManager)
        monitor = this.windowedMonitor
        monitor[3] <= 0 && (monitor = monitor_for_window(this))
        fitted = fit_windowed_size(Int(this.windowSize.x), Int(this.windowSize.y), monitor)
        this.windowSize = Math.Vector2(fitted[1], fitted[2])
        SDL2.SDL_SetWindowSize(this.window, Int32(fitted[1]), Int32(fitted[2]))
        center_window_on_monitor(this, monitor)
    end

    function reapply_logical_size!()
        JulGame.MAIN === nothing && return
        scene = JulGame.main_loop().scene
        scene === nothing && return
        camera = scene.camera
        camera === nothing && return
        camera.size.x > 0 && camera.size.y > 0 || return
        JulGame.Renderer == C_NULL && return
        set_logical_size(Int32(camera.size.x), Int32(camera.size.y))
    end

    function resize_window(width::Int, height::Int)
        resize_window(JulGame.main_loop().windowManager, width, height)
    end

    """
        toggle_fullscreen(this::WindowManager)

    Toggles between fullscreen and windowed mode.
    """
    function toggle_fullscreen(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot toggle fullscreen: Window has not been created"
            return
        end
        
        set_fullscreen(this, !this.isFullscreen)
    end

    function toggle_fullscreen()
        toggle_fullscreen(JulGame.main_loop().windowManager)
    end

    """
        set_fullscreen(this::WindowManager, fullscreen::Bool)

    Sets the fullscreen state of the window.
    """
    function set_fullscreen(this::WindowManager, fullscreen::Bool)
        if this.window == C_NULL
            @error "Cannot set fullscreen: Window has not been created"
            return
        end
        
        if fullscreen == this.isFullscreen
            return
        end

        if fullscreen
            remember_windowed_geometry!(this)
            # Put the window fully on one monitor first. A window sitting on the
            # gap between screens otherwise fullscreens onto the wrong display.
            monitor = this.windowedMonitor
            monitor[3] <= 0 && (monitor = monitor_for_window(this))
            center_window_on_monitor(this, monitor)
            SDL2.SDL_SetWindowFullscreen(this.window, SDL2.SDL_WINDOW_FULLSCREEN_DESKTOP)
            this.isFullscreen = true
        else
            SDL2.SDL_SetWindowFullscreen(this.window, 0)
            restore_windowed_geometry!(this)
            SDL2.SDL_PumpEvents()
            this.isFullscreen = false
        end
        SDL2.SDL_PumpEvents()
        reapply_logical_size!()
    end

    function set_fullscreen(fullscreen::Bool)
        set_fullscreen(JulGame.main_loop().windowManager, fullscreen)
    end

    """
        set_borderless_fullscreen(this::WindowManager, enable::Bool)

    Enables or disables borderless fullscreen mode (windowed fullscreen).
    """
    function set_borderless_fullscreen(this::WindowManager, enable::Bool)
        if this.window == C_NULL
            @error "Cannot set borderless fullscreen: Window has not been created"
            return
        end
        
        if enable
            # Save current position and size for restoration later
            x = Ref{Cint}(0)
            y = Ref{Cint}(0)
            SDL2.SDL_GetWindowPosition(this.window, x, y)
            this.position = Math.Vector2(x[], y[])
            
            # Get the display dimensions
            display_index = SDL2.SDL_GetWindowDisplayIndex(this.window)
            mode = Ref{SDL2.SDL_DisplayMode}()
            if SDL2.SDL_GetCurrentDisplayMode(display_index, mode) == 0
                # Go borderless and resize to fill screen
                this.isBorderless = true
                SDL2.SDL_SetWindowBordered(this.window, SDL2.SDL_FALSE)
                SDL2.SDL_SetWindowSize(this.window, mode[].w, mode[].h)
                SDL2.SDL_SetWindowPosition(this.window, 0, 0)
            else
                @warn "Failed to get display mode: $(unsafe_string(SDL2.SDL_GetError()))"
            end
        elseif this.isBorderless
            # Restore window borders and original size
            this.isBorderless = false
            SDL2.SDL_SetWindowBordered(this.window, SDL2.SDL_TRUE)
            restore_windowed_geometry!(this)
        end
    end

    function set_borderless_fullscreen(enable::Bool)
        set_borderless_fullscreen(JulGame.main_loop().windowManager, enable)
    end

    """
        toggle_borderless(this::WindowManager)

    Toggles the window border.
    """
    function toggle_borderless(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot toggle borderless: Window has not been created"
            return
        end
        
        this.isBorderless = !this.isBorderless
        SDL2.SDL_SetWindowBordered(this.window, this.isBorderless ? SDL2.SDL_FALSE : SDL2.SDL_TRUE)
    end

    function toggle_borderless()
        toggle_borderless(JulGame.main_loop().windowManager)
    end

    """
        set_vsync(this::WindowManager, enabled::Bool)

    Enables or disables vertical synchronization.
    """
    function set_vsync(this::WindowManager, enabled::Bool)
        if JulGame.Renderer == C_NULL
            @error "Cannot set vsync: Renderer has not been created"
            return
        end
        
        result = SDL2.SDL_RenderSetVSync(JulGame.Renderer, enabled ? 1 : 0)
        if result == 0
            this.isVsyncEnabled = enabled
            @debug "VSync $(enabled ? "enabled" : "disabled")"
        else
            @warn "Failed to set VSync: $(unsafe_string(SDL2.SDL_GetError()))"
        end
    end

    function set_vsync(enabled::Bool)
        set_vsync(JulGame.main_loop().windowManager, enabled)
    end

    """
        toggle_vsync(this::WindowManager)

    Toggles vertical synchronization on/off.
    """
    function toggle_vsync(this::WindowManager)
        toggle_vsync(JulGame.main_loop().windowManager)
    end

    """
        set_render_scale(this::WindowManager, scaleX::Float32, scaleY::Float32)

    Sets the scaling factor used for rendering. This allows rendering at different resolutions than the window size.
    """
    function set_render_scale(this::WindowManager, scaleX::Float32, scaleY::Float32)
        if JulGame.Renderer == C_NULL
            @error "Cannot set render scale: Renderer has not been created"
            return
        end
        
        result = SDL2.SDL_RenderSetScale(JulGame.Renderer, scaleX, scaleY)
        if result == 0
            this.renderScale = Math.Vector2f(scaleX, scaleY)
            @debug "Render scale set to ($scaleX, $scaleY)"
        else
            @warn "Failed to set render scale: $(unsafe_string(SDL2.SDL_GetError()))"
        end
    end

    function set_render_scale(scaleX::Float32, scaleY::Float32)
        set_render_scale(JulGame.main_loop().windowManager, scaleX, scaleY)
    end

    """
        set_logical_size(this::WindowManager, width::Int32, height::Int32)

    Sets a device independent resolution for rendering.
    """
    function set_logical_size(this::WindowManager, width::Int32, height::Int32)
        if JulGame.Renderer == C_NULL
            @error "Cannot set logical size: Renderer has not been created"
            return
        end
        
        result = SDL2.SDL_RenderSetLogicalSize(JulGame.Renderer, width, height)
        if result == 0
            @debug "Logical size set to ($width, $height)"
        else
            @warn "Failed to set logical size: $(unsafe_string(SDL2.SDL_GetError()))"
        end
    end

    function set_logical_size(width::Int32, height::Int32)
        set_logical_size(JulGame.main_loop().windowManager, width, height)
    end

    function get_logical_size(this::WindowManager)::Math.Vector2
        if this.window == C_NULL
            @error "Cannot get logical size: Window has not been created"
            return Math.Vector2(0, 0)
        end

        width = Ref{Cint}(0)
        height = Ref{Cint}(0)
        SDL2.SDL_RenderGetLogicalSize(JulGame.Renderer, width, height)

        return Math.Vector2(width[], height[])
    end


    """
        get_logical_size()

    Gets the logical size of the window.
    """
    function get_logical_size()
        get_logical_size(JulGame.main_loop().windowManager)
    end

    """
        set_display_mode(this::WindowManager, width::Int32, height::Int32, refresh_rate::Int32)

    Attempts to set the display mode to the specified parameters.
    """
    function set_display_mode(this::WindowManager, width::Int32, height::Int32, refresh_rate::Int32 = 0)
        if this.window == C_NULL
            @error "Cannot set display mode: Window has not been created"
            return
        end
        
        # Create desired display mode
        desired_mode = SDL2.SDL_DisplayMode(0, width, height, refresh_rate, C_NULL)
        
        # Get closest supported mode
        display_index = SDL2.SDL_GetWindowDisplayIndex(this.window)
        closest_mode = Ref{SDL2.SDL_DisplayMode}()
        result = SDL2.SDL_GetClosestDisplayMode(display_index, Ref(desired_mode), closest_mode)
        
        if result != C_NULL
            # Set the display mode
            if SDL2.SDL_SetWindowDisplayMode(this.window, closest_mode) == 0
                this.displayMode = closest_mode[]
                @debug "Display mode set to $(closest_mode[].w)x$(closest_mode[].h) @ $(closest_mode[].refresh_rate)Hz"
            else
                @warn "Failed to set display mode: $(unsafe_string(SDL2.SDL_GetError()))"
            end
        else
            @warn "Failed to find compatible display mode"
        end
    end

    function set_display_mode(width::Int32, height::Int32, refresh_rate::Int32 = 0)
        set_display_mode(JulGame.main_loop().windowManager, width, height, refresh_rate)
    end

    """
        center_window(this::WindowManager)

    Centers the window on the screen.
    """
    function center_window(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot center window: Window has not been created"
            return
        end
        
        center_window_on_monitor(this, monitor_for_window(this))
    end

    function center_window()
        center_window(JulGame.main_loop().windowManager)
    end

    """
        set_window_position(this::WindowManager, x::Int, y::Int)

    Sets the position of the window.
    """
    function set_window_position(this::WindowManager, x::Int, y::Int)
        if this.window == C_NULL
            @error "Cannot set window position: Window has not been created"
            return
        end
        
        SDL2.SDL_SetWindowPosition(this.window, Math.TypeConversions.safe_int32_convert(x), Math.TypeConversions.safe_int32_convert(y))
        this.position = Math.Vector2(x, y)
    end

    function set_window_position(x::Int, y::Int)
        set_window_position(JulGame.main_loop().windowManager, x, y)
    end

    """
        set_window_title(this::WindowManager, title::String)

    Sets the window title.
    """
    function set_window_title(this::WindowManager, title::String)
        if this.window == C_NULL
            @error "Cannot set window title: Window has not been created"
            return
        end
        
        this.windowName = title
        SDL2.SDL_SetWindowTitle(this.window, title)
    end

    function set_window_title(title::String)
        set_window_title(JulGame.main_loop().windowManager, title)
    end

    """
        set_frame_rate(this::WindowManager, frameRate::Int32)

    Sets the target frame rate for the game.
    """
    function set_frame_rate(this::WindowManager, frameRate::Int)
        if JulGame.MAIN !== nothing
            this.targetFrameRate = frameRate
            SDL2.SDL_setFramerate(this.fpsManager, UInt32(frameRate))
            @debug "Frame rate set to $frameRate FPS"
        else
            @warn "Cannot set frame rate: Main loop not initialized"
        end
    end

    function set_frame_rate(frameRate::Int)
        set_frame_rate(JulGame.main_loop().windowManager, frameRate)
    end

    """
        set_window_icon(this::WindowManager, iconPath::String)

    Sets the window icon from an image file.
    """
    function set_window_icon(this::WindowManager, iconPath::String)
        if this.window == C_NULL
            @error "Cannot set window icon: Window has not been created"
            return
        end
        
        fullPath = joinpath(JulGame.BasePath, "assets", "images", iconPath)
        surface = SDL2.IMG_Load(fullPath)
        
        if surface == C_NULL
            @error "Failed to load icon image: $(unsafe_string(SDL2.SDL_GetError()))"
            return
        end
        
        SDL2.SDL_SetWindowIcon(this.window, surface)
        SDL2.SDL_FreeSurface(surface)
        
        @debug "Window icon set to $iconPath"
    end

    function set_window_icon(iconPath::String)
        set_window_icon(JulGame.main_loop().windowManager, iconPath)
    end

    """
        set_window_opacity(this::WindowManager, opacity::Float32)

    Sets the opacity of the window (if supported by the platform).
    """
    function set_window_opacity(this::WindowManager, opacity::Float32)
        if this.window == C_NULL
            @error "Cannot set window opacity: Window has not been created"
            return
        end
        
        # Clamp opacity between 0.0 and 1.0
        opacity = clamp(opacity, 0.0f0, 1.0f0)
        
        result = SDL2.SDL_SetWindowOpacity(this.window, opacity)
        if result != 0
            @warn "Failed to set window opacity: $(unsafe_string(SDL2.SDL_GetError()))"
        end
    end

    function set_window_opacity()
        set_window_opacity(JulGame.main_loop().windowManager, opacity)
    end

    """
        toggle_resizable(this::WindowManager)

    Toggles whether the window can be resized by the user.
    """
    function toggle_resizable(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot toggle resizable: Window has not been created"
            return
        end
        
        this.isResizable = !this.isResizable
        SDL2.SDL_SetWindowResizable(this.window, this.isResizable ? SDL2.SDL_TRUE : SDL2.SDL_FALSE)
    end

    function toggle_resizable()
        toggle_resizable(JulGame.main_loop().windowManager)
    end

    """
        set_resizable(this::WindowManager, resizable::Bool)

    Sets whether the window can be resized by the user.
    """
    function set_resizable(this::WindowManager, resizable::Bool)
        if this.window == C_NULL
            @error "Cannot set resizable: Window has not been created"
            return
        end
        
        this.isResizable = resizable
        SDL2.SDL_SetWindowResizable(this.window, resizable ? SDL2.SDL_TRUE : SDL2.SDL_FALSE)
    end

    function set_resizable(resizable::Bool)
        set_resizable(JulGame.main_loop().windowManager, resizable)
    end

    """
        get_window_size(this::WindowManager)::Math.Vector2

    Returns the current window size.
    """
    function get_window_size(this::WindowManager)::Math.Vector2
        if this.window == C_NULL
            return Math.Vector2(0, 0)
        end
        
        width = Ref{Cint}(0)
        height = Ref{Cint}(0)
        SDL2.SDL_GetWindowSize(this.window, width, height)
        
        return Math.Vector2(width[], height[])
    end

    function JulGame.get_window_size()
        get_window_size(JulGame.main_loop().windowManager)
    end

    """
        get_display_dimensions(this::WindowManager)::Math.Vector2

    Gets the dimensions of the display the window is on.
    """
    function get_display_dimensions(this::WindowManager)::Math.Vector2
        if this.window == C_NULL
            @error "Cannot get display dimensions: Window has not been created"
            return Math.Vector2(0, 0)
        end
        
        display_index = SDL2.SDL_GetWindowDisplayIndex(this.window)
        mode = Ref{SDL2.SDL_DisplayMode}()
        
        if SDL2.SDL_GetCurrentDisplayMode(display_index, mode) == 0
            return Math.Vector2(mode[].w, mode[].h)
        else
            @warn "Failed to get display dimensions: $(unsafe_string(SDL2.SDL_GetError()))"
            return Math.Vector2(0, 0)
        end
    end

    function get_display_dimensions()
        get_display_dimensions(JulGame.main_loop().windowManager)
    end

    """
        get_display_name(display_index::Int)::String

    Returns the human-readable display name for the given display index.
    """
    function get_display_name(display_index::Int)::String
        name_ptr = SDL2.SDL_GetDisplayName(display_index)
        return name_ptr == C_NULL ? "" : unsafe_string(name_ptr)
    end

    """
        get_available_displays()::Vector{Tuple{Int, String, SDL2.SDL_DisplayMode}}

    Returns a list of available displays with their indices, names, and current display modes.
    """
    function get_available_displays()::Vector{Tuple{Int, String, SDL2.SDL_DisplayMode}}
        nd = SDL2.SDL_GetNumVideoDisplays()
        if nd < 1
            @warn "No video displays reported: $(unsafe_string(SDL2.SDL_GetError()))"
            return Tuple{Int, String, SDL2.SDL_DisplayMode}[]
        end

        displays = Tuple{Int, String, SDL2.SDL_DisplayMode}[]
        for display_index in 0:(nd - 1)
            mode = Ref{SDL2.SDL_DisplayMode}()
            if SDL2.SDL_GetCurrentDisplayMode(display_index, mode) == 0
                push!(displays, (display_index, get_display_name(display_index), mode[]))
            else
                @warn "Failed to get current display mode for display $display_index: $(unsafe_string(SDL2.SDL_GetError()))"
            end
        end

        return displays
    end

    """
        get_display_modes(display_index::Int)::Vector{SDL2.SDL_DisplayMode}

    Returns all available display modes for the given display index.
    """
    function get_display_modes(display_index::Int)::Vector{SDL2.SDL_DisplayMode}
        ndm = SDL2.SDL_GetNumDisplayModes(display_index)
        if ndm < 1
            @warn "No display modes reported for display $display_index: $(unsafe_string(SDL2.SDL_GetError()))"
            return SDL2.SDL_DisplayMode[]
        end

        modes = SDL2.SDL_DisplayMode[]
        for i in 0:(ndm - 1)
            mode = Ref{SDL2.SDL_DisplayMode}()
            if SDL2.SDL_GetDisplayMode(display_index, i, mode) == 0
                push!(modes, mode[])
            else
                @warn "Failed to get display mode $i for display $display_index: $(unsafe_string(SDL2.SDL_GetError()))"
            end
        end

        return modes
    end

    """
        get_display_refresh_rate(this::WindowManager)::Int32

    Gets the refresh rate of the display the window is on.
    """
    function get_display_refresh_rate(this::WindowManager)::Int32
        if this.window == C_NULL
            @error "Cannot get display refresh rate: Window has not been created"
            return 0
        end
        
        display_index = SDL2.SDL_GetWindowDisplayIndex(this.window)
        mode = Ref{SDL2.SDL_DisplayMode}()
        
        if SDL2.SDL_GetCurrentDisplayMode(display_index, mode) == 0
            return mode[].refresh_rate
        else
            @warn "Failed to get display refresh rate: $(unsafe_string(SDL2.SDL_GetError()))"
            return 0
        end
    end

    function get_display_refresh_rate()
        get_display_refresh_rate(JulGame.main_loop().windowManager)
    end

    """
        minimize_window(this::WindowManager)

    Minimizes the window.
    """
    function minimize_window(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot minimize window: Window has not been created"
            return
        end
        
        SDL2.SDL_MinimizeWindow(this.window)
    end

    function minimize_window()
        minimize_window(JulGame.main_loop().windowManager)
    end

    """
        maximize_window(this::WindowManager)

    Maximizes the window.
    """
    function maximize_window(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot maximize window: Window has not been created"
            return
        end
        
        SDL2.SDL_MaximizeWindow(this.window)
    end

    function maximize_window()
        maximize_window(JulGame.main_loop().windowManager)
    end

    """
        restore_window(this::WindowManager)

    Restores the window to its original size and position.
    """
    function restore_window(this::WindowManager)
        if this.window == C_NULL
            @error "Cannot restore window: Window has not been created"
            return
        end
        
        SDL2.SDL_RestoreWindow(this.window)
    end

    function restore_window()
        restore_window(JulGame.main_loop().windowManager)
    end

    """
        handle_window_event(this::WindowManager, event::SDL2.SDL_WindowEvent)

    Handles window events like resizing, focus changes, etc.
    """
    function handle_window_event(this::WindowManager, event::SDL2.SDL_WindowEvent)
        windowEvent = event.event
        if windowEvent == SDL2.SDL_WINDOWEVENT_FOCUS_GAINED
            this.isWindowFocused = true
            @debug "Window focus gained"
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_FOCUS_LOST
            this.isWindowFocused = false
            @debug "Window focus lost"
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_RESIZED
            width = event.data1
            height = event.data2
            if !this.isFullscreen
                this.windowSize = Math.Vector2(width, height)
            end
            @debug "Window resized to $(width)x$(height)"
            
            # Update all TextBoxes when window is resized
            if JulGame.MAIN !== nothing && JulGame.main_loop().scene !== nothing
                for element in JulGame.main_loop().scene.uiElements
                    type_name = "$(typeof(element))"
                    if type_name == "JulGame.UI.TextBoxModule.TextBox" || type_name == "JulGame.UI.ScreenButtonModule.ScreenButton"
                        JulGame.UI.handle_window_resize(element)
                    end
                end
            end
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_SHOWN
            @debug(string("Window $(event.windowID) shown"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_HIDDEN
            @debug(string("Window $(event.windowID) hidden"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_EXPOSED
            @debug(string("Window $(event.windowID) exposed"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_MOVED
            @debug(string("Window $(event.windowID) moved to $(event.data1),$(event.data2)"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_SIZE_CHANGED
            width = event.data1
            height = event.data2
            @debug(string("Window $(event.windowID) size changed to $(event.data1)x$(event.data2)"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_MINIMIZED
            @debug(string("Window $(event.windowID) minimized"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_MAXIMIZED
            @debug(string("Window $(event.windowID) maximized"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_RESTORED
            @debug(string("Window $(event.windowID) restored"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_ENTER
            @debug(string("Mouse entered window $(event.windowID)"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_LEAVE
            @debug(string("Mouse left window $(event.windowID)"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_CLOSE
            @debug(string("Window $(event.windowID) closed"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_TAKE_FOCUS
            @debug(string("Window $(event.windowID) is offered a focus"))
        elseif windowEvent == SDL2.SDL_WINDOWEVENT_HIT_TEST
            @debug(string("Window $(event.windowID) has a special hit test"))
        else
            @debug(string("Window $(event.windowID) got unknown event $(event.event)"))   
        end    
    end

    function handle_window_event(event::SDL2.SDL_WindowEvent)
        handle_window_event(JulGame.main_loop().windowManager, event)
    end

    """
        close_window(this::WindowManager)

    Closes and destroys the window.
    """
    function close_window(this::WindowManager)
        @debug "Closing window"
        if this.window != C_NULL
            SDL2.SDL_DestroyWindow(this.window)
            this.window = C_NULL
            if unsafe_string(SDL2.SDL_GetError()) != ""
                @error "Failed to destroy window, $(unsafe_string(SDL2.SDL_GetError()))"
            end
        end
    end

    function close_window()
        close_window(JulGame.main_loop().windowManager)
    end

    """
        set_base_resolution(this::WindowManager, width::Int, height::Int)

    Sets the base resolution for UI scaling. This is the resolution that UI elements are designed for.
    The mouse coordinates and UI elements will be scaled relative to this resolution.

    # Arguments
    - `width::Int`: The base width resolution
    - `height::Int`: The base height resolution
    """
    function set_base_resolution(this::WindowManager, width::Int, height::Int)
        if width <= 0 || height <= 0
            @error "Base resolution must be positive"
            return
        end
        this.baseResolution = Math.Vector2(width, height)
        # SDL2.SDL_RenderSetLogicalSize(JulGame.Renderer, this.baseResolution.x, this.baseResolution.y) # Commented out - let window events handle logical size
        @debug "Base resolution set to $(width)x$(height)"
    end

    function set_base_resolution(width::Int, height::Int)
        set_base_resolution(JulGame.main_loop().windowManager, width, height)
    end

    """
        get_base_resolution(this::WindowManager)::Math.Vector2

    Gets the current base resolution used for UI scaling.

    # Returns
    - `Math.Vector2`: The current base resolution
    """
    function get_base_resolution(this::WindowManager)::Math.Vector2
        return this.baseResolution
    end

    function get_base_resolution()::Math.Vector2
        return get_base_resolution(JulGame.main_loop().windowManager)
    end
end 