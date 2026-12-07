mutable struct Retro3DRenderPass{F} <: AbstractWorldRenderPass
    raycaster::Retro3DRenderer
    renderer::Ptr{SDL2.SDL_Renderer}
    texture::Ptr{SDL2.SDL_Texture}
    destination::Base.RefValue{SDL2.SDL_Rect}
    after_render!::F
end

function create_render_pass(
    raycaster::Retro3DRenderer,
    destination::SDL2.SDL_Rect;
    renderer::Ptr{SDL2.SDL_Renderer}=JulGame.Renderer,
    after_render! = nothing,
)
    if renderer == C_NULL
        throw(ArgumentError("A live SDL_Renderer is required for a Retro3D render pass"))
    end
    if destination.w <= 0 || destination.h <= 0
        throw(ArgumentError("Retro3D render-pass destination dimensions must be positive"))
    end

    texture = SDL2.SDL_CreateTexture(
        renderer,
        SDL2.SDL_PIXELFORMAT_RGBA8888,
        SDL2.SDL_TEXTUREACCESS_STREAMING,
        raycaster.width,
        raycaster.height,
    )
    if texture == C_NULL
        error("Failed to create Retro3D streaming texture: $(unsafe_string(SDL2.SDL_GetError()))")
    end

    if SDL2.SDL_SetTextureScaleMode(texture, SDL2.SDL_ScaleModeNearest) != 0
        @warn "Failed to set Retro3D texture to nearest-neighbor scaling: $(unsafe_string(SDL2.SDL_GetError()))"
    end

    pass = Retro3DRenderPass(raycaster, renderer, texture, Ref(destination), after_render!)
    register_world_render_pass!(pass)
    return pass
end

function create_render_pass(
    raycaster::Retro3DRenderer,
    output_width::Integer,
    output_height::Integer;
    renderer::Ptr{SDL2.SDL_Renderer}=JulGame.Renderer,
    after_render! = nothing,
)
    if output_width <= 0 || output_height <= 0 || output_width > typemax(Int32) || output_height > typemax(Int32)
        throw(ArgumentError("Retro3D output dimensions must be positive Int32 values"))
    end
    destination = SDL2.SDL_Rect(0, 0, Int32(output_width), Int32(output_height))
    return create_render_pass(raycaster, destination; renderer=renderer, after_render! = after_render!)
end

function render_world_pass!(pass::Retro3DRenderPass)
    render_frame!(pass.raycaster)
    if pass.after_render! !== nothing
        pass.after_render!(pass.raycaster)
    end
    pixels = pass.raycaster.framebuffer
    pitch = Int32(sizeof(UInt32) * pass.raycaster.width)
    update_result = GC.@preserve pixels begin
        SDL2.SDL_UpdateTexture(pass.texture, C_NULL, Ptr{Cvoid}(pointer(pixels)), pitch)
    end
    if update_result != 0
        @error "Failed to upload Retro3D frame: $(unsafe_string(SDL2.SDL_GetError()))"
        return nothing
    end

    if SDL2.SDL_RenderCopy(pass.renderer, pass.texture, C_NULL, pass.destination) != 0
        @error "Failed to draw Retro3D frame: $(unsafe_string(SDL2.SDL_GetError()))"
    end
    return nothing
end

function destroy_world_render_pass!(pass::Retro3DRenderPass)
    if pass.texture != C_NULL
        SDL2.SDL_DestroyTexture(pass.texture)
        pass.texture = C_NULL
    end
    pass.renderer = C_NULL
    return nothing
end

function destroy_render_pass!(pass::Retro3DRenderPass)
    unregister_world_render_pass!(pass)
    destroy_world_render_pass!(pass)
    return nothing
end
