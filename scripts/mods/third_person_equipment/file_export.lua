
local mod = get_mod("third_person_equipment")

--------------------------------------------------
-- Configuration
--------------------------------------------------

-- Absolute path to the editable mod source.
-- Adjust this path to your actual project directory.

local SCRIPT_PATH =
    "C:/Modding/vt2/Vermintide-Mod-Setup-master/vermintide-mod-builder/mods/third_person_equipment/scripts/mods/third_person_equipment/"

local DEFINITIONS_PATH = SCRIPT_PATH .. "definitions/"

local CREATE_BACKUP = true

--------------------------------------------------
-- File helpers
--------------------------------------------------

local function read_file(path)

    local file, err = io.open(path, "r")

    if not file then
        error("Cannot read " .. path .. ": " .. tostring(err))
    end

    local content, read_error = file:read("*a")

    file:close()

    if not content then
        error(tostring(read_error))
    end

    return content
end

local function write_file(path, content)

    local file, err = io.open(path, "w")

    if not file then
        error("Cannot write " .. path .. ": " .. tostring(err))
    end

    local written, write_error = file:write(content)
    local closed, close_error = file:close()

    if not written or not closed then
        error(tostring(write_error or close_error))
    end
end

--------------------------------------------------
-- Read a definition table from disk
--------------------------------------------------

local function read_definition(content, path)

    local chunk, err = loadstring(content, "@" .. path)

    if not chunk then
        error(tostring(err))
    end

    -- Definition files contain Lua tables and local
    -- attachment definitions. No game globals needed.

    setfenv(chunk, {})

    local definition = chunk()

    if type(definition) ~= "table" then
        error("Invalid definition: " .. path)
    end

    return definition
end

--------------------------------------------------
-- Retrieve existing definition filenames
--------------------------------------------------

local function get_definition_files()

    local content = read_file(
        SCRIPT_PATH .. "equipment_settings.lua"
    )

    local base_skins = content:match(
        "local%s+base_skins%s*=%s*(%b{})"
    )

    if not base_skins then
        error("Could not locate base_skins table.")
    end

    local files = {}
    local seen = {}

    for name in base_skins:gmatch('"([^"]+)"') do

        if not seen[name] then

            files[#files + 1] = name
            seen[name] = true

        end
    end

    return files
end

--------------------------------------------------
-- Find definition containing the active mesh
--------------------------------------------------

local function find_definition(mesh_name)

    local files = get_definition_files()

    local match_path
    local match_definition
    local match_content

    for _, name in ipairs(files) do

        local path = DEFINITIONS_PATH .. name .. ".lua"

        local content = read_file(path)

        local definition = read_definition(content, path)

        if definition[mesh_name] then

            if match_path then
                error(
                    "Mesh occurs in multiple definition files: "
                    .. mesh_name
                )
            end

            match_path = path
            match_definition = definition
            match_content = content

        end
    end

    if not match_path then
        error("No definition found for: " .. mesh_name)
    end

    return match_path, match_definition, match_content
end

--------------------------------------------------
-- Export implementation
--------------------------------------------------

local function export_mesh(mesh_name)

    if not mesh_name then
        error("No active character mesh.")
    end

    if not mod.equipment[mesh_name] then
        error("No equipment configuration for this mesh.")
    end

    ----------------------------------------------
    -- Find the original definition file
    ----------------------------------------------

    local path, definition, original_content =
        find_definition(mesh_name)

    ----------------------------------------------
    -- Replace complete active mesh table
    ----------------------------------------------

    local config = table.clone(
        mod.equipment[mesh_name],
        true
    )

    -- Include current trinket placements.

    if mod.trinkets[mesh_name] then

        config.trinket = table.clone(
            mod.trinkets[mesh_name],
            true
        )

    end

    definition[mesh_name] = config

    ----------------------------------------------
    -- Serialize using Penlight
    ----------------------------------------------

    local pretty = require "pl.pretty"

    local output =
        "local tisch = "
        .. pretty.write(definition, "    ")
        .. "\n\nreturn tisch\n"

    ----------------------------------------------
    -- Validate generated definition
    ----------------------------------------------

    local validated = read_definition(output, path)

    if not validated[mesh_name] then
        error("Generated definition is missing the mesh.")
    end

    ----------------------------------------------
    -- Back up original file
    ----------------------------------------------

    if CREATE_BACKUP then
        write_file(path .. ".bak", original_content)
    end

    ----------------------------------------------
    -- Write replacement
    ----------------------------------------------

    local success, err = pcall(
        write_file,
        path,
        output
    )

    if not success then

        -- Attempt to restore the original if writing
        -- the replacement failed.

        local restored = pcall(
            write_file,
            path,
            original_content
        )

        if not restored then
            error(
                "Export failed and original could not "
                .. "be restored: " .. tostring(err)
            )
        end

        error("Export failed: " .. tostring(err))
    end

    return path
end

--------------------------------------------------
-- Public export function
--------------------------------------------------

mod.export_mesh_definition = function(mesh_name)

    if not io or not io.open then
        -- mod:echo("File access is unavailable.")
        return
    end

    local success, result = pcall(
        export_mesh,
        mesh_name
    )

    if success then

        -- mod:echo("Definition exported to: " .. result)

    else

        -- mod:echo("Export failed: " .. tostring(result))

    end
end

--------------------------------------------------
-- ImGui integration
--------------------------------------------------

mod.draw_export_button = function(mesh_name)

    local skin_name = mesh_name:match("units/beings/player/([^/]+)/")
        or mesh_name

    if Imgui.button("Export " .. skin_name) then
        mod.export_mesh_definition(mesh_name)
    end

end
