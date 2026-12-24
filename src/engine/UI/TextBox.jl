module TextBoxModule
    using ..UI.JulGame
    using ..UI.JulGame.Math
    import ..UI
    using JulGame.EffectsModule
    using JulGame.EffectRendererModule
    using JulGame.EffectCacheModule

    export TextBox
    export DEFAULT_FONT
    export apply_effects!
    export update_effects
    export request_effects_refresh!
    DEFAULT_FONT::String = "Default"
    
    # Helper to map JulGame.SCALE_QUALITY ("0","1","2") to SDL scale mode
    function get_scale_mode_from_quality()
        return SDL2.SDL_ScaleModeBest
        # TODO: Add text scaling option?
        q = try
            string(JulGame.SCALE_QUALITY)
        catch
            "2"
        end
        val = try
            parse(Int, q)
        catch
            2
        end
        if val == 0
            return SDL2.SDL_ScaleModeNearest
        elseif val == 2
            return SDL2.SDL_ScaleModeBest
        else
            return SDL2.SDL_ScaleModeLinear
        end
    end
    mutable struct TextBox <: UI.UIElement
        base::UI.UIElementInstance
        font::Union{Ptr{SDL2.TTF_Font}, Ptr{Nothing}}
        fontPath::String
        fontSize::Int
        isConstructed::Bool
        maxLineWidth::Int
        renderText::Union{Ptr{SDL2.SDL_Surface}, Ptr{Nothing}}
        text::String
        textTexture::Union{Ptr{SDL2.SDL_Texture}, Ptr{Nothing}}
        wrapWords::Bool
        isDynamic::Bool
        openedFontPath::String
        fitFontSize::Int
        fitOffsetX::Float64
        fitOffsetY::Float64
        #  effects support
        effects::Vector{Any}  # Will hold Effect objects
        effectTexture::Union{Ptr{SDL2.SDL_Texture}, Ptr{Nothing}}
        needsEffectUpdate::Bool
        effectCacheKey::String  # Content hash for caching

        function TextBox(text::String, id::String, name::String, anchor::Symbol,
            anchorOffset::Math.Vector2, isWorldEntity::Bool, layer::Int, position::Math.Vector2,
            clickEvents, hoverEnterEvents, hoverExitEvents, isActive::Bool, persistentBetweenScenes::Bool,
            color::NTuple{4, Int}, fontPath::String, fontSize::Int, maxLineWidth::Int, wrapWords::Bool,
            isDynamic::Bool, parent::P) where {P}

            this = new()
            setfield!(this, :base, UI.UIElementInstance())
            
            this.isConstructed = false
            this.anchor = deepcopy(UI.anchor_types)

            this.anchor.current_state = anchor
            this.anchorOffset = anchorOffset

            this.clickEvents = clickEvents
            this.hoverEnterEvents = hoverEnterEvents
            this.hoverExitEvents = hoverExitEvents

            this.font = C_NULL
            this.fontPath = fontPath
            this.fontSize = fontSize  # Store the base font size
            this.id = id
            this.layer = layer
            this.name = name
            this.position = position
            setfield!(this, :text, text)
            this.isWorldEntity = isWorldEntity
            this.persistentBetweenScenes = persistentBetweenScenes
            this.isActive = isActive
            this.color = color
            this.maxLineWidth = maxLineWidth
            this.wrapWords = wrapWords
            this.isHovered = false
            this.isDynamic = isDynamic
            this.openedFontPath = ""
            this.fitFontSize = 0
            this.fitOffsetX = 0.0
            this.fitOffsetY = 0.0
            
            this.textTexture = C_NULL
            this.renderText = C_NULL
            this.parent = parent
            # Initialize effects
            this.effects = Any[]
            this.effectTexture = C_NULL
            this.needsEffectUpdate = false
            this.effectCacheKey = ""
            if strip(fontPath) == ""
                @debug "fontPath is empty, using default font"
                fontPath = "Default"
            end

            # Load the font with the true font size (scaled for current window size)
            UI.load_font(this, fontPath)
            this.isConstructed = true

            return this
        end
    end

    # See ScreenButton: a keyword `parent` union cannot be trimmed, so the wrapper inlines to one concrete parent.
    Base.@constprop :aggressive @inline function TextBox(text::String;
        id::String = JulGame.generate_uuid(),
        name::String = "TextBox",
        anchor::Symbol = :none,
        anchorOffset::Math.Vector2 = Math.Vector2(0, 0),
        isWorldEntity::Bool = false,
        layer::Int = 0,
        position::Math.Vector2 = Math.Vector2(0, 0),
        clickEvents = ClickCallback[],
        hoverEnterEvents = HoverCallback[],
        hoverExitEvents = HoverCallback[],
        isActive::Bool = true,
        persistentBetweenScenes::Bool = false,
        color::NTuple{4, Int} = (255, 255, 255, 255),
        fontPath::String = "FiraCode-Regular.ttf",
        fontSize::Int = 16,
        maxLineWidth::Int = 0,
        wrapWords::Bool = true,
        isDynamic::Bool = false,
        parent = nothing,
    )
        return _text_box_parent(text, parent, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistentBetweenScenes, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic)
    end

    Base.@constprop :aggressive @inline function _text_box_parent(text, parent, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic)
        if parent isa JulGame.Component.SpriteModule.InternalSprite
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        elseif parent isa JulGame.EntityModule.Entity
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        elseif parent isa JulGame.UI.UIImageModule.UIImage
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        elseif parent isa TextBox
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        elseif parent isa JulGame.UI.RectangleModule.Rectangle
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        elseif parent isa JulGame.UI.ScreenButtonModule.ScreenButton
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        elseif parent isa JulGame.UI.CanvasModule.Canvas
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, parent)
        else
            return TextBox(text, id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvents, hoverEnterEvents, hoverExitEvents, isActive, persistent, color, fontPath, fontSize, maxLineWidth, wrapWords, isDynamic, nothing)
        end
    end

    function UI.render(this::TextBox)
        if !this.isActive || JulGame.IS_CHANGING_SCENE
            return
        end
        
        # Only apply effects if they're pending and renderer is available
        # This should be rare after initial setup due to caching
        if !isempty(this.effects) && this.needsEffectUpdate
            update_effects(this)
        end
        
        # Use effect texture if available, otherwise use regular texture
        @debug "Render select" name=this.name has_effects=!isempty(this.effects) effect_tex=this.effectTexture text_tex=this.textTexture needsUpdate=this.needsEffectUpdate
        
        # Force effect texture usage when effects exist
        if !isempty(this.effects)
            if this.effectTexture != C_NULL
                @debug "Using effect texture" name=this.name
                texture_to_render = this.effectTexture
            else
                @debug "Effects exist but no effect texture - forcing update" name=this.name
                this.needsEffectUpdate = true
                update_effects(this)
                if this.effectTexture != C_NULL
                    @debug "Using effect texture after forced update" name=this.name
                    texture_to_render = this.effectTexture
                else
                    @debug "No effect texture available, using regular texture" name=this.name
                    texture_to_render = this.textTexture
                end
            end
        elseif this.textTexture != C_NULL
            @debug "Using regular texture" name=this.name
            texture_to_render = this.textTexture
        else
            @debug "No texture to render" name=this.name
            return  # No texture to render
        end
        @debug "Rendering texture" name=this.name ptr=texture_to_render size=(this.size.x,this.size.y) position=(this.position.x,this.position.y)
        SDL2.SDL_SetTextureAlphaMod(texture_to_render, UInt8(clamp(this.color[4], 0, 255)))
        if !this.isWorldEntity
            UI.align_to_anchor(this)
        end

        if JulGame.IS_DEBUG
            rgba = (r = Ref(UInt8(0)), g = Ref(UInt8(0)), b = Ref(UInt8(0)), a = Ref(UInt8(255)))
            SDL2.SDL_GetRenderDrawColor(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, rgba.r, rgba.g, rgba.b, rgba.a)
            SDL2.SDL_SetRenderDrawColor(Renderer, 0, 255, 0, 255);
            SDL2.SDL_RenderDrawLines(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, [
                SDL2.SDL_Point(this.position.x, this.position.y), 
                SDL2.SDL_Point(this.position.x + this.size.x, this.position.y),
                SDL2.SDL_Point(this.position.x + this.size.x, this.position.y + this.size.y), 
                SDL2.SDL_Point(this.position.x, this.position.y + this.size.y), 
                SDL2.SDL_Point(this.position.x, this.position.y)], 5)
            SDL2.SDL_SetRenderDrawColor(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, rgba.r[], rgba.g[], rgba.b[], rgba.a[]);
        end

        camera = JulGame.main_loop().scene.camera
        
        SDL2.SDL_SetTextureScaleMode(texture_to_render, get_scale_mode_from_quality())
        # Handle world coordinates for world entities, similar to Sprite component
        if this.isWorldEntity && camera !== nothing
            S = JulGame.pixels_per_world_unit(camera)
            posX = (this.position.x + this.fitOffsetX - (camera.position.x + camera.offset.x)) * S
            posY = (this.position.y + this.fitOffsetY - (camera.position.y + camera.offset.y)) * S
            @assert SDL2.SDL_RenderCopyF(
                JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, 
                texture_to_render, 
                C_NULL, 
                Ref(SDL2.SDL_FRect(
                    Float32(posX), 
                    Float32(posY), 
                    Float32(this.size.x * camera.zoom), 
                    Float32(this.size.y * camera.zoom)
                ))
            ) == 0 "error rendering textbox text: $(unsafe_string(SDL2.SDL_GetError()))"
        else
            # Render with screen-space positioning (traditional UI)
            adjusted_position = Math.Vector2(0, 0)
            if this.originalSize != this.size && this.anchor.current_state == :none
                adjusted_position = Math.Vector2(this.position.x - (this.size.x - this.originalSize.x)/2, this.position.y - (this.size.y - this.originalSize.y)/2)
                # @debug "difference in size: $(this.size.x - this.originalSize.x), $(this.size.y - this.originalSize.y)"
                # @debug "adjusted position: $(adjusted_position.x), $(adjusted_position.y)"
            else
                adjusted_position = this.position
            end
            adjusted_position = Math.Vector2(adjusted_position.x + this.fitOffsetX, adjusted_position.y + this.fitOffsetY)
            @assert SDL2.SDL_RenderCopyF(
                JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, 
                texture_to_render, 
                C_NULL, 
                Ref(SDL2.SDL_FRect(
                    Float32(adjusted_position.x), 
                    Float32(adjusted_position.y), 
                    Float32(this.size.x), 
                    Float32(this.size.y)
                ))
            ) == 0 "error rendering textbox text: $(unsafe_string(SDL2.SDL_GetError()))"
        end
    end

    function _textbox_draw_size(this::TextBox)::Int
        return this.fitFontSize > 0 ? this.fitFontSize : this.fontSize
    end

    function _logical_surface_size(surface, logicalFontSize::Int)
        arr = unsafe_wrap(Array, surface, 10; own = false)
        return Math.Vector2(
            JulGame.logical_from_raster(arr[1].w, logicalFontSize),
            JulGame.logical_from_raster(arr[1].h, logicalFontSize),
        )
    end

    function UI.load_font(this::TextBox, fontPath::String)
        drawSize = _textbox_draw_size(this)
        trueFontSize = JulGame.raster_font_size(drawSize)

        # If the font is already loaded, clean it up
        if this.font != C_NULL
            @debug("closing font")
            #println(this.font)
            SDL2.TTF_CloseFont(this.font)
            this.font = C_NULL
        end
        free_text_resources(this)

        
        this.openedFontPath = JulGame.resolve_font_path(fontPath, this.text)
        this.font = load_font_sdl(fontPath, trueFontSize, this.text)
        if this.font == C_NULL
            error("Failed to load font, $(unsafe_string(SDL2.SDL_GetError())), loading default font")
            this.fontPath = DEFAULT_FONT
            this.font = CallSDLFunction(SDL2.TTF_OpenFontRW, SDL2.SDL_RWFromConstMem(pointer(JulGame.BUILT_IN_ASSETS["Font"]), length(JulGame.BUILT_IN_ASSETS["Font"])), 1, Math.TypeConversions.safe_int32_convert(trueFontSize))
        end
        if fontPath != "Default"
            this.fontPath = fontPath
        end

        # prevents segfault when text is empty
        if this.text == ""
            setfield!(this, :text, " ")
        end

        # Use high-quality font rendering with or without effects
        this.renderText = render_blended_text(
            this.font,
            this.text,
            _opaque_text_color(this),
            JulGame.raster_wrap_width(this.maxLineWidth, drawSize),
            this.wrapWords,
        )
        if this.renderText == C_NULL
            error("Failed to render text for textbox $(this.name)")
            return
        end
        this.size = _logical_surface_size(this.renderText, drawSize)
        this.originalSize = this.size
        this.textTexture = CallSDLFunction(SDL2.SDL_CreateTextureFromSurface, JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, this.renderText)

        if !this.isWorldEntity
            UI.align_to_anchor(this)
        end

        JulGame.fit_textbox_font!(this)
        _invalidate_text_effects!(this)
    end

    function UI.initialize(this::TextBox)
        # Ensure font is properly scaled for the current window size
        UI.handle_window_resize(this)
        # Only center screen-space UI, not world entities
        if !this.isWorldEntity
            UI.align_to_anchor(this)
        end
    end


    function load_font_sdl(fontPath::String, fontSize::Int, text::AbstractString = "")
        fontPath = JulGame.resolve_font_path(fontPath, text)
        if haskey(JulGame.FONT_CACHE, get_comma_separated_path(fontPath)) || fontPath == "Default" || fontPath == ""
            if fontPath == "Default" || fontPath == ""
                raw_data = JulGame.BUILT_IN_ASSETS["Font"]
                @debug "loading default font"
            else
                raw_data = JulGame.FONT_CACHE[get_comma_separated_path(fontPath)]
                @debug "loading font from cache"
            end
            rw = SDL2.SDL_RWFromConstMem(pointer(raw_data), length(raw_data))
            if rw != C_NULL
                @debug("loading font from cache")
                @debug("comma separated path: ", get_comma_separated_path(fontPath))
                return CallSDLFunction(SDL2.TTF_OpenFontRW, rw, 1, Math.TypeConversions.safe_int32_convert(fontSize))
            end
        end
        @debug "Loading font from disk, there are $(length(JulGame.FONT_CACHE)) fonts in cache"
        
        basePath = joinpath(JulGame.BasePath, "assets", "fonts")
        return CallSDLFunction(SDL2.TTF_OpenFont, joinpath(basePath, fontPath), Math.TypeConversions.safe_int32_convert(fontSize))
    end

    function get_comma_separated_path(path::String)
        # Normalize the path to use forward slashes
        normalized_path = replace(path, '\\' => '/')
        
        # Split the path into components
        parts = split(normalized_path, '/')
        
        result = join(parts[1:end], ",")
    
        return result  
    end

    """
        rerender_text(this::TextBox)

    Recreates the font surface and texture. If the TextBox is not a world entity, it centers the text.

    # Arguments
    - `this::TextBox`: The TextBox object to update.

    # Examples
    """
    function UI.rerender_text(this::TextBox)
        if JulGame.IS_CHANGING_SCENE
            return
        end
        free_text_resources(this)

        if this.text == ""
            setfield!(this, :text, " ")
        end

        color = _opaque_text_color(this)
        drawSize = _textbox_draw_size(this)
        this.renderText = render_blended_text(
            this.font,
            this.text,
            color,
            JulGame.raster_wrap_width(this.maxLineWidth, drawSize),
            this.wrapWords,
        )
        if this.renderText == C_NULL
            @debug("Failed to render text for textbox $(this.name)")
            return
        end
        this.size = _logical_surface_size(this.renderText, drawSize)
        this.originalSize = Math.Vector2(this.size.x, this.size.y)
        this.textTexture = SDL2.SDL_CreateTextureFromSurface(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, this.renderText)

        if !this.isWorldEntity
            UI.align_to_anchor(this)
        end

        JulGame.fit_textbox_font!(this)
        _invalidate_text_effects!(this)
    end

    function _invalidate_text_effects!(this::TextBox)
        isempty(this.effects) && return
        new_key = generate_effect_cache_key(this)
        new_key == this.effectCacheKey && this.effectTexture != C_NULL && return
        this.effectCacheKey = new_key
        this.needsEffectUpdate = true
        update_effects(this)
    end

    function free_text_resources(this::TextBox)
        if this.renderText != C_NULL
            SDL2.SDL_FreeSurface(this.renderText)
            this.renderText = C_NULL
        end
        
        # DON'T destroy effect textures - they are managed by the cache
        # Just clear the reference
        if this.effectTexture != C_NULL
            @debug("Clearing effect texture reference for $(this.name)")
            this.effectTexture = C_NULL
        end
        
        # Handle regular text texture
        @debug("Destroying text texture for $(this.name)")
        SDL2.SDL_DestroyTexture(this.textTexture)
        this.textTexture = C_NULL
    end

    function _text_width(font, text::String)::Int
        isempty(text) && return 0
        w = Ref{Cint}(0)
        h = Ref{Cint}(0)
        SDL2.TTF_SizeUTF8(font, text, w, h)
        return Int(w[])
    end

    function _wrap_paragraph_by_char(text::String, font, maxWidth::Int)::Vector{String}
        lines = String[]
        current_line = ""
        current_width = 0
        for c in text
            char_str = string(c)
            char_width = _text_width(font, char_str)
            if current_width + char_width > maxWidth && !isempty(current_line)
                push!(lines, current_line)
                current_line = char_str
                current_width = char_width
            else
                current_line *= char_str
                current_width += char_width
            end
        end
        isempty(current_line) || push!(lines, current_line)
        return lines
    end

    function _wrap_paragraph_by_word(text::String, font, maxWidth::Int)::Vector{String}
        lines = String[]
        current_line = ""
        current_width = 0
        for word in split(text)
            token = String(word)
            token_width = _text_width(font, token)
            if token_width > maxWidth
                isempty(current_line) || push!(lines, current_line)
                broken = _wrap_paragraph_by_char(token, font, maxWidth)
                if !isempty(broken)
                    append!(lines, broken[1:end-1])
                    current_line = broken[end]
                    current_width = _text_width(font, current_line)
                else
                    current_line = ""
                    current_width = 0
                end
                continue
            end
            spacer = isempty(current_line) ? 0 : _text_width(font, " ")
            if current_width + spacer + token_width > maxWidth && !isempty(current_line)
                push!(lines, current_line)
                current_line = token
                current_width = token_width
            else
                current_line = isempty(current_line) ? token : current_line * " " * token
                current_width += spacer + token_width
            end
        end
        isempty(current_line) || push!(lines, current_line)
        return lines
    end

    function _pull_orphan_character!(lines::Vector{String})
        length(lines) < 2 && return
        last = strip(lines[end])
        length(collect(last)) == 1 || return
        prev = lines[end-1]
        prev_chars = collect(prev)
        length(prev_chars) <= 1 && return
        moved = string(prev_chars[end])
        lines[end-1] = rstrip(String(prev_chars[1:end-1]))
        lines[end] = moved * last
        isempty(lines[end-1]) && deleteat!(lines, length(lines) - 1)
    end

    function _wrap_paragraph(text::String, font, maxWidth::Int, wrapWords::Bool)::Vector{String}
        isempty(text) && return String[""]
        lines = if wrapWords && occursin(' ', text)
            _wrap_paragraph_by_word(text, font, maxWidth)
        else
            _wrap_paragraph_by_char(text, font, maxWidth)
        end
        _pull_orphan_character!(lines)
        return lines
    end

    # Helper function to manually wrap text at character boundaries
    function wrap_text(text::String, font, maxWidth::Int, wrapWords::Bool)
        if maxWidth <= 0 || isempty(text)
            return text
        end
        lines = String[]
        for paragraph in split(text, '\n'; keepempty=true)
            append!(lines, _wrap_paragraph(String(paragraph), font, maxWidth, wrapWords))
        end
        return join(lines, "\n")
    end

    # Blended does not treat newline as a break, so the font draws a missing glyph.
    # Wrapped with length 0 breaks on newlines only.
    function render_blended_text(font, text::String, color, maxLineWidth::Int, wrapWords::Bool)
        font == C_NULL && return C_NULL
        text == "" && return C_NULL
        if occursin('\r', text)
            text = replace(replace(text, "\r\n" => "\n"), '\r' => '\n')
        end
        if maxLineWidth > 0 || occursin('\n', text)
            # Pre-wrap ourselves so SDL does not leave a single leftover character
            # on the next line when hinting makes a line a pixel or two too wide.
            body = maxLineWidth > 0 ? wrap_text(text, font, maxLineWidth, wrapWords) : text
            return SDL2.TTF_RenderUTF8_Blended_Wrapped(font, body, color, Int32(0))
        end
        return SDL2.TTF_RenderUTF8_Blended(font, text, color)
    end

    function _opaque_text_color(this::TextBox)
        return SDL2.SDL_Color(
            Math.TypeConversions.safe_int32_convert(this.color[1]),
            Math.TypeConversions.safe_int32_convert(this.color[2]),
            Math.TypeConversions.safe_int32_convert(this.color[3]),
            Math.TypeConversions.safe_int32_convert(255),
        )
    end

    function UI.set_color(this::TextBox; r=nothing, g=nothing, b=nothing, a=nothing)
        old = this.color
        new_color = (
            r === nothing ? old[1] : Int(r) % 256,
            g === nothing ? old[2] : Int(g) % 256,
            b === nothing ? old[3] : Int(b) % 256,
            a === nothing ? old[4] : Int(a) % 256,
        )
        rgb_changed = new_color[1] != old[1] || new_color[2] != old[2] || new_color[3] != old[3]
        # `color` lives on `base`. Write it there so an alpha-only fade does not rerender.
        setfield!(getfield(this, :base), :color, new_color)
        if rgb_changed
            if !isempty(this.effects)
                this.needsEffectUpdate = true
            end
            this.isConstructed && UI.rerender_text(this)
        end
    end
    
    function UI.update_font_size(this::TextBox, newSize::Int; basePath::String = "")
        applied_size = max(1, newSize)
        if this.fontSize == applied_size && this.font != C_NULL
            return
        end
        # Store the user-facing base size and force a fresh font/surface rebuild.
        this.fontSize = applied_size

        if this.font != C_NULL
            SDL2.TTF_CloseFont(this.font)
            this.font = C_NULL
        end
        UI.load_font(this, this.fontPath)
        UI.rerender_text(this)
        if !isempty(this.effects)
            UI.request_effects_refresh!(this)
        end
    end

    """
        get_true_font_size(baseFontSize::Int)::Int

    Calculates the true font size based on the current window size and base resolution.
    This ensures text appears at a consistent size regardless of window resolution.

    # Arguments
    - `baseFontSize::Int`: The base font size (designed for the base resolution)

    # Returns
    - `Int`: The scaled font size for the current window resolution
    """
    function get_true_font_size(baseFontSize::Int)::Int
        # Get current window size and base resolution
        windowSize = JulGame.get_window_size()
        baseResolution = JulGame.main_loop().windowManager.baseResolution
        
        # Calculate scaling factors
        scaleX = windowSize.x / baseResolution.x
        scaleY = windowSize.y / baseResolution.y
        
        # Use the smaller scaling factor to ensure text fits in both dimensions
        scale = min(scaleX, scaleY)
        
        # Calculate and return the scaled font size
        return Math.TypeConversions.safe_int32_convert(round(baseFontSize * scale))
    end

    function UI.destroy(this::TextBox)
        if this.font != C_NULL
            SDL2.TTF_CloseFont(this.font)
            this.font = C_NULL
        end
        
        free_text_resources(this)

        JulGame.main_loop().scene.uiElements = filter(x -> x !== this, JulGame.main_loop().scene.uiElements)
    end
    
    # Generate a stable string for effects to use in cache keys
    function generate_effect_cache_key_from_parts(
        text::AbstractString,
        color::NTuple{4, Int},
        fontPath::AbstractString,
        fontSize::Int,
        effects::Vector{Any},
        size,
    )::String
        # `string` with more than 10 arguments is not inferable, so it is built in two parts.
        size_x = size isa Tuple ? size[1] : size.x
        size_y = size isa Tuple ? size[2] : size.y
        content = string(
            string(text, "|", color, "|", fontPath, "|", fontSize, "|"),
            string(serialize_effects(effects), "|", size_x, "x", size_y),
        )
        return string(hash(content))
    end

    # Generate cache key for effects based on content
    function generate_effect_cache_key(this::TextBox)::String
        draw_size = this.fitFontSize > 0 ? this.fitFontSize : this.fontSize
        raster_size = JulGame.raster_font_size(draw_size)
        # Use the raw text size. Effect baking replaces `size` with the padded texture size,
        # and putting that back into the key makes every later apply_effects! miss the cache.
        # Size is derived from the text, font, and draw size. Including the live texture
        # size makes a fade or hover rebuild miss the cache and rebake the outline.
        # Raster size is part of the key so a 720p bake is not reused at 1080p.
        return generate_effect_cache_key_from_parts(
            this.text, (this.color[1], this.color[2], this.color[3], 255), JulGame.resolve_font_path(this.fontPath, this.text), raster_size, this.effects, this.originalSize
        )
    end
    
    #  effects API
    function UI.apply_effects!(this::TextBox, effects::Vector)
        this.effects = Any[effect for effect in effects]
        
        # Generate new cache key
        newCacheKey = generate_effect_cache_key(this)
        @debug "TextBox.apply_effects!: effects updated" name=this.name key=newCacheKey effects_count=length(this.effects)
        
        # Only update if cache key changed
        if this.effectCacheKey != newCacheKey
            this.effectCacheKey = newCacheKey
            this.needsEffectUpdate = true
        else
            @debug "apply_effects!: cache key unchanged; skipping recompute" name=this.name
        end
        
        # Try to apply effects now, but don't fail if renderer isn't ready
        update_effects(this)
        return this
    end

    """Apply effects only if the texture is already cached. Returns false without baking."""
    function try_apply_effects_from_cache!(this::TextBox, effects::Vector)::Bool
        previous_effects = this.effects
        this.effects = Any[effect for effect in effects]
        newCacheKey = generate_effect_cache_key(this)
        if haskey(EFFECT_CACHE, newCacheKey)
            this.effectCacheKey = newCacheKey
            this.needsEffectUpdate = true
            update_effects(this)
            return true
        end
        this.effects = previous_effects
        return false
    end

    """
        request_effects_refresh!(this::TextBox)

    Recompute the effect texture after **in-place** edits to effect objects (e.g. inspector sliders).
    `apply_effects!` already bumps the cache key when the `effects` vector is replaced; mutating fields
    inside a `BevelEmbossEffect` does not, so callers that edit effects directly must call this.
    """
    function UI.request_effects_refresh!(this::TextBox)
        length(this.effects) < 1 && return this
        this.effectCacheKey = generate_effect_cache_key(this)
        this.needsEffectUpdate = true
        update_effects(this)
        return this
    end
    
    function apply_style!(this::TextBox, style)
        return apply_effects!(this, style.effects)
    end
    
    # Global effects cache
    const EFFECT_CACHE = Dict{String, Ptr{SDL2.SDL_Texture}}()
    const MAX_CACHE_SIZE = 100
    
    # Cache management functions
    function cache_effect_texture(key::String, texture::Ptr{SDL2.SDL_Texture})
        # Simple approach: just store the texture, let GC handle cleanup
        # Don't evict automatically to avoid destroying active textures
        EFFECT_CACHE[key] = texture
        @debug("Cached effect texture for key: $key")
    end
    
    function clear_effects_cache()
        for (key, texture) in EFFECT_CACHE
            if texture != C_NULL
                SDL2.SDL_DestroyTexture(texture)
            end
        end
        empty!(EFFECT_CACHE)
    end

    function get_effect_cache_snapshot()
        snapshot = NamedTuple[]
        for (key, texture) in EFFECT_CACHE
            width = 0
            height = 0
            if texture != C_NULL
                w = Ref{Cint}(0)
                h = Ref{Cint}(0)
                fmt = Ref{UInt32}(0)
                access = Ref{Cint}(0)
                if SDL2.SDL_QueryTexture(texture, fmt, access, w, h) == 0
                    width = Int(w[])
                    height = Int(h[])
                end
            end
            push!(snapshot, (
                key = key,
                texture = texture,
                width = width,
                height = height,
                approxBytes = width * height * 4,
            ))
        end
        return snapshot
    end
    
    function update_effects(this::TextBox)
        if isempty(this.effects) || !this.needsEffectUpdate
            return
        end
        
        # Check if we have a cached version
        if haskey(EFFECT_CACHE, this.effectCacheKey)
            @debug("Using cached effect texture", name=this.name, key=this.effectCacheKey)
            # Don't destroy the old texture, just replace the reference
            this.effectTexture = EFFECT_CACHE[this.effectCacheKey]
            
            # Update size from cached texture
            if this.effectTexture != C_NULL
                w = Ref{Cint}(0); h = Ref{Cint}(0)
                fmt = Ref{UInt32}(0); access = Ref{Cint}(0)
                SDL2.SDL_QueryTexture(this.effectTexture, fmt, access, w, h)
                drawSize = _textbox_draw_size(this)
                this.size = Math.Vector2(
                    JulGame.logical_from_raster(w[], drawSize),
                    JulGame.logical_from_raster(h[], drawSize),
                )
                @debug "Cached effect texture size updated" name=this.name w=w[] h=h[]
            end
            
            this.needsEffectUpdate = false
            return
        end
        
        @debug("Computing new effect texture", name=this.name, key=this.effectCacheKey, effects=serialize_effects(this.effects))
        
        # Check if renderer is available
        if JulGame.Renderer == C_NULL
            @debug("Renderer not available yet, deferring effects", name=this.name)
            return
        end
        
        # Check if font is available
        if this.font == C_NULL
            @debug("Font not available for effects", name=this.name)
            return
        end
        
        # Create a fresh base surface for effects processing (like the old system does)
        drawSize = _textbox_draw_size(this)
        baseSurface = render_blended_text(
            this.font,
            this.text,
            _opaque_text_color(this),
            JulGame.raster_wrap_width(this.maxLineWidth, drawSize),
            this.wrapWords,
        )
        if baseSurface == C_NULL
            @error("Failed to create base surface for effects", name=this.name)
            return
        end
        try
            arr = unsafe_wrap(Array, baseSurface, 10; own=false)
            @debug "Base surface created" name=this.name w=arr[1].w h=arr[1].h
        catch e
            @debug "Failed to log base surface dims" err=e
        end
        
        # Create target for effects with original color
        target = EffectsModule.SurfaceTarget(baseSurface, (this.color[1], this.color[2], this.color[3], 255))
        
        # Apply effects
        try
            result = EffectRendererModule.apply_effects!(target, this.effects)
            if result isa EffectsModule.SurfaceTarget && result.surface != C_NULL
                # Verify renderer is still valid before creating texture
                if JulGame.Renderer == C_NULL
                    @error("Renderer became null during effects processing for $(this.name)")
                    SDL2.SDL_FreeSurface(result.surface)
                    return
                end
                
                # Convert surface to texture
                # Don't destroy old texture - it might be cached and used by other TextBoxes
                
                # Use CallSDLFunction like the old system for better error handling
                this.effectTexture = CallSDLFunction(SDL2.SDL_CreateTextureFromSurface, JulGame.Renderer, result.surface)
                
                if this.effectTexture != C_NULL
                    # Update size from the effect texture
                    w = Ref{Cint}(0); h = Ref{Cint}(0)
                    fmt = Ref{UInt32}(0); access = Ref{Cint}(0)
                    SDL2.SDL_QueryTexture(this.effectTexture, fmt, access, w, h)
                    this.size = Math.Vector2(
                        JulGame.logical_from_raster(w[], drawSize),
                        JulGame.logical_from_raster(h[], drawSize),
                    )
                    @debug "Effect texture created" name=this.name tex_ptr=this.effectTexture w=w[] h=h[]
                    # Set scaling mode according to JulGame.SCALE_QUALITY
                    SDL2.SDL_SetTextureScaleMode(this.effectTexture, get_scale_mode_from_quality())
                    
                    # Cache the result
                    cache_effect_texture(this.effectCacheKey, this.effectTexture)
                    
                    this.needsEffectUpdate = false
                else
                    @error("Failed to create texture from effect surface", name=this.name)
                end
                
                # Clean up the result surface
                if result.surface != baseSurface
                    SDL2.SDL_FreeSurface(result.surface)
                end
            else
                @error("Effects application returned invalid result", name=this.name)
            end
            
            # Clean up base surface if it wasn't consumed by effects
            if baseSurface != C_NULL && (!isdefined(result, :surface) || result.surface != baseSurface)
                SDL2.SDL_FreeSurface(baseSurface)
            end
        catch e
            JulGame.log_exception("Failed to apply effects to $(this.name)", e)
            # Clean up on error
            if baseSurface != C_NULL
                SDL2.SDL_FreeSurface(baseSurface)
            end
        end
    end
#= 
    function Base.setproperty!(this::TextBox, s::Symbol, x)
        try
            setfield!(this, s, x)
            if s == :text || s == :isActive || s == :textColor || s == :maxLineWidth || s == :wrapWords || s == :fontSize || s == :color
                if s == :text && length(x) == 0
                    setfield!(this, s, " ")# prevents segfault when text is empty
                end
                if this.isConstructed
                    @debug("rerendering text for $(this.name) because of $(s) = $(x)")
                    UI.rerender_text(this) # this line MUST stay inside the if for specific fields as we can't call this on fields that are used in this function
                end
            end
        catch e
            JulGame.log_exception("Error in TextBox", e)
        end
    end =#

    function UI.on_property_set(this::TextBox, property::Symbol)
        if property === :text && this.isConstructed
            path = this.fontPath == "" ? DEFAULT_FONT : this.fontPath
            needed = JulGame.resolve_font_path(path, this.text)
            if needed != this.openedFontPath
                UI.load_font(this, path)
            else
                UI.rerender_text(this)
            end
            return
        end
        if property === :textColor || property === :maxLineWidth || property === :wrapWords || property === :fontSize || property === :color
            if this.isConstructed
                @debug("rerendering text for $(this.name) because of $(property)")
                UI.rerender_text(this) # this line MUST stay inside the if for specific fields as we can't call this on fields that are used in this function
            end
        end
    end

    # Add methods to set and get the maximum line width
    function set_max_line_width(this::TextBox, maxWidth::Int)
        this.maxLineWidth = Math.TypeConversions.safe_int32_convert(maxWidth)
        UI.rerender_text(this)
    end
    
    # Add method to control word wrapping behavior
    function set_wrap_words(this::TextBox, wrapWords::Bool)
        this.wrapWords = wrapWords
        UI.rerender_text(this)
    end
    
    function get_wrap_words(this::TextBox)
        return this.wrapWords
    end
    
    """
        handle_window_resize(this::TextBox)

    Handles window resize events by recalculating the font size and reloading the font.
    This ensures text appears at the correct size after window resizing.

    # Arguments
    - `this::TextBox`: The TextBox object to update
    """
    function UI.handle_window_resize(this::TextBox)
        if this.font != C_NULL
            # Close the current font
            @debug("closing font from handle_window_resize")
            SDL2.TTF_CloseFont(this.font)
            this.font = C_NULL
            # Reload the font with the new scaled size
            UI.load_font(this, joinpath(this.fontPath))
            
            # Rerender the text
            UI.rerender_text(this)
        end
    end

    function UI.duplicate(this::TextBox, id::String = JulGame.generate_uuid())
        newTextBox = TextBox(this.text; 
        id=id, 
        name=this.name, 
        anchor=this.anchor.current_state,
        anchorOffset=this.anchorOffset, 
        isWorldEntity=this.isWorldEntity, 
        layer=this.layer,
        position=this.position, 
        clickEvents=this.clickEvents,
        hoverEnterEvents=this.hoverEnterEvents,
        hoverExitEvents=this.hoverExitEvents,
        isActive=this.isActive,
        persistentBetweenScenes=this.persistentBetweenScenes,
        color=this.color, 
        fontPath=this.fontPath, 
        fontSize=this.fontSize, 
        maxLineWidth=this.maxLineWidth, 
        wrapWords=this.wrapWords,
        parent=this.parent
    )
        UI.initialize(newTextBox)
        push!(JulGame.main_loop().scene.uiElements, newTextBox)
        return newTextBox
    end

    # --- Async text-effect prewarm (own worker + channel; not the sprite prewarm) ---
    # CPU surface bake on a worker thread; renderer upload on the main thread via
    # pump_text_effect_prewarm!. Requires Threads.nthreads() > 1.
    struct TextEffectPrewarmJob
        text::String
        fontPath::String
        fontSize::Int
        color::NTuple{4, Int}
        maxLineWidth::Int
        wrapWords::Bool
        effects::Vector{Any}
    end

    const TEXT_EFFECT_PREWARM_RESULTS = Channel{Tuple{String, Ptr{SDL2.SDL_Surface}}}(Inf)
    const TEXT_EFFECT_PREWARM_SUBMITTED = Set{String}()
    const TEXT_EFFECT_PREWARM_PENDING = Threads.Atomic{Int}(0)

    function _prewarm_job_signature(job::TextEffectPrewarmJob)::String
        # Split because `string` with more than 10 arguments is not inferable.
        return string(
            string(job.text, "|", job.color, "|", job.fontPath, "|", job.fontSize, "|"),
            string(serialize_effects(job.effects), "|", job.maxLineWidth, "|", job.wrapWords),
        )
    end

    function _open_font_for_prewarm(fontPath::String, fontSize::Int, text::AbstractString = "")
        fontPath = JulGame.resolve_font_path(fontPath, text)
        size32 = Math.TypeConversions.safe_int32_convert(fontSize)
        if fontPath == "Default" || fontPath == ""
            raw_data = JulGame.BUILT_IN_ASSETS["Font"]
            rw = SDL2.SDL_RWFromConstMem(pointer(raw_data), length(raw_data))
            rw == C_NULL && return C_NULL
            return SDL2.TTF_OpenFontRW(rw, 1, size32)
        end
        basePath = joinpath(JulGame.BasePath, "assets", "fonts")
        return SDL2.TTF_OpenFont(joinpath(basePath, fontPath), size32)
    end

    function compute_text_effect_prewarm_surface(job::TextEffectPrewarmJob)::Union{Nothing, Tuple{String, Ptr{SDL2.SDL_Surface}}}
        rasterSize = JulGame.raster_font_size(job.fontSize)
        font = _open_font_for_prewarm(job.fontPath, rasterSize, job.text)
        if font == C_NULL
            @warn "Text effect prewarm: failed to open font $(job.fontPath)"
            return nothing
        end
        color = SDL2.SDL_Color(
            Math.TypeConversions.safe_int32_convert(job.color[1]),
            Math.TypeConversions.safe_int32_convert(job.color[2]),
            Math.TypeConversions.safe_int32_convert(job.color[3]),
            Math.TypeConversions.safe_int32_convert(job.color[4]),
        )
        text = job.text == "" ? " " : job.text
        base = try
            render_blended_text(font, text, color, JulGame.raster_wrap_width(job.maxLineWidth, job.fontSize), job.wrapWords)
        finally
            SDL2.TTF_CloseFont(font)
        end
        if base == C_NULL
            @warn "Text effect prewarm: failed to render text"
            return nothing
        end
        arr = unsafe_wrap(Array, base, 10; own = false)
        size = Math.Vector2(
            JulGame.logical_from_raster(arr[1].w, job.fontSize),
            JulGame.logical_from_raster(arr[1].h, job.fontSize),
        )
        key = generate_effect_cache_key_from_parts(text, job.color, JulGame.resolve_font_path(job.fontPath, text), rasterSize, job.effects, size)
        target = EffectsModule.SurfaceTarget(base, job.color)
        processed = EffectRendererModule.process_effects_to_surface(base, job.effects, target)
        if processed == C_NULL
            SDL2.SDL_FreeSurface(base)
            return nothing
        end
        if processed != base
            SDL2.SDL_FreeSurface(base)
        end
        return (key, processed)
    end

    function finalize_text_effect_prewarm!(key::String, surface::Ptr{SDL2.SDL_Surface})
        if haskey(EFFECT_CACHE, key)
            SDL2.SDL_FreeSurface(surface)
            Threads.atomic_sub!(TEXT_EFFECT_PREWARM_PENDING, 1)
            return
        end
        texture = CallSDLFunction(SDL2.SDL_CreateTextureFromSurface, JulGame.Renderer, surface)
        if texture != C_NULL
            SDL2.SDL_SetTextureScaleMode(texture, get_scale_mode_from_quality())
            cache_effect_texture(key, texture)
        else
            @error "Text effect prewarm: failed to create texture: $(unsafe_string(SDL2.SDL_GetError()))"
        end
        SDL2.SDL_FreeSurface(surface)
        Threads.atomic_sub!(TEXT_EFFECT_PREWARM_PENDING, 1)
    end

    """
    Queue CPU-only text effect bakes on a dedicated worker thread. Uploads happen
    on the main thread via `pump_text_effect_prewarm!`. No-op if Julia has a
    single thread (avoids stealing battle frames). Duplicate jobs are ignored.
    """
    function prewarm_text_effect_textures!(jobs::Vector{TextEffectPrewarmJob})
        Threads.nthreads() <= 1 && return
        pending = TextEffectPrewarmJob[]
        for job in jobs
            sig = _prewarm_job_signature(job)
            if sig in TEXT_EFFECT_PREWARM_SUBMITTED
                continue
            end
            push!(TEXT_EFFECT_PREWARM_SUBMITTED, sig)
            push!(pending, job)
        end
        isempty(pending) && return
        Threads.atomic_add!(TEXT_EFFECT_PREWARM_PENDING, length(pending))
        Threads.@spawn begin
            for job in pending
                try
                    result = compute_text_effect_prewarm_surface(job)
                    if result === nothing
                        Threads.atomic_sub!(TEXT_EFFECT_PREWARM_PENDING, 1)
                    else
                        put!(TEXT_EFFECT_PREWARM_RESULTS, result)
                    end
                catch e
                    Threads.atomic_sub!(TEXT_EFFECT_PREWARM_PENDING, 1)
                    @error "Text effect prewarm failed: $e"
                end
            end
        end
    end

    function pump_text_effect_prewarm!()
        while isready(TEXT_EFFECT_PREWARM_RESULTS)
            key, surface = take!(TEXT_EFFECT_PREWARM_RESULTS)
            finalize_text_effect_prewarm!(key, surface)
        end
    end

    text_effect_prewarm_pending() = TEXT_EFFECT_PREWARM_PENDING[] > 0
end
