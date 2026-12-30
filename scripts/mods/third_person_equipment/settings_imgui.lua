local mod = get_mod("third_person_equipment")
local selected_deus_potion = "liquid_bravado_potion"

local function drag_position(label, x, y, z, min, max)
    x, y, z = Imgui.drag_float_3(label .. " (mm)", x * 1000, y * 1000, z * 1000)
    return math.clamp(x / 1000, min, max), math.clamp(y / 1000, min, max), math.clamp(z / 1000, min, max)
end

local function drag_rotation(label, x, y, z, min, max)
    x, y, z = Imgui.drag_float_3(label .. " (deg)", math.deg(x), math.deg(y), math.deg(z))
    return math.clamp(math.rad(x), min, max), math.clamp(math.rad(y), min, max), math.clamp(math.rad(z), min, max)
end

-- Load extension
mod:dofile("scripts/mods/third_person_equipment/third_person_equipment_ext")

mod:dofile("scripts/mods/third_person_equipment/equipment_settings")

local _node_melee_r, _node_melee_l, _node_ranged_r, _node_ranged_l, _node_career_skill_r
local _node_health_r, _node_health_l, _node_potion, _node_grenade_r

--helpers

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

---
--[[
local function text_disabled(text)
    Imgui.text_colored(text, 130, 130, 130, 255)
end
--]]
local function text_disabled(text, tooltip)
    Imgui.text_colored(text, 130, 130, 130, 255)

    if tooltip and Imgui.is_item_hovered() then
        Imgui.begin_tool_tip()
        Imgui.text(tooltip)
        Imgui.end_tool_tip()
    end
end

local function ensure_transform(placement)
    if not placement.offset then placement.offset = {} end
    if not placement.angle then placement.angle = {} end
    for axis = 1, 3 do
        if placement.offset[axis] == nil then placement.offset[axis] = 0 end
        if placement.angle[axis] == nil then placement.angle[axis] = 0 end
    end
end

local function ensure_hand(mesh, key, hand, scalable)
    if not key or not hand then return end

    local item = mesh[key]
    if not item then
        item = {}
        mesh[key] = item
    end

    local placement = item[hand]
    if not placement then
        -- Preserve the item-level fallback without sharing editable tables.
        placement = {}
        if item.offset then placement.offset = table.clone(item.offset, true) end
        if item.angle then placement.angle = table.clone(item.angle, true) end
        if item.attachement_nodes then
            placement.attachement_nodes = table.clone(item.attachement_nodes, true)
        end
        item[hand] = placement
    end
    ensure_transform(placement)
    if scalable and placement.scale == nil then
        placement.scale = item.scale or 1
    end
end

function deepcopy(orig)
    local orig_type = type(orig)
    local copy
    if orig_type == 'table' then
        copy = {}
        for orig_key, orig_value in next, orig, nil do
            copy[deepcopy(orig_key)] = deepcopy(orig_value)
        end
        setmetatable(copy, deepcopy(getmetatable(orig)))
    else -- number, string, boolean, etc
        copy = orig
    end
    return copy
end

-- get current weapons & trinket 

local function get_cur_equip(player)
    local player = Managers.player:local_player()
    if player then
        local player_unit = player.player_unit
        local inventory_extension = ScriptUnit.extension(player_unit, "inventory_system")
        local career_extension = ScriptUnit.extension(player_unit, "career_system")
        if career_extension then
            local career_name = career_extension._career_data.name
            local career_skill_slot = inventory_extension:get_slot_data("slot_career_skill_weapon")
            local career_skill_type

            if mod.is_engineer_minigun_slot("slot_career_skill_weapon", career_skill_slot) then
                career_skill_type = career_skill_slot.item_data.item_type
            end

            local item_melee_type = BackendUtils.get_loadout_item(career_name, "slot_melee").data.item_type
            local item_ranged_type = BackendUtils.get_loadout_item(career_name, "slot_ranged").data.item_type
            
            local Item_melee_r = nil
            local Item_melee_l = nil
            local item_ranged_l = nil
            local item_ranged_r = nil

            if BackendUtils.get_loadout_item(career_name, "slot_melee").data.right_hand_unit then
                item_melee_r = "right"
            else item_melee_r = nil
            end
            
            if BackendUtils.get_loadout_item(career_name, "slot_melee").data.left_hand_unit then
                  item_melee_l = "left"
                else item_melee_l = nil
            end

            if BackendUtils.get_loadout_item(career_name, "slot_ranged").data.left_hand_unit then
                item_ranged_l = "left"
            else item_ranged_l = nil
            end

            if BackendUtils.get_loadout_item(career_name, "slot_ranged").data.right_hand_unit then
                item_ranged_r = "right"
            else item_ranged_r = nil
            end

			local item_trinket = BackendUtils.get_loadout_item(career_name, "slot_trinket_1").data.name
            local item_skin =  BackendUtils.get_loadout_item(career_name, "slot_skin")

	        local skin_name = item_skin.data.name
	        local mesh_name = Cosmetics[skin_name].third_person_attachment.unit

            print("fetched cur_equip:")
			print(career_name, item_melee_type, item_ranged_type, item_melee_r, item_melee_l, item_ranged_r, item_ranged_l, item_trinket, mesh_name)
			          
            return career_name, item_melee_type, item_ranged_type, item_melee_r, item_melee_l, item_ranged_r, item_ranged_l, item_trinket, mesh_name, skin_name, career_skill_type, player_unit
        end
    end
end

local function slot_item(inventory, slot_name)
    local slot = inventory:get_slot_data(slot_name)
    return slot and slot.item_data
end

-- Menu

settings_menu = class(settings_menu)

function settings_menu.init(self, postion)
    self._is_open = false  
end

function settings_menu.toggle(self)
    if self._is_open then
        self:close()
        self.set = false
        _pause_game(self, set)
    else
        self:open()
        self.set = true
        _pause_game(self, set)
    end
end

local shield_clearance_meshes = {
    ["units/beings/player/empire_soldier/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_huntsman/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_huntsman_skin_01/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_knight/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_knight_skin_01/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_knight_skin_02/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_longshark/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_mercenary/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_mercenary_skin_01/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_mercenary_skin_02/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/empire_soldier_mercenary_skin_03/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/dwarf_ranger_upgraded_skin_02/third_person_base/chr_third_person_mesh"] = true,
    ["units/beings/player/dwarf_ranger_ironbreaker_skin_01/third_person_base/chr_third_person_mesh"] = true,
    
}

-- collect all equipment info & append table if necessary

function settings_menu.get_equip_info(self)

    self.career_name, self.item_melee_type, self.item_ranged_type, self.item_melee_r, self.item_melee_l, self.item_ranged_r, self.item_ranged_l, self.item_trinket, self.mesh_name, self.skin_name, self.item_career_skill_type, self.player_unit = get_cur_equip()
    self.show_shield_controls = shield_clearance_meshes[self.mesh_name] == true
    local trinket = mod.trinkets[self.mesh_name]
    if not trinket then
        trinket = {}
        mod.trinkets[self.mesh_name] = trinket
    end
    if not trinket.attachement_nodes or not trinket.attachement_nodes[1] then
        trinket.attachement_nodes = table.clone(AttachmentNodeLinking.trophies.hanging.slot_trinket_1, true)
    end
    ensure_transform(trinket)

    local mesh = mod.equipment[self.mesh_name]
    if not mesh then
        mesh = {}
        mod.equipment[self.mesh_name] = mesh
    end

    ensure_hand(mesh, self.item_melee_type, self.item_melee_r, true)
    ensure_hand(mesh, self.item_melee_type, self.item_melee_l, true)
    ensure_hand(mesh, self.item_ranged_type, self.item_ranged_r, true)
    ensure_hand(mesh, self.item_ranged_type, self.item_ranged_l, true)
    ensure_hand(mesh, self.item_career_skill_type, "right", true)
end

local visibility_heroes = {
    { profile = "empire_soldier", name = "Markus Kruber" },
    { profile = "dwarf_ranger", name = "Bardin Goreksson" },
    { profile = "wood_elf", name = "Kerillian" },
    { profile = "witch_hunter", name = "Victor Saltzpyre" },
    { profile = "bright_wizard", name = "Sienna Fuegonasus" },
}

local native_nodes

local function collect_attachment_nodes(t, seen)
    if seen[t] then return end
    seen[t] = true
    for key, value in pairs(t) do
        if type(value) == "table" then
            collect_attachment_nodes(value, seen)
        elseif key == "source" and type(value) == "string" and value:match("^a_") then
            native_nodes[value] = true
        end
    end
end

local function build_node_list(self)
    if not native_nodes then
        native_nodes = {}
        collect_attachment_nodes(AttachmentNodeLinking, {})
    end

    local player = self.player_unit
    local cosmetic = ScriptUnit.has_extension(player, "cosmetic_system")
    local mesh = cosmetic and cosmetic:get_third_person_mesh_unit()
    local nodes = Unit.bones(player)
    local indices = {}
    for i, name in ipairs(nodes) do
        indices[name] = i
    end

    -- Keep the original bone order and append available attachment points.
    local extra = {}
    for name in pairs(native_nodes) do
        if not indices[name] and (Unit.has_node(player, name)
            or (mesh and Unit.alive(mesh) and Unit.has_node(mesh, name))) then
            extra[#extra + 1] = name
        end
    end
    table.sort(extra)
    for _, name in ipairs(extra) do
        nodes[#nodes + 1] = name
        indices[name] = #nodes
    end
    self.trinket_nodes = nil
    self.trinket_node = nil
    self.player_nodes = nodes
    self.node_indices = indices
end

local function node_index(self, data, hand, key)
    if not data or not hand then return end
    local item = mod.equipment[self.mesh_name][key or data.item_type]
    local placement = item and (item[hand] or item)
    local links = placement and placement.attachement_nodes
    if not links then
        local template = Weapons[data.template or data.temporary_template]
        local link = template and template[hand .. "_hand_attachment_node_linking"]
        if data.item_type == "we_javelin" and hand == "left" and template and template.ammo_data then
            link = template.ammo_data.ammo_unit_attachment_node_linking
        end
        links = link and link.third_person and link.third_person.unwielded
    end
    return links and links[1] and self.node_indices[links[1].source]
end

function settings_menu.sync_pickup_nodes(self, inventory, slot_name)
    local equipment = mod.equipment[self.mesh_name]

    if not slot_name or slot_name == "slot_healthkit" then
        local data = slot_item(inventory, "slot_healthkit")
        local left = data and data.left_hand_unit and "left"
        local right = data and data.right_hand_unit and "right"
        local key = (left or right) and mod.get_placement_key(data.item_type, data.name)
        self.item_health, self.item_health_l, self.item_health_r = key, left, right

        ensure_hand(equipment, key, left)
        ensure_hand(equipment, key, right)
        _node_health_l = node_index(self, data, left, key)
        _node_health_r = node_index(self, data, right, key)
    end

    if not slot_name or slot_name == "slot_potion" then
        local data = slot_item(inventory, "slot_potion")
        local hand = data and (data.left_hand_unit and "left" or data.right_hand_unit and "right")
        local key = hand and mod.get_placement_key(data.item_type, data.name)
        self.item_potion_placement, self.potion_hand = key, hand
        if key then
            local item = equipment[key] or {}
            equipment[key] = item
            ensure_transform(item[hand] or item)
        end
        _node_potion = node_index(self, data, hand, key)
    end

    if not slot_name or slot_name == "slot_grenade" then
        local data = slot_item(inventory, "slot_grenade")
        local key = data and data.right_hand_unit and mod.get_placement_key(data.item_type, data.name)
        self.item_grenade = key
        ensure_hand(equipment, key, "right")
        _node_grenade_r = key and node_index(self, data, "right", key)
    end
end

local function sync_equipment_nodes(self)
    local inventory = ScriptUnit.extension(self.player_unit, "inventory_system")
    local melee = slot_item(inventory, "slot_melee")
    local ranged = slot_item(inventory, "slot_ranged")
    local skill = slot_item(inventory, "slot_career_skill_weapon")

    _node_melee_r = node_index(self, melee, "right")
    _node_melee_l = node_index(self, melee, "left")
    _node_ranged_r = node_index(self, ranged, "right")
    _node_ranged_l = node_index(self, ranged, "left")
    _node_career_skill_r = node_index(self, skill, "right")
    self:sync_pickup_nodes(inventory)
    self.node_equipment = mod.equipment[self.mesh_name]
end

function settings_menu.open(self)
    local player = mod.editor_player()
    if not player then return end
    settings_menu.get_equip_info(self)
    build_node_list(self)
    sync_equipment_nodes(self)

    if not mod.enter_editor_camera(player) then return end
    self._is_open = true
    Imgui.open_imgui()
    self:capture_input()
    self._paused = true
end

function settings_menu.release_input()
    ShowCursorStack.pop()
    Imgui.disable_imgui_input_system(Imgui.KEYBOARD)
    Imgui.disable_imgui_input_system(Imgui.MOUSE)
end

function settings_menu.close(self)
    self._is_open = false
    mod.leave_editor_camera()
    Imgui.close_imgui()
    self:release_input()
end

function settings_menu.capture_input()
    ShowCursorStack.push()
    Imgui.enable_imgui_input_system(Imgui.KEYBOARD)
    Imgui.enable_imgui_input_system(Imgui.MOUSE)
end

local function draw_visibility(self)
    local state = mod:is_career_enabled(self.career_name) and "[ON] " or "[OFF] "
    if Imgui.begin_combo("Equipment visibility", state .. Localize(self.career_name)) then
        for index, hero in ipairs(visibility_heroes) do
            if index > 1 then
                Imgui.separator()
            end
            Imgui.text(hero.name)
            local profile = SPProfiles[FindProfileIndex(hero.profile)]
            for _, career in ipairs(profile.careers) do
                local name = career.name
                local enabled = mod:is_career_enabled(name)
                local checked = Imgui.checkbox(Localize(name) .. "##tpe_" .. name, enabled)
                if checked ~= enabled then
                    mod:set_career_visibility(name, checked)
                end
            end
        end
        Imgui.end_combo()
    end
    Imgui.separator()
end

function settings_menu.set_attachment_node(self, placement, source)
    if not source or not Unit.alive(self.player_unit) then return false end
    local extension = mod.extensions[self.player_unit]
    if extension then
        if not extension:relink_placement(placement, source) then return false end
    else
        if not Unit.has_node(self.player_unit, source) then
            if placement == mod.trinkets[self.mesh_name] then return false end
            local cosmetic = ScriptUnit.has_extension(self.player_unit, "cosmetic_system")
            local mesh = cosmetic and cosmetic:get_third_person_mesh_unit()
            if not mesh or not Unit.alive(mesh) or not Unit.has_node(mesh, source) then return false end
        end
        placement.attachement_nodes = { { target = 0, source = source } }
    end
    mod:refresh_preview_placements(self.mesh_name, placement, true)
    return true
end

local function apply_node(self, placement, index, slot, hand)
    if self:set_attachment_node(placement, self.player_nodes[index]) then return index end
    if not Unit.alive(self.player_unit) then return end
    local inventory = ScriptUnit.has_extension(self.player_unit, "inventory_system")
    local data = inventory and slot_item(inventory, slot)
    if data then
        return node_index(self, data, hand, mod.get_placement_key(data.item_type, data.name))
    end
end

local function draw_trinket_node(self, placement)
    if not Imgui.tree_node("Trinket attachment node", false) then
        return
    end

    -- Trinkets attach to the player in both gameplay and the inventory preview.
    if not self.trinket_nodes then
        self.trinket_nodes = {}
        for _, name in ipairs(self.player_nodes) do
            if Unit.has_node(self.player_unit, name) then
                self.trinket_nodes[#self.trinket_nodes + 1] = name
            end
        end
    end

    local links = placement.attachement_nodes
    if self.trinket_links ~= links then
        self.trinket_links = links
        self.trinket_node = nil
    end
    local selected = self.trinket_node or (links and links[1] and links[1].source)
    if Imgui.begin_combo("Trinket node", selected or "Select node") then
        for _, name in ipairs(self.trinket_nodes) do
            if Imgui.selectable(name, name == selected) then
                self.trinket_node = name
                selected = name
            end
        end
        Imgui.end_combo()
    end
    if Imgui.button("Set trinket attachment node") and selected then
        self:set_attachment_node(placement, selected)
        self.trinket_node = nil
    end
    Imgui.tree_pop()
end

local function refresh_equipment_visibility(self)
    for unit, extension in pairs(mod.extensions) do
        if Unit.alive(unit) and extension:get_player_mesh() == self.mesh_name then
            extension:set_equipment_visibility()
        end
    end
end

local function draw_item_visibility(self, label, item, hand)
    local visible = mod.item_visible(item, hand)
    local checked = Imgui.checkbox(label, visible)
    if checked == visible then return end

    local placement = hand and item[hand] or item
    placement.visible = checked
    refresh_equipment_visibility(self)
    mod:refresh_preview_visibility(nil, self.mesh_name)
end

local function draw_pickup_size(self, key, hand)
    local item = mod.equipment[self.mesh_name][key]
    local placement = item[hand] or item
    local extension = mod.extensions[self.player_unit]
    local scale = placement.scale or item.scale or (extension and extension.items_with_preset_scale[key]) or 1
    local percent = math.floor(scale * 100 + 0.5)
    local size = Imgui.slider_int(hand == "left" and "Size % L" or "Size % R", percent, 50, 100)
    if size ~= percent then
        placement.scale = size / 100
        return placement
    end
end

local function draw_back_mounted(self, item)
    if not item then return end
    local mounted = item.back_mounted ~= false
    local checked = Imgui.checkbox("Triggers shield clearance (use when carried on back)", mounted)
    if checked ~= mounted then
        item.back_mounted = checked
        refresh_equipment_visibility(self)
    end
end

local function draw_gk_mount(self, item)
    if not item then return end
    local mounted = item.gk_back_mounted == true
    local checked = Imgui.checkbox("Carried on back", mounted)
    if checked ~= mounted then
        item.gk_back_mounted = checked
        refresh_equipment_visibility(self)
    end
end

local function draw_gk_vector(label, values, limit)
    local x, y, z = Imgui.drag_float_3(label, values[1], values[2], values[3])
    x = math.clamp(x, -limit, limit)
    y = math.clamp(y, -limit, limit)
    z = math.clamp(z, -limit, limit)
    if x == values[1] and y == values[2] and z == values[3] then return false end
    values[1], values[2], values[3] = x, y, z
    return true
end

local function draw_gk_clearance(mesh_name)
    if not Imgui.tree_node("Grail Knight - Weapon 2 clearance", false) then return end
    Imgui.text("Applies when both back-mounted weapons are visible in gameplay.")
    local config = mod.get_gk_clearance(mesh_name)
    local moved = draw_gk_vector("Position XYZ (mm)", config.position_mm, 300)
    local rotated = draw_gk_vector("Rotation XYZ (deg)", config.rotation_deg, 180)
    if moved or rotated then
        for unit, extension in pairs(mod.extensions) do
            local target = extension.gk_secondary
            if target and Unit.alive(unit) and Unit.alive(target) and extension:get_player_mesh() == mesh_name then
                extension:update_unit_placement(target)
            end
        end
    end
    Imgui.tree_pop()
end

local directions = { "+X", "-X", "+Y", "-Y", "+Z", "-Z" }

local function draw_shield_clearance(self, placement, grail_slot)
    local extension = mod.extensions[self.player_unit]
    local offset = placement.shield_offset or placement.disabled_shield_offset
    local axis, distance = 1, -0.06
    if offset then
        axis = offset[1] ~= 0 and 1 or offset[2] ~= 0 and 2 or 3
        distance = offset[axis]
    end
    local direction = axis * 2 - (distance < 0 and 0 or 1)
    local mm = math.floor(math.abs(distance) * 1000 + 0.5)
    local available = extension and extension.shield_clearance_available
    if grail_slot and available then
        available = extension.weapons[extension.shield_unit] == grail_slot
    end

    if not available then
        text_disabled(placement.shield_offset and "[x] Enable shield clearance" or "[ ] Enable shield clearance",
            grail_slot and "Show this shield and a back-mounted weapon to edit clearance."
            or "Show both the shield and a back-mounted ranged weapon to edit clearance.")
    end
    local enabled = placement.shield_offset ~= nil
    if available then
        enabled = Imgui.checkbox("Enable shield clearance", enabled)
    end

    if not available or not enabled then
        text_disabled("Direction  " .. directions[direction])
        text_disabled("Distance  " .. mm .. " mm")
        if not available or not placement.shield_offset then return end
        placement.disabled_shield_offset, placement.shield_offset = offset, nil
    else
        local selected = direction
        if Imgui.begin_combo("Clearance direction", directions[direction]) then
            for i, label in ipairs(directions) do
                if Imgui.selectable(label, i == direction) then selected = i end
            end
            Imgui.end_combo()
        end
        local magnitude = Imgui.slider_int("Clearance distance (mm)", mm, 0, 300)
        if offset and selected == direction and magnitude == mm then
            if placement.shield_offset then return end
            placement.shield_offset, placement.disabled_shield_offset = offset, nil
        elseif magnitude == 0 then
            placement.disabled_shield_offset, placement.shield_offset = offset, nil
        else
            offset = offset or {}
            offset[1], offset[2], offset[3] = 0, 0, 0
            offset[math.ceil(selected / 2)] = (selected % 2 == 0 and -magnitude or magnitude) / 1000
            placement.shield_offset, placement.disabled_shield_offset = offset, nil
        end
    end

    extension:update_unit_placement(extension.shield_unit)
end

function settings_menu.draw(self)

    Imgui.begin_window("Third Person Equipment Redux - Settings")
    Imgui.spacing()

    
    local changed_placement
    mod.draw_preset_menu()
    

    if self.node_equipment ~= mod.equipment[self.mesh_name] then
        sync_equipment_nodes(self)
        mod:refresh_preview_placements()
    end
    local _player_nodes = self.player_nodes

    
    Imgui.spacing()

    --Loadout

    header("Loadout: ", "Current equipment and pickups for the selected career.")
    Imgui.spacing()
    Imgui.spacing()
    text_disabled("(Position and Rotation values are offsets relative to the attachment node.)", "Tip: Try a matching node first for the desired position, then adjust offsets as needed.")
    
    Imgui.spacing()
    Imgui.spacing()
    Imgui.separator()
    Imgui.spacing()
    Imgui.text("Weapons & Trinkets:")
    Imgui.spacing()
    Imgui.spacing()



    Imgui.tree_push("Tree_Weapons")

    local grail = self.career_name == "es_questingknight"
    if grail then draw_gk_clearance(self.mesh_name) end

    -- Weapon 1 --done
    if Imgui.tree_node("Weapon 1: " .. self.item_melee_type, false) then 
        if grail then draw_gk_mount(self, mod.equipment[self.mesh_name][self.item_melee_type]) end
        --right
        if self.item_melee_r ~= nil then
            draw_item_visibility(self, "Visible (right)##melee", mod.equipment[self.mesh_name][self.item_melee_type], "right")
            Imgui.text("Right:") 

            -- right pos
            
            local melee_x_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].offset[1]
            local melee_y_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].offset[2]
            local melee_z_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].offset[3]

            melee_x_r, melee_y_r, melee_z_r = drag_position("Position: right", melee_x_r, melee_y_r, melee_z_r, -0.5, 0.5)
        

            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].offset[1] = melee_x_r
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].offset[2] = melee_y_r
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].offset[3] = melee_z_r

            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r]
            end
            
            Imgui.spacing()
            
            
            -- right rot
            
            local melee_r1_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].angle[1]
            local melee_r2_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].angle[2]
            local melee_r3_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].angle[3]
            
            melee_r1_r, melee_r2_r, melee_r3_r = drag_rotation("Rotation: right", melee_r1_r, melee_r2_r, melee_r3_r, -math.pi, math.pi)
            
            
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].angle[1] = melee_r1_r
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].angle[2] = melee_r2_r
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].angle[3] = melee_r3_r
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r]
            end

            Imgui.spacing()

            -- scaling                       
            local _scale_melee_r = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].scale * 100
            
            _scale_melee_r = Imgui.slider_int("Size % R", _scale_melee_r, 50, 100)

            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r].scale = _scale_melee_r / 100
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r]
            end
            -- Nodes m r 

            if Imgui.tree_node("Nodes R", false) then
                
                if Imgui.begin_combo("Nodes R", _player_nodes[_node_melee_r] or "Unknown node") then
                    -- Loop over all nodes
                    for i = 1, #_player_nodes do
                        if Imgui.selectable(_player_nodes[i], _node_melee_r == i) then
                            
                            _node_melee_r = i
                            
                        end
                    end
                    
                    Imgui.end_combo()
                end
                
                if Imgui.button("Set new node R") then
                    _node_melee_r = apply_node(self, mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_r], _node_melee_r, "slot_melee", "right")
                end

                Imgui.tree_pop()
            end
            
            Imgui.spacing()
            Imgui.spacing()
        end

        --left
        if self.item_melee_l ~= nil then
            local melee = mod.equipment[self.mesh_name][self.item_melee_type]
            draw_item_visibility(self, "Visible (left)##melee", melee, "left")
            if (grail or self.show_shield_controls) and mod.shield_types[self.item_melee_type] then
                draw_shield_clearance(self, melee.left, grail and "slot_melee")
            end
           
            Imgui.text("Left:") 

            local melee_x_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].offset[1]
            local melee_y_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].offset[2]
            local melee_z_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].offset[3]

            melee_x_l, melee_y_l, melee_z_l = drag_position("Position: left", melee_x_l, melee_y_l, melee_z_l, -0.5, 0.5)
        
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].offset[1] = melee_x_l
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].offset[2] = melee_y_l
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].offset[3] = melee_z_l
        
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l]
            end
            
            Imgui.spacing()

            local melee_r1_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].angle[1]
            local melee_r2_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].angle[2]
            local melee_r3_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].angle[3]

            melee_r1_l, melee_r2_l, melee_r3_l = drag_rotation("Rotation: left", melee_r1_l, melee_r2_l, melee_r3_l, -math.pi, math.pi)
        

            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].angle[1] = melee_r1_l
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].angle[2] = melee_r2_l
            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].angle[3] = melee_r3_l

            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l]
            end
            

            Imgui.spacing()

            -- scaling                       
            local _scale_melee_l = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].scale * 100
            
            _scale_melee_l = Imgui.slider_int("Size % L", _scale_melee_l, 50, 100)

            mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l].scale = _scale_melee_l / 100

            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l]
            end

            -- Nodes m l 

            if Imgui.tree_node("Nodes L", false) then
                          
                if Imgui.begin_combo("Nodes L", _player_nodes[_node_melee_l] or "Unknown node") then
                    -- Loop over all nodes
                    for i = 1, #_player_nodes do
                        if Imgui.selectable(_player_nodes[i], _node_melee_l == i) then
                            
                            _node_melee_l = i
                            
                        end
                    end
                    
                    Imgui.end_combo()
                end
                
                if Imgui.button("Set new node L") then
                    _node_melee_l = apply_node(self, mod.equipment[self.mesh_name][self.item_melee_type][self.item_melee_l], _node_melee_l, "slot_melee", "left")
                end

                Imgui.tree_pop()
            end

            Imgui.spacing()        
            Imgui.spacing()
            Imgui.spacing()

        end
        Imgui.spacing()
        Imgui.spacing()
        Imgui.spacing()
        Imgui.tree_pop()
    end

    -- Weapon 2 --done
    if Imgui.tree_node("Weapon 2: " .. self.item_ranged_type, false) then 
        if grail then
            draw_gk_mount(self, mod.equipment[self.mesh_name][self.item_ranged_type])
        elseif self.show_shield_controls then
            draw_back_mounted(self, mod.equipment[self.mesh_name][self.item_ranged_type])
        end
        if self.item_ranged_r ~= nil then
            draw_item_visibility(self, "Visible (right)##ranged", mod.equipment[self.mesh_name][self.item_ranged_type], "right")
            -- right pos
            Imgui.text("Right:") 
            local ranged_x_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].offset[1]
            local ranged_y_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].offset[2]
            local ranged_z_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].offset[3]

            ranged_x_r, ranged_y_r, ranged_z_r = drag_position("Position: right", ranged_x_r, ranged_y_r, ranged_z_r, -0.5, 0.5)
        

            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].offset[1] = ranged_x_r
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].offset[2] = ranged_y_r
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].offset[3] = ranged_z_r
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r]
            end

            Imgui.spacing()
         
            -- right rot

            local ranged_r1_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].angle[1]
            local ranged_r2_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].angle[2]
            local ranged_r3_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].angle[3]

            ranged_r1_r, ranged_r2_r, ranged_r3_r = drag_rotation("Rotation: right", ranged_r1_r, ranged_r2_r, ranged_r3_r, -math.pi, math.pi)
       

            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].angle[1] = ranged_r1_r
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].angle[2] = ranged_r2_r
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].angle[3] = ranged_r3_r
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r]
            end
            
            Imgui.spacing()
            -- scaling                       
            local _scale_ranged_r = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].scale * 100
            
            _scale_ranged_r = Imgui.slider_int("Size % R", _scale_ranged_r, 50, 100)

            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r].scale = _scale_ranged_r / 100
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r]
            end

            Imgui.spacing()
            -- Nodes 

            if Imgui.tree_node("Nodes R", false) then
                                          
                if Imgui.begin_combo("Nodes R", _player_nodes[_node_ranged_r] or "Unknown node") then
                    -- Loop over all choices
                    for i = 1, #_player_nodes do
                        if Imgui.selectable(_player_nodes[i], _node_ranged_r == i) then
                            
                            _node_ranged_r = i
                            
                        end
                    end
                    
                    Imgui.end_combo()
                end
                
                if Imgui.button("Set new node R") then
                    _node_ranged_r = apply_node(self, mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_r], _node_ranged_r, "slot_ranged", "right")
                end

                Imgui.tree_pop()
            end
          
            Imgui.spacing()
            Imgui.spacing()
            Imgui.spacing()
        end

        if self.item_ranged_l ~= nil then
            draw_item_visibility(self, "Visible (left)##ranged", mod.equipment[self.mesh_name][self.item_ranged_type], "left")
            if grail and mod.shield_types[self.item_ranged_type] then
                draw_shield_clearance(self, mod.equipment[self.mesh_name][self.item_ranged_type].left, "slot_ranged")
            end
            --left pos
            Imgui.text("Left:") 

            local ranged_x_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].offset[1]
            local ranged_y_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].offset[2]
            local ranged_z_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].offset[3]

            ranged_x_l, ranged_y_l, ranged_z_l = drag_position("Position: left", ranged_x_l, ranged_y_l, ranged_z_l, -0.5, 0.5)
        
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].offset[1] = ranged_x_l
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].offset[2] = ranged_y_l
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].offset[3] = ranged_z_l
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l]
            end
            
            
            Imgui.spacing()

            -- left rot
            local ranged_r1_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].angle[1]
            local ranged_r2_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].angle[2]
            local ranged_r3_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].angle[3]

            ranged_r1_l, ranged_r2_l, ranged_r3_l = drag_rotation("Rotation: left", ranged_r1_l, ranged_r2_l, ranged_r3_l, -math.pi, math.pi)
        
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].angle[1] = ranged_r1_l
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].angle[2] = ranged_r2_l
            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].angle[3] = ranged_r3_l
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l]
            end
            
            Imgui.spacing()
            -- scaling                       
            local _scale_ranged_l = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].scale * 100
            
            _scale_ranged_l = Imgui.slider_int("Size % L", _scale_ranged_l, 50, 100)

            mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l].scale = _scale_ranged_l / 100
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l]
            end

            Imgui.spacing()
            -- Nodes 

            if Imgui.tree_node("Nodes L", false) then
                
                if Imgui.begin_combo("Nodes L", _player_nodes[_node_ranged_l] or "Unknown node") then
                    -- Loop over all choices
                    for i = 1, #_player_nodes do
                        if Imgui.selectable(_player_nodes[i], _node_ranged_l == i) then
                            
                            _node_ranged_l = i
                            
                        end
                    end
                    
                    Imgui.end_combo()
                end
                
                if Imgui.button("Set new node L") then
                    _node_ranged_l = apply_node(self, mod.equipment[self.mesh_name][self.item_ranged_type][self.item_ranged_l], _node_ranged_l, "slot_ranged", "left")
                end

                Imgui.tree_pop()
            end

            Imgui.spacing()
            Imgui.spacing()
            Imgui.spacing()
        end
        Imgui.spacing()
        Imgui.spacing()
        Imgui.spacing()
        Imgui.tree_pop()
    end

    if self.item_career_skill_type and Imgui.tree_node("Engineer Minigun", false) then
        local minigun_data = mod.equipment[self.mesh_name][self.item_career_skill_type].right
        draw_item_visibility(self, "Visible##minigun", mod.equipment[self.mesh_name][self.item_career_skill_type], "right")

        Imgui.text("Right:")

        local minigun_x = minigun_data.offset[1]
        local minigun_y = minigun_data.offset[2]
        local minigun_z = minigun_data.offset[3]

        minigun_x, minigun_y, minigun_z = drag_position("Minigun position", minigun_x, minigun_y, minigun_z, -0.5, 0.5)

        minigun_data.offset[1] = minigun_x
        minigun_data.offset[2] = minigun_y
        minigun_data.offset[3] = minigun_z

        if Imgui.is_item_active() == true then
            changed_placement = minigun_data
        end

        Imgui.spacing()

        local minigun_angle_x = minigun_data.angle[1]
        local minigun_angle_y = minigun_data.angle[2]
        local minigun_angle_z = minigun_data.angle[3]

        minigun_angle_x, minigun_angle_y, minigun_angle_z = drag_rotation("Minigun rotation", minigun_angle_x, minigun_angle_y, minigun_angle_z, -math.pi, math.pi)

        minigun_data.angle[1] = minigun_angle_x
        minigun_data.angle[2] = minigun_angle_y
        minigun_data.angle[3] = minigun_angle_z

        if Imgui.is_item_active() == true then
            changed_placement = minigun_data
        end

        Imgui.spacing()

        local minigun_scale = minigun_data.scale * 100
        minigun_scale = Imgui.slider_int("Minigun size %", minigun_scale, 50, 100)
        minigun_data.scale = minigun_scale / 100

        if Imgui.is_item_active() == true then
            changed_placement = minigun_data
        end

        if Imgui.tree_node("Minigun attachment node", false) then
            if Imgui.begin_combo("Minigun node", _player_nodes[_node_career_skill_r] or "Unknown node") then
                for i = 1, #_player_nodes do
                    if Imgui.selectable(_player_nodes[i], _node_career_skill_r == i) then
                        _node_career_skill_r = i
                    end
                end

                Imgui.end_combo()
            end

            if Imgui.button("Set minigun attachment node") then
                _node_career_skill_r = apply_node(self, minigun_data, _node_career_skill_r, "slot_career_skill_weapon", "right")
            end

            Imgui.tree_pop()
        end

        Imgui.tree_pop()
    end
    
    -- Trinket --done
    if Imgui.tree_node("Trinket : " .. self.item_trinket, false) then
        draw_item_visibility(self, "Visible##trinket", mod.trinkets[self.mesh_name])
        --Imgui.text("Trinket: " .. self.item_trinket)
        Imgui.spacing()
         
        local trinket_x = mod.trinkets[self.mesh_name].offset[1]
        local trinket_y = mod.trinkets[self.mesh_name].offset[2]
        local trinket_z = mod.trinkets[self.mesh_name].offset[3]

        trinket_x, trinket_y, trinket_z = drag_position("Position: Trinket "..self.item_trinket, trinket_x, trinket_y, trinket_z, -0.2, 0.2)
        
        mod.trinkets[self.mesh_name].offset[1] = trinket_x
        mod.trinkets[self.mesh_name].offset[2] = trinket_y
        mod.trinkets[self.mesh_name].offset[3] = trinket_z
        
        if Imgui.is_item_active() == true then 
            changed_placement = mod.trinkets[self.mesh_name]
        end
        

        
        Imgui.spacing()

        local trinket_r1 = mod.trinkets[self.mesh_name].angle[1]
        local trinket_r2 = mod.trinkets[self.mesh_name].angle[2]
        local trinket_r3 = mod.trinkets[self.mesh_name].angle[3]

        trinket_r1, trinket_r2, trinket_r3 = drag_rotation("Rotation: Trinket "..self.item_trinket, trinket_r1, trinket_r2, trinket_r3, -math.pi, math.pi)

        mod.trinkets[self.mesh_name].angle[1] = trinket_r1
        mod.trinkets[self.mesh_name].angle[2] = trinket_r2
        mod.trinkets[self.mesh_name].angle[3] = trinket_r3
        
        if Imgui.is_item_active() == true then 
            changed_placement = mod.trinkets[self.mesh_name]
        end
        
        draw_trinket_node(self, mod.trinkets[self.mesh_name])
        Imgui.spacing()
        Imgui.tree_pop()
    end

    Imgui.tree_pop()
      
    Imgui.spacing()
    Imgui.spacing()
    Imgui.spacing()
    Imgui.separator()
    Imgui.spacing()

    -- Pickups

    Imgui.text("Pickups: ")
    Imgui.spacing()
    Imgui.spacing()
    Imgui.tree_push("Tree_Pickups")

    -- Health_slot done
    if self.item_health and Imgui.tree_node(self.item_health, false) then
        --left
        if self.item_health_l then
            draw_item_visibility(self, "Visible (left)##health", mod.equipment[self.mesh_name][self.item_health], "left")
            Imgui.text("Left:")
    
            Imgui.spacing()
            Imgui.spacing()
            Imgui.spacing()

            -- health pos

            local health_x_l = mod.equipment[self.mesh_name][self.item_health][self.item_health_l].offset[1]
            local health_y_l = mod.equipment[self.mesh_name][self.item_health][self.item_health_l].offset[2]
            local health_z_l = mod.equipment[self.mesh_name][self.item_health][self.item_health_l].offset[3]

            health_x_l, health_y_l, health_z_l = drag_position("Position left:", health_x_l, health_y_l, health_z_l, -0.5, 0.5)
            
            mod.equipment[self.mesh_name][self.item_health][self.item_health_l].offset[1] = health_x_l
            mod.equipment[self.mesh_name][self.item_health][self.item_health_l].offset[2] = health_y_l
            mod.equipment[self.mesh_name][self.item_health][self.item_health_l].offset[3] = health_z_l
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_health][self.item_health_l]
            end
            
            Imgui.spacing()
            
            -- health rot

            local health_r1_l = mod.equipment[self.mesh_name][self.item_health][self.item_health_l].angle[1]
            local health_r2_l = mod.equipment[self.mesh_name][self.item_health][self.item_health_l].angle[2]
            local health_r3_l = mod.equipment[self.mesh_name][self.item_health][self.item_health_l].angle[3]

            health_r1_l, health_r2_l, health_r3_l = drag_rotation("Rotation left:", health_r1_l, health_r2_l, health_r3_l, -math.pi, math.pi)
        
            mod.equipment[self.mesh_name][self.item_health][self.item_health_l].angle[1] = health_r1_l
            mod.equipment[self.mesh_name][self.item_health][self.item_health_l].angle[2] = health_r2_l
            mod.equipment[self.mesh_name][self.item_health][self.item_health_l].angle[3] = health_r3_l
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_health][self.item_health_l]
            end
            

            
            Imgui.spacing()
            changed_placement = draw_pickup_size(self, self.item_health, self.item_health_l) or changed_placement
            Imgui.spacing()

            -- Nodes 

            if Imgui.tree_node("Nodes L", false) then
                
                if Imgui.begin_combo("Node L", _player_nodes[_node_health_l] or "Unknown node") then
                    -- Loop over all nodes
                    for i = 1, #_player_nodes do
                        if Imgui.selectable(_player_nodes[i], _node_health_l == i) then
                            
                            _node_health_l = i
                            
                        end
                    end
                    
                    Imgui.end_combo()
                end
                
                if Imgui.button("Set new node L") then
                    _node_health_l = apply_node(self, mod.equipment[self.mesh_name][self.item_health][self.item_health_l], _node_health_l, "slot_healthkit", "left")
                end

                Imgui.tree_pop()
            end
            
            
            Imgui.spacing()
            Imgui.spacing()
            Imgui.spacing()
            
        end
    
        --right
    
        if self.item_health_r then
            draw_item_visibility(self, "Visible (right)##health", mod.equipment[self.mesh_name][self.item_health], "right")
            Imgui.text("Right:")
        
            Imgui.spacing()
            Imgui.spacing()
            Imgui.spacing()
            -- health pos

            local health_x_r = mod.equipment[self.mesh_name][self.item_health][self.item_health_r].offset[1]
            local health_y_r = mod.equipment[self.mesh_name][self.item_health][self.item_health_r].offset[2]
            local health_z_r = mod.equipment[self.mesh_name][self.item_health][self.item_health_r].offset[3]

            health_x_r, health_y_r, health_z_r = drag_position("Position right:", health_x_r, health_y_r, health_z_r, -0.5, 0.5)
            
            mod.equipment[self.mesh_name][self.item_health][self.item_health_r].offset[1] = health_x_r
            mod.equipment[self.mesh_name][self.item_health][self.item_health_r].offset[2] = health_y_r
            mod.equipment[self.mesh_name][self.item_health][self.item_health_r].offset[3] = health_z_r
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_health][self.item_health_r]
            end
            
            Imgui.spacing()
            
            -- health rot

            local health_r1_r = mod.equipment[self.mesh_name][self.item_health][self.item_health_r].angle[1]
            local health_r2_r = mod.equipment[self.mesh_name][self.item_health][self.item_health_r].angle[2]
            local health_r3_r = mod.equipment[self.mesh_name][self.item_health][self.item_health_r].angle[3]

            health_r1_r, health_r2_r, health_r3_r = drag_rotation("Rotation right:", health_r1_r, health_r2_r, health_r3_r, -math.pi, math.pi)
        
            mod.equipment[self.mesh_name][self.item_health][self.item_health_r].angle[1] = health_r1_r
            mod.equipment[self.mesh_name][self.item_health][self.item_health_r].angle[2] = health_r2_r
            mod.equipment[self.mesh_name][self.item_health][self.item_health_r].angle[3] = health_r3_r
            
            if Imgui.is_item_active() == true then 
                changed_placement = mod.equipment[self.mesh_name][self.item_health][self.item_health_r]
            end
            

            Imgui.spacing()
            changed_placement = draw_pickup_size(self, self.item_health, self.item_health_r) or changed_placement
            Imgui.spacing()

            -- Nodes m r 

            if Imgui.tree_node("Node R", false) then
                
                if Imgui.begin_combo("Node R", _player_nodes[_node_health_r] or "Unknown node") then
                    -- Loop over all nodes
                    for i = 1, #_player_nodes do
                        if Imgui.selectable(_player_nodes[i], _node_health_r == i) then
                            
                            _node_health_r = i
                            
                        end
                    end
                    
                    Imgui.end_combo()
                end
                
                if Imgui.button("Set new node R") then
                    _node_health_r = apply_node(self, mod.equipment[self.mesh_name][self.item_health][self.item_health_r], _node_health_r, "slot_healthkit", "right")
                end

                Imgui.tree_pop()
            end
            
            Imgui.spacing()
            Imgui.spacing()
            Imgui.spacing()
                        
        end
        Imgui.spacing()
        Imgui.spacing()
        Imgui.spacing()
        Imgui.tree_pop()
    end

    -- Potion_slot done
        -- Potion slot
    if self.item_potion_placement and Imgui.tree_node(self.item_potion_placement, false) then
        local item_data = mod.equipment[self.mesh_name][self.item_potion_placement]
        local hand = self.potion_hand
        local placement = item_data[hand] or item_data
        draw_item_visibility(self, "Visible##potion", item_data, hand)

        local offset = placement.offset
        offset[1], offset[2], offset[3] = drag_position(
            "Position Potion", offset[1], offset[2], offset[3], -0.5, 0.5
        )
        if Imgui.is_item_active() then
            changed_placement = placement
        end

        Imgui.spacing()

        local angle = placement.angle
        angle[1], angle[2], angle[3] = drag_rotation(
            "Rotation Potion", angle[1], angle[2], angle[3], -math.pi, math.pi
        )
        if Imgui.is_item_active() then
            changed_placement = placement
        end

        Imgui.spacing()

        changed_placement = draw_pickup_size(self, self.item_potion_placement, hand) or changed_placement
        Imgui.spacing()

        if Imgui.tree_node("Node potion", false) then
            if Imgui.begin_combo("Node Potion", _player_nodes[_node_potion] or "Unknown node") then
                for i = 1, #_player_nodes do
                    if Imgui.selectable(_player_nodes[i], _node_potion == i) then
                        _node_potion = i
                    end
                end
                Imgui.end_combo()
            end

            if Imgui.button("Set new node Potion") then
                _node_potion = apply_node(self, placement, _node_potion, "slot_potion", hand)
            end

            Imgui.tree_pop()
        end

        Imgui.tree_pop()
    end

    if self.item_grenade and Imgui.tree_node(self.item_grenade, false) then
        local placement = mod.equipment[self.mesh_name][self.item_grenade].right
        draw_item_visibility(self, "Visible##grenade", mod.equipment[self.mesh_name][self.item_grenade], "right")

        local offset = placement.offset
        offset[1], offset[2], offset[3] = drag_position(
            "Position right:", offset[1], offset[2], offset[3], -0.5, 0.5
        )
        if Imgui.is_item_active() then
            changed_placement = placement
        end

        Imgui.spacing()

        local angle = placement.angle
        angle[1], angle[2], angle[3] = drag_rotation(
            "Rotation right:", angle[1], angle[2], angle[3], -math.pi, math.pi
        )
        if Imgui.is_item_active() then
            changed_placement = placement
        end

        Imgui.spacing()

        changed_placement = draw_pickup_size(self, self.item_grenade, "right") or changed_placement
        Imgui.spacing()

        if Imgui.tree_node("Node R", false) then
            if Imgui.begin_combo("Node R", _player_nodes[_node_grenade_r] or "Unknown node") then
                for i = 1, #_player_nodes do
                    if Imgui.selectable(_player_nodes[i], _node_grenade_r == i) then
                        _node_grenade_r = i
                    end
                end
                Imgui.end_combo()
            end

            if Imgui.button("Set new node R") then
                _node_grenade_r = apply_node(self, placement, _node_grenade_r, "slot_grenade", "right")
            end

            Imgui.tree_pop()
        end

        Imgui.tree_pop()
    end

    Imgui.tree_pop()

    Imgui.spacing()
    Imgui.spacing()
    Imgui.spacing()

    Imgui.separator()
    Imgui.spacing()

    Imgui.text("Info:")
    Imgui.text("Career: " .. self.career_name)
    Imgui.text("Mesh: " .. self.mesh_name)
    Imgui.text("Skin: " .. self.skin_name)

    Imgui.separator()
    Imgui.spacing()

    
    header("Development and Emergency:", "These are tools for development and emergency situations. Use with caution.")

    Imgui.spacing()
    Imgui.spacing()

    -- With tooltip:
    text_disabled(
        "Make all equipment invisible for the selected career in an emergency.",
        "For example when Kruber's spear is up his bum in a way he might or might not enjoy and you can't adjust immediately during gameplay"
    )

    draw_visibility(self)

    Imgui.spacing()
    Imgui.spacing()
    text_disabled(
        "Equip a deus potion for the selected career for position testing.",
        "Spawns directly into the inventory for technical reasons"
    )

    if Imgui.begin_combo("deus_potion", selected_deus_potion) then
        for _, pickup_name in ipairs(mod.deus_potion_names) do
            if Imgui.selectable(pickup_name, selected_deus_potion == pickup_name) then
                selected_deus_potion = pickup_name
            end
        end
        Imgui.end_combo()
    end

    if Imgui.button("Equip deus_potion") then
        mod.equip_deus_potion(selected_deus_potion)
    end

    --[[ Debug print controls
    if Imgui.button("Print Pretty by Mesh") then
        settings_menu.print_by_mesh(self.mesh_name)
    end

    if Imgui.button("Print Pretty Trinkets") then
        settings_menu.print_trinkets(mod.trinkets)
    end

    if Imgui.button("Print Pretty whole config table") then
        settings_menu.print_settings()
    end
    --]]


    
    Imgui.separator()
    Imgui.spacing()
    
    Imgui.text("Camera:")
    if Imgui.button("Toggle Camera") then
        mod.toggle_camera_lock()
    end
    Imgui.text("!! Set Keybind for cam toggle in Mod-Menu !!")

    Imgui.separator()
    Imgui.spacing()

    if Imgui.button("Reload") then
        mod:reload_extensions()
        mod:echo("Reloaded")
    end
    text_disabled("Reloads all extensions and refreshes the placements. Usually only needed for development purposes.")
    
    
    Imgui.separator()
    mod.draw_export_button(self.mesh_name)
    


    if changed_placement then
        local extension = mod.extensions[self.player_unit]
        if extension then
            extension:refresh_placements()
        end
        mod:refresh_preview_placements(self.mesh_name, changed_placement)
    end
    

    Imgui.end_window()
end

function settings_menu.print_settings()
    require 'pl.pretty'.dump(mod.equipment)
end

function settings_menu.print_by_mesh(_mesh_name)
    print(_mesh_name)
    require 'pl.pretty'.dump(mod.equipment[_mesh_name])
end

function settings_menu.print_trinkets()
    require 'pl.pretty'.dump(mod.trinkets)
end

return settings_menu



