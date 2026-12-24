MAIN = nothing
"""Typed access to `MAIN` (a MainLoop once the game runs). Method defined in MainLoop.jl."""
function main_loop end

IS_WEB::Bool = false
IS_DEBUG::Bool = false
IS_PACKAGE_COMPILED::Bool = false
IS_CHANGING_SCENE::Bool = false
SCALE_QUALITY::String = "2"

# Temporary variable for recent project path selection
TEMP_SELECTED_PATH::String = ""
    
DELTA_TIME::Float64 = 0.0
    
SCENE_CACHE::Dict{String, JSONValue} = Dict{String, JSONValue}()
IMAGE_CACHE::Dict{String, Vector{UInt8}} = Dict{String, Vector{UInt8}}()
FONT_CACHE::Dict{String, Vector{UInt8}} = Dict{String, Vector{UInt8}}()

"""
    resolve_font_path(fontPath::String) -> String

Font file to open for `fontPath`. The default keeps the requested file. A game can
replace this method to choose a font from the current language. `@noinline` keeps
callers from baking in the default body before the game replaces it.
"""
@noinline resolve_font_path(fontPath::String)::String = fontPath

"""
    resolve_font_path(fontPath::String, text::AbstractString) -> String

Font file to open for `fontPath` when drawing `text`. The default ignores the
string and keeps `resolve_font_path(fontPath)`. A game can replace this to pick a
fallback font for glyphs the requested file cannot draw.
"""
@noinline resolve_font_path(fontPath::String, text::AbstractString)::String = resolve_font_path(fontPath)

"""
    fit_textbox_font!(textbox)

Optional game hook after a text box rebuilds its font surface. The default does nothing.
"""
@noinline fit_textbox_font!(textbox) = nothing

"""
    fit_button_font!(button)

Optional game hook after a screen button rebuilds its label. The default does nothing.
"""
@noinline fit_button_font!(button) = nothing
AUDIO_CACHE::Dict{String, Vector{UInt8}} = Dict{String, Vector{UInt8}}()
    
BUILT_IN_ASSETS::Dict{String, Vector{UInt8}} = Dict{String, Vector{UInt8}}()
BUILT_IN_ASSETS["Font"] = read(joinpath(@__DIR__, "engine", "Assets", "Fonts", "FiraCode-Regular.ttf"))
    
IS_EDITOR::Bool = false
IS_EDITOR_PLAY_MODE::Bool = false
    
RENDER_FUNCTIONS::Vector{RenderFunction} = RenderFunction[]

ProjectModule::String = ""
ScriptModule::Module = Module(:Scripts)
LoadedScripts::Set{String} = Set{String}()
# Content hash of each script file last installed into ScriptModule. Scene loads skip a file when this still matches.
ScriptSources::Dict{String, UInt64} = Dict{String, UInt64}()