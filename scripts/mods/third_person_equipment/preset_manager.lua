
local mod = get_mod("third_person_equipment")

mod:dofile("scripts/mods/third_person_equipment/file_export")

--------------------------------------------------
-- Configuration
--------------------------------------------------

local SAVE_NAME = "third_person_equipment_presets"
local DEFAULT_NAME = "Default"
local FORCE_LOCAL_SAVE = true

--------------------------------------------------
-- Hardcoded defaults
--------------------------------------------------

local defaults = {
    equipment = table.clone(mod.equipment, true),
    trinkets = table.clone(mod.trinkets, true)
}

--------------------------------------------------
-- Persistent placement data
--------------------------------------------------

local saved_data = {
    active_preset = DEFAULT_NAME,
    presets = {}
}

--------------------------------------------------
-- Runtime state
--------------------------------------------------

local initialized = false
local loading = false
local saving = false
local apply_on_load = false

local selected_preset = DEFAULT_NAME
local preset_names = { DEFAULT_NAME }
local new_preset_name = ""
local status = ""

--------------------------------------------------
-- Helpers
--------------------------------------------------

local function is_busy()
    return loading or saving
end

local function normalize_name(name)
    return name:match("^%s*(.-)%s*$")
end

local function capture_config()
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

--------------------------------------------------
-- Apply configuration
--------------------------------------------------

local function apply_preset(name)

    local config = get_preset(name)

    if not is_valid_config(config) then
        status = "Invalid preset: " .. tostring(name)
        return false
    end

    mod.equipment = table.clone(config.equipment, true)
    mod.trinkets = table.clone(config.trinkets, true)

    saved_data.active_preset = name

    -- Existing equipment must be recreated using
    -- the newly loaded configuration.
    --
    -- If no extensions exist yet, future extensions
    -- will automatically use the new tables.

    if mod.extensions and next(mod.extensions) then
        mod:reload_extensions()
    end

    return true
end

--------------------------------------------------
-- Save collection
--------------------------------------------------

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
                mod:echo(status)
            else
                status = "Preset save completed."
            end

        end,
        FORCE_LOCAL_SAVE
    )

    refresh_preset_names()
end

--------------------------------------------------
-- Load collection callback
--------------------------------------------------

mod.cb_load_presets_done = function(_, result)

    local should_apply = apply_on_load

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

        apply_preset(saved_data.active_preset)

    end

    selected_preset = saved_data.active_preset

    if not get_preset(selected_preset) then
        selected_preset = DEFAULT_NAME
    end

    refresh_preset_names()

    initialized = true
    status = ""
end

--------------------------------------------------
-- Request collection loading
--------------------------------------------------

mod.load_presets = function(apply_active)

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

--------------------------------------------------
-- Load selected preset
--------------------------------------------------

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

--------------------------------------------------
-- Create new preset
--------------------------------------------------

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

--------------------------------------------------
-- Overwrite selected preset
--------------------------------------------------

local function overwrite_selected_preset()

    if is_busy() or not initialized then
        return
    end

    local name = selected_preset

    if name == DEFAULT_NAME then
        status = "Default cannot be overwritten."
        return
    end

    if not saved_data.presets[name] then
        status = "Preset not found."
        return
    end

    saved_data.presets[name] = capture_config()

    -- The overwritten preset now represents
    -- the configuration currently in use.

    saved_data.active_preset = name

    status = "Overwritten: " .. name

    save_presets()
end

--------------------------------------------------
-- Delete selected preset
--------------------------------------------------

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

--------------------------------------------------
-- ImGui interface
--------------------------------------------------

--test


mod.draw_preset_menu = function()

    Imgui.text("Equipment Presets")

    Imgui.text(
        "Active preset: " .. saved_data.active_preset
    )


 --[[    Imgui.text("Initialized: " .. tostring(initialized))
Imgui.text("Loading: " .. tostring(loading))
Imgui.text("Saving: " .. tostring(saving))
Imgui.text("Apply on load: " .. tostring(apply_on_load)) ]]
    ----------------------------------------------
    -- Pending operations
    ----------------------------------------------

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

    ----------------------------------------------
    -- Preset dropdown
    ----------------------------------------------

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

                selected_preset = name

            end
        end

        Imgui.end_combo()
    end

    ----------------------------------------------
    -- Load selected preset
    ----------------------------------------------

    if Imgui.button("Load preset") then

        load_selected_preset()

        Imgui.separator()
        return
    end

    ----------------------------------------------
    -- Custom preset operations
    ----------------------------------------------

    if selected_preset ~= DEFAULT_NAME then

        Imgui.same_line()

        if Imgui.button("Overwrite preset") then

            overwrite_selected_preset()

            Imgui.separator()
            return
        end

        Imgui.same_line()

        if Imgui.button("Delete preset") then

            delete_selected_preset()

            Imgui.separator()
            return
        end
    end

    ----------------------------------------------
    -- New preset name
    ----------------------------------------------

    local a, b = Imgui.input_text(
        "New preset name",
        new_preset_name
    )

    if type(a) == "string" then
        new_preset_name = a
    elseif type(b) == "string" then
        new_preset_name = b
    end

    ----------------------------------------------
    -- Create preset
    ----------------------------------------------

    if Imgui.button("Save as new preset") then

        save_new_preset()

        Imgui.separator()
        return
    end

    ----------------------------------------------
    -- Status
    ----------------------------------------------

    if status ~= "" then
        Imgui.text(status)
    end

    Imgui.spacing()
    Imgui.separator()
    Imgui.spacing()
end
