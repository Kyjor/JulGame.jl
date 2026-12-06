module Retro3DModule
    using ..JulGame
    import ..Rendering: AbstractWorldRenderPass, register_world_render_pass!, unregister_world_render_pass!, render_world_pass!, destroy_world_render_pass!

    include("Map.jl")
    include("Camera.jl")
    include("Raycaster.jl")
    include("SDLTexture.jl")

    export Retro3DMap, map_in_bounds, tile_at
    export Retro3DCamera, move_forward!, strafe!, rotate!
    export RayHit, Retro3DRenderer, cast_ray, render_frame!
    export Retro3DRenderPass, create_render_pass, destroy_render_pass!
end
