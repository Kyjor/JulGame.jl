module JulGame
    include("utils/CommonFunctions.jl")
    using SimpleDirectMediaLayer
    const SDL2 = SimpleDirectMediaLayer

    include("utils/Callback.jl")
    export Callback, ClickEvent, ClickCallback, HoverCallback, ObserverEvent, ObserverCallback, RenderFunction
    include("utils/Json.jl")
    using .SceneJSON: JSONValue
    include("Globals.jl")

    include("utils/Interfaces.jl")
    export IEntity, IUIElement, ITransform, IShape, ISoundSource, ISprite, IAnimator, ICollider, IObserver, IHistory, ICanvas
   
    include("engine/Events/Events.jl")
    using .EventsModule
    export EventsModule, ObserverModule, add_observer, remove_observer, notify_observer

    EditorState::Dict{String, Any} = Dict{String, Any}(
        "HistoryData" => Dict{String, IHistory}(),
        "HistoryStack" => [],
        "HistoryStackIndex" => 0,
    )
   
    include("engine/History/History.jl")
    using .HistoryModule
    export HistoryModule, undo, redo

    FrameCount::Int = 0
    UserGlobals::Dict{String, Any} = Dict{String, Any}()

    include("engine/Logging/Logging.jl")
    using .Logging
    export ErrorLoggerModule

    include("engine/Diagnostics/Diagnostics.jl")
    using .Diagnostics

    include("ModuleExtensions/SDL2Extension.jl")
    const SDL2E = SDL2Extension
    export DELTA_TIME, IS_EDITOR, SDL2, SDL2E, MAIN

    include("utils/Structs.jl")
    export EditorExport, Enum

    const engine_states = Enum{Any}(
        :startup, 
        :scene_change,
        :game_mode,
        :editor_mode,
        :quit
    )
    engine_states.current_state = :startup

    export engine_states

    include("Coroutine/Coroutine.jl")
    using .CoroutineModule
    export Coroutine
    Coroutines::Vector{Coroutine} = Coroutine[]
    
    include("utils/Types.jl")
    export Script

    include("utils/TrimSupport.jl")

    include("utils/Helpers.jl")
    export get_comma_separated_path

    include("utils/Utils.jl")
    export CallSDLFunction

    include("utils/Constants.jl")
    export SCALE_UNITS, GRAVITY

    PIXELS_PER_UNIT::Int = 16
    export PIXELS_PER_UNIT
    
    BasePath::String = ""
    export BasePath

    function set_base_path!(path::String)
        global BasePath
        BasePath = path
        return nothing
    end

    function set_web!(value::Bool)
        global IS_WEB
        IS_WEB = value
        return nothing
    end

    function bump_frame!()
        global FrameCount
        FrameCount += 1
        return FrameCount
    end

    function set_main!(main)
        global MAIN
        MAIN = main
        return nothing
    end

    function set_script_module!(mod::Module)
        global ScriptModule
        ScriptModule = mod
        return nothing
    end

    function set_debug!(value::Bool)
        global IS_DEBUG
        IS_DEBUG = value
        return nothing
    end

    function set_changing_scene!(value::Bool)
        # Nothing in the web build reads this flag. A global that is only written is rejected.
        @static if !WASM_BUILD
            global IS_CHANGING_SCENE
            IS_CHANGING_SCENE = value
        end
        return nothing
    end
    
    Renderer::Ptr{SDL2.LibSDL2.SDL_Renderer} = Ptr{SDL2.LibSDL2.SDL_Renderer}(C_NULL)
    export Renderer

    Headless::Bool = false
    export Headless
    
    include("utils/Macros.jl")
    using .Macros: @event, @argevent, @timed_step
    export @event, @argevent, @timed_step

    include("Math/Math.jl")
    using .Math: Math, Vector2f, Vector3f, Vector4f, Vector2, Vector3, Vector4, Lerp, SmoothLerp, to_vector3
    export Math

    EditorGameWindowSize::Math.Vector2 = Math.Vector2(0, 0)

    """
        EditorGameViewPosition::Math.Vector2

    Stores the top-left screen coordinate of the editor's game view panel. Updated by `GameViewer.jl`.
    """
    EditorGameViewPosition::Math.Vector2 = Math.Vector2(0,0)

    """
        EditorGameViewSize::Math.Vector2

    Stores the rendered size (potentially scaled/letterboxed) of the editor's game view panel. Updated by `GameViewer.jl`.
    """
    EditorGameViewSize::Math.Vector2 = Math.Vector2(0,0) # Holds the size of the rendered game texture (could be letterboxed)

    include("engine/DataManagement/DataManagement.jl")
    using .DataManagement: PrefHandlerModule, SaveSystemModule
    export PrefHandlerModule, SaveSystemModule

    include("engine/Resource/Resource.jl")
    using .ResourceModule
    export ImageModule

    include("engine/Window/WindowManager.jl")
    using .WindowManagerModule: WindowManager
    export WindowManager

    include("engine/Static/JGStatic.jl")
    using .JGStaticModule
    export JGStaticModule

    include("engine/Static/UIHitTest.jl")
    using .UIHitTestModule
    export UIHitTestModule

    include("engine/Input/Input.jl")
    using .InputModule: Input
    export Input

    include("engine/Component/Component.jl")
    using .Component
    export AnimationModule, AnimatorModule, ColliderModule, RigidbodyModule, ShapeModule, SoundSourceModule, SpriteModule, TransformModule

    include("engine/Effects/Effects.jl")
    using .Effects
    export EffectsModule, EffectRendererModule, EffectCacheModule, EffectAlgorithmsModule, EffectExamplesModule

    include("engine/UI/UI.jl")
    using .UI
    export ScreenButtonModule, TextBoxModule, ImmediateUIModule, CanvasModule, UIImageModule

    include("engine/FX/FX.jl")
    using .FX
    export ImageFXModule, BackgroundFXModule
    
    include("engine/Camera/Camera.jl")
    using .CameraModule: Camera, pixels_per_world_unit
    export pixels_per_world_unit
    
    include("engine/Entity.jl") 
    using .EntityModule   
    export Entity

    include("engine/Scene.jl")
    using .SceneModule: Scene

    include("engine/SceneManagement/SceneManagement.jl")
    using .SceneManagement
    export SceneBuilderModule, SceneLoaderModule, SceneReaderModule, SceneWriterModule 

    include("engine/Rendering/Rendering.jl")
    using .Rendering
    export Rendering

    include("engine/Platform/Platform.jl")
    using .PlatformModule
    export PlatformModule

    include("MainLoop.jl") 
    using .MainLoopModule: MainLoop, mark_input_layer_order_dirty!
    export MainLoop, mark_input_layer_order_dirty!

    include("utils/Exports.jl")
end