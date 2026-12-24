module ImmediateUIModule
    using ..UI.JulGame
    using ..UI.JulGame.Math
    using ..UI.TextBoxModule
    using ..UI.ScreenButtonModule
    using ..UI.RectangleModule
    using ..UI.CanvasModule
    using ..UI.UIImageModule
    import ..UI

    export immediate_text, immediate_button, immediate_rect, immediate_image, manage_all_immediate_components, cleanup_all_immediate_components, remove_immediate_component, set_immediate_component_lifetime

    # Dictionary to store active immediate UI components by their id and type
    mutable struct ImmediateEntry
        element::JulGame.IUIElement
        lifetime::Int
    end

    const IMMEDIATE_UI_CACHE = Dict{String, ImmediateEntry}()
    
    # Stores the last update timestamp for each component
    const IMMEDIATE_UI_TIMESTAMPS = Dict{String, UInt32}()

    # `SDL_GetTicks` is `UInt32`. Storing it in a `UInt64` calls `convert`, which trim misses.
    _ui_ticks()::UInt32 = SDL2.SDL_GetTicks()
    const IMMEDIATE_UI_FRAME_COUNT = Dict{String, Int}()
    
    # Lifetime constants:
    # -1: Remove the component the first time it is not used (default, short-lived)
    # -2: Never expire (indefinite lifetime)
    # >= 0: Lifetime in milliseconds before an unused immediate component is removed
    const DEFAULT_LIFETIME = -1
    const INFINITE_LIFETIME = -2

    # `parent` is a union field. Assigning a concrete parent calls convert under trim.
    function _as_parent_field(parent::P) where {P}
        if parent isa Nothing
            return parent
        elseif parent isa JulGame.IUIElement
            return parent
        elseif parent isa JulGame.IEntity
            return parent
        elseif parent isa JulGame.ISprite
            return parent
        else
            return nothing
        end
    end

    function _parent_changed(current, parent::P) where {P}
        if parent isa Nothing
            return !(current isa Nothing)
        elseif parent isa JulGame.IEntity
            return !(current isa JulGame.IEntity) || current !== parent
        elseif parent isa JulGame.IUIElement
            return !(current isa JulGame.IUIElement) || current !== parent
        elseif parent isa JulGame.ISprite
            return !(current isa JulGame.ISprite) || current !== parent
        else
            return true
        end
    end
    last_timestamp::Int = 0

    """
    immediate_text(id::String, text::String; 
        name::String = "TextBox", 
        anchor::Symbol = :none,
        anchorOffset::Math.Vector2 = Math.Vector2(0,0), 
        isWorldEntity::Bool=false, 
        layer::Int=0,
        position::Math.Vector2 = Math.Vector2(0,0), 
        clickEvents = ClickCallback[],
        hoverEnterEvents = HoverCallback[],
        hoverExitEvents = HoverCallback[],
        isActive::Bool=true,
        persistentBetweenScenes::Bool=false,
        color::NTuple{4, Int}=(255, 255, 255, 255), 
        fontPath::String = "Default", 
        fontSize::Int = 16, 
        maxLineWidth::Int=0, 
        wrapWords::Bool=true,
        lifetime::Int=DEFAULT_LIFETIME)

    Creates or updates a text component that will be rendered on the screen. This can be called once (short-lived text) or be placed in an update loop for continuous rendering.
    
    # Arguments
    - `id::String`: Unique identifier for this immediate component
    - `text::String`: The text to display
    - `name::String`: Name of the text box
    - `anchor::Symbol`: Anchor point for positioning (:center, :top, :bottom, :left, :right, :topLeft, :topRight, :bottomLeft, :bottomRight)
    - `anchorOffset::Math.Vector2`: Offset from the anchor point
    - `isWorldEntity::Bool`: Whether this text should be positioned in world space
    - `layer::Int`: Rendering layer (higher values render on top)
    - `position::Math.Vector2`: Position of the text
    - `clickEvents::Vector{ClickCallback}`: Functions to call when clicked
    - `hoverEnterEvents::Vector{HoverCallback}`: Functions to call when hover starts
    - `hoverExitEvents::Vector{HoverCallback}`: Functions to call when hover ends
    - `isActive::Bool`: Whether the text is active/visible
    - `persistentBetweenScenes::Bool`: Whether the text persists between scene changes
    - `color::NTuple{4, Int}`: Color of the text (r,g,b,a)
    - `fontPath::String`: Path to the font file
    - `fontSize::Int`: Size of the font
    - `maxLineWidth::Int`: Maximum width before text wrapping (0 for no wrapping)
    - `wrapWords::Bool`: Whether to wrap at word boundaries (true) or characters (false)
    - `lifetime::Int`: How long the component should persist without updates (ms)
    
    # Returns
    The TextBox object
    """
    # The callbacks are type parameters: an argument that is only passed on is otherwise not specialized, which leaves
    # its closure type abstract for `juliac --trim`.
    function immediate_text(id::String, text::String = "TextBox"; 
        name::String = "TextBox", 
        anchor::Symbol = :none,
        anchorOffset::Math.Vector2 = Math.Vector2(0,0), 
        isWorldEntity::Bool=false, 
        layer::Int=0,
        position::Math.Vector2 = Math.Vector2(0,0), 
        clickEvent::C=nothing,
        hoverEnterEvent::HE=nothing,
        hoverExitEvent::HX=nothing,
        isActive::Bool=true,
        persistentBetweenScenes::Bool=false,
        color::NTuple{4, Int}=(255, 255, 255, 255), 
        fontPath::String = "Default", 
        fontSize::Int = 16, 
        maxLineWidth::Int=0, 
        wrapWords::Bool=true,
        lifetime::Int=DEFAULT_LIFETIME,
        parent::P=nothing,
    ) where {C, HE, HX, P}
        
        # Generate a composite ID that includes the component type
        composite_id = "text_$(id)"
        
        # Update timestamp
        IMMEDIATE_UI_TIMESTAMPS[composite_id] = _ui_ticks()
        IMMEDIATE_UI_FRAME_COUNT[composite_id] = JulGame.FrameCount

        if haskey(IMMEDIATE_UI_CACHE, composite_id)
            # Update existing text component
            textBox = IMMEDIATE_UI_CACHE[composite_id].element::TextBox
            
            # Only update if something has changed
            needsUpdate = false
            contentChanged = false
            fontChanged = textBox.fontPath != fontPath || textBox.fontSize != fontSize
            
            if textBox.text != text
                # Set the string without the property hook. The update below rerenders once.
                setfield!(textBox, :text, text)
                contentChanged = true
                path = textBox.fontPath == "" ? "Default" : textBox.fontPath
                JulGame.resolve_font_path(path, text) != textBox.openedFontPath && (fontChanged = true)
            end
            
            if textBox.position != position
                textBox.position = position
                needsUpdate = true
            end
            
            if textBox.fontSize != fontSize
                textBox.fontSize = fontSize
                contentChanged = true
            end
            
            if textBox.fontPath != fontPath
                textBox.fontPath = fontPath
                contentChanged = true
            end
            
            if textBox.anchor.current_state != anchor
                textBox.anchor.current_state = anchor
                needsUpdate = true
            end
            
            if textBox.anchorOffset != anchorOffset
                textBox.anchorOffset = anchorOffset
                needsUpdate = true
            end
            
            if textBox.isWorldEntity != isWorldEntity
                textBox.isWorldEntity = isWorldEntity
                needsUpdate = true
            end
            
            if textBox.color != color
                setfield!(getfield(textBox, :base), :color, color)
                contentChanged = true
            end

            if textBox.isActive != isActive
                textBox.isActive = isActive
                needsUpdate = true
            end
            
            if textBox.layer != layer
                textBox.layer = layer
                needsUpdate = true
            end
            
            if textBox.maxLineWidth != maxLineWidth
                textBox.maxLineWidth = maxLineWidth
                contentChanged = true
            end
            
            if textBox.wrapWords != wrapWords
                textBox.wrapWords = wrapWords
                contentChanged = true
            end

            if _parent_changed(textBox.parent, parent)
                textBox.parent = _as_parent_field(parent)
                needsUpdate = true
            end 
            
            if contentChanged || fontChanged
                # Reload the font when the face or size changes. Updating fontPath alone
                # leaves the previous TTF handle in place, so Japanese rows keep the Latin font.
                if fontChanged
                    UI.load_font(textBox, fontPath)
                else
                    UI.rerender_text(textBox)
                end
            elseif needsUpdate && !textBox.isWorldEntity
                UI.align_to_anchor(textBox)
            end
            
            # Ensure the component is in the scene's uiElements
            if !(textBox in JulGame.main_loop().scene.uiElements)
                push!(JulGame.main_loop().scene.uiElements, textBox)
            end

            # if doesn't have click events, add click events 
            if clickEvent !== nothing
                textBox.clickEvents = ClickCallback[]
                UI.add_click_event(textBox, clickEvent)
            end
            if hoverEnterEvent !== nothing
                textBox.hoverEnterEvents = HoverCallback[]
                UI.add_hover_enter_event(textBox, hoverEnterEvent)
            end
            if hoverExitEvent !== nothing
                textBox.hoverExitEvents = HoverCallback[]
                UI.add_hover_exit_event(textBox, hoverExitEvent)
            end
            
            return textBox
        else
            @debug "creating new text component with id $(composite_id): $(length(IMMEDIATE_UI_CACHE))"
            # Create new text component
            textBox = TextBox(text; 
                id=id,
                name=name,
                anchor=anchor,
                anchorOffset=anchorOffset,
                isWorldEntity=isWorldEntity,
                layer=layer,
                position=position,
                clickEvents=clickEvent !== nothing ? ClickCallback[clickEvent isa ClickCallback ? clickEvent : ClickCallback(clickEvent)] : ClickCallback[],
                hoverEnterEvents=hoverEnterEvent !== nothing ? HoverCallback[hoverEnterEvent isa HoverCallback ? hoverEnterEvent : HoverCallback(hoverEnterEvent)] : HoverCallback[],
                hoverExitEvents=hoverExitEvent !== nothing ? HoverCallback[hoverExitEvent isa HoverCallback ? hoverExitEvent : HoverCallback(hoverExitEvent)] : HoverCallback[],
                isActive=isActive,
                persistentBetweenScenes=persistentBetweenScenes,
                color=color,
                fontPath=fontPath,
                fontSize=fontSize,
                maxLineWidth=maxLineWidth,
                wrapWords=wrapWords)
            textBox.parent = _as_parent_field(parent)
            
            # Store in cache
            IMMEDIATE_UI_CACHE[composite_id] = ImmediateEntry(textBox, lifetime)
            
            # Add to scene's uiElements
            push!(JulGame.main_loop().scene.uiElements, textBox)

            if textBox.anchor.current_state != :none
                UI.align_to_anchor(textBox)
            end
            
            return textBox
        end
    end

    """
    immediate_button(id::String, text::String, fontPath::String, fontSize::Int, position::Math.Vector2,
                     width::Int, height::Int, isCentered::Bool=true, callback=() -> nothing;
                     buttonUpPath::String="", buttonDownPath::String="", textOffset::Math.Vector2=Math.Vector2(0,0),
                     alpha::Int=255, layer::Int=0, lifetime::Int=DEFAULT_LIFETIME)

    Creates or updates an immediate button component.
    
    # Arguments
    - `id::String`: Unique identifier for this immediate component
    - `text::String`: The text label on the button
    - `fontPath::String`: Path to the font file
    - `fontSize::Int`: Size of the font
    - `position::Math.Vector2`: Position of the button
    - `width::Int`: Width of the button
    - `height::Int`: Height of the button
    - `isCentered::Bool`: Whether the button is centered at its position
    - `callback::Function`: Function to call when the button is clicked
    - `buttonUpPath::String`: Image for button normal state (optional)
    - `buttonDownPath::String`: Image for button pressed state (optional)
    - `textOffset::Math.Vector2`: Offset for positioning the text
    - `color::NTuple{4, Int}`: Color of the button (r,g,b,a)
    - `isActive::Bool`: Whether the button is active/visible
    - `layer::Int`: Rendering layer (higher values render on top)
    - `lifetime::Int`: How long the component should persist without updates (ms)
    
    # Returns
    The ScreenButton object
    """
    @inline function immediate_button(id::String, clickEvent::C=nothing; 
        text::String="", 
        name::String="Button",
        anchor::Symbol=:none,
        anchorOffset::Math.Vector2=Math.Vector2(0,0),
        isWorldEntity::Bool=false,
        fontPath::String="Default", 
        fontSize::Int=16, 
        position::Math.Vector2=Math.Vector2(0,0),
        size::Math.Vector2=Math.Vector2(2, 1),
        isCentered::Bool=true, 
        buttonUpPath::String="", 
        buttonDownPath::String="", 
        hoverEnterEvent::HE=nothing,
        hoverExitEvent::HX=nothing,
        forceClickCheck::Bool=false,
        textOffset::Math.Vector2=Math.Vector2(0,0),
        color::NTuple{4, Int}=(255, 255, 255, 255),
        isActive::Bool=true, 
        persistentBetweenScenes::Bool=false,
        rotation::Float64=0.0,
        layer::Int=0, 
        lifetime::Int=DEFAULT_LIFETIME,
        parent::P=nothing
    ) where {C, HE, HX, P}
        return _immediate_button(id, clickEvent, text, name, anchor, anchorOffset, isWorldEntity, fontPath, fontSize, position, size, isCentered, buttonUpPath, buttonDownPath, hoverEnterEvent, hoverExitEvent, forceClickCheck, textOffset, color, isActive, persistentBetweenScenes, rotation, layer, lifetime, parent)
    end

    function _immediate_button(id::String, clickEvent::C, text::String, name::String, anchor::Symbol, anchorOffset::Math.Vector2, isWorldEntity::Bool, fontPath::String, fontSize::Int, position::Math.Vector2, size::Math.Vector2, isCentered::Bool, buttonUpPath::String, buttonDownPath::String, hoverEnterEvent::HE, hoverExitEvent::HX, forceClickCheck::Bool, textOffset::Math.Vector2, color::NTuple{4, Int}, isActive::Bool, persistentBetweenScenes::Bool, rotation::Float64, layer::Int, lifetime::Int, parent::P) where {C, HE, HX, P}
        
        # Generate a composite ID that includes the component type
        composite_id = "button_$(id)"
        
        # Update timestamp
        IMMEDIATE_UI_TIMESTAMPS[composite_id] = _ui_ticks()
        IMMEDIATE_UI_FRAME_COUNT[composite_id] = JulGame.FrameCount

        # Center if requested
        local adjusted_position = position
        if isCentered
            adjusted_position = Math.Vector2(position.x - size.x/2, position.y - size.y/2)
        end
        
        if haskey(IMMEDIATE_UI_CACHE, composite_id)
            # Update existing button component
            button = IMMEDIATE_UI_CACHE[composite_id].element::ScreenButton
            
            # Only update if something has changed
            needsReinitialize = false
            
            if button.text != text
                # Use the update_button_text function which handles rerendering
                UI.update_button_text(button, text)
            end
            
            if button.position != adjusted_position
                button.position = adjusted_position
            end
            
            if button.size != size
                button.size = size
                # If the size changed, we need to recenter the text
                center_text_on_button(button)
            end
            
            if button.fontSize != fontSize
                button.fontSize = fontSize
                needsReinitialize = true
            end
            
            if button.textOffset != textOffset
                button.textOffset = textOffset
            end
            
            if button.color[4] != color[4]
                JulGame.UI.set_color(button; r=color[1], g=color[2], b=color[3], a=color[4])
            end

            if button.isActive != isActive
                button.isActive = isActive
            end
            
            if button.layer != layer
                button.layer = layer
            end
            
            if button.anchor.current_state != anchor
                button.anchor.current_state = anchor
            end
            
            if button.anchorOffset != anchorOffset
                button.anchorOffset = anchorOffset
            end

            if button.isWorldEntity != isWorldEntity
                button.isWorldEntity = isWorldEntity
            end

            if button.layer != layer
                button.layer = layer
            end

            if _parent_changed(button.parent, parent)
                button.parent = _as_parent_field(parent)
            end

            if button.name != name
                button.name = name
            end

            if button.rotation != rotation
                button.rotation = rotation
            end

            if button.forceClickCheck != forceClickCheck
                button.forceClickCheck = forceClickCheck
            end

            # Check if button sprites need updating
            if (buttonUpPath != "" && button.buttonUpSpritePath != buttonUpPath) ||
               (buttonDownPath != "" && button.buttonDownSpritePath != buttonDownPath)
                
                if buttonUpPath != "" && button.buttonUpSpritePath != buttonUpPath
                    button.buttonUpSpritePath = buttonUpPath
                    needsReinitialize = true
                end
                
                if buttonDownPath != "" && button.buttonDownSpritePath != buttonDownPath
                    button.buttonDownSpritePath = buttonDownPath
                    needsReinitialize = true
                end
            end
            
            if needsReinitialize
                # Reinitialize button with new sprites and text
                UI.initialize(button)
            end
            
            # Update click handler
            if clickEvent !== nothing
                button.clickEvents = ClickCallback[]
                UI.add_click_event(button, clickEvent)
            end

            if hoverEnterEvent !== nothing
                button.hoverEnterEvents = HoverCallback[]
                UI.add_hover_enter_event(button, hoverEnterEvent)
            end

            if hoverExitEvent !== nothing
                button.hoverExitEvents = HoverCallback[]
                UI.add_hover_exit_event(button, hoverExitEvent)
            end
            
            # Ensure the component is in the scene's uiElements
            if !(button in JulGame.main_loop().scene.uiElements)
                push!(JulGame.main_loop().scene.uiElements, button)
            end
            
            return button
        else
            # Use default button images if not provided
            if buttonUpPath == ""
                buttonUpPath = "ButtonUp.png" # Default button up image
            end
            
            if buttonDownPath == ""
                buttonDownPath = "ButtonDown.png" # Default button down image
            end
            
            # Create new button component
            button = ScreenButton(
                clickEvent; 
                id=id, # Use id from function args
                name=name, # Use generated name
                anchor=anchor, # Default for immediate mode unless specified otherwise
                anchorOffset=anchorOffset, # Default
                isWorldEntity=isWorldEntity, # Default
                layer=layer,
                position=adjusted_position, 
                buttonUpSpritePath=buttonUpPath, 
                buttonDownSpritePath=buttonDownPath, 
                hoverEnterEvent=hoverEnterEvent, 
                hoverExitEvent=hoverExitEvent, 
                isActive=isActive, 
                persistentBetweenScenes=persistentBetweenScenes, # Immediate components are not persistent
                color=color, 
                fontPath=fontPath, 
                fontSize=fontSize, 
                size=size, 
                text=text, 
                textOffset=textOffset, 
                rotation=rotation
            )
            button.parent = _as_parent_field(parent)
            
            # Set button properties - These are now handled by the constructor or defaults
            # JulGame.UI.set_color(button; a=color[4]) # Handled by color=color
            # button.persistentBetweenScenes = false # Handled by persistentBetweenScenes=false
            # UI.add_click_event(button, callback) # Handled by clickEvent=clickEvent
            
            # Initialize the button - Constructor likely handles this, but check if needed
            if !button.isInitialized
                 UI.initialize(button)
            end
            
            # Store in cache
            IMMEDIATE_UI_CACHE[composite_id] = ImmediateEntry(button, lifetime)
            
            # Add to scene's uiElements
            push!(JulGame.main_loop().scene.uiElements, button)

            return button
        end
    end

    """
    immediate_rect(id::String, x::Int, y::Int, width::Int, height::Int, 
                  color::NTuple{4, Int}=(255, 255, 255, 255),
                  borderWidth::Int=0, fillMode::Bool=true;
                  isWorldEntity::Bool=false, borderColor::NTuple{4, Int}=(0, 0, 0, 255),
                  borderRadius::Int=0, layer::Int=0, lifetime::Int=DEFAULT_LIFETIME)

    Creates or updates an immediate rectangle component.
    
    # Arguments
    - `id::String`: Unique identifier for this immediate component
    - `x::Int`: X position of the rectangle
    - `y::Int`: Y position of the rectangle
    - `width::Int`: Width of the rectangle
    - `height::Int`: Height of the rectangle
    - `color::Tuple{<:Int, <:Int, <:Int, <:Int}`: Color of the rectangle (RGBA)
    - `borderWidth::<:Int`: Width of the border (0 for no border)
    - `fillMode::Bool`: Whether to fill the rectangle or just draw the outline
    - `isWorldEntity::Bool`: Whether this rectangle should be positioned in world space
    - `borderColor::Tuple{<:Int, <:Int, <:Int, <:Int}`: Color of the border (RGBA)
    - `borderRadius::<:Int`: Radius of the rounded corners (0 for sharp corners)
    - `layer::<:Int`: Rendering layer (higher values render on top)
    - `lifetime::Int`: How long the component should persist without updates (ms)
    
    # Returns
    The Rectangle object
    """
    @inline function immediate_rect(
        id::String;
        name::String = "Rectangle",
        anchor::Symbol = :none,
        anchorOffset::Math.Vector2 = Math.Vector2(0, 0),
        isWorldEntity::Bool=false, 
        layer::Int=0,
        position::Math.Vector2 = Math.Vector2(0, 0), 
        clickEvent::C=nothing,
        hoverEnterEvent::HE=nothing,
        hoverExitEvent::HX=nothing,
        isActive::Bool=true,
        persistentBetweenScenes::Bool=false,
        color::NTuple{4, Int}=(255, 255, 255, 255),
        borderColor::NTuple{4, Int}=(0, 0, 0, 255),
        borderRadius::Int=0, 
        borderWidth::Int=0, 
        fillMode::Bool=true,
        lifetime::Int=DEFAULT_LIFETIME,
        parent::P=nothing,
        size::Math.Vector2 = Math.Vector2(1, 1),
        forceClickCheck::Bool=false
    ) where {C, HE, HX, P}
        return _immediate_rect(id, name, anchor, anchorOffset, isWorldEntity, layer, position, clickEvent, hoverEnterEvent, hoverExitEvent, isActive, persistentBetweenScenes, color, borderColor, borderRadius, borderWidth, fillMode, lifetime, parent, size, forceClickCheck)
    end

    function _immediate_rect(
        id::String,
        name::String,
        anchor::Symbol,
        anchorOffset::Math.Vector2,
        isWorldEntity::Bool,
        layer::Int,
        position::Math.Vector2,
        clickEvent::C,
        hoverEnterEvent::HE,
        hoverExitEvent::HX,
        isActive::Bool,
        persistentBetweenScenes::Bool,
        color::NTuple{4, Int},
        borderColor::NTuple{4, Int},
        borderRadius::Int,
        borderWidth::Int,
        fillMode::Bool,
        lifetime::Int,
        parent::P,
        size::Math.Vector2,
        forceClickCheck::Bool
    ) where {C, HE, HX, P}
        
        # Convert colors to Int32 tuples
        color = (color[1],
                color[2],
                color[3],
                color[4])
        
        borderColor = (borderColor[1],
                      borderColor[2],
                      borderColor[3],
                      borderColor[4])
        
        # Convert other integer parameters
        borderWidth = borderWidth
        borderRadius = borderRadius
        layer = layer
        
        # Generate a composite ID that includes the component type
        composite_id = "rect_$(id)"
        
        # Update timestamp
        IMMEDIATE_UI_TIMESTAMPS[composite_id] = _ui_ticks()
        IMMEDIATE_UI_FRAME_COUNT[composite_id] = JulGame.FrameCount
        if haskey(IMMEDIATE_UI_CACHE, composite_id)
            # Update existing rect component
            rect = IMMEDIATE_UI_CACHE[composite_id].element::Rectangle
            
            # Only update if something has changed
            needsUpdate = false
            
            if rect.position != position
                rect.position = position
                needsUpdate = true
            end
            
            if rect.size != size
                rect.size = size
                needsUpdate = true
            end
            
            if rect.color != color
                rect.color = color
                JulGame.UI.set_color(rect; r=color[1], g=color[2], b=color[3], a=color[4])
                needsUpdate = true
            end
            
            if rect.forceClickCheck != forceClickCheck
                rect.forceClickCheck = forceClickCheck
                needsUpdate = true
            end
            
            if rect.borderWidth != borderWidth
                rect.borderWidth = borderWidth
                needsUpdate = true
            end
            
            if rect.fillMode != fillMode
                rect.fillMode = fillMode
                needsUpdate = true
            end
            
            if rect.isWorldEntity != isWorldEntity
                rect.isWorldEntity = isWorldEntity
                needsUpdate = true
            end
            
            if rect.borderColor != borderColor
                rect.borderColor = borderColor
                needsUpdate = true
            end
            
            if rect.borderRadius != borderRadius
                rect.borderRadius = borderRadius
                needsUpdate = true
            end

            if rect.isActive != isActive
                rect.isActive = isActive
                needsUpdate = true
            end
            
            if rect.layer != layer
                rect.layer = layer
                needsUpdate = true
            end
            
            if _parent_changed(rect.parent, parent)
                rect.parent = _as_parent_field(parent)
                needsUpdate = true
            end

            if rect.name != name
                rect.name = name
                needsUpdate = true
            end

            if rect.anchor.current_state != anchor
                #println("anchor: $anchor")
                rect.anchor.current_state = anchor
                needsUpdate = true
            end
            
            if rect.anchorOffset != anchorOffset
                rect.anchorOffset = anchorOffset
                needsUpdate = true
            end

            if rect.position != position
                rect.position = position
                needsUpdate = true
            end

            if rect.size != size
                rect.size = size
                needsUpdate = true
            end

            if needsUpdate
                UI.align_to_anchor(rect)
            end

            # Ensure the component is in the scene's uiElements
            if !(rect in JulGame.main_loop().scene.uiElements)
                push!(JulGame.main_loop().scene.uiElements, rect)
            end

           # if doesn't have click events, add click events 
            if clickEvent !== nothing
                rect.clickEvents = ClickCallback[]
                UI.add_click_event(rect, clickEvent)
            end
            if hoverEnterEvent !== nothing
                rect.hoverEnterEvents = HoverCallback[]
                UI.add_hover_enter_event(rect, hoverEnterEvent)
            end
            if hoverExitEvent !== nothing
                rect.hoverExitEvents = HoverCallback[]
                UI.add_hover_exit_event(rect, hoverExitEvent)
            end
            
            return rect
        else
            # Create new rect component
            rect = Rectangle(;
                id="immediate_$(id)", 
                name=name,
                anchor=anchor,
                anchorOffset=anchorOffset,
                isWorldEntity=isWorldEntity, 
                layer=layer,
                position=position, 
                color=color, 
                fillMode=fillMode,
                borderRadius=borderRadius, 
                borderWidth=borderWidth, 
                borderColor=borderColor,
                isActive=isActive,
                persistentBetweenScenes=persistentBetweenScenes,
                clickEvents=clickEvent !== nothing ? ClickCallback[clickEvent isa ClickCallback ? clickEvent : ClickCallback(clickEvent)] : ClickCallback[],
                hoverEnterEvents=hoverEnterEvent !== nothing ? HoverCallback[hoverEnterEvent isa HoverCallback ? hoverEnterEvent : HoverCallback(hoverEnterEvent)] : HoverCallback[],
                hoverExitEvents=hoverExitEvent !== nothing ? HoverCallback[hoverExitEvent isa HoverCallback ? hoverExitEvent : HoverCallback(hoverExitEvent)] : HoverCallback[],
                size=size,
                forceClickCheck=forceClickCheck
            )
            rect.parent = _as_parent_field(parent)
            
            rect.isActive = isActive
            rect.persistentBetweenScenes = false
            
            # Store in cache
            IMMEDIATE_UI_CACHE[composite_id] = ImmediateEntry(rect, lifetime)
            
            # Add to scene's uiElements
            push!(JulGame.main_loop().scene.uiElements, rect)

            if rect.anchor.current_state != :none
                UI.align_to_anchor(rect)
            end

            return rect
        end
    end

    Base.@constprop :aggressive @inline function immediate_image(id::String, path::String;
        name::String = "Image",
        anchor::Symbol = :none,
        anchorOffset::Math.Vector2 = Math.Vector2(0, 0),
        crop = C_NULL,
        layer::Int = 0,
        position::Math.Vector2 = Math.Vector2(0, 0),
        isActive::Bool = true,
        persistentBetweenScenes::Bool = false,
        color::NTuple{4, Int} = (255, 255, 255, 255),
        size::Math.Vector2 = Math.Vector2(0, 0),
        parent = nothing,
        rotation::Float64 = 0.0,
        clickEvents = ClickCallback[],
        hoverEnterEvents = HoverCallback[],
        hoverExitEvents = HoverCallback[],
        lifetime::Int = DEFAULT_LIFETIME,
        forceClickCheck::Bool = false,
    )
        return _immediate_image_parent(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistentBetweenScenes, color, size, rotation, clickEvents, hoverEnterEvents, hoverExitEvents, lifetime, forceClickCheck)
    end

    Base.@constprop :aggressive @inline function _immediate_image_parent(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        if parent isa JulGame.Component.SpriteModule.InternalSprite
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        elseif parent isa JulGame.EntityModule.Entity
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        elseif parent isa UIImage
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        elseif parent isa TextBox
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        elseif parent isa Rectangle
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        elseif parent isa ScreenButton
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        elseif parent isa Canvas
            return _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        else
            return _immediate_image_crop(id, path, nothing, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        end
    end

    Base.@constprop :aggressive @inline function _immediate_image_crop(id, path, parent, crop::Math.Vector4, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        return _immediate_image(id, path; name=name, anchor=anchor, anchorOffset=anchorOffset, crop=crop, layer=layer, position=position, isActive=isActive, persistentBetweenScenes=persistent, color=color, size=size, parent=parent, rotation=rotation, clickEvents=clickEvents, hoverEnterEvents=hoverEnter, hoverExitEvents=hoverExit, lifetime=lifetime, forceClickCheck=forceClick)
    end

    Base.@constprop :aggressive @inline function _immediate_image_crop(id, path, parent, crop, name, anchor, anchorOffset, layer, position, isActive, persistent, color, size, rotation, clickEvents, hoverEnter, hoverExit, lifetime, forceClick)
        return _immediate_image(id, path; name=name, anchor=anchor, anchorOffset=anchorOffset, crop=C_NULL, layer=layer, position=position, isActive=isActive, persistentBetweenScenes=persistent, color=color, size=size, parent=parent, rotation=rotation, clickEvents=clickEvents, hoverEnterEvents=hoverEnter, hoverExitEvents=hoverExit, lifetime=lifetime, forceClickCheck=forceClick)
    end

    function _immediate_image(id::String, path::String;
                            name::String="Image",
                            anchor::Symbol=:none,
                            anchorOffset::Math.Vector2=Math.Vector2(0,0),
                            crop::Union{Ptr{Nothing}, Math.Vector4}=C_NULL,
                            layer::Int=0,
                            position::Math.Vector2=Math.Vector2(0,0),
                            isActive::Bool=true,
                            persistentBetweenScenes::Bool=false,
                            color::NTuple{4, Int}=(255, 255, 255, 255),
                            size::Math.Vector2=Math.Vector2(0,0),
                            parent::Union{UI.UIElement, Nothing, JulGame.IEntity, JulGame.ISprite}=nothing,
                            rotation::Float64=0.0,
                            clickEvents=ClickCallback[],
                            hoverEnterEvents=HoverCallback[],
                            hoverExitEvents=HoverCallback[],
                            lifetime::Int=DEFAULT_LIFETIME,
                            forceClickCheck::Bool=false)
        # Generate a composite ID that includes the component type
        composite_id = "image_$(id)"
        
        # Update timestamp
        IMMEDIATE_UI_TIMESTAMPS[composite_id] = _ui_ticks()
        IMMEDIATE_UI_FRAME_COUNT[composite_id] = JulGame.FrameCount

        if haskey(IMMEDIATE_UI_CACHE, composite_id)
            image = IMMEDIATE_UI_CACHE[composite_id].element::UIImage

            needsUpdate = false

            if image.id != id
                image.id = id
                needsUpdate = true
            end

            if image.name != name
                image.name = name
                needsUpdate = true
            end

            if image.anchor.current_state != anchor
                image.anchor.current_state = anchor
                needsUpdate = true
            end

            if image.anchorOffset != anchorOffset
                image.anchorOffset = anchorOffset
                needsUpdate = true
            end

            if image.forceClickCheck != forceClickCheck
                image.forceClickCheck = forceClickCheck
                needsUpdate = true
            end

            if image.position != position
                image.position = position
                needsUpdate = true
            end

            if image.size != size && image.originalSize != size
                image.size = size
                needsUpdate = true
            end

            if image.isActive != isActive
                image.isActive = isActive
                needsUpdate = true
            end

            if image.persistentBetweenScenes != persistentBetweenScenes
                image.persistentBetweenScenes = persistentBetweenScenes
                needsUpdate = true
            end

            if image.layer != layer
                image.layer = layer
                needsUpdate = true
            end

            if _parent_changed(image.parent, parent)
                image.parent = _as_parent_field(parent)
                needsUpdate = true
            end

            if image.rotation != rotation
                image.rotation = rotation
                needsUpdate = true
            end

            crop_now = image.crop
            crop_differs = !(crop isa Math.Vector4 && crop_now isa Math.Vector4 && crop_now == crop)
            if crop_differs
                image.crop = crop
                needsUpdate = true
            end

            if image.color != color
                image.color = color
                JulGame.UI.set_color(image)
                needsUpdate = true
            end

            if image.path != path && !isempty(path)
                image.path = path
                needsUpdate = true
            end

            if needsUpdate && image.anchor.current_state != :none
                UI.align_to_anchor(image)
            end

            # Ensure the component is in the scene's uiElements
            if !(image in JulGame.main_loop().scene.uiElements)
                push!(JulGame.main_loop().scene.uiElements, image)
            end

            # Replace events if provided
            if !isempty(clickEvents)
                image.clickEvents = ClickCallback[]
                for ev in clickEvents
                    UI.add_click_event(image, ev)
                end
            end
            if !isempty(hoverEnterEvents)
                image.hoverEnterEvents = HoverCallback[]
                append!(image.hoverEnterEvents, hoverEnterEvents)
            end
            if !isempty(hoverExitEvents)
                image.hoverExitEvents = HoverCallback[]
                append!(image.hoverExitEvents, hoverExitEvents)
            end

            return image
        else
            # Create new image component
            image = UIImage(path;
                id=id,
                name=name,
                anchor=anchor,
                anchorOffset=anchorOffset,
                crop=crop,
                layer=layer,
                position=position,
                isActive=isActive,
                persistentBetweenScenes=persistentBetweenScenes,
                color=color,
                size=size,
                rotation=rotation,
                forceClickCheck=forceClickCheck,
                clickEvents=clickEvents,
                hoverEnterEvents=hoverEnterEvents,
                hoverExitEvents=hoverExitEvents
            )
            image.parent = _as_parent_field(parent)

            # Store in cache
            IMMEDIATE_UI_CACHE[composite_id] = ImmediateEntry(image, lifetime)

            # Add to scene's uiElements
            push!(JulGame.main_loop().scene.uiElements, image)

            if image.anchor.current_state != :none
                UI.align_to_anchor(image)
            end

            return image
        end
    end

    @inline function _immediate_wants_render(el::JulGame.IUIElement)::Bool
        return el.isActive
    end

    """
        immediate_ui_managed_scene_skip_ids()

    `objectid` set for every element stored in the immediate UI cache. Cached widgets are
    also pushed into `scene.uiElements`; the main loop must skip those when building the
    UI render list so each element is drawn only once. Pooling with `INFINITE_LIFETIME` and
    `isActive = false` then avoids both allocation and per-frame sort/render work for hidden UI.
    """
    function immediate_ui_managed_scene_skip_ids()::Set{UInt}
        s = Set{UInt}()
        n = length(IMMEDIATE_UI_CACHE)
        n > 0 && sizehint!(s, n)
        for packed in values(IMMEDIATE_UI_CACHE)
            push!(s, Base.objectid(packed.element))
        end
        return s
    end

    """
    manage_all_immediate_components(debug::Bool=false)
    
    Renders all active immediate UI components.
    Should be called once per frame in the main render loop.
    Also handles cleanup of unused components based on their last update time.
    
    # Arguments
    - `debug::Bool`: Whether to draw debug visualizations
    """
    function manage_all_immediate_components()
        current_time = _ui_ticks()
        expired_ids = String[]

        # Sort component IDs by layer before rendering
        component_layers = Dict{String, Int}()

        t_scan = time_ns()
        # First pass: collect layers for each component and check expiration
        for (composite_id, component) in IMMEDIATE_UI_CACHE
            el = component.element

            # Infinite lifetime: never expire; omit hidden pooled widgets from sort/render
            if component.lifetime == INFINITE_LIFETIME
                if _immediate_wants_render(el)
                    component_layers[composite_id] = el.layer
                end
                continue
            end

            # Check if this component hasn't been used for a while
            if component.lifetime == -1
                if !haskey(IMMEDIATE_UI_FRAME_COUNT, composite_id) || abs(IMMEDIATE_UI_FRAME_COUNT[composite_id] - JulGame.FrameCount) > 2
                    @debug "component $(composite_id) expired from frame difference $(abs(IMMEDIATE_UI_FRAME_COUNT[composite_id] - JulGame.FrameCount))"
                    push!(expired_ids, composite_id)
                    continue
                else 
                    @debug "component $(composite_id) is still active"
                end
            elseif component.lifetime >= 0 && (!haskey(IMMEDIATE_UI_TIMESTAMPS, composite_id) || Int(current_time) - Int(IMMEDIATE_UI_TIMESTAMPS[composite_id]) > component.lifetime)
                @debug "component $(composite_id) expired from lifetime $(component.lifetime)"
                push!(expired_ids, composite_id)
                continue
            end

            if _immediate_wants_render(el)
                component_layers[composite_id] = el.layer
            end
        end

        # Sort component IDs by layer
        sorted_ids = sort(collect(keys(component_layers)), by = id -> component_layers[id])

        # Second pass: render components in layer order
        itemsToRender = JulGame.IUIElement[]
        for id in sorted_ids
            component = IMMEDIATE_UI_CACHE[id].element
            push!(itemsToRender, component)
        end

        # Clean up expired components
        for id in expired_ids
            cleanup_immediate_component(id)
        end

        return itemsToRender
    end

    """
    cleanup_immediate_component(id::String)
    
    Removes an immediate UI component from the cache and cleans up its resources.
    Also removes it from the scene's uiElements array.
    """
    function cleanup_immediate_component(id::String)
        if haskey(IMMEDIATE_UI_CACHE, id)
            component = IMMEDIATE_UI_CACHE[id].element
            
            # Remove from scene's uiElements if present
            if component in JulGame.main_loop().scene.uiElements
                filter!(x -> x !== component, JulGame.main_loop().scene.uiElements)
            end
            
            # Clean up component resources using appropriate destroy method
            if component isa TextBox || component isa ScreenButton || component isa Canvas || component isa UIImage
                component.isActive = false
                component.isHovered = false
                UI.destroy(component)
            end
            
            # Remove from cache
            delete!(IMMEDIATE_UI_CACHE, id)
            delete!(IMMEDIATE_UI_TIMESTAMPS, id)
            delete!(IMMEDIATE_UI_FRAME_COUNT, id)
        end
    end

    """
    cleanup_all_immediate_components()
    
    Cleans up all immediate UI components.
    Useful when changing scenes or shutting down the game.
    """
    function cleanup_all_immediate_components()
        # Get all IDs to avoid modifying the dict during iteration
        ids = collect(keys(IMMEDIATE_UI_CACHE))
        
        for id in ids
            cleanup_immediate_component(id)
        end
        
        # Clear the dictionaries
        empty!(IMMEDIATE_UI_CACHE)
        empty!(IMMEDIATE_UI_TIMESTAMPS)
        empty!(IMMEDIATE_UI_FRAME_COUNT)
    end

    """
    remove_immediate_component(id::String, component_type::String="")
    
    Manually removes a specific immediate UI component by its ID.
    
    # Arguments
    - `id::String`: The ID of the component to remove
    - `component_type::String`: Optional component type prefix (e.g., "text", "button", "rect"). 
                                If not provided, will try common prefixes.
    
    # Returns
    `true` if the component was found and removed, `false` otherwise
    """
    function remove_immediate_component(id::String, component_type::String="")
        # Try with provided type, or try common types
        types_to_try = isempty(component_type) ? ["text", "button", "rect", "line", "circle", "progress_bar", "canvas", "image"] : [component_type]
        
        for type_prefix in types_to_try
            composite_id = "$(type_prefix)_$(id)"
            if haskey(IMMEDIATE_UI_CACHE, composite_id)
                cleanup_immediate_component(composite_id)
                return true
            end
        end
        
        return false
    end

    """
    set_immediate_component_lifetime(id::String, lifetime::Int, component_type::String="")
    
    Sets or updates the lifetime of an existing immediate UI component.
    The lifetime countdown starts from when this function is called.
    
    # Arguments
    - `id::String`: The ID of the component
    - `lifetime::Int`: New lifetime in milliseconds. Use `INFINITE_LIFETIME` (-2) for indefinite, 
                      `-1` for "remove when not updated for 2 frames", or `>= 0` for milliseconds.
    - `component_type::String`: Optional component type prefix (e.g., "text", "button", "rect"). 
                                If not provided, will try common prefixes.
    
    # Returns
    `true` if the component was found and lifetime was updated, `false` otherwise
    """
    function set_immediate_component_lifetime(id::String, lifetime::Int, component_type::String="")
        # Try with provided type, or try common types
        types_to_try = isempty(component_type) ? ["text", "button", "rect", "line", "circle", "progress_bar", "canvas", "image"] : [component_type]
        
        for type_prefix in types_to_try
            composite_id = "$(type_prefix)_$(id)"
            if haskey(IMMEDIATE_UI_CACHE, composite_id)
                component = IMMEDIATE_UI_CACHE[composite_id]
                component.lifetime = lifetime
                
                # Update timestamp to start the countdown from now
                if lifetime >= 0
                    IMMEDIATE_UI_TIMESTAMPS[composite_id] = _ui_ticks()
                end
                
                return true
            end
        end
        
        return false
    end

    """
    center_text_on_button(button::ScreenButton)
    
    Centers the text within the button.
    """
    function center_text_on_button(button::ScreenButton)
        # Calculate the position to center the text
        textX = (button.size.x - button.textSize.x) / 2
        textY = (button.size.y - button.textSize.y) / 2
        
        # Update the text offset
        button.textOffset = Math.Vector2(textX, textY)
    end
end 