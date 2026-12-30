
local mod = get_mod("third_person_equipment")

mod:dofile("scripts/mods/third_person_equipment/file_export")

-- Configuration

local SAVE_NAME = "third_person_equipment_presets"
local DEFAULT_NAME = "Default"
local FORCE_LOCAL_SAVE = true

-- Hardcoded defaults

local defaults = {
    equipment = table.clone(mod.equipment, true),
    trinkets = table.clone(mod.trinkets, true)
}

-- A definition may itself predate clearance. Never clone a missing field.
local fallback = { position_mm = {41, -44, 0}, rotation_deg = {-11, -3, 0} }

local function ensure_clearance(mesh, source)
    local changed = false
    if type(mesh.gk_clearance) ~= "table" then
        mesh.gk_clearance = {}
        changed = true
    end
    for key, initial in pairs(fallback) do
        local values = mesh.gk_clearance[key]
        local defined = type(source) == "table" and source[key]
        if type(values) ~= "table" then
            values = {}
            mesh.gk_clearance[key] = values
            changed = true
        end
        for axis = 1, 3 do
            if type(values[axis]) ~= "number" then
                local value = type(defined) == "table" and defined[axis]
                values[axis] = type(value) == "number" and value or initial[axis]
                changed = true
            end
        end
    end
    return changed
end

-- Identify shipped Grail Knight meshes even if a definition lost its field.
local grail_meshes = {}
for name, mesh in pairs(defaults.equipment) do
    if mesh.gk_clearance or name:match("^units/beings/player/empire_soldier_breton[^/]*/third_person_base/") then
        ensure_clearance(mesh)
        grail_meshes[name] = mesh
    end
end

local function ensure_preset_clearance(equipment)
    local changed = false
    for name, default in pairs(grail_meshes) do
        if not equipment[name] then
            equipment[name] = table.clone(default, true)
            changed = true
        elseif ensure_clearance(equipment[name], default.gk_clearance) then
            changed = true
        end
    end
    return changed
end

function mod.get_gk_clearance(mesh_name)
    local mesh = mod.equipment[mesh_name]
    local default = grail_meshes[mesh_name]
    if not mesh then
        mesh = default and table.clone(default, true) or {}
        mod.equipment[mesh_name] = mesh
    end
    ensure_clearance(mesh, default and default.gk_clearance)
    return mesh.gk_clearance
end

-- Persistent placement data

local saved_data = {
    active_preset = DEFAULT_NAME,
    presets = {}
}

-- Runtime state

local initialized = false
local loading = false
local saving = false
local apply_on_load = false

local previous_selection, current_selection = {}, {}
local selected_preset = DEFAULT_NAME
local preset_names = { DEFAULT_NAME }
local new_preset_name = ""
local status = ""

-- Helpers

local function header(text, tooltip)
    Imgui.spacing()
    Imgui.set_window_font_scale(1.15)
    Imgui.text_colored(text:upper(), 230, 180, 80, 255)
    Imgui.set_window_font_scale(1.0)

    if tooltip and Imgui.is_item_hovered() then
        Imgui.begin_tool_tip()
        Imgui.text(tooltip)
        Imgui.end_tool_tip()
    end

    Imgui.separator()
end

local function text_disabled(text)
    Imgui.text_colored(text, 130, 130, 130, 255)
end

local function is_busy()
    return loading or saving
end

local function normalize_name(name)
    return name:match("^%s*(.-)%s*$")
end

local function capture_config()
    ensure_preset_clearance(mod.equipment)
    return {
        equipment = table.clone(mod.equipment, true),
        trinkets = table.clone(mod.trinkets, true)
    }
end

local function is_valid_config(config)
    return type(config) == "table"
        and type(config.equipment) == "table"
        and type(config.trinkets) == "table"
end

local function get_preset(name)
    if name == DEFAULT_NAME then
        return defaults
    end

    return saved_data.presets[name]
end

local function refresh_preset_names()

    local names = {}

    for name in pairs(saved_data.presets) do
        names[#names + 1] = name
    end

    table.sort(names)
    table.insert(names, 1, DEFAULT_NAME)

    preset_names = names

    if not get_preset(selected_preset) then
        selected_preset = saved_data.active_preset
    end
end

-- Apply configuration

local function apply_preset(name)

    local config = get_preset(name)

    if not is_valid_config(config) then
        status = "Invalid preset: " .. tostring(name)
        return false
    end

    -- Upgrade only the selected preset, before copying it into the editor.
    local upgraded = ensure_preset_clearance(config.equipment)
    mod.equipment = table.clone(config.equipment, true)
    mod.trinkets = table.clone(config.trinkets, true)

    if mod.settings_menu and mod.settings_menu._is_open then
        mod.settings_menu:get_equip_info()
    end

    saved_data.active_preset = name

    -- Existing equipment must be recreated using
    -- the newly loaded configuration.
    --
    -- If no extensions exist yet, future extensions
    -- will automatically use the new tables.

    if mod.extensions and next(mod.extensions) then
        mod:reload_extensions()
    end
    mod:refresh_preview_visibility()

    return true, upgraded
end

-- Save collection

local function save_presets()

    if is_busy() or not initialized then
        return
    end

    saving = true

    local snapshot = table.clone(saved_data, true)

    Managers.save:auto_save(
        SAVE_NAME,
        snapshot,
        function(result)

            saving = false

            if result and result.error then
                status = "Preset save failed."
                -- mod:echo(status)
            else
                status = "Preset save completed."
            end

        end,
        FORCE_LOCAL_SAVE
    )

    refresh_preset_names()
end

-- Load collection callback

mod.cb_load_presets_done = function(_, result)

    local should_apply = apply_on_load
    local upgraded, skipped = false, false

    loading = false
    apply_on_load = false

    if result and type(result.data) == "table" then

        local data = result.data

        local valid_presets = {}

        if type(data.presets) == "table" then

            for name, config in pairs(data.presets) do

                if type(name) == "string"
                    and name:lower() ~= DEFAULT_NAME:lower()
                    and is_valid_config(config)
                then
                    valid_presets[name] = config
                else
                    skipped = true
                end

            end
        end

        saved_data.presets = valid_presets

        -- Only restore the persisted active selection
        -- during initialization.

        if should_apply then

            if type(data.active_preset) == "string"
                and get_preset(data.active_preset)
            then
                saved_data.active_preset =
                    data.active_preset
            else
                saved_data.active_preset = DEFAULT_NAME
            end

        end

    end

    -- Default is always supplied by the mod itself.

    saved_data.presets[DEFAULT_NAME] = nil

    if should_apply then

        if not get_preset(saved_data.active_preset) then
            saved_data.active_preset = DEFAULT_NAME
        end

        local _, migrated = apply_preset(saved_data.active_preset)
        upgraded = migrated

    end

    selected_preset = saved_data.active_preset

    if not get_preset(selected_preset) then
        selected_preset = DEFAULT_NAME
    end

    refresh_preset_names()

    initialized = true
    status = ""

    -- Manual Load already saves the selection. Persist a startup upgrade once,
    -- but never rewrite a collection automatically after a partial/failed read.
    if upgraded and not skipped and result and not result.error and saved_data.active_preset ~= DEFAULT_NAME then
        save_presets()
    end
end

-- Request collection loading

local function clear_selection(selection)
    for mesh in pairs(selection) do
        selection[mesh] = nil
    end
end

mod.load_presets = function(apply_active)
    -- Every editor session starts with no selections, even if loading is skipped.
    clear_selection(previous_selection)
    clear_selection(current_selection)

    -- Initial loading must happen only once.

    if apply_active and initialized then
        return
    end

    -- Do not start overlapping load operations.

    if loading then
        apply_on_load = apply_on_load or apply_active
        return
    end

    -- Do not read an older disk version while a
    -- newer collection is still being written.

    if saving then
        return
    end

    if not Managers or not Managers.save then
        return
    end

    loading = true
    apply_on_load = apply_active or not initialized

    Managers.save:auto_load(
        SAVE_NAME,
        callback(mod, "cb_load_presets_done"),
        FORCE_LOCAL_SAVE
    )
end

-- Load selected preset

local function load_selected_preset()

    if is_busy() or not initialized then
        return
    end

    if apply_preset(selected_preset) then

        status = "Loaded: " .. selected_preset

        -- Persist the active preset name so that
        -- it can be restored on the next launch.

        save_presets()

    end
end

-- Create new preset

local function save_new_preset()

    if is_busy() or not initialized then
        return
    end

    local name = normalize_name(new_preset_name)

    if name == "" then
        status = "Enter a preset name."
        return
    end

    if name:lower() == DEFAULT_NAME:lower() then
        status = "Default is a reserved name."
        return
    end

    if saved_data.presets[name] then
        status = "A preset with this name already exists."
        return
    end

    saved_data.presets[name] = capture_config()

    -- The newly created preset contains the
    -- configuration that is currently in use.

    selected_preset = name
    saved_data.active_preset = name

    new_preset_name = ""

    status = "Created: " .. name

    save_presets()
end

-- Save the loaded preset, even if another entry is highlighted.

local function save_active_preset()

    if is_busy() or not initialized then
        return
    end

    local name = saved_data.active_preset

    if name == DEFAULT_NAME then
        status = "Default cannot be overwritten."
        return
    end

    if not saved_data.presets[name] then
        status = "Preset not found."
        return
    end

    saved_data.presets[name] = capture_config()

    status = "Saved: " .. name

    save_presets()
end

-- Delete selected preset

local function delete_selected_preset()

    if is_busy() or not initialized then
        return
    end

    local name = selected_preset

    if name == DEFAULT_NAME then
        status = "Default cannot be deleted."
        return
    end

    if not saved_data.presets[name] then
        status = "Preset not found."
        return
    end

    saved_data.presets[name] = nil

    -- Only change equipment configuration if the
    -- deleted preset was the currently active one.

    if saved_data.active_preset == name then
        apply_preset(DEFAULT_NAME)
    end

    selected_preset = saved_data.active_preset

    if not get_preset(selected_preset) then
        selected_preset = DEFAULT_NAME
    end

    status = "Deleted: " .. name

    save_presets()
end

-- ImGui interface

-- Recolours share a mesh. Use the base skin's shorter key for the label.
local function build_skin_groups()
    local skins = {}
    for key, cosmetic in pairs(Cosmetics) do
        local attachment = cosmetic.third_person_attachment
        local mesh = attachment and attachment.unit
        local item = mesh and ItemMasterList[key]
        local career = item and item.can_wield and item.can_wield[1]
        if career and defaults.equipment[mesh] and defaults.trinkets[mesh] then
            local current = skins[mesh]
            if not current or #key < #current or (#key == #current and key < current) then
                skins[mesh] = key
            end
        end
    end

    local groups = {}
    for mesh, key in pairs(skins) do
        local item = ItemMasterList[key]
        -- Group multi-career cosmetics under the first listed career only.
        local career = item.can_wield[1]
        local group = groups[career] or {}
        groups[career] = group
        group[#group + 1] = {
            mesh = mesh,
            label = Localize(item.display_name or key) .. "##restore_" .. key
        }
    end
    for _, group in pairs(groups) do
        table.sort(group, function(a, b) return a.label < b.label end)
    end
    return groups
end

local heroes = {
    { profile = "empire_soldier", name = "Markus Kruber" },
    { profile = "dwarf_ranger", name = "Bardin Goreksson" },
    { profile = "wood_elf", name = "Kerillian" },
    { profile = "witch_hunter", name = "Victor Saltzpyre" },
    { profile = "bright_wizard", name = "Sienna Fuegonasus" },
}

local skin_groups

local function restore_selected_placements(selected_meshes)
    if not next(selected_meshes) then
        status = "Select at least one skin."
        return
    end

    for mesh in pairs(selected_meshes) do
        mod.equipment[mesh] = table.clone(defaults.equipment[mesh], true)
        mod.trinkets[mesh] = table.clone(defaults.trinkets[mesh], true)
    end

    -- The open editor may need fresh entries for items without shipped offsets.
    if selected_meshes[mod.settings_menu.mesh_name] then
        mod.settings_menu:get_equip_info()
    end
    if mod.extensions and next(mod.extensions) then
        mod:reload_extensions()
    end
    mod:refresh_preview_visibility()
    status = "Defaults applied. Use Save or Save as to keep changes."
end

local function draw_restore_menu()
    if not Imgui.tree_node("Restore or update with default placements", false) then
        return
    end

    skin_groups = skin_groups or build_skin_groups()
    text_disabled("Select skins to overwrite with the mod defaults.")
    text_disabled("Recolours of the same mesh share placements.")
    text_disabled("Collapsing a group clears its selections.")

    for _, hero in ipairs(heroes) do
        if Imgui.tree_node(hero.name, false) then
            local profile = SPProfiles[FindProfileIndex(hero.profile)]
            for _, career in ipairs(profile.careers) do
                local group = skin_groups[career.name]
                if group and Imgui.tree_node(Localize(career.name), false) then
                    for _, skin in ipairs(group) do
                        if Imgui.checkbox(skin.label, previous_selection[skin.mesh] == true) then
                            current_selection[skin.mesh] = true
                        end
                    end
                    Imgui.tree_pop()
                end
            end
            Imgui.tree_pop()
        end
    end

    if Imgui.button("Restore Selected Placements") then
        restore_selected_placements(current_selection)
        clear_selection(current_selection)
    end
    Imgui.tree_pop()
end

mod.draw_preset_menu = function()
    -- Swap before any early return so skipped frames cannot carry selections forward.
    previous_selection, current_selection = current_selection, previous_selection
    clear_selection(current_selection)

    header("Global Equipment Presets:", "Presets are global and contain all offsets across all weapons and careers.\nThe default preset is always available and cannot be deleted or overwritten. \nUse Save as to create a new preset from the current configuration.")
    --Imgui.spacing()
    --Imgui.spacing()
    text_disabled("(!!!Adjustments made in the editor are not automatically saved. \nAlways save your changes into a preset to store them across game-sessions.!!!)")

    Imgui.spacing()
    Imgui.spacing()
    Imgui.spacing()
    

    Imgui.text(
        "Active preset: " .. saved_data.active_preset
    )


 --[[    Imgui.text("Initialized: " .. tostring(initialized))
Imgui.text("Loading: " .. tostring(loading))
Imgui.text("Saving: " .. tostring(saving))
Imgui.text("Apply on load: " .. tostring(apply_on_load)) ]]
    -- Pending operations

    if loading or not initialized then

        Imgui.text("Loading presets...")
        Imgui.separator()

        return
    end

    if saving then

        Imgui.text("Saving presets...")
        Imgui.separator()

        return
    end

    -- Preset dropdown

    if Imgui.begin_combo(
        "Preset",
        selected_preset
    ) then

        for _, name in ipairs(preset_names) do

            if Imgui.selectable(
                name,
                name == selected_preset
            ) then

                -- Selection only.
                -- No loading, saving or equipment
                -- modification takes place here.

                clear_selection(previous_selection)
                selected_preset = name

            end
        end

        Imgui.end_combo()
    end

    -- Load selected preset

    if Imgui.button("Load preset") then

        load_selected_preset()

        Imgui.separator()
        return
    end

    -- Custom preset operations

    if saved_data.active_preset ~= DEFAULT_NAME then

        Imgui.same_line()

        if Imgui.button("Save") then

            save_active_preset()

            Imgui.separator()
            return
        end

    end

    if selected_preset ~= DEFAULT_NAME then
        Imgui.same_line()

        if Imgui.button("Delete preset") then

            delete_selected_preset()

            Imgui.separator()
            return
        end
    end

    -- New preset name

    local a, b = Imgui.input_text(
        "New preset name",
        new_preset_name
    )

    if type(a) == "string" then
        new_preset_name = a
    elseif type(b) == "string" then
        new_preset_name = b
    end

    -- Create preset

    if Imgui.button("Save as") then

        save_new_preset()

        Imgui.separator()
        return
    end

    -- Status

    if saved_data.active_preset ~= DEFAULT_NAME then
        draw_restore_menu()
    end

    if status ~= "" then
        Imgui.text(status)
    end

    Imgui.spacing()
    Imgui.separator()
    Imgui.spacing()
end
