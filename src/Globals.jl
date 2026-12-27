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

# A trimmed executable cannot replace methods during bootstrap, so a game installs a
# resolver object instead of redefining the methods below. Compile-time trim dispatch
# is rewritten once the game resolver type exists.
abstract type AbstractFontResolver end
struct DefaultFontResolver <: AbstractFontResolver end
const FONT_RESOLVER = Ref{AbstractFontResolver}(DefaultFontResolver())

font_path_hook(::DefaultFontResolver, fontPath::String)::String = fontPath
font_path_hook(::DefaultFontResolver, fontPath::String, text::AbstractString)::String = fontPath
fit_textbox_hook(::DefaultFontResolver, textbox) = nothing
fit_button_hook(::DefaultFontResolver, button) = nothing

# Defined in TrimSupport.jl after the trim helpers exist. The wrapper is concrete so
# `juliac --trim` can resolve the call; the generated body then switches on the resolver type.
struct ErasedFontResolver
    value::Any
end
function dispatch_resolved_font_path end
function dispatch_resolved_font_text end
function dispatch_resolved_fit_textbox! end
function dispatch_resolved_fit_button! end

"""
    resolve_font_path(fontPath::String) -> String

Font file to open for `fontPath`. The default keeps the requested file. A game can
assign `FONT_RESOLVER` to choose a font from the current language. `@noinline` keeps
callers from baking in the default body before the game installs its resolver.
"""
@noinline resolve_font_path(fontPath::String)::String = dispatch_resolved_font_path(ErasedFontResolver(FONT_RESOLVER[]), fontPath)::String

"""
    resolve_font_path(fontPath::String, text::AbstractString) -> String

Font file to open for `fontPath` when drawing `text`. The default ignores the
string and keeps `resolve_font_path(fontPath)`. A game can assign `FONT_RESOLVER`
to pick a fallback font for glyphs the requested file cannot draw.
"""
@noinline resolve_font_path(fontPath::String, text::AbstractString)::String = dispatch_resolved_font_text(ErasedFontResolver(FONT_RESOLVER[]), fontPath, text)::String

"""
    fit_textbox_font!(textbox)

Optional game hook after a text box rebuilds its font surface. The default does nothing.
"""
@noinline fit_textbox_font!(textbox) = dispatch_resolved_fit_textbox!(ErasedFontResolver(FONT_RESOLVER[]), textbox)

"""
    fit_button_font!(button)

Optional game hook after a screen button rebuilds its label. The default does nothing.
"""
@noinline fit_button_font!(button) = dispatch_resolved_fit_button!(ErasedFontResolver(FONT_RESOLVER[]), button)
"""
    text_output_scale() -> Float64

Renderer pixels per logical pixel. UI text rasterizes at this scale so glyphs stay
sharp when the window is not the authored resolution.
"""
function text_output_scale()::Float64
    logical_w = 0
    logical_h = 0
    try
        logical = WindowManagerModule.get_logical_size()
        logical_w = Int(logical.x)
        logical_h = Int(logical.y)
    catch
        return 1.0
    end
    (logical_w <= 0 || logical_h <= 0) && return 1.0

    out_w = 0
    out_h = 0
    if Renderer != C_NULL
        w = Ref{Cint}(0)
        h = Ref{Cint}(0)
        if SDL2.SDL_GetRendererOutputSize(Renderer, w, h) == 0
            out_w = Int(w[])
            out_h = Int(h[])
        end
    end
    if out_w <= 0 || out_h <= 0
        try
            window = get_window_size()
            out_w = Int(window.x)
            out_h = Int(window.y)
        catch
            return 1.0
        end
    end
    (out_w <= 0 || out_h <= 0) && return 1.0
    return min(Float64(out_w) / Float64(logical_w), Float64(out_h) / Float64(logical_h))
end

"""Point size used to rasterize a logical UI font size at the current output scale."""
function raster_font_size(logicalSize::Int)::Int
    logicalSize <= 0 && return 1
    return max(1, round(Int, Float64(logicalSize) * text_output_scale()))
end

"""Wrap width in raster pixels for a logical wrap width."""
function raster_wrap_width(logicalWidth::Int, logicalFontSize::Int)::Int
    logicalWidth <= 0 && return logicalWidth
    logicalFontSize <= 0 && return logicalWidth
    raster = raster_font_size(logicalFontSize)
    # A couple of extra pixels keep hinting from wrapping a single leftover glyph.
    return max(1, round(Int, Float64(logicalWidth) * Float64(raster) / Float64(logicalFontSize)) + 2)
end

"""Convert a raster pixel extent back to logical UI pixels."""
function logical_from_raster(rasterPx::Integer, logicalFontSize::Int)::Float64
    logicalFontSize <= 0 && return Float64(rasterPx)
    raster = raster_font_size(logicalFontSize)
    raster <= 0 && return Float64(rasterPx)
    return Float64(rasterPx) * Float64(logicalFontSize) / Float64(raster)
end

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