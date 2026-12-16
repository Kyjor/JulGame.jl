module EntityModule
    using UUIDs
    using ..JulGame.AnimationModule
    using ..JulGame.AnimatorModule
    using ..JulGame.ColliderModule
    using ..JulGame.Math
    using ..JulGame.RigidbodyModule
    using ..JulGame.ShapeModule
    using ..JulGame.SoundSourceModule
    using ..JulGame.SpriteModule
    using ..JulGame.TransformModule
    import ..JulGame: Component
    import ..JulGame
    using ..JulGame: ClickCallback, HoverCallback

    export Entity, ScriptSpec

    "A script declared in a scene file, constructed later by `SceneBuilderModule.add_scripts_to_entities`."
    struct ScriptSpec
        name::String
        fields::JulGame.SceneJSON.JSONValue
    end

    mutable struct Entity <: JulGame.IEntity
        id::String
        name::String
        isActive::Bool
        persistentBetweenScenes::Bool
        transform::Transform
        scripts::Vector{JulGame.Script}
        pendingScripts::Vector{ScriptSpec}
        parent::Union{Entity, Nothing}
        animator::Union{InternalAnimator, Ptr{Nothing}}
        collider::Union{InternalCollider, Ptr{Nothing}}
        rigidbody::Union{InternalRigidbody, Ptr{Nothing}}
        shape::Union{InternalShape, Ptr{Nothing}}
        soundSource::Union{InternalSoundSource, Ptr{Nothing}}
        sprite::Union{InternalSprite, Ptr{Nothing}}

        clickEvents::Vector{ClickCallback}
        hoverEnterEvents::Vector{HoverCallback}
        hoverExitEvents::Vector{HoverCallback}
        isHovered::Bool
        forceClickCheck::Bool
        ignoreInputEvents::Bool

        function Entity(name::String, id::String, transform::Transform)
            entity = new(
                id,
                name,
                true,
                false,
                transform,
                JulGame.Script[],
                ScriptSpec[],
                nothing,
                C_NULL,
                C_NULL,
                C_NULL,
                C_NULL,
                C_NULL,
                C_NULL,
                ClickCallback[],
                HoverCallback[],
                HoverCallback[],
                false,
                false,
                false,
            )
            transform.parent = entity
            return entity
        end
    end

    Entity(name::String, id::String) = Entity(name, id, Transform())
    Entity(name::String) = Entity(name, JulGame.generate_uuid(), Transform())
    Entity() = Entity("New entity", JulGame.generate_uuid(), Transform())

    JulGame.as_entity(entity::Entity)::Entity = entity
    # `IEntity` is abstract, so the typeassert has to be inlined into the caller for `juliac --trim` to see `Entity`.
    @inline JulGame.as_entity(entity::JulGame.IEntity)::Entity = entity::Entity

    # `isa` a concrete entity, then read the field. A typeassert on the abstract `IEntity` traps under wasm.
    Base.@constprop :aggressive @inline function JulGame.read_entity_field(entity, property::Symbol)
        if entity isa Entity
            return getfield(entity, property)
        end
        error("not an entity")
    end

    # Desktop assigns through `setproperty!`. The web compile replaces this with a concrete `setfield!`
    # so the parent slot is actually stored. An unset parent reads back as a wasm trap.
    function JulGame.attach_script_parent!(script::JulGame.Script, entity::Entity)
        script.parent = entity
        return nothing
    end

    function JulGame.add_script(this::Entity, script::JulGame.Script)
        @debug(string("Adding script of type: ", typeof(script), " to entity named " , this.name))
        push!(this.scripts, script)
        JulGame.attach_script_parent!(script, this)
        try
            JulGame.dispatch(JulGame.initialize, script)
        catch e
            JulGame.log_exception("Failed to initialize script on entity $(this.name)", e)
        end
    end

    function JulGame.update(this::Entity, deltaTime)
        if !this.isActive 
            this.isHovered = false
            return
        end

        for script in this.scripts
            try
                JulGame.dispatch(JulGame.update, script, deltaTime)
            catch e
                JulGame.log_exception("Script update failed", e)
            end
        end
    end

    function JulGame.add_animator(this::Entity, animator::Animator = Animator(Animation[Animation(Vector4[Vector4(0,0,0,0)], 60)]))
        if this.animator != C_NULL
            JulGame.print_line("Animator already exists on entity named " * this.name)
            return
        end

        newAnimator = InternalAnimator(this::Entity, animator.animations)
        this.animator = newAnimator
        sprite = this.sprite
        if sprite isa InternalSprite
            newAnimator.sprite = sprite
        end

        return newAnimator
    end

    function JulGame.add_collider(this::Entity, collider::Collider = Collider(true, false, false, Vector2f(0,0), Vector2f(1,1), "Default"))
        if this.collider != C_NULL
            JulGame.print_line("Collider already exists on entity named " * this.name)
            return
        end
            
        this.collider = InternalCollider(this::Entity, collider.size::Vector2f, collider.offset::Vector2f, collider.tag::String, collider.isTrigger::Bool, collider.isPlatformerCollider::Bool, collider.enabled::Bool)

        return this.collider
    end

    function JulGame.add_rigidbody(this::Entity, rigidbody::Rigidbody = Rigidbody(1.0, true))
        if this.rigidbody != C_NULL
            JulGame.print_line("Rigidbody already exists on entity named " * this.name)
            return
        end

        this.rigidbody = InternalRigidbody(this::Entity, rigidbody.mass, rigidbody.useGravity)
        
        return this.rigidbody
    end

    function JulGame.add_sound_source(this::Entity, soundSource::SoundSource = SoundSource(-1, false, "", false, 50))
        if this.soundSource != C_NULL
            JulGame.print_line("SoundSource already exists on entity named " * this.name)
            return
        end

        this.soundSource = InternalSoundSource(this::Entity, soundSource.path, soundSource.channel, soundSource.volume, soundSource.isMusic, soundSource.playOnStart)

        return this.soundSource
    end

    function JulGame.create_sound_source(this::Entity, soundSource::SoundSource = SoundSource(-1, false, "", false, 50))
        newSoundSource::InternalSoundSource = InternalSoundSource(this::Entity, soundSource.path, soundSource.channel, soundSource.volume, soundSource.isMusic, soundSource.playOnStart)
        return newSoundSource
    end

    function JulGame.add_sprite(this::Entity, isCreatedInEditor::Bool = false, sprite::Sprite = Sprite((255, 255, 255, 255), C_NULL, false, "", 0, Math.Vector2f(0,0), Math.Vector2f(0,0), 0, -1, Math.Vector2f(0.5,0.5), :center, false))
        if this.sprite != C_NULL
            JulGame.print_line("Sprite already exists on entity named " * this.name)
            return
        end

        newSprite = InternalSprite(this::Entity, sprite.imagePath, sprite.crop, sprite.isFlipped, sprite.color, isCreatedInEditor; pixelsPerUnit=sprite.pixelsPerUnit, position=sprite.position, rotation=sprite.rotation, layer=sprite.layer, center=sprite.center, anchor=sprite.anchor, offset=sprite.offset)
        this.sprite = newSprite
        animator = this.animator
        if animator isa InternalAnimator
            animator.sprite = newSprite
        end
        Component.initialize(newSprite)

        return newSprite
    end

    function JulGame.add_shape(this::Entity, shape::Shape = Shape(Math.Vector3(255,0,0), true, true, 0, Math.Vector2f(0,0), Math.Vector2f(0,0), Math.Vector2f(1,1), 255))
        if this.shape != C_NULL
            JulGame.print_line("Shape already exists on entity named " * this.name)
            return
        end

        this.shape = InternalShape(this::Entity, shape.color, shape.isFilled, shape.offset, shape.size; isWorldEntity = shape.isWorldEntity, position = shape.position, layer = shape.layer, alpha = shape.alpha)
        
        return this.shape
    end

    function JulGame.duplicate(this::Entity, id::String = JulGame.generate_uuid())
        newEntity = Entity(this.name, id, Component.duplicate(this.transform, nothing))
        # animator::Union{InternalAnimator, Ptr{Nothing}}
        if this.animator != C_NULL && this.animator !== nothing
            newEntity.animator = Component.duplicate(this.animator, newEntity)
        end
        # collider::Union{InternalCollider, Ptr{Nothing}}
        if this.collider != C_NULL && this.collider !== nothing
            newEntity.collider = Component.duplicate(this.collider, newEntity)
        end
        # isActive::Bool
        newEntity.isActive = this.isActive
        # persistentBetweenScenes::Bool
        newEntity.persistentBetweenScenes = this.persistentBetweenScenes
        # rigidbody::Union{InternalRigidbody, Ptr{Nothing}}
        if this.rigidbody != C_NULL && this.rigidbody !== nothing
            newEntity.rigidbody = Component.duplicate(this.rigidbody, newEntity)
        end
        # scripts::Vector{Any}
        # for script in this.scripts
        #     JulGame.add_script(newEntity, script)
        # end
        # shape::Union{InternalShape, Ptr{Nothing}}
        if this.shape != C_NULL && this.shape !== nothing
            newEntity.shape = Component.duplicate(this.shape, newEntity)
        end
        # soundSource::Union{InternalSoundSource, Ptr{Nothing}}
        if this.soundSource != C_NULL && this.soundSource !== nothing
            newEntity.soundSource = Component.duplicate(this.soundSource, newEntity)
        end
        # sprite::Union{InternalSprite, Ptr{Nothing}}
        if this.sprite != C_NULL && this.sprite !== nothing
            newEntity.sprite = Component.duplicate(this.sprite, newEntity)
        end
        
        push!(JulGame.main_loop().scene.entities, newEntity)
        return newEntity
    end

    const _WEB_IDS = Ref(0)
    function JulGame.generate_uuid()
        @static if JulGame.WASM_BUILD
            _WEB_IDS[] += 1
            return string(_WEB_IDS[])
        else
            return string(UUIDs.uuid4())
        end
    end
end
