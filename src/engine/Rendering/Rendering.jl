module Rendering
using ..JulGame

    export AbstractWorldRenderPass
    export register_world_render_pass!, unregister_world_render_pass!, render_world_passes!, cleanup_world_render_passes!
    export render_world_pass!, destroy_world_render_pass!

    abstract type AbstractWorldRenderPass end
    const WORLD_RENDER_PASSES = AbstractWorldRenderPass[]

    function register_world_render_pass!(pass::AbstractWorldRenderPass)
        for registered_pass in WORLD_RENDER_PASSES
            if registered_pass === pass
                return pass
            end
        end
        push!(WORLD_RENDER_PASSES, pass)
        return pass
    end

    function unregister_world_render_pass!(pass::AbstractWorldRenderPass)
        for index in eachindex(WORLD_RENDER_PASSES)
            if WORLD_RENDER_PASSES[index] === pass
                deleteat!(WORLD_RENDER_PASSES, index)
                return pass
            end
        end
        return pass
    end

    function render_world_pass!(pass::AbstractWorldRenderPass)
        throw(MethodError(render_world_pass!, (pass,)))
    end

    destroy_world_render_pass!(::AbstractWorldRenderPass) = nothing

    function render_world_passes!()
        for pass in WORLD_RENDER_PASSES
            render_world_pass!(pass)
        end
        return nothing
    end

    function cleanup_world_render_passes!()
        for pass in WORLD_RENDER_PASSES
            try
                destroy_world_render_pass!(pass)
            catch exception
                @error "Failed to clean up a world render pass" exception=(exception, catch_backtrace())
            end
        end
        empty!(WORLD_RENDER_PASSES)
        return nothing
    end

    function queue_render_function(render_function; isWorldEntity::Bool = true, layer::Int = 0)
        push!(JulGame.RENDER_FUNCTIONS, (function_to_call = render_function, isWorldEntity = isWorldEntity, layer = layer))
    end
end
