EditableComponent = Union{AnimatorModule.InternalAnimator, ColliderModule.InternalCollider, ShapeModule.InternalShape, RigidbodyModule.InternalRigidbody, SoundSourceModule.InternalSoundSource, SpriteModule.InternalSprite, TransformModule.Transform}
EditableStructure = Union{JulGame.CameraModule.Camera, Entity, UI.UIElement, EditableComponent}
include.(sort(filter(contains(r".jl$"), readdir(joinpath(@__DIR__, "Fields"); join=true))))
include(joinpath(@__DIR__, "TextEffects", "TextEffectsDebounce.jl"))
include(joinpath(@__DIR__, "TextEffects", "TextEffectsHelpers.jl"))
include(joinpath(@__DIR__, "TextEffects", "BevelEmbossEffectPanel.jl"))
include(joinpath(@__DIR__, "TextEffects", "EffectPanels.jl"))
include(joinpath(@__DIR__, "TextEffects", "TextEffectsInspector.jl"))

function show_inspector(currentSceneMain::Union{MainLoop, Nothing})
    CImGui.PushStyleVar(CImGui.ImGuiStyleVar_WindowMinSize, CImGui.ImVec2(0, 0))
    CImGui.PushStyleVar(CImGui.ImGuiStyleVar_WindowPadding, CImGui.ImVec2(0, 0))
    CImGui.Begin("Inspector")
    try
    if currentSceneMain !== nothing && currentSceneMain.selectedEntities !== nothing && length(currentSceneMain.selectedEntities) == 1
        selectedEntity = currentSceneMain.selectedEntities[1]
        display_context_menu = 0
        if selectedEntity !== nothing
            display_context_menu = display_inspector_header(selectedEntity)
            display_fields(selectedEntity)
        end
        
        # Left-click context menu for adding components
        # Check if left mouse button is clicked in the Inspector window
        if display_context_menu == 1
            @debug "Opening entity context menu"
            CImGui.OpenPopup(INSPECTOR_LEFT_CLICK_MENU)
        end
        
        # # Define the popup content
        CImGui.PushStyleVar(CImGui.ImGuiStyleVar_WindowPadding, CImGui.ImVec2(5, 5))
        try
            if CImGui.BeginPopup(INSPECTOR_LEFT_CLICK_MENU)
                show_entity_context_menu_inspector(selectedEntity)
                CImGui.EndPopup()
            end
        finally
            CImGui.PopStyleVar()
        end
    elseif currentSceneMain !== nothing && currentSceneMain.selectedEntities !== nothing && length(currentSceneMain.selectedEntities) > 1
        CImGui.Text("Please select only one entity to inspect.")
    end
    finally
        CImGui.PopStyleVar(2)
        CImGui.End()
    end
end

# Newer CImGui builds return the column name as a C string. `replace` needs a String.
function table_column_name(name)::String
    name isa String && return name
    name == C_NULL && return ""
    return unsafe_string(name)
end

function display_inspector_header(structure::EditableStructure)
    display_menu = 0
    #add component, duplicate, delete buttons
    #CImGui.PushStyleVar(CImGui.ImGuiStyleVar_CellPadding, CImGui.ImVec2(100, 100))
    table_flags = CImGui.ImGuiTableFlags_SizingFixedFit | CImGui.ImGuiTableFlags_NoPadOuterX
    # CImGui.SetNextItemWidth(CImGui.GetContentRegionAvail().x)
    available_width = CImGui.GetContentRegionAvail().x
    if CImGui.BeginTable("Inspector Header", 3, table_flags)#, CImGui.ImVec2(available_width, 0))
        try
        CImGui.TableSetupColumn("Add Component",CImGui.ImGuiTableColumnFlags_WidthStretch)
        CImGui.TableSetupColumn("Duplicate",CImGui.ImGuiTableColumnFlags_WidthStretch)
        CImGui.TableSetupColumn("Delete",CImGui.ImGuiTableColumnFlags_WidthStretch)
        CImGui.TableNextRow(CImGui.ImGuiTableRowFlags_Headers)
        column_selected = [false, false, false]
        for column = 0:2
            CImGui.TableSetColumnIndex(column)
            column_name = table_column_name(CImGui.TableGetColumnName(column))
            CImGui.PushID(column)
            try
            # CImGui.PushStyleVar(CImGui.ImGuiStyleVar_FramePadding, CImGui.ImVec2(0, 0))
            # @c CImGui.Checkbox("##checkall", &column_selected[column])
            # CImGui.PopStyleVar()
            CImGui.SameLine(0.0f0, unsafe_load(CImGui.GetStyle().ItemInnerSpacing.x))
            CImGui.TableHeader(column_name)
            if CImGui.IsItemHovered()
                CImGui.BeginTooltip()
                try
                    CImGui.PushTextWrapPos(CImGui.GetFontSize() * 35.0)
                    CImGui.TextUnformatted(get(ToolTips, Symbol(replace(column_name, " " => "")), ""))
                    CImGui.PopTextWrapPos()
                finally
                    CImGui.EndTooltip()
                end
            end
            if CImGui.IsItemClicked()
                display_menu = handle_column_click(column_name, structure)
            end
            finally
                CImGui.PopID()
            end
        end
        finally
            CImGui.EndTable()
        end
    end

    return display_menu
end

function handle_column_click(column_name, structure)
    if column_name == "Add Component"
        return 1
    elseif column_name == "Duplicate"
        JulGame.duplicate(structure)
    elseif column_name == "Delete"
        JulGame.EditorState[DELETE_CONFIRMATION] = () -> begin JulGame.destroy(structure); MAIN.selectedEntities = [];  end
        return 2
    end

    return 0
end

function display_fields(structure::EditableStructure)
    CImGui.Indent(8.0f0)  # Left padding
    CImGui.PushStyleVar(CImGui.ImGuiStyleVar_ItemSpacing, CImGui.ImVec2(8, 8))

    fields = [fieldnames(typeof(structure))...]
    if isa(structure, UI.UIElement)
        uiFields = [fieldnames(JulGame.UI.UIElementInstance)...]
        prepend!(fields, uiFields)
    end
    for field in fields
        structureType = split(string(typeof(structure)), ".")[end]
        if (get(FieldExclusions, structureType, []) != [] && field in get(FieldExclusions, structureType, [])) || (isa(structure, UI.UIElement) && field in get(FieldExclusions, "UIElement", [])) && field != :parent
            continue
        end

        customFieldKey = get(CustomMappings, structureType, nothing)
        customDisplay = if customFieldKey !== nothing 
            get(customFieldKey, field, nothing) 
        else 
            nothing 
        end
        if field == :parent
            show_parent_field(structure, field, getproperty(structure, field))
        elseif field == :scripts
            show_script_editor(structure, "")
        elseif field == :color || field == :borderColor
            show_color_field(structure, field, getproperty(structure, field))
        elseif customDisplay !== nothing
            show_custom_field_mapping(structure, field, customDisplay, getproperty(structure, field))
        else
            show_field(structure, field, getproperty(structure, field))
        end
    end
    if hasproperty(structure, :effects)
        show_text_effects_inspector(structure)
    end
    CImGui.Unindent(8.0f0)
    CImGui.PopStyleVar()
end

function display_fields(structure::Any)
    # unmapped fields
end

function show_field(structure::EditableStructure, field::Symbol, value::Any)
    #unmapped fields
end

# Non-removable fields
function show_field(structure::EditableStructure, field::Symbol, value::Union{TransformModule.Transform})
    typeName = split(string(typeof(value)), ".")[end]
    if CImGui.CollapsingHeader(replace(typeName, "Internal" => ""))
        display_fields(value)
    end
end

function show_color_field(structure::EditableStructure, field::Symbol, value::NTuple{4, Int})
    show_field_label(field)
    color = edit_color("$(field)", value)
    setproperty!(structure, field, color)
end

# Removable fields
function show_field(structure::EditableStructure, field::Symbol, value::Union{EditableComponent})
    typeName = split(string(typeof(value)), ".")[end]
    closableHeader = Ref(true)
    if CImGui.CollapsingHeader(replace(typeName, "Internal" => ""), closableHeader)
        display_fields(value)
    end
    if !closableHeader[]
        # remove the component from the structure
        JulGame.EditorState[DELETE_CONFIRMATION] = () -> setproperty!(structure, field, C_NULL)
    end
end


function show_field_label(field::Symbol)
    # capitalize the first letter
    toolTip = get(ToolTips, field, "")
    label = string(field)
    label = uppercase(label[1]) * label[2:end]
    # Space between each word (capital letter)
    label = replace(label, r"(?<=[a-z])(?=[A-Z])" => " ")#replace(label, r"(?=[A-Z])" => " ")
    label = strip(label)

    CImGui.Text("$(label)")
    if toolTip != ""
        CImGui.SameLine()
        show_help_marker("$(toolTip)")
    end
end