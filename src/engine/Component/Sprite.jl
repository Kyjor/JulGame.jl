module SpriteModule
    using ..Component.JulGame
    using ..Component.JulGame.ResourceModule
    import ..Component
    # Effects imports - will be available after Effects module is loaded
    import ..Component.JulGame as JG

    export Sprite
    struct Sprite
        color::NTuple{4, Int}
        crop::Union{Ptr{Nothing}, Math.Vector4}
        isFlipped::Bool
        imagePath::String
        layer::Int
        offset::Math.Vector2f
        position::Math.Vector2f
        rotation::Float64
        pixelsPerUnit::Int
        center::Math.Vector2f
        anchor::Symbol
    end

    export InternalSprite
    mutable struct InternalSprite <: JulGame.ISprite 
        imagePath::String
        layer::Int
        offset::Math.Vector2f
        center::Math.Vector2f
        rotation::Float64
        color::NTuple{4, Int}
        crop::Union{Ptr{Nothing}, Math.Vector4}
        isFlipped::Bool
        isFloatPrecision::Bool
        image::Union{Ptr{Nothing}, Ptr{SDL2.LibSDL2.SDL_Surface}}
        parent::JulGame.IEntity # Entity
        lastRenderedScreenPosition::Union{Math.Vector2f, Nothing}
        lastRenderedScreenSize::Union{Math.Vector2f, Nothing}
        pixelsPerUnit::Int
        size::Math.Vector2
        texture::Union{Ptr{Nothing}, Ptr{SDL2.LibSDL2.SDL_Texture}}
        position::Math.Vector2f
        anchor::Symbol
        #  effects support
        effects::Vector{Any}  # Will hold Effect objects
        effectTexture::Union{Ptr{Nothing}, Ptr{SDL2.LibSDL2.SDL_Texture}}
        effectSize::Math.Vector2  # Size of effect texture (may be larger due to glow padding)
        effectCacheKey::String  # Cache key for sharing effect textures
        needsEffectUpdate::Bool
        useEffectTexture::Bool  # Toggle to enable/disable effect texture rendering
        interactionScale::Float64  # Scale factor for hover/click hitbox (1.0 = full size, <1.0 = smaller)
        renderScale::Math.Vector2f
        
        function InternalSprite(parent::JulGame.IEntity, imagePath::String, crop::Union{Ptr{Nothing}, Math.Vector4}=C_NULL, isFlipped::Bool=false, color::NTuple{4, Int} = (255,255,255,255), isCreatedInEditor::Bool=false; pixelsPerUnit::Int=0, position::Math.Vector2f = Math.Vector2f(0,0), rotation::Float64 = 0.0, layer::Int = 0, center::Math.Vector2f = Math.Vector2f(0.5,0.5), anchor::Symbol = :center, offset::Math.Vector2f = Math.Vector2f(0,0))
            this = new()

            this.offset = offset
            this.isFlipped = isFlipped
            @debug "attemping to load sprite with path: $(imagePath)"
            this.color = color
            this.imagePath = imagePath
            this.center = center
            this.crop = crop
            this.image = C_NULL
            this.layer = layer
            this.parent = parent
            this.pixelsPerUnit = pixelsPerUnit
            this.position = position
            this.rotation = rotation
            this.texture = C_NULL
            this.isFloatPrecision = false
            this.lastRenderedScreenPosition = nothing
            this.lastRenderedScreenSize = nothing
            this.anchor = anchor

            # Initialize effects
            this.effects = Any[]
            this.effectTexture = C_NULL
            this.effectSize = Math.Vector2(0, 0)
            this.effectCacheKey = ""
            this.needsEffectUpdate = false
            this.useEffectTexture = true  # Default to showing effects when applied
            this.interactionScale = 1.0  # Default to full-size hitbox
            this.renderScale = Math.Vector2f(1.0, 1.0)

            # Early returns
            if isCreatedInEditor
                return this
            end

            @static if JulGame.WASM_BUILD
                loaded = JulGame.PlatformModule.load_rgba(joinpath(JulGame.BasePath, "assets", "images", imagePath))
                if loaded !== nothing
                    JulGame.PlatformModule.store_image!(imagePath, loaded)
                    this.size = Math.Vector2(loaded.width, loaded.height)
                end
            else
                Component.load_image(this, imagePath)
                if this.image == C_NULL
                    error = unsafe_string(SDL2.SDL_GetError())
                    @error(string("Couldn't open image! path: $(fullPath) SDL Error: ", error))
                    return
                end
                surface = unsafe_wrap(Array, this.image, 10; own = false)
                this.size = Math.Vector2(surface[1].w, surface[1].h)
            end

            return this
        end
    end

    include(joinpath(@__DIR__, "Sprite", "constants.jl"))
    include(joinpath(@__DIR__, "Sprite", "effects_functions.jl"))

    function _static_sprite_anchor(anchor::Symbol)::Int32
        anchor === :top && return Int32(1)
        anchor === :bottom && return Int32(2)
        anchor === :left && return Int32(3)
        anchor === :right && return Int32(4)
        anchor === :topleft && return Int32(5)
        anchor === :topright && return Int32(6)
        anchor === :bottomleft && return Int32(7)
        anchor === :bottomright && return Int32(8)
        return Int32(0)
    end
    
    function Component.draw(this::InternalSprite, camera)
        @static if JulGame.WASM_BUILD
            return JulGame.PlatformModule.draw_sprite(this, camera)
        else
        if this.image == C_NULL || JulGame.Renderer::Ptr{SDL2.SDL_Renderer} == C_NULL
            return
        end

        using_effect_texture = this.useEffectTexture && length(this.effects) > 0 && this.effectTexture != C_NULL
        # The static draw path does not know about renderScale.
        has_render_scale = this.renderScale.x != 1.0 || this.renderScale.y != 1.0
        if JGStaticModule.LIB_AVAILABLE && !(length(this.effects) > 0 && this.needsEffectUpdate) && !using_effect_texture && !has_render_scale
            if this.texture == C_NULL && this.image != C_NULL
                this.texture = get_or_create_texture(this.imagePath, this.image)
                Component.set_color(this)
            end
            if this.texture == C_NULL
                return
            end
            has_crop = Int32(0)
            crop_x = Int32(0)
            crop_y = Int32(0)
            crop_z = Int32(0)
            crop_t = Int32(0)
            if this.crop != C_NULL && this.crop != Math.Vector4(0, 0, 0, 0)
                has_crop = Int32(1)
                crop_x = Int32(this.crop.x)
                crop_y = Int32(this.crop.y)
                crop_z = Int32(this.crop.z)
                crop_t = Int32(this.crop.t)
            end
            camera_ptr = camera === nothing ? C_NULL : pointer_from_objref(camera)
            screen_rect = zeros(Float64, 4)
            render_status = GC.@preserve screen_rect ccall(
                (:static_draw_sprite, JGStaticModule.LIB_PATH),
                Int32,
                (
                    Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid}, Ptr{Cvoid},
                    Int64, Int64,
                    Int32, Int32, Int32, Int32, Int32,
                    Int32, Int32,
                    Int64, Int32, Int32, Int32,
                    Ptr{Float64},
                ),
                pointer_from_objref(this),
                Ptr{Cvoid}(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}),
                camera_ptr,
                Ptr{Cvoid}(this.texture),
                pointer_from_objref(this.parent.transform),
                reinterpret(Int64, Float64(JulGame.SCALE_UNITS)),
                Int64(JulGame.PIXELS_PER_UNIT),
                has_crop, crop_x, crop_y, crop_z, crop_t,
                Int32(this.size.x), Int32(this.size.y),
                Int64(this.pixelsPerUnit),
                Int32(this.isFlipped),
                Int32(this.isFloatPrecision),
                _static_sprite_anchor(this.anchor),
                pointer(screen_rect),
            )
            if all(isfinite, screen_rect)
                this.lastRenderedScreenPosition = Math.Vector2f(screen_rect[1], screen_rect[2])
                this.lastRenderedScreenSize = Math.Vector2f(screen_rect[3], screen_rect[4])
            else
                this.lastRenderedScreenPosition = nothing
                this.lastRenderedScreenSize = nothing
            end
            if render_status != 0
                if get(TEXTURE_CACHE, this.imagePath, C_NULL) == this.texture
                    delete!(TEXTURE_CACHE, this.imagePath)
                end
                this.texture = C_NULL
            end
            return
        end
        
        # Update effects if needed
        if length(this.effects) > 0 && this.needsEffectUpdate
            update_effects(this)
        end
    
        # Use effect texture if available and enabled, otherwise use regular texture
        texture_to_render = nothing
        if this.useEffectTexture && length(this.effects) > 0 && this.effectTexture != C_NULL
            texture_to_render = this.effectTexture
        else
            # Create or get cached texture if it doesn't exist
            if this.texture == C_NULL && this.image != C_NULL
                this.texture = get_or_create_texture(this.imagePath, this.image)
                Component.set_color(this)
            end
            texture_to_render = this.texture
        end

        if texture_to_render == C_NULL
            return
        end
    
        # Check and set color if necessary (for both regular and effect textures)
        colorRefs = (Ref(UInt8(0)), Ref(UInt8(0)), Ref(UInt8(0)))
        alphaRef = Ref(UInt8(0))
        SDL2.SDL_GetTextureColorMod(texture_to_render, colorRefs...)
        SDL2.SDL_GetTextureAlphaMod(texture_to_render, alphaRef)
        if colorRefs[1][] != this.color[1] || colorRefs[2][] != this.color[2] || colorRefs[3][] != this.color[3] || this.color[4] != alphaRef[]
            SDL2.SDL_SetTextureColorMod(texture_to_render, UInt8(clamp(this.color[1], 0, 255)), UInt8(clamp(this.color[2], 0, 255)), UInt8(clamp(this.color[3], 0, 255)))
            SDL2.SDL_SetTextureAlphaMod(texture_to_render, UInt8(clamp(this.color[4], 0, 255)))
        end
    
        S = JulGame.pixels_per_world_unit(camera)
        # Calculate camera difference
        cameraDiff = camera !== nothing ? 
            Math.Vector2((camera.position.x + camera.offset.x) * S, (camera.position.y + camera.offset.y) * S) : 
            Math.Vector2(0, 0)
    
        # Calculate position
        position = this.parent.transform.position
    
        # Calculate source rectangle
        srcRect = (this.crop == Math.Vector4(0, 0, 0, 0) || this.crop == C_NULL) ? C_NULL : Ref(SDL2.SDL_Rect(this.crop.x, this.crop.y, this.crop.z, this.crop.t))
    
        # Calculate pixels per unit
        ppu = this.pixelsPerUnit > 0 ? this.pixelsPerUnit : JulGame.PIXELS_PER_UNIT
    
        # Check if using effect texture
        usingEffectTex = texture_to_render == this.effectTexture && this.effectSize != Math.Vector2(0, 0)
        
        # Always use original sprite size for positioning calculations
        crop = this.crop == C_NULL ? Math.Vector4(0, 0, 0, 0) : this.crop
        cropWidth = srcRect == C_NULL ? this.size.x : crop.z
        cropHeight = srcRect == C_NULL ? this.size.y : crop.t
        scaleX = this.parent.transform.scale.x
        scaleY = this.parent.transform.scale.y
    
        # Compute position adjustment
        # VERBOSE because of transpiler 
        adjustedX = position.x
        adjustedX += this.offset.x
        adjustedX *= S
        adjustedX -= cameraDiff.x
        adjustedY = position.y
        adjustedY += this.offset.y
        adjustedY *= S
        adjustedY -= cameraDiff.y
    
        # Handle pixelsPerUnit == 0 (use true size without scaling)
        scaledWidth = 0.0
        scaledHeight = 0.0
        if this.pixelsPerUnit == 0
            scaledWidth = cropWidth * scaleX * S / 64.0
            scaledHeight = cropHeight * scaleY * S / 64.0
        else
            # Use pixelsPerUnit or default PIXELS_PER_UNIT for scaling
            ppu = this.pixelsPerUnit > 0 ? this.pixelsPerUnit : JulGame.PIXELS_PER_UNIT
            scaleFactor = S / ppu
            scaledWidth = cropWidth * scaleFactor * scaleX
            scaledHeight = cropHeight * scaleFactor * scaleY
        end
    
        # Compute position based on anchor (using original sprite dimensions)
        centeredX = adjustedX
        centeredY = adjustedY
        
        # Apply anchor positioning
        if this.anchor == :center
            # Center anchor (default behavior)
            centeredX -= (scaledWidth - S * scaleX) / 2
            centeredY -= (scaledHeight - S * scaleY) / 2
        elseif this.anchor == :top
            # Top anchor
            centeredX -= (scaledWidth - S * scaleX) / 2
            # No adjustment for Y
        elseif this.anchor == :bottom
            # Bottom anchor
            centeredX -= (scaledWidth - S * scaleX) / 2
            centeredY -= (scaledHeight - S * scaleY)
        elseif this.anchor == :left
            # Left anchor
            centeredY -= (scaledHeight - S * scaleY) / 2
            # No adjustment for X
        elseif this.anchor == :right
            # Right anchor
            centeredX -= (scaledWidth - S * scaleX)
            centeredY -= (scaledHeight - S * scaleY) / 2
        elseif this.anchor == :topleft
            # Top-left anchor
            # No adjustment needed
        elseif this.anchor == :topright
            # Top-right anchor
            centeredX -= (scaledWidth - S * scaleX)
        elseif this.anchor == :bottomleft
            # Bottom-left anchor
            centeredY -= (scaledHeight - S * scaleY)
        elseif this.anchor == :bottomright
            # Bottom-right anchor
            centeredX -= (scaledWidth - S * scaleX)
            centeredY -= (scaledHeight - S * scaleY)
        end
        
        # AFTER anchor positioning: expand render size for effect texture and offset to center it
        if usingEffectTex
            scaleFactor = this.pixelsPerUnit == 0 ? (S / 64.0) : (S / ppu)
            effectScaledWidth = this.effectSize.x * scaleFactor * scaleX
            effectScaledHeight = this.effectSize.y * scaleFactor * scaleY
            # Offset to center the larger effect texture over the original sprite position
            centeredX -= (effectScaledWidth - scaledWidth) / 2
            centeredY -= (effectScaledHeight - scaledHeight) / 2
            # Use effect dimensions for rendering
            scaledWidth = effectScaledWidth
            scaledHeight = effectScaledHeight
        end

        renderScaleX = this.renderScale.x
        renderScaleY = this.renderScale.y
        if renderScaleX != 1 || renderScaleY != 1
            centeredX -= scaledWidth * (renderScaleX - 1) / 2
            centeredY -= scaledHeight * (renderScaleY - 1) / 2
            scaledWidth *= renderScaleX
            scaledHeight *= renderScaleY
        end
    
        # Select float or integer precision
        dstRect = Ref(SDL2.SDL_FRect(centeredX, centeredY, scaledWidth, scaledHeight))
        if !this.isFloatPrecision
            dstRect = Ref(SDL2.SDL_Rect(
                Math.TypeConversions.safe_int32_convert(round(centeredX)),
                Math.TypeConversions.safe_int32_convert(round(centeredY)),
                Math.TypeConversions.safe_int32_convert(round(scaledWidth)),
                Math.TypeConversions.safe_int32_convert(round(scaledHeight))
            ))
        end
    
        # Calculate center for rotation
        calculatedCenter = Math.Vector2(dstRect[].w * (this.center.x % 1), dstRect[].h * (this.center.y % 1))
        rotationCenter = !this.isFloatPrecision ? 
            Ref(SDL2.SDL_Point(Math.TypeConversions.safe_int32_convert(round(calculatedCenter.x)), Math.TypeConversions.safe_int32_convert(round(calculatedCenter.y)))) :
            Ref(SDL2.SDL_FPoint(calculatedCenter.x, calculatedCenter.y))
    
        this.lastRenderedScreenPosition = Math.Vector2f(Float64(dstRect[].x), Float64(dstRect[].y))
        this.lastRenderedScreenSize = Math.Vector2f(Float64(dstRect[].w), Float64(dstRect[].h))
        # Render with appropriate precision
        renderFn = this.isFloatPrecision ? SDL2.SDL_RenderCopyExF : SDL2.SDL_RenderCopyEx
        if renderFn(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, texture_to_render, srcRect, dstRect, this.rotation, rotationCenter, this.isFlipped ? SDL2.SDL_FLIP_HORIZONTAL : SDL2.SDL_FLIP_NONE) != 0
            error = unsafe_string(SDL2.SDL_GetError())
            @error("Failed to render sprite $(this.imagePath): $error")
            # Self-heal: drop the (likely dangling) texture so the next draw
            # recreates it from this.image instead of erroring every frame.
            if texture_to_render == this.texture
                if get(TEXTURE_CACHE, this.imagePath, C_NULL) == this.texture
                    delete!(TEXTURE_CACHE, this.imagePath)
                end
                this.texture = C_NULL
            end
        end
        end
    end

    function Component.initialize(this::InternalSprite)
        if this.image == C_NULL
            return
        end

        this.texture = get_or_create_texture(this.imagePath, this.image)
    end

    function Component.flip(this::InternalSprite)
        this.isFlipped = !this.isFlipped
    end

    # Shared texture cache for base images (keyed by image path) — TEXTURE_CACHE in constants.jl

    # Shared surface cache for base images (keyed by image path). Sprites that
    # use the same image share one decoded surface instead of re-decoding the
    # PNG on every spawn. Cached surfaces are owned by the cache: they must
    # never be freed by individual sprites (see is_shared_surface guards).
    const SURFACE_CACHE = Dict{String, Ptr{SDL2.LibSDL2.SDL_Surface}}()
    const SURFACE_CACHE_PTRS = Set{Ptr{SDL2.LibSDL2.SDL_Surface}}()

    is_shared_surface(surface)::Bool = surface in SURFACE_CACHE_PTRS

    function get_or_load_surface(fullPath::String, imagePath::String)
        @static if JulGame.WASM_BUILD
            return C_NULL
        else
        if JGStaticModule.LIB_AVAILABLE
            cached = get(SURFACE_CACHE, imagePath, C_NULL)
            if cached != C_NULL
                return cached
            end
            base_path = JulGame.BasePath
            surface = GC.@preserve base_path imagePath ccall(
                (:static_load_image, JGStaticModule.LIB_PATH),
                Ptr{Cvoid},
                (Ptr{UInt8}, Ptr{UInt8}),
                pointer(base_path),
                pointer(imagePath),
            )
            if surface != C_NULL
                typed_surface = Ptr{SDL2.LibSDL2.SDL_Surface}(surface)
                SURFACE_CACHE[imagePath] = typed_surface
                push!(SURFACE_CACHE_PTRS, typed_surface)
            end
            return surface == C_NULL ? Ptr{SDL2.LibSDL2.SDL_Surface}(C_NULL) : Ptr{SDL2.LibSDL2.SDL_Surface}(surface)
        end
        cached = get(SURFACE_CACHE, imagePath, C_NULL)
        if cached != C_NULL
            return cached
        end
        surface = load_image_sdl(fullPath, imagePath)
        if surface != C_NULL
            SURFACE_CACHE[imagePath] = surface
            push!(SURFACE_CACHE_PTRS, surface)
        end
        return surface
        end
    end

    function clear_surface_cache()
        for (_, surface) in SURFACE_CACHE
            if surface != C_NULL
                SDL2.SDL_FreeSurface(surface)
            end
        end
        empty!(SURFACE_CACHE)
        empty!(SURFACE_CACHE_PTRS)
    end

    function get_or_create_texture(imagePath::String, surface::Ptr{SDL2.LibSDL2.SDL_Surface})
        @static if JulGame.WASM_BUILD
            return nothing
        else


        if haskey(TEXTURE_CACHE, imagePath)
            @debug("Using cached texture for: $(imagePath)")
            return TEXTURE_CACHE[imagePath]
        end
        if JGStaticModule.LIB_AVAILABLE
            tex = ccall(
                (:static_create_texture_from_surface, JGStaticModule.LIB_PATH),
                Ptr{Cvoid},
                (Ptr{Cvoid}, Ptr{Cvoid}),
                Ptr{Cvoid}(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}),
                Ptr{Cvoid}(surface),
            )
            if tex != C_NULL
                typed_texture = Ptr{SDL2.LibSDL2.SDL_Texture}(tex)
                @debug("Created and cached texture for: $(imagePath)")
                return typed_texture
            else
                @error("Failed to create texture for: $(imagePath)")
            end
            return C_NULL
        end
        tex = SDL2.SDL_CreateTextureFromSurface(JulGame.Renderer::Ptr{SDL2.SDL_Renderer}, surface)
        if tex != C_NULL
            TEXTURE_CACHE[imagePath] = tex
            @debug("Created and cached texture for: $(imagePath)")
        else
            @error("Failed to create texture for: $(imagePath)")
        end
        return tex
    
        end
end
    
    # --- Async effect-texture prewarm -------------------------------------
    # The expensive part of baking an effect texture (e.g. OuterGlow) is pure
    # CPU surface processing. When Julia runs with more than one thread, that
    # half runs on a worker thread; the renderer-bound half (texture upload)
    # always runs on the main thread via pump_effect_prewarm!, which the game
    # loop calls once per frame. With a single thread, jobs are processed one
    # per frame to bound the hitch. Only CPU-only effects are supported
    # (anything that needs the renderer, e.g. TextureFill, must not be used).
    const EFFECT_PREWARM_RESULTS = Channel{Tuple{String, Ptr{SDL2.SDL_Surface}}}(Inf)
    const EFFECT_PREWARM_SYNC_QUEUE = Vector{Tuple{String, Vector{Any}}}()
    const EFFECT_PREWARM_SUBMITTED = Set{String}()
    const EFFECT_PREWARM_PENDING = Threads.Atomic{Int}(0)

    # Thread-safe half: loads a private copy of the image (never the live
    # sprite surface) and runs the CPU-only effect pipeline.
    function compute_effect_prewarm_surface(imagePath::String, effects::Vector{Any})::Union{Nothing, Tuple{String, Ptr{SDL2.SDL_Surface}}}
        @static if JulGame.WASM_BUILD
            return nothing
        else


        fullPath = joinpath(BasePath, "assets", "images", imagePath)
        base = load_image_sdl(fullPath, imagePath)
        if base == C_NULL
            @warn "Effect prewarm: failed to load image $(imagePath)"
            return nothing
        end
        arr = unsafe_wrap(Array, base, 10; own = false)
        # NOTE: do not read SPRITE_EFFECT_CACHE here - this may run on a worker
        # thread while the main thread mutates the Dict. Duplicates are dropped
        # in finalize_effect_prewarm! on the main thread instead.
        key = generate_effect_cache_key(imagePath, Math.Vector2(arr[1].w, arr[1].h), effects)
        target = JG.EffectsModule.SurfaceTarget(base)
        processed = JG.EffectRendererModule.process_effects_to_surface_cached(base, effects, target)
        if processed == C_NULL || processed == base
            SDL2.SDL_FreeSurface(base)
            return nothing
        end
        SDL2.SDL_FreeSurface(base)
        return (key, processed)
    
        end
end

    # Main-thread half: upload a processed surface into the shared cache.
    function finalize_effect_prewarm!(key::String, surface::Ptr{SDL2.SDL_Surface})
        @static if JulGame.WASM_BUILD
            return nothing
        else


        if haskey(SPRITE_EFFECT_CACHE, key)
            # Something else (e.g. an actual hover) already baked this key
            SDL2.SDL_FreeSurface(surface)
            Threads.atomic_sub!(EFFECT_PREWARM_PENDING, 1)
            return
        end
        texture = SDL2.SDL_CreateTextureFromSurface(JulGame.Renderer, surface)
        if texture != C_NULL
            SDL2.SDL_SetTextureBlendMode(texture, SDL2.SDL_BLENDMODE_BLEND)
            arr = unsafe_wrap(Array, surface, 10; own = false)
            SPRITE_EFFECT_CACHE[key] = (texture, Math.Vector2(arr[1].w, arr[1].h))
            @debug "Effect prewarm: cached texture" key=key
        else
            @error "Effect prewarm: failed to create texture: $(unsafe_string(SDL2.SDL_GetError()))"
        end
        SDL2.SDL_FreeSurface(surface)
        Threads.atomic_sub!(EFFECT_PREWARM_PENDING, 1)
    
        end
end

    """
        prewarm_effect_textures!(jobs)

    Queue effect textures to be baked ahead of time so the first
    `apply_effects!` on a matching sprite is a cache hit instead of a frame
    spike. `jobs` is a vector of `(imagePath, effects)` tuples. Duplicate
    submissions are ignored, so this is safe to call multiple times.
    """
    function prewarm_effect_textures!(jobs::Vector)
        for (imagePath, effects) in jobs
            effects_any = Any[e for e in effects]
            signature = string(imagePath, "|", JG.EffectsModule.serialize_effects(effects_any))
            if signature in EFFECT_PREWARM_SUBMITTED
                continue
            end
            push!(EFFECT_PREWARM_SUBMITTED, signature)
            Threads.atomic_add!(EFFECT_PREWARM_PENDING, 1)
            if !JG.is_wasm_target() && Threads.nthreads() > 1
                Threads.@spawn begin
                    try
                        result = compute_effect_prewarm_surface(imagePath, effects_any)
                        if result === nothing
                            Threads.atomic_sub!(EFFECT_PREWARM_PENDING, 1)
                        else
                            put!(EFFECT_PREWARM_RESULTS, result)
                        end
                    catch e
                        Threads.atomic_sub!(EFFECT_PREWARM_PENDING, 1)
                        @error "Effect prewarm failed for $(imagePath): $e"
                    end
                end
            else
                push!(EFFECT_PREWARM_SYNC_QUEUE, (String(imagePath), effects_any))
            end
        end
    end

    # Called once per frame from the game loop (main thread).
    function pump_effect_prewarm!()
        while isready(EFFECT_PREWARM_RESULTS)
            key, surface = take!(EFFECT_PREWARM_RESULTS)
            finalize_effect_prewarm!(key, surface)
        end
        # Single-threaded fallback: bake one job per frame to bound the hitch.
        if !isempty(EFFECT_PREWARM_SYNC_QUEUE)
            imagePath, effects = popfirst!(EFFECT_PREWARM_SYNC_QUEUE)
            try
                result = compute_effect_prewarm_surface(imagePath, effects)
                if result === nothing
                    Threads.atomic_sub!(EFFECT_PREWARM_PENDING, 1)
                else
                    finalize_effect_prewarm!(result[1], result[2])
                end
            catch e
                Threads.atomic_sub!(EFFECT_PREWARM_PENDING, 1)
                @error "Effect prewarm failed for $(imagePath): $e"
            end
        end
    end

    effect_prewarm_pending() = EFFECT_PREWARM_PENDING[] > 0

    function Component.load_image(this::InternalSprite, imagePath::String)
        @static if JulGame.WASM_BUILD
            return nothing
        else


        if JGStaticModule.LIB_AVAILABLE
            ccall((:static_sdl_clear_error, JGStaticModule.LIB_PATH), Cvoid, ())
            this.image = get_or_load_surface(imagePath, imagePath)
            if this.image == C_NULL
                @error("Couldn't open image '$imagePath'!")
                return
            end
            size_xy = Vector{Int32}(undef, 2)
            GC.@preserve size_xy ccall(
                (:static_surface_size, JGStaticModule.LIB_PATH),
                Cvoid,
                (Ptr{Cvoid}, Ptr{Int32}),
                Ptr{Cvoid}(this.image),
                pointer(size_xy),
            )
            this.size = Math.Vector2(size_xy[1], size_xy[2])
            this.image = Ptr{SDL2.LibSDL2.SDL_Surface}(this.image)
            this.texture = get_or_create_texture(this.imagePath, this.image)
            if this.texture == C_NULL
                @error("Failed to create texture from image.")
                return
            end
            Component.set_color(this)
            return
        end
        SDL2.SDL_ClearError()

        fullPath = joinpath(BasePath, "assets", "images", imagePath)
        this.image = get_or_load_surface(fullPath, imagePath)
        error = unsafe_string(SDL2.SDL_GetError())
    
        # if length(error) > 0 || this.image == C_NULL
        #     try
        #         throw(error)
        #     catch e
        #         @error("Error loading image '$imagePath'! SDL Error: ", e)
        #         Base.show_backtrace(stdout, catch_backtrace()) # Backtrace won't be shown if we don't throw the error
        #     end
        #     SDL2.SDL_ClearError()
    
        #     # Load from byte array
        #     this.image = load_fallback_image()
        #     setfield!(this, :imagePath, "fallback.png")
        #     this.pixelsPerUnit = 0
        #     if this.image == C_NULL
        #         @error("Fallback image also failed to load! $(unsafe_string(SDL2.SDL_GetError()))")
        #         return
        #     end
        # elseif this.imagePath != imagePath
        #     this.imagePath = imagePath
        # end

        # A missing file leaves a null surface. Wrapping that pointer segfaults.
        if this.image == C_NULL
            @error("Couldn't open image '$imagePath'! SDL Error: $(error)")
            return
        end

        # Get image size
        surface = unsafe_wrap(Array, this.image, 10; own = false)
        this.size = Math.Vector2(surface[1].w, surface[1].h)

        # Create or get cached texture
        this.texture = get_or_create_texture(this.imagePath, this.image)

        if this.texture == C_NULL
            @error("Failed to create texture from image.")
            return
        end

        Component.set_color(this)
    
        end
end

    function load_image_sdl(fullPath::String, imagePath::String)
        @static if JulGame.WASM_BUILD
            return nothing
        else


        if JGStaticModule.LIB_AVAILABLE
            base_path = JulGame.BasePath
            return GC.@preserve base_path imagePath ccall(
                (:static_load_image, JGStaticModule.LIB_PATH),
                Ptr{Cvoid},
                (Ptr{UInt8}, Ptr{UInt8}),
                pointer(base_path),
                pointer(imagePath),
            )
        end
        commaSeparatedPath = JulGame.get_comma_separated_path(imagePath)
        if haskey(JulGame.IMAGE_CACHE, commaSeparatedPath)
            raw_data = JulGame.IMAGE_CACHE[commaSeparatedPath]
            rw = SDL2.SDL_RWFromConstMem(pointer(raw_data), length(raw_data))
            if rw != C_NULL
                @debug("loading image from cache")
                @debug("comma separated path: ", commaSeparatedPath)
                return SDL2.IMG_Load_RW(rw, 1)
            end
        end
        @debug "Loading image from disk $(fullPath) for sprite, there are $(length(JulGame.IMAGE_CACHE)) images in cache"

        return SDL2.IMG_Load(fullPath)
    
        end
end

    function Component.destroy(this::InternalSprite)
        @static if JulGame.WASM_BUILD
            this.image = C_NULL
            this.texture = C_NULL
            return nothing
        else
        if this.image == C_NULL
            return
        end

        if JGStaticModule.LIB_AVAILABLE
            if this.texture != C_NULL && !haskey(TEXTURE_CACHE, this.imagePath)
                ccall((:static_destroy_texture, JGStaticModule.LIB_PATH), Cvoid, (Ptr{Cvoid},), Ptr{Cvoid}(this.texture))
            end
            if !is_shared_surface(this.image)
                ccall((:static_free_surface, JGStaticModule.LIB_PATH), Cvoid, (Ptr{Cvoid},), Ptr{Cvoid}(this.image))
            end
            this.image = C_NULL
            this.texture = C_NULL
            return
        end
        # Only destroy texture if it's not in the shared cache
        if this.texture != C_NULL && !haskey(TEXTURE_CACHE, this.imagePath)
            SDL2.SDL_DestroyTexture(this.texture)
        end
        # Shared surfaces are owned by SURFACE_CACHE; only free sprite-owned
        # surfaces (e.g. replaced by ImageFX, or the fallback image).
        if !is_shared_surface(this.image)
            SDL2.SDL_FreeSurface(this.image)
        end
        this.image = C_NULL
        this.texture = C_NULL
        return nothing
        end
    end

    function Component.set_color(this::InternalSprite)
        @static if JulGame.WASM_BUILD
            return nothing
        else


        if JGStaticModule.LIB_AVAILABLE
            ccall(
                (:static_set_texture_color, JGStaticModule.LIB_PATH),
                Cvoid,
                (Ptr{Cvoid}, Int32, Int32, Int32, Int32),
                Ptr{Cvoid}(this.texture),
                Int32(this.color[1]),
                Int32(this.color[2]),
                Int32(this.color[3]),
                Int32(this.color[4]),
            )
            return
        end
        SDL2.SDL_SetTextureColorMod(this.texture, UInt8(clamp(this.color[1], 0, 255)), UInt8(clamp(this.color[2], 0, 255)), UInt8(clamp(this.color[3], 0, 255)));
        SDL2.SDL_SetTextureAlphaMod(this.texture, UInt8(clamp(this.color[4], 0, 255)));
    
        end
end

    function Component.duplicate(this::InternalSprite, parent::Any)
        newSprite = InternalSprite(parent, this.imagePath, this.crop, this.isFlipped, this.color, false; pixelsPerUnit=this.pixelsPerUnit, position=this.position, rotation=this.rotation, layer=this.layer, center=this.center, anchor=this.anchor, offset=this.offset)
        newSprite.interactionScale = this.interactionScale
        newSprite.renderScale = this.renderScale
        Component.initialize(newSprite)
        return newSprite
    end

    function Component.is_mouse_hovering(this::InternalSprite)
       # TODO: check if the mouse is hovering over any of the sprites pixels
       return false
    end

    JulGame.as_sprite(sprite::InternalSprite)::InternalSprite = sprite
    @inline JulGame.as_sprite(sprite::JulGame.ISprite)::InternalSprite = sprite::InternalSprite

    Base.@constprop :aggressive function Base.setproperty!(this::InternalSprite, s::Symbol, x)
        @debug("setting sprite property $(s) to: $(x)")
        try
            if s == :imagePath
                @debug("setting imagePath to: $(x)")
                if !isdefined(this, :imagePath) || (this.imagePath != x && length(x) > 0)
                    # Reload the image, cleaning up the old one first
                    setfield!(this, s, String(x))
                    Component.load_image(this, String(x))
                end
                return
            end
            
            setfield!(this, s, x)
        catch e
            JulGame.log_exception("Error setting sprite property $(s)", e)
        end
    end
end
