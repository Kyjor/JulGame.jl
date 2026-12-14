# https://github.com/ocornut/imgui/blob/master/backends/imgui_impl_sdlrenderer2.cpp
# SDL2.SDL_Renderer data

# Backend data stored in io.BackendRendererUserData to allow support for multiple Dear ImGui contexts
# It is STRONGLY preferred that you use docking branch with multi-viewports (== single Dear ImGui context + multiple windows) instead of multiple Dear ImGui contexts.
function ImGui_ImplSDLRenderer2_GetBackendData()::Ptr{ImGui_ImplSDLRenderer2_Data}
    io::Ptr{CImGui.ImGuiIO} = CImGui.GetIO()
    return CImGui.GetCurrentContext() != C_NULL ? unsafe_load(io.BackendRendererUserData) : Ptr{ImGui_ImplSDLRenderer2_Data}(C_NULL)
end

# Identifier callback. ImGui compares the function pointer, so the body stays empty.
function ImGui_ImplSDLRenderer2_DrawCallback_ResetRenderState(::Ptr{CImGui.ImDrawList}, ::Ptr{CImGui.ImDrawCmd})
end

const _RESET_RENDER_STATE = Ref{Ptr{Cvoid}}(C_NULL)

# Functions
function ImGui_ImplSDLRenderer2_Init(renderer::Ptr{SDL2.SDL_Renderer})
    io = CImGui.GetIO()
    @assert unsafe_load(io.BackendRendererUserData) == C_NULL "Already initialized a renderer backend!"
    @assert renderer !== C_NULL && renderer != C_NULL "SDL2.SDL_Renderer not initialized!"

    # Setup backend capabilities flags
    bd = ImGui_ImplSDLRenderer2_Data(renderer)
    bd_ptr = Ptr{ImGui_ImplSDLRenderer2_Data}(Libc.malloc(sizeof(ImGui_ImplSDLRenderer2_Data)))
    unsafe_store!(bd_ptr, bd)

    io.BackendRendererUserData = bd_ptr
    io.BackendRendererName = pointer("imgui_impl_sdlrenderer2")
    io.BackendFlags = unsafe_load(io.BackendFlags) | CImGui.ImGuiBackendFlags_RendererHasVtxOffset # We can honor the ImDrawCmd::VtxOffset field, allowing for large meshes.
    io.BackendFlags = unsafe_load(io.BackendFlags) | CImGui.ImGuiBackendFlags_RendererHasTextures # Dynamic font atlas. Textures are created from ImDrawData during render.

    if _RESET_RENDER_STATE[] == C_NULL
        _RESET_RENDER_STATE[] = @cfunction(ImGui_ImplSDLRenderer2_DrawCallback_ResetRenderState, Cvoid, (Ptr{CImGui.ImDrawList}, Ptr{CImGui.ImDrawCmd}))
    end
    platform_io = CImGui.GetPlatformIO()
    platform_io.DrawCallback_ResetRenderState = _RESET_RENDER_STATE[]
    return true
end

function ImGui_ImplSDLRenderer2_Shutdown()
    bd = ImGui_ImplSDLRenderer2_GetBackendData()
    @assert bd != Ptr{ImGui_ImplSDLRenderer2_Data}(C_NULL) "No renderer backend to shutdown, or already shutdown?"
    io = CImGui.GetIO()
    platform_io = CImGui.GetPlatformIO()

    ImGui_ImplSDLRenderer2_DestroyDeviceObjects()

    io.BackendRendererName = C_NULL
    io.BackendRendererUserData = C_NULL
    io.BackendFlags = unsafe_load(io.BackendFlags) & ~(CImGui.ImGuiBackendFlags_RendererHasVtxOffset | CImGui.ImGuiBackendFlags_RendererHasTextures)
    CImGui.ImGuiPlatformIO_ClearRendererHandlers(platform_io)
    Libc.free(bd)
end

function ImGui_ImplSDLRenderer2_SetupRenderState()
    bd = ImGui_ImplSDLRenderer2_GetBackendData()
    # Clear out any viewports and cliprect set by the user
    # FIXME: Technically speaking there are lots of other things we could backup/setup/restore during our render process.
    SDL2.SDL_RenderSetViewport(bd.SDLRenderer, C_NULL)
    SDL2.SDL_RenderSetClipRect(bd.SDLRenderer, C_NULL)
end

function ImGui_ImplSDLRenderer2_NewFrame()
    #todo
    bd = ImGui_ImplSDLRenderer2_GetBackendData()
    @assert bd != C_NULL "Did you call ImGui_ImplSDLRenderer2_Init()?"
    # bd = unsafe_load(bd)

    # if bd.FontTexture == C_NULL
    #   if bd == C_NULL
    #     ImGui_ImplSDLRenderer2_CreateDeviceObjects()
    #   end
    # end
end

# Backup SDL2.SDL_Renderer state that will be modified to restore it afterwards
Base.@kwdef mutable struct BackupSDLRendererState
    Viewport::SDL2.SDL_Rect = SDL2.SDL_Rect(0, 0, 0, 0)
    ClipEnabled::Bool = false
    ClipRect::SDL2.SDL_Rect = SDL2.SDL_Rect(0, 0, 0, 0)
end

function ImGui_ImplSDLRenderer2_RenderDrawData(draw_data)
    bd = ImGui_ImplSDLRenderer2_GetBackendData()
    if bd == Ptr{SDL2.SDL_Renderer}(C_NULL)
        println("Error: Backend data is C_NULL in RenderDrawData")
        return
    end
    # println("Backend data retrieved: ", bd)
    # println("Renderer from backend: ", bd.SDLRenderer)

    # If there's a scale factor set by the user, use that instead
    # If the user has specified a scale factor to SDL2.SDL_Renderer already via SDL2.SDL_RenderSetScale(), SDL will scale whatever we pass
    # to SDL2.SDL_RenderGeometryRaw() by that scale factor. In that case we don't want to be also scaling it ourselves here.
    rsx = Cfloat(1.0)
    rsy = Cfloat(1.0)
    @c SDL2.SDL_RenderGetScale(bd.SDLRenderer, &rsx, &rsy)
    #println("SDL render scale: rsx=", rsx, " rsy=", rsy)
    
    framebuffer_scale_x = unsafe_load(draw_data.FramebufferScale.x)
    framebuffer_scale_y = unsafe_load(draw_data.FramebufferScale.y)
    #println("Framebuffer scale: ", framebuffer_scale_x, " x ", framebuffer_scale_y)
    
    render_scale = ImVec2((rsx == 1.0) ? framebuffer_scale_x : 1.0,(rsy == 1.0) ? framebuffer_scale_y : 1.0)

    # Avoid rendering when minimized, scale coordinates for retina displays (screen coordinates != framebuffer coordinates)
    display_size_x = unsafe_load(draw_data.DisplaySize.x)
    display_size_y = unsafe_load(draw_data.DisplaySize.y)
    
    # Get the actual framebuffer size from SDL renderer (don't overwrite it!)
    fb_width = Int32(0)
    fb_height = Int32(0)
    @c SDL2.SDL_GetRendererOutputSize(bd.SDLRenderer, &fb_width, &fb_height)
    
    # If SDL returns 0, fall back to display size calculation
    if fb_width == 0 || fb_height == 0
        fb_width = Int(display_size_x * render_scale.x) 
        fb_height = Int(display_size_y * render_scale.y)
        #println("Using calculated framebuffer size: ", fb_width, " x ", fb_height)
    end
    
    if fb_width == 0 || fb_height == 0
        #println("Error: Framebuffer width or height is 0 in RenderDrawData")
        return
    end

    # Dynamic font atlas. Most frames the list is one texture that is already OK.
    tex_list = unsafe_load(draw_data.Textures)
    if tex_list != C_NULL
        textures = unsafe_load(tex_list)
        for tex_i in 0:textures.Size-1
            tex = unsafe_load(textures.Data, tex_i + 1)
            if unsafe_load(tex.Status) != CImGui.ImTextureStatus_OK
                ImGui_ImplSDLRenderer2_UpdateTexture(tex)
            end
        end
    end

    old = BackupSDLRendererState()
    old.ClipEnabled = SDL2.SDL_RenderIsClipEnabled(bd.SDLRenderer) == SDL2.SDL_TRUE
    @c SDL2.SDL_RenderGetViewport(bd.SDLRenderer, &old.Viewport)
    @c SDL2.SDL_RenderGetClipRect(bd.SDLRenderer, &old.ClipRect)

    # will project scissor/clipping rectangles into framebuffer space
    clip_off = unsafe_load(draw_data.DisplayPos)         # (0,0) unless using multi-viewports
    clip_scale = render_scale

    # Render command lists
    ImGui_ImplSDLRenderer2_SetupRenderState()
    data = unsafe_load(draw_data)
    GC.@preserve cmd_lists = unsafe_wrap(Vector{Ptr{CImGui.ImDrawList}}, data.CmdLists.Data, data.CmdLists.Size)
    for cmd_list in cmd_lists # struct  CImGui.ImDrawList

        vtx_buffer = cmd_list.VtxBuffer |> unsafe_load
        idx_buffer = cmd_list.IdxBuffer |> unsafe_load
        cmd_buffer = cmd_list.CmdBuffer |> unsafe_load
        
        for cmd_i = 0:cmd_buffer.Size-1
            # Julia 1.13 pointer addition is in bytes, so scale element offsets explicitly.
            pcmd = Ptr{CImGui.ImDrawCmd}(Ptr{UInt8}(cmd_buffer.Data) + cmd_i * sizeof(CImGui.ImDrawCmd))

            cb_funcptr = unsafe_load(pcmd.UserCallback)
            if cb_funcptr != C_NULL
                # User callback, registered via  CImGui.ImDrawList::AddCallback()
                # (ImDrawCallback_ResetRenderState is a special callback value used by the user to request the renderer to reset render state.)
                if cb_funcptr == _RESET_RENDER_STATE[]
                    ImGui_ImplSDLRenderer2_SetupRenderState()
                else
                    ccall(cb_funcptr, Cvoid, (Ptr{ CImGui.ImDrawList}, Ptr{ CImGui.ImDrawCmd}), cmd_list, pcmd)
                end
            else
                # Project scissor/clipping rectangles into framebuffer space
                clip_min = ImVec2((unsafe_load(pcmd.ClipRect.x) - clip_off.x) * clip_scale.x, (unsafe_load(pcmd.ClipRect.y) - clip_off.y) * clip_scale.y)
                clip_max = ImVec2((unsafe_load(pcmd.ClipRect.z) - clip_off.x) * clip_scale.x , (unsafe_load(pcmd.ClipRect.w) - clip_off.y) * clip_scale.y)
                if clip_min.x < 0.0
                    clip_min = ImVec2(0.0, clip_min.y)
                end
                if clip_min.y < 0.0  
                    clip_min = ImVec2(clip_min.x, 0.0)
                end
                if clip_max.x > fb_width 
                     clip_max = ImVec2(fb_width, clip_max.y)
                end
                if clip_max.y > fb_height 
                    clip_max = ImVec2(clip_max.x, fb_height)
                end
                if clip_max.x <= clip_min.x || clip_max.y <= clip_min.y
                    continue
                end
                r = SDL2.SDL_Rect((Int)(round(clip_min.x)), (Int)(round(clip_min.y)), (Int)(round(clip_max.x - clip_min.x)), (Int)(round(clip_max.y - clip_min.y)))

                @c SDL2.SDL_RenderSetClipRect(bd.SDLRenderer, &r) # This prevents rendering to outside of the current window. For example, if you have a window that is 800x600 and you try to render a 1000x1000 image, it will only render the part that is inside the window.
                
                vtx_base = Ptr{UInt8}(vtx_buffer.Data) + unsafe_load(pcmd.VtxOffset) * sizeof(CImGui.ImDrawVert)
                pos_offset = offsetof(CImGui.ImDrawVert, Val(:pos))
                uv_offset = offsetof(CImGui.ImDrawVert, Val(:uv))
                col_offset = offsetof(CImGui.ImDrawVert, Val(:col))
                xy = Ptr{Cfloat}(vtx_base + pos_offset)
                uv = Ptr{Cfloat}(vtx_base + uv_offset)
                color = Ptr{UInt32}(vtx_base + col_offset)

                tex = Ptr{SDL2.SDL_Texture}(UInt64(CImGui.ImDrawCmd_GetTexID(pcmd)))
                elem_count = Int(unsafe_load(pcmd.ElemCount))
                indices = Ptr{CImGui.ImDrawIdx}(Ptr{UInt8}(idx_buffer.Data) + unsafe_load(pcmd.IdxOffset) * sizeof(CImGui.ImDrawIdx)) 
                
                num_vertices = vtx_buffer.Size-unsafe_load(pcmd.VtxOffset)
                owner_name = cmd_list._OwnerName |> unsafe_load |> unsafe_string # use for debugging

                res = SDL2.SDL_RenderGeometryRaw(bd.SDLRenderer,
                tex,
                xy, Int32(sizeof(CImGui.ImDrawVert)),
                color, Int32(sizeof(CImGui.ImDrawVert)),
                uv, Int32(sizeof(CImGui.ImDrawVert)),
                num_vertices,
                indices, elem_count, sizeof(CImGui.ImDrawIdx))

                if res != 0
                    error_msg = unsafe_string(SDL2.SDL_GetError())
                    println("SDL_RenderGeometryRaw error: ", error_msg)
                    println("  tex: ", tex)
                    println("  num_vertices: ", num_vertices)
                    println("  elem_count: ", elem_count)
                    println("  owner_name: ", owner_name)
                end
            end
        end
    end

    # Restore modified SDL2.SDL_Renderer state
    @c SDL2.SDL_RenderSetViewport(bd.SDLRenderer, &old.Viewport)
    if old.ClipEnabled == SDL2.SDL_TRUE
        @c SDL2.SDL_RenderSetClipRect(bd.SDLRenderer, &old.ClipRect)
    else
        @c SDL2.SDL_RenderSetClipRect(bd.SDLRenderer, C_NULL)
    end
end

function ImGui_ImplSDLRenderer2_UpdateTexture(tex::Ptr{CImGui.ImTextureData})
    bd = ImGui_ImplSDLRenderer2_GetBackendData()
    status = unsafe_load(tex.Status)
    if status == CImGui.ImTextureStatus_WantCreate
        width = unsafe_load(tex.Width)
        height = unsafe_load(tex.Height)
        sdl_texture = SDL2.SDL_CreateTexture(bd.SDLRenderer, SDL2.SDL_PIXELFORMAT_RGBA32, SDL2.SDL_TEXTUREACCESS_STATIC, width, height)
        if sdl_texture == C_NULL
            println("error creating texture: ", unsafe_string(SDL2.SDL_GetError()))
            return
        end
        SDL2.SDL_UpdateTexture(sdl_texture, C_NULL, CImGui.ImTextureData_GetPixels(tex), CImGui.ImTextureData_GetPitch(tex))
        SDL2.SDL_SetTextureBlendMode(sdl_texture, SDL2.SDL_BLENDMODE_BLEND)
        SDL2.SDL_SetTextureScaleMode(sdl_texture, SDL2.SDL_ScaleModeLinear)
        CImGui.ImTextureData_SetTexID(tex, CImGui.ImTextureID(UInt64(sdl_texture)))
        CImGui.ImTextureData_SetStatus(tex, CImGui.ImTextureStatus_OK)
    elseif status == CImGui.ImTextureStatus_WantUpdates
        sdl_texture = Ptr{SDL2.SDL_Texture}(UInt64(CImGui.ImTextureData_GetTexID(tex)))
        updates = unsafe_load(tex.Updates)
        pitch = CImGui.ImTextureData_GetPitch(tex)
        for i in 0:updates.Size-1
            rect = unsafe_load(updates.Data, i + 1)
            sdl_rect = SDL2.SDL_Rect(Int32(rect.x), Int32(rect.y), Int32(rect.w), Int32(rect.h))
            pixels = CImGui.ImTextureData_GetPixelsAt(tex, Int32(rect.x), Int32(rect.y))
            SDL2.SDL_UpdateTexture(sdl_texture, Ref(sdl_rect), pixels, pitch)
        end
        CImGui.ImTextureData_SetStatus(tex, CImGui.ImTextureStatus_OK)
    elseif status == CImGui.ImTextureStatus_WantDestroy
        tex_id = CImGui.ImTextureData_GetTexID(tex)
        if tex_id != CImGui.ImTextureID_Invalid
            sdl_texture = Ptr{SDL2.SDL_Texture}(UInt64(tex_id))
            if sdl_texture != C_NULL
                SDL2.SDL_DestroyTexture(sdl_texture)
            end
        end
        CImGui.ImTextureData_SetTexID(tex, CImGui.ImTextureID_Invalid)
        CImGui.ImTextureData_SetStatus(tex, CImGui.ImTextureStatus_Destroyed)
    end
end

function ImGui_ImplSDLRenderer2_CreateDeviceObjects()
end

function ImGui_ImplSDLRenderer2_DestroyDeviceObjects()
    platform_io = CImGui.GetPlatformIO()
    textures = unsafe_load(platform_io.Textures)
    for i in 0:textures.Size-1
        tex = unsafe_load(textures.Data, i + 1)
        if unsafe_load(tex.RefCount) == 1
            CImGui.ImTextureData_SetStatus(tex, CImGui.ImTextureStatus_WantDestroy)
            ImGui_ImplSDLRenderer2_UpdateTexture(tex)
        end
    end
end