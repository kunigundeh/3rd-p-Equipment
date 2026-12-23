local mod = get_mod("third_person_equipment")

local HERO_PREVIEW_IDS = {
    HeroWindowCharacterPreview = true,
    HeroWindowBackgroundConsole = true,
}
local PRESET_SCALES = {
    wpn_side_objective_tome_01 = 0.67,
    wpn_grimoire_01 = 0.80,
    healthkit_first_aid_kit_01 = 0.75,
}

local function is_hero_preview(previewer)
    return HERO_PREVIEW_IDS[previewer.unique_id] == true
end

local previews = setmetatable({}, { __mode = "k" })

local function equipment_visible(previewer)
    previews[previewer] = true
    return previewer.character_unit_visible == true and mod:is_career_enabled(previewer._current_career_name)
end

local function mesh_name(previewer)
    local skin_data = previewer.character_unit_skin_data
    local attachment = skin_data and skin_data.third_person_attachment

    return attachment and attachment.unit
end

local function link_preview_unit(previewer, unit, mesh_unit, attachment_nodes)
    if not attachment_nodes or not attachment_nodes[1] then
        return
    end

    local parent_unit = previewer.character_unit

    if mesh_unit and Unit.alive(mesh_unit) and Unit.has_node(mesh_unit, attachment_nodes[1].source) then
        parent_unit = mesh_unit
    end

    AttachmentUtils.unlink(previewer.world, unit)
    AttachmentUtils.link(previewer.world, parent_unit, unit, attachment_nodes)
end

local function apply_equipment_placement(previewer, item_name, item_type, hand, unit, default_nodes)
    local current_mesh_name = mesh_name(previewer)

    if not current_mesh_name then
        return
    end

    local placement_context = {
        get_player_mesh = function()
            return current_mesh_name, previewer.mesh_unit
        end,
        link_unit = function(_, item_unit, current_mesh_unit, attachment_nodes)
            link_preview_unit(previewer, item_unit, current_mesh_unit, attachment_nodes)
        end,
        apply_scaling = function(_, item_unit, scaling_data)
            ThirdPersonEquipmentExtension.apply_scaling({
                items_with_preset_scale = PRESET_SCALES,
            }, item_unit, scaling_data)
        end,
    }

    ThirdPersonEquipmentExtension.offset_unit_by_mesh(
        placement_context,
        unit,
        item_type,
        default_nodes,
        hand,
        item_name
    )
end

local function apply_preview_weapon_placements(previewer, item_name, spawn_data)
    if not is_hero_preview(previewer) then
        return
    end

    local item_data = ItemMasterList[item_name]
    local item_type = item_data and item_data.item_type

    if not item_type then
        return
    end

    for _, unit_data in ipairs(spawn_data) do
        local slot_type = unit_data.item_slot_type

        if (slot_type == "melee" or slot_type == "ranged") and slot_type ~= previewer._wielded_slot_type then
            local hand = unit_data.left_hand and "left" or unit_data.right_hand and "right"
            local slot_units = previewer._equipment_units[unit_data.slot_index]
            local unit = slot_units and hand and slot_units[hand]
            local default_nodes = unit_data.unit_attachment_node_linking
                and unit_data.unit_attachment_node_linking.unwielded

            if hand and Unit.alive(unit) then
                apply_equipment_placement(previewer, item_name, item_type, hand, unit, default_nodes)

                Unit.set_unit_visibility(unit, equipment_visible(previewer))
            end
        end
    end
end

local function trinket_reference_name(previewer)
    return previewer:_reference_name() .. "_ThirdPersonEquipmentTrinket"
end

local function clear_preview_trinket(previewer)
    local unit = previewer._tpe_preview_trinket_unit

    if unit and Unit.alive(unit) and previewer.world then
        World.destroy_unit(previewer.world, unit)
    end

    previewer._tpe_preview_trinket_unit = nil

    local package_name = previewer._tpe_preview_trinket_package
    local reference_name = previewer._tpe_preview_trinket_reference

    if package_name and reference_name then
        local package_manager = Managers.package

        if package_manager:has_loaded(package_name, reference_name) or package_manager:is_loading(package_name, reference_name) then
            package_manager:unload(package_name, reference_name)
        end
    end

    previewer._tpe_preview_trinket_name = nil
    previewer._tpe_preview_trinket_mesh_name = nil
    previewer._tpe_preview_trinket_package = nil
    previewer._tpe_preview_trinket_reference = nil
    previewer._tpe_preview_trinket_error_reported = nil
end

local function request_preview_trinket(previewer, item_name)
    if not is_hero_preview(previewer) then
        return
    end

    local current_mesh_name = mesh_name(previewer)

    if not item_name or not current_mesh_name then
        clear_preview_trinket(previewer)

        return
    end

    local package_name = mod.trinket_lookup[item_name]

    if package_name == nil then
        package_name = mod.trinket_lookup.trinket_11
    end

    if not package_name or package_name == "" then
        -- mod:echo("TPE preview: no unit configured for trinket " .. tostring(item_name))

        return
    end

    if previewer._tpe_preview_trinket_name == item_name
        and previewer._tpe_preview_trinket_mesh_name == current_mesh_name
        and previewer._tpe_preview_trinket_package == package_name
    then
        return
    end

    clear_preview_trinket(previewer)

    local reference_name = trinket_reference_name(previewer)

    previewer._tpe_preview_trinket_name = item_name
    previewer._tpe_preview_trinket_mesh_name = current_mesh_name
    previewer._tpe_preview_trinket_package = package_name
    previewer._tpe_preview_trinket_reference = reference_name

    Managers.package:load(package_name, reference_name, nil, true, true)
end

local function spawn_preview_trinket(previewer)
    local package_name = previewer._tpe_preview_trinket_package

    if not package_name or previewer._tpe_preview_trinket_unit then
        return
    end

    local package_manager = Managers.package
    local reference_name = previewer._tpe_preview_trinket_reference

    if not package_manager:has_loaded(package_name, reference_name) then
        return
    end

    local character_unit = previewer.character_unit

    if not previewer.world or not character_unit or not Unit.alive(character_unit) then
        return
    end

    local current_mesh_name = mesh_name(previewer)
    local trinket_data = current_mesh_name and mod.trinkets[current_mesh_name]
    local attachment_nodes = trinket_data and trinket_data.attachement_nodes
    local attachment_offset = trinket_data and trinket_data.offset
    local attachment_angle = trinket_data and trinket_data.angle

    if not attachment_nodes or not attachment_offset or not attachment_angle then
        if not previewer._tpe_preview_trinket_error_reported then
            -- mod:echo("TPE preview: incomplete trinket placement for mesh " .. tostring(current_mesh_name))
            previewer._tpe_preview_trinket_error_reported = true
        end

        return
    end

    local unit = World.spawn_unit(previewer.world, package_name)

    AttachmentUtils.link(previewer.world, character_unit, unit, attachment_nodes)

    local position = Vector3(attachment_offset[1], attachment_offset[2], attachment_offset[3])

    Unit.set_local_position(unit, 0, position)

    local theta = attachment_angle[1]
    local rho = attachment_angle[2]
    local phi = attachment_angle[3]
    local c1 = math.cos(theta / 2)
    local c2 = math.cos(rho / 2)
    local c3 = math.cos(phi / 2)
    local s1 = math.sin(theta / 2)
    local s2 = math.sin(rho / 2)
    local s3 = math.sin(phi / 2)
    local rotation = Quaternion.from_elements(
        (s1 * s2 * c3) + (c1 * c2 * s3),
        (s1 * c2 * c3) + (c1 * s2 * s3),
        (c1 * s2 * c3) - (s1 * c2 * s3),
        (c1 * c2 * c3) - (s1 * s2 * s3)
    )

    Unit.set_local_rotation(unit, 0, rotation)
    Unit.set_unit_visibility(unit, equipment_visible(previewer))

    previewer._tpe_preview_trinket_unit = unit
end

local preview_hooks_installed = false

local function install_preview_hooks()
    if preview_hooks_installed then
        return
    end

    preview_hooks_installed = true

    mod:hook_safe(MenuWorldPreviewer, "_spawn_item", apply_preview_weapon_placements)

    local function update_visibility(previewer, visible)
        if not is_hero_preview(previewer) then
            return
        end

        previews[previewer] = true
        visible = visible and mod:is_career_enabled(previewer._current_career_name)

        for slot_index, slot_units in pairs(previewer._equipment_units) do
            local slot = InventorySettings.slots_by_slot_index[slot_index]

            if slot and (slot.type == "melee" or slot.type == "ranged") and slot.type ~= previewer._wielded_slot_type then
                for _, unit in pairs(slot_units) do
                    if Unit.alive(unit) then
                        Unit.set_unit_visibility(unit, visible)
                    end
                end
            end
        end

        local trinket_unit = previewer._tpe_preview_trinket_unit

        if trinket_unit and Unit.alive(trinket_unit) then
            Unit.set_unit_visibility(trinket_unit, visible)
        end
    end

    mod:hook_safe(MenuWorldPreviewer, "_set_character_visibility", update_visibility)
    mod.update_preview_visibility = update_visibility

    mod:hook_safe(MenuWorldPreviewer, "equip_item", function(previewer, item_name, slot)
        if slot and slot.name == "slot_trinket_1" then
            request_preview_trinket(previewer, item_name)
        end
    end)

    mod:hook_safe(MenuWorldPreviewer, "post_update", function(previewer)
        if is_hero_preview(previewer) then
            spawn_preview_trinket(previewer)
        end
    end)

    mod:hook(MenuWorldPreviewer, "clear_units", function(func, previewer, ...)
        if is_hero_preview(previewer) then
            clear_preview_trinket(previewer)
            previews[previewer] = nil
        end

        return func(previewer, ...)
    end)
end

function mod:refresh_preview_visibility(name)
    for previewer in pairs(previews) do
        if previewer._current_career_name == name and Unit.alive(previewer.character_unit) then
            mod.update_preview_visibility(previewer, previewer.character_unit_visible == true)
        end
    end
end

if MenuWorldPreviewer then
    install_preview_hooks()
else
    mod:hook_require("scripts/ui/views/menu_world_previewer", install_preview_hooks)
end
