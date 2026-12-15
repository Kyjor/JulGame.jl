module TransformModule
    using ..Component.JulGame 
    import ..Component
    
    export Transform
    mutable struct Transform
        position::Math.Vector3f
        scale::Math.Vector3f
        rotation::Math.Vector3f
        screenPosition::Math.Vector2
        screenRotation::Math.Vector2
        parent::Union{JulGame.IEntity, Nothing}

        function Transform(position::Math.Vector3f = Math.Vector3f(0.0, 0.0, 0.0), scale::Math.Vector3f = Math.Vector3f(1.0, 1.0, 1.0), rotation::Math.Vector3f = Math.Vector3f(0.0, 0.0, 0.0), parent::Union{JulGame.IEntity, Nothing} = nothing)
            this = new()
            
            this.position = position
            this.scale = scale
            this.rotation = rotation
            this.screenPosition = Math.Vector2(0.0, 0.0)
            this.screenRotation = Math.Vector2(0.0, 0.0)
            this.parent = parent
            JulGame.unless_trimmed(_register_transform_observer)

            return this
        end   
    end     

    # `Transform` is not inlined, so a parent known only as `IEntity` reaches it through the dispatch over the concrete types.
    _transform_with_parent(parent, position, scale, rotation) = Transform(position, scale, rotation, parent)

    function Component.duplicate(this::Transform, parent::Any)
        owner = this.parent
        owner === nothing && return Transform(this.position, this.scale, this.rotation, nothing)
        return JulGame.dispatch_over_subtypes(_transform_with_parent, Val{JulGame.IEntity}(), JulGame.ErasedTarget(owner), this.position, this.scale, this.rotation)
    end

    function Component.is_mouse_hovering(this::Transform)
        mousePosition = JulGame.InputModule.get_mouse_position_in_world_space()
        if mousePosition.x >= this.position.x && mousePosition.x <= this.position.x + this.scale.x && mousePosition.y >= this.position.y && mousePosition.y <= this.position.y + this.scale.y
            return true
        end
        
        return false
    end

    function notify_transform_updated(this::Transform, property::Symbol, value)
        JulGame.EventsModule.ObserverModule.notify_observer(:updated_transform, (id = this.parent.id, property = property, oldValue = getfield(this, property), newValue = value))
    end

    Base.@constprop :aggressive function Base.setproperty!(this::Transform, property::Symbol, value::Any)
        # only log if the property is already defined
        if JulGame.IS_EDITOR && !JulGame.IS_EDITOR_PLAY_MODE && isdefined(this, property) && JulGame.engine_states.current_state == :game_mode && isdefined(this, :parent) && this.parent !== nothing
            #@debug "setting transform property $(property) to: $(value)"
            # Only the editor listens, so a trimmed game build leaves the notification out
            JulGame.unless_trimmed(notify_transform_updated, this, property, value)
        end
        # Call the default setproperty! behavior
        JulGame.set_field_converted!(this, property, value)
    end

    function _register_transform_observer()
        JulGame.EventsModule.ObserverModule.add_observer((event, data) -> on_notify(event, data))
    end

    function on_notify(event::Symbol, data::Any)
        if event == :updated_transform
          #  @debug "updated_transform oldValue: $(data.oldValue) newValue: $(data.newValue)"
        end
    end
end
