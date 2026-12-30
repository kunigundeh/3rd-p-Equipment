local mod = get_mod("third_person_equipment")
--[[
    Third Person Equipment Redux extension

    Extends simple_inventory_extension and simple_husk_inventory_extension with additional features

	Authors: grasmann, kunigundeh, dalo_kraff
--]]

-- slots excluded for equipment-spawning
local excluded_slots = {
	slot_packmaster_claw = true,
	slot_career_skill_weapon = true,
}

-- excluded slots when pickup items are disabled in mod-menu

local excluded_slots_choice = {
	slot_packmaster_claw = true,
	slot_career_skill_weapon = true,
	slot_healthkit = true,
	slot_potion = true,
	slot_grenade = true,
}

-- indiscriminate career-weapon returning engi-minigun for later (needs system-rework to respect all career-weapons and offer choice per career)

local function is_engineer_minigun_slot(slot_name, slot_data)
	if slot_name ~= "slot_career_skill_weapon" then
		return false
	end

	local item_data = slot_data and slot_data.item_data
	local item_type = item_data and item_data.item_type

	return item_type == "bardin_engineer_career_skill_weapon"
		or item_type == "bardin_engineer_career_skill_weapon_heavy"
end

mod.is_engineer_minigun_slot = is_engineer_minigun_slot

--	collect equipment-item-identifier
--	make all frag-grenades and al fire-grenades use the same placement respectively
--  make all deus potions use same placement

local function get_placement_key(item_type, item_name)
	if item_name == "grenade_engineer"  or item_name == "grenade_frag_02" then
		return "grenade_frag_01"
	end

	if item_name == "grenade_fire_02" then
		return "grenade_fire_01"
	end

	if item_type == "potion" then
		local deus_potions = Pickups and Pickups.deus_potions
		for _, pickup in pairs(deus_potions or {}) do
			if pickup.item_name == item_name then
				return "deus_potion"
			end
		end
	end

	if item_type == "healthkit" or item_type == "potion" or item_type == "grenade" then
		return item_name
	end

	return item_type
end

mod.get_placement_key = get_placement_key

-- collect unit to spawn

local function unit_item(unit)
	local mesh = mod.equipment[Unit.get_data(unit, "third_person_equipment_mesh_name")]
	return mesh and mesh[Unit.get_data(unit, "third_person_equipment_placement_key")]
end

-- read visibility for item-unit (l/r)

function mod.item_visible(item, hand)
	if not item then return true end
	local placement = hand and item[hand]
	if placement and placement.visible ~= nil then
		return placement.visible
	end
	return item.visible ~= false
end

-- used to check for units that are excluded and replace them with hopefully visibel ones
-- for example throwing axes' right_hand_unit vs ammo_unit


local excluded_units = {
	["units/weapons/player/wpn_invisible_weapon"] = true,
}

local check_for_excluded_units = function(weapon_skin_data, unit_name)
	local new_unit_name = unit_name

	if excluded_units[unit_name] then
		new_unit_name = weapon_skin_data.ammo_unit or weapon_skin_data.unit_name
	end

	return new_unit_name
end

-- quaternion helper

local function radians_to_quaternion(theta, ro, phi)
    local c1 =  math.cos(theta/2)
    local c2 = math.cos(ro/2)
    local c3 = math.cos(phi/2)
    local s1 = math.sin(theta/2)
    local s2 = math.sin(ro/2)
    local s3 = math.sin(phi/2)
    local x = (s1*s2*c3) + (c1*c2*s3)
    local y = (s1*c2*c3) + (c1*s2*s3)
    local z = (c1*s2*c3) - (s1*c2*s3)
    local w = (c1*c2*c3) - (s1*s2*s3)
    local rot = Quaternion.from_elements(x, y, z, w)
    return rot
end

-- special states from source code, not all needed

local special_states = {
	catapulted = true, dead = true, grabbed_by_chaos_spawn = true, grabbed_by_corruptor = true,
	grabbed_by_pack_master = true, grabbed_by_tentacle = true, in_hanging_cage = true,
	in_vortex = true, interacting = true, knocked_down = true, leave_ledge_hanging_falling = true,
	leave_ledge_hanging_pull_up = true, ledge_hanging = true, overcharge_exploding = true,
	overpowered = true, pounced_down = true, waiting_for_assisted_respawn = true,
}

-- special states that are synchronized for remote players as per source code

local function remote_special_state(status)
	return status:is_disabled() or status:get_is_on_ladder() or status:is_catapulted()
		or status:is_overcharge_exploding() or status:is_dropping_from_hook()
		or status.pack_master_status == "pack_master_unhooked" or status.in_hanging_cage or false
end


ThirdPersonEquipmentExtension = class(ThirdPersonEquipmentExtension)

ThirdPersonEquipmentExtension.init = function(self, inventory_extension, data)
	self.show_pickups = mod:get("setting_show_pickups")
	self.inventory_extension = inventory_extension
    self.unit = inventory_extension._unit
    self.slots = {"slot_melee", "slot_ranged", "slot_healthkit", "slot_potion", "slot_grenade", "slot_level_event"}
    self.active_slot = inventory_extension:equipment().wielded_slot or "slot_melee"
	self.equipment = {}
	self.show = false
	self.delayed_visibility_check = false
	self.is_emoting = false
	self.initialized = true
    -- Add to list
    mod.extensions[self.unit] = self

	--setup a trophies list that a trinket can occupy
	--may make it so more of the "generic_trophies" units can be used
	self.attached_trophies = {}

	self.world = Managers.world:world("level_world")
	self.weapons = {}
	self.career_skill_weapon_item_type = nil

	self.items_with_preset_scale = {
		wpn_side_objective_tome_01 = 0.67,
		wpn_grimoire_01 = 0.80,
		healthkit_first_aid_kit_01 = 0.75
	}

	self.add_all_queue = false

	local status = ScriptUnit.has_extension(self.unit, "status_system")
	if status and status.is_husk then
		self.show = inventory_extension:is_showing_third_person_inventory()
		self.remote_special_state = remote_special_state(status)
		local interactor = ScriptUnit.has_extension(self.unit, "interactor_system")
		self.remote_interacting = interactor and interactor:is_interacting() or false
	end
end

ThirdPersonEquipmentExtension.refresh_remote_special_state = function(self, status)
	local active = remote_special_state(status)
	if self.remote_special_state == active then return end
	self.remote_special_state = active
	self.delayed_visibility_check = true
end

ThirdPersonEquipmentExtension.destroy = function(self)
    self:remove_all()
	self:remove_trinket()
    mod.extensions[self.unit] = nil
	self.attached_trophies = nil
end

ThirdPersonEquipmentExtension.update = function(self)
	if self.add_all_queue then
		self.add_all_queue = false
		self.delayed_visibility_check = false
		self:add_all()
	elseif self.update_trinket then
		self:add_trinket()
	end
	if self.delayed_visibility_check then
		self.delayed_visibility_check = false
		self:set_equipment_visibility()
	end
end

ThirdPersonEquipmentExtension.refresh_career_skill_weapon = function(self)
	local slot_name = "slot_career_skill_weapon"
	local slot_data = self.inventory_extension:get_slot_data(slot_name)

	if not is_engineer_minigun_slot(slot_name, slot_data) then
		return
	end

	local item_type = slot_data.item_data.item_type
	if item_type == self.career_skill_weapon_item_type then
		return
	end

	self:clear_slot(slot_name)
	self:add(slot_name, slot_data)
	self.career_skill_weapon_item_type = item_type
end

--[[
    Check for special state where equipment should be visible but base game tries to make it not so.
--]]
ThirdPersonEquipmentExtension.is_special_state = function(self)
	if self.is_emoting then return true end
	if self.remote_special_state ~= nil then
		if not self.remote_special_state and not self.remote_interacting then return false end
		return not self.show or self.inventory_extension:get_wielded_slot_name() == "slot_packmaster_claw"
	end
	local state = self:get_animation_state()
	return special_states[state] or (state == "climbing_ladder" and self.inventory_extension.is_bot) or false
end

ThirdPersonEquipmentExtension.get_animation_state = function(self)
	local state_system = ScriptUnit.extension(self.unit, "character_state_machine_system")
	local current_state = nil
	if state_system ~= nil then
		local state = state_system.state_machine.state_current
		current_state = state.name
	end
	return current_state
end

ThirdPersonEquipmentExtension.wield = function(self, slot_name)
	if self.active_slot ~= slot_name then
		self.active_slot = slot_name
		self:set_equipment_visibility()
	end
end

local shield_types = {
	dr_1h_axe_shield = true,
	dr_1h_hammer_shield = true,
	es_1h_mace_shield = true,
	es_1h_sword_shield = true,
	es_1h_sword_shield_breton = true,
	es_deus_01 = true,
	we_1h_spears_shield = true,
	wh_flail_shield = false,
	wh_hammer_shield = false,
}

mod.shield_types = shield_types

local function set_placement_position(unit, offset, extra)
	local x, y, z = offset[1], offset[2], offset[3]
	if extra then
		x, y, z = x + extra[1], y + extra[2], z + extra[3]
	end
	Unit.set_local_position(unit, 0, Vector3(x, y, z))
end

local function set_shield_clearance(self, active)
	if self.shield_clearance_available == active then return end
	self.shield_clearance_available = active

	local item = unit_item(self.shield_unit)
	local placement = item and item.left
	if placement and placement.shield_offset and placement.offset then
		set_placement_position(self.shield_unit, placement.offset, active and placement.shield_offset)
	end
end

local function resolve_gk_clearance(self, primary, secondary, shield)
	-- The shared shield visibility key has already selected at most one unit.
	if self.shield_unit ~= shield then
		if self.shield_unit and Unit.alive(self.shield_unit) then
			set_shield_clearance(self, false)
		end
		self.shield_unit, self.shield_clearance_available = shield, false
	end
	if shield then
		set_shield_clearance(self, primary ~= nil or secondary ~= nil)
	end

	local previous = self.gk_secondary
	local target = primary and secondary or nil
	if previous ~= target then
		self.gk_secondary = target
		if previous and self.weapons[previous] and Unit.alive(previous) then
			self:update_unit_placement(previous)
		end
		if target then self:update_unit_placement(target) end
	end
end

ThirdPersonEquipmentExtension.set_weapon_visibility = function(self, unit, item_type, slot, visible_item_types, force_visible)
	local visible = force_visible or (slot ~= self.active_slot and self.show)
	if slot == "slot_career_skill_weapon" and mod:get("setting_show_crankgun") == false then
		visible = false
	end
	if visible and item_type and visible_item_types[item_type] then
		visible = false
	end
	if visible and item_type then
		visible_item_types[item_type] = true
	end
	Unit.set_unit_visibility(unit, visible)
	return visible
end

ThirdPersonEquipmentExtension.set_equipment_visibility = function(self)
	local career = self:career_name()
	local grail = career == "es_questingknight"
	self.gk_gameplay = grail
	if not mod:is_career_enabled(career) then
		if grail then resolve_gk_clearance(self, nil, nil, nil) end
		if self.shield_unit then set_shield_clearance(self, false) end
		for unit in pairs(self.weapons) do
			if Unit.alive(unit) then
				Unit.set_unit_visibility(unit, false)
			end
		end
		self:set_trinket_visibility(self.attached_trophies["trinket"], false)
		return
	end

	local primary, secondary, shield
	local shield_visible, ranged_visible = false, false
	local visible_item_types = {}
	local force_visible = self:is_special_state()

	for unit, slot in pairs(self.weapons) do
		local item = unit_item(unit)
		if mod.item_visible(item, Unit.get_data(unit, "third_person_equipment_hand")) then
			local item_type = Unit.get_data(unit, "third_person_equipment_type")
			local weapon_slot = grail and (slot == "slot_melee" or slot == "slot_ranged")
			local visibility_key = item_type
			if weapon_slot and item_type and item_type ~= "shield" then
				visibility_key = slot .. ":" .. item_type
			end
			if self:set_weapon_visibility(unit, visibility_key, slot, visible_item_types, force_visible) then
				if weapon_slot then
					if item_type == "shield" then
						shield = unit
					elseif item and item.gk_back_mounted == true then
						if slot == "slot_melee" then primary = unit else secondary = unit end
					end
				elseif not grail and unit == self.shield_unit then
					shield_visible = true
				elseif slot == "slot_ranged" and (not item or item.back_mounted ~= false) then
					ranged_visible = true
				end
			end
		else
			Unit.set_unit_visibility(unit, false)
		end
	end

	if grail then
		resolve_gk_clearance(self, primary, secondary, shield)
	elseif self.shield_unit then
		set_shield_clearance(self, shield_visible and ranged_visible)
	end
	self:set_trinket_visibility(self.attached_trophies["trinket"], self.show or force_visible)
end

ThirdPersonEquipmentExtension.get_weapon_skin_material_settings = function(self, slot_data)
	local skin = slot_data.skin
	local skin_data = WeaponSkins.skins[skin]

	local material_settings = nil
	if skin_data then
		material_settings = skin_data.material_settings_name
	end

	return material_settings
end

--[[
	applies material settings on unit
--]]
ThirdPersonEquipmentExtension.apply_skin_material_settings = function(self, unit, material_settings)
	if material_settings then
		GearUtils.apply_material_settings(unit, material_settings)
	end
end

--[[
	Applies scaling to units, supports preset scaling as defined in the ThirdPersonEquipmentExtension.items_with_preset_scale table
	or based on some scaling number passed into it; determined by the type of the third arguement passed in.
--]]
local scaling_funcs = {
	string = function(tpe, unit, item_name)
		local scale_factor = tpe.items_with_preset_scale[item_name]
		if scale_factor then
			Unit.set_local_scale(unit, 0, Vector3(scale_factor, scale_factor, scale_factor))
		end
	end,

	number = function(tpe, unit, scale_factor)
		Unit.set_local_scale(unit, 0, Vector3(scale_factor, scale_factor, scale_factor))
	end,
}
ThirdPersonEquipmentExtension.apply_scaling = function(self, unit, item_name_or_scale_factor)
	local func_key = item_name_or_scale_factor or 1
	scaling_funcs[type(func_key)](self, unit, func_key)
end

--[[
	applies offset to a unit based off the mesh it's attached to, the unit name
	defaults to vanilla preset nodes if the mod does not define an offset
--]]
ThirdPersonEquipmentExtension.offset_unit_by_mesh = function(self, unit, item_type, attachment_node_tisch, hand, item_name)
	local mesh_name, mesh_unit = self:get_player_mesh()
	local mesh_attach_data = mod.equipment[mesh_name]
	local item_attach_data
	-- Pickup items use their item name, except Deus potions.
	if mesh_attach_data then
		item_attach_data = mesh_attach_data[get_placement_key(item_type, item_name)]
		if item_attach_data then
			local handed_attach_data = item_attach_data[hand]
			local scaling_data
			-- fix for items indexed by item_name without handedness
			if handed_attach_data then
				scaling_data = handed_attach_data.scale or item_attach_data.scale or item_name
			else
				scaling_data = item_attach_data.scale or item_name
			end

			--assumes that if item_attach_data exists then it has handed or non-handed attachment data
			if handed_attach_data then
				local attachment_table = handed_attach_data.attachement_nodes or attachment_node_tisch or {
					{
						source = 0,
						target = 0
					}
				}
				self:link_unit(unit, mesh_unit, attachment_table)

				local attachment_offset = handed_attach_data.offset
				local attachment_angle = handed_attach_data.angle
				if attachment_offset and attachment_angle then
					local pos = Vector3(attachment_offset[1], attachment_offset[2], attachment_offset[3])
					Unit.set_local_position(unit, 0, pos)

					local rot = radians_to_quaternion(attachment_angle[1], attachment_angle[2], attachment_angle[3])
					Unit.set_local_rotation(unit, 0, rot)

					-- scaling
					self:apply_scaling(unit, scaling_data)
				end
			else
				local attachment_table = item_attach_data.attachement_nodes or attachment_node_tisch
				self:link_unit(unit, mesh_unit, attachment_table)

				local attachment_offset = item_attach_data.offset
				local attachment_angle = item_attach_data.angle
				if attachment_offset and attachment_angle then
					local pos = Vector3(attachment_offset[1], attachment_offset[2], attachment_offset[3])
					Unit.set_local_position(unit, 0, pos)

					local rot = radians_to_quaternion(attachment_angle[1], attachment_angle[2], attachment_angle[3])
					Unit.set_local_rotation(unit, 0, rot)

					-- scaling
					self:apply_scaling(unit, scaling_data)
				end
			end
		else
			self:link_unit(unit, mesh_unit, attachment_node_tisch)
			self:apply_scaling(unit, item_name)
		end
	else
		self:link_unit(unit, mesh_unit, attachment_node_tisch)
		self:apply_scaling(unit, item_name)
	end
end

local default_trinket = {
	attachement_nodes = AttachmentNodeLinking.trophies.hanging.slot_trinket_1,
	offset = {0, 0, 0},
	angle = {0, 0, 0},
}

function mod.resolve_trinket_placement(data)
	if data and data.attachement_nodes and data.attachement_nodes[1] and data.offset and data.angle then
		return data
	end
	return default_trinket
end

local function apply_trinket_placement(self, unit, data)
	local placement = mod.resolve_trinket_placement(data)
	local nodes = placement.attachement_nodes
	if self.trinket_nodes ~= nodes then
		if self.trinket_nodes then
			AttachmentUtils.unlink(self.world, unit)
		end
		AttachmentUtils.link(self.world, self.unit, unit, nodes)
		self.trinket_nodes = nodes
	end

	local offset, angle = placement.offset, placement.angle
	Unit.set_local_position(unit, 0, Vector3(offset[1], offset[2], offset[3]))
	Unit.set_local_rotation(unit, 0, radians_to_quaternion(angle[1], angle[2], angle[3]))
end

ThirdPersonEquipmentExtension.relink_placement = function(self, placement, source)
	if not source or not Unit.alive(self.unit) then
		return false
	end

	local mesh_name, mesh = self:get_player_mesh()
	if placement == mod.trinkets[mesh_name] then
		if not Unit.has_node(self.unit, source) then
			return false
		end

		placement.attachement_nodes = { { target = 0, source = source } }
		local trinket = self.attached_trophies.trinket
		if Unit.alive(trinket) then
			apply_trinket_placement(self, trinket, placement)
		end
		return true
	end

	if not mesh or not Unit.alive(mesh) or not (Unit.has_node(mesh, source) or Unit.has_node(self.unit, source)) then
		return false
	end

	placement.attachement_nodes = { { target = 0, source = source } }
	for unit in pairs(self.weapons) do
		if Unit.alive(unit) then
			self:update_unit_placement(unit, placement, mesh)
		end
	end
	return true
end

ThirdPersonEquipmentExtension.update_unit_placement = function(self, unit, changed_placement, mesh)
	local item_name = Unit.get_data(unit, "third_person_equipment_item_name")
	local hand = Unit.get_data(unit, "third_person_equipment_hand")
	local item_attach_data = unit_item(unit)

	if not item_attach_data then
		return
	end

	local placement_data = item_attach_data[hand] or item_attach_data
	if changed_placement then
		if placement_data ~= changed_placement then
			return
		end

		AttachmentUtils.unlink(self.world, unit)
		self:link_unit(unit, mesh, placement_data.attachement_nodes)
	end

	local attachment_offset = placement_data.offset
	local attachment_angle = placement_data.angle

	if attachment_offset and attachment_angle then
		local extra = unit == self.shield_unit and self.shield_clearance_available and placement_data.shield_offset
		local rot = radians_to_quaternion(attachment_angle[1], attachment_angle[2], attachment_angle[3])
		if unit == self.gk_secondary then
			-- Compose from the saved transform in attachment space. Never accumulate offsets.
			local config = mod.get_gk_clearance(Unit.get_data(unit, "third_person_equipment_mesh_name"))
			local pos, angles = config.position_mm, config.rotation_deg
			local delta = Vector3(pos[1] / 1000, pos[2] / 1000, pos[3] / 1000)
			local base = Vector3(attachment_offset[1], attachment_offset[2], attachment_offset[3])
			Unit.set_local_position(unit, 0, base + delta)
			-- Apply X, then Y, then Z about the attachment axes.
			local x = Quaternion.axis_angle(Vector3(1, 0, 0), math.rad(angles[1]))
			local y = Quaternion.axis_angle(Vector3(0, 1, 0), math.rad(angles[2]))
			local z = Quaternion.axis_angle(Vector3(0, 0, 1), math.rad(angles[3]))
			local turn = Quaternion.multiply(z, Quaternion.multiply(y, x))
			rot = Quaternion.multiply(turn, rot)
		else
			set_placement_position(unit, attachment_offset, extra)
		end
		Unit.set_local_rotation(unit, 0, rot)

		local scaling_data = placement_data.scale or item_attach_data.scale or item_name
		self:apply_scaling(unit, scaling_data)
	end
end

ThirdPersonEquipmentExtension.refresh_placements = function(self)
	for unit in pairs(self.weapons) do
		if Unit.alive(unit) then
			self:update_unit_placement(unit)
		end
	end

	local trinket_unit = self.attached_trophies.trinket
	if Unit.alive(trinket_unit) then
		apply_trinket_placement(self, trinket_unit, mod.trinkets[self:get_player_mesh()])
	end
end


--[[
	Methods Chief purpose is for supporting integration with Loremaster's Armoury mod.
--]]
ThirdPersonEquipmentExtension.add_skin_name_to_unit = function(self, unit, skin_name, hand)
	if Unit.alive(unit) then
		Unit.set_data(unit, "skin_name", skin_name)
		Unit.set_data(unit, "hand_unit", hand.."_hand_unit")
	end
end

--[[
	Adds equipment to a slot with given slot data
--]]
local function add_stored_items(self, slot_name, items)
	for _, item in pairs(items) do
		if type(item) == "table" then
			self:add_item_to_slot(slot_name, item.name, "")
		end
	end
end

ThirdPersonEquipmentExtension.add_additional_slots = function(self, slot_name)
	for _, data in pairs(self.inventory_extension._additional_items) do
		add_stored_items(self, slot_name, data.items)
	end
end

ThirdPersonEquipmentExtension.refresh_pickup_slot = function(self, slot_name)
	self:clear_slot(slot_name)
	if self.show_pickups ~= true then return end

	local inventory = self.inventory_extension
	local slot = inventory:get_slot_data(slot_name)
	if not slot or not slot.item_data then return end

	self:add_item_to_slot(slot_name, slot.item_data.name, slot.skin)
	local stored = inventory:get_additional_items(slot_name)
	if stored then
		add_stored_items(self, slot_name, stored)
	end
end

--[[
	Adds equipment to a slot with given slot data
--]]
ThirdPersonEquipmentExtension.add = function(self, slot_name, slot_data)

	local item_type = slot_data.item_data.item_type
	local item_name = slot_data.item_data.name --for pickups
	local skin_name = slot_data.skin

	self:add_item_to_slot(slot_name, item_name, skin_name)
	self:add_additional_slots(slot_name)
end

--[[
	Adds equipment to a slot with given item name and skin name
--]]
ThirdPersonEquipmentExtension.add_item_to_slot = function(self, slot_name, item_name, skin_name)
	local item_data = ItemMasterList[item_name]

	local weapon_template_name = item_data.template or item_data.temporary_template
	local weapon_template = Weapons[weapon_template_name]

	local item_type = item_data.item_type or ''

	local skin_data = WeaponSkins.skins[skin_name] or item_data
	local material_settings = skin_data.material_settings_name

	if not material_settings and slot_name == "slot_potion" then
		local pickup_data = weapon_template and weapon_template.pickup_data
		local deus_potions = Pickups and Pickups.deus_potions
		local deus_potion = pickup_data and deus_potions
			and deus_potions[pickup_data.pickup_name]

		if deus_potion and deus_potion.item_name == item_name then
			material_settings = weapon_template.material_settings_name
		end
	end

	local left_hand_unit_name = nil
	local right_hand_unit_name = nil

	if skin_data then
		local real_left_unit = skin_data.left_hand_unit
		local real_right_unit = skin_data.right_hand_unit
		if skin_data.right_hand_unit_override then
			local career_name = self:career_name()
			real_right_unit = skin_data.right_hand_unit_override[career_name] or skin_data.right_hand_unit
		end
		if skin_data.left_hand_unit_override then
			local career_name = self:career_name()
			real_left_unit = skin_data.left_hand_unit_override[career_name] or skin_data.left_hand_unit
		end
		left_hand_unit_name = check_for_excluded_units(skin_data, real_left_unit)
		if item_type == "we_javelin" and excluded_units[real_right_unit] then
			right_hand_unit_name = nil
		else
			right_hand_unit_name = check_for_excluded_units(skin_data, real_right_unit)
		end
	else
		left_hand_unit_name = check_for_excluded_units(weapon_template, weapon_template.left_hand_unit)
		right_hand_unit_name = check_for_excluded_units(weapon_template, weapon_template.right_hand_unit)
	end

	if left_hand_unit_name and slot_name ~= "slot_grenade" and item_type ~= "grenade" then
		local left_link = weapon_template.left_hand_attachment_node_linking
		if item_type == "we_javelin" then
			-- Match the inventory preview's unwielded ammo model and attachment.
			left_hand_unit_name = skin_data.ammo_unit or item_data.ammo_unit or left_hand_unit_name
			left_link = weapon_template.ammo_data.ammo_unit_attachment_node_linking
		end

		local left_attach_tisch = left_link.third_person.unwielded
		local left_unit = self:spawn(slot_name, left_hand_unit_name .. "_3p", left_attach_tisch, "left", item_type, item_name, skin_name)
		self:apply_skin_material_settings(left_unit, material_settings)
		if slot_name == "slot_melee" and shield_types[item_type] and self:career_name() ~= "es_questingknight" then
			self.shield_unit, self.shield_clearance_available = left_unit, false
		end
	end

	if right_hand_unit_name then
		local right_attach_tisch = weapon_template.right_hand_attachment_node_linking.third_person.unwielded
		local right_unit = self:spawn(slot_name, right_hand_unit_name .. "_3p", right_attach_tisch, "right", item_type, item_name, skin_name)
		self:apply_skin_material_settings(right_unit, material_settings)
	end

    -- Update visibility
    self:set_equipment_visibility()
end

ThirdPersonEquipmentExtension.spawn = function(self, slot_name, unit_name, attachment_node_tisch, hand, item_type, item_name, skin_name)
	local item_unit = Managers.state.unit_spawner:spawn_local_unit(unit_name)
	self.weapons[item_unit] = slot_name
	local mesh_name = self:get_player_mesh()
	local visibility_type = item_type..hand
	if hand == "left" and shield_types[item_type] ~= nil then
		visibility_type = "shield"
	end
	Unit.set_data(item_unit, "third_person_equipment_type", visibility_type)
	Unit.set_data(item_unit, "third_person_equipment_mesh_name", mesh_name)
	Unit.set_data(item_unit, "third_person_equipment_item_name", item_name or "")
	Unit.set_data(item_unit, "third_person_equipment_hand", hand)
	Unit.set_data(item_unit, "third_person_equipment_placement_key", get_placement_key(item_type, item_name))

	self:add_skin_name_to_unit(item_unit, skin_name, hand)
	-- Link unit
	self:offset_unit_by_mesh(item_unit, item_type, attachment_node_tisch, hand, item_name)

	return item_unit
end

ThirdPersonEquipmentExtension.link_unit = function(self, item_unit, mesh_unit, attachment_node_tisch)
	local world = self.world
	if mesh_unit and Unit.has_node(mesh_unit, attachment_node_tisch[1].source) then
		AttachmentUtils.link(world, mesh_unit, item_unit, attachment_node_tisch)
	else
		AttachmentUtils.link(world, self.unit, item_unit, attachment_node_tisch)
	end
end

ThirdPersonEquipmentExtension.reload = function(self)
    self:remove_all()
	self:add_all()
end

ThirdPersonEquipmentExtension.add_all = function(self)
    for slot_name, slot in pairs(self.inventory_extension:equipment().slots) do
		local excluded = excluded_slots[slot_name]
		if self.show_pickups ~= true then
			excluded = excluded_slots_choice[slot_name]
		end

		if not excluded or is_engineer_minigun_slot(slot_name, slot) then
			self:clear_slot(slot_name)
			self:add(slot_name, slot)
			if is_engineer_minigun_slot(slot_name, slot) then
				self.career_skill_weapon_item_type = slot.item_data.item_type
			end
			-- mod:echo(slot_name)

			if self.show_pickups ~= true then
				-- mod:echo("pickups not shown")
			end
		end
    end

	self:add_trinket()

	if self.remote_special_state == nil and not self:is_local_player() then
		self.show = true
	end

    self:set_equipment_visibility()
end

--[[
	queue a call to self:add_item_to_slot() for executiorn
--]]
ThirdPersonEquipmentExtension.queue_add_all = function(self)
    self.add_all_queue = true
end

ThirdPersonEquipmentExtension.get_player_mesh = function(self)
	local units_cosmetic_extension = ScriptUnit.has_extension(self.unit, "cosmetic_system")
	if units_cosmetic_extension then
		local mesh = units_cosmetic_extension:get_third_person_mesh_unit()
		if not mesh or not Unit.alive(mesh) then return nil, nil end
		return Unit.get_data(mesh, "unit_name"), mesh
	end
	return nil, nil
end

--[[
	queue a call to self:add_trinket() for execution
--]]
ThirdPersonEquipmentExtension.queue_trinket = function(self, trinket_name)
	self.trinketName = trinket_name
	self.update_trinket = true
end

ThirdPersonEquipmentExtension.add_trinket = function(self)
	self.update_trinket = false
	local name = self.trinketName
	if not name or not Unit.alive(self.unit) then return end

	local package_name = mod.trinket_lookup[name] or mod.trinket_lookup.trinket_11
	local unit = self.attached_trophies.trinket
	if not Unit.alive(unit) or Unit.get_data(unit, "unit_name") ~= package_name then
		if unit then self:remove_trinket() end
		Managers.package:load(package_name, "global")
		unit = Managers.state.unit_spawner:spawn_local_unit(package_name)
		self.attached_trophies.trinket = unit
	end

	self:set_trinket_visibility(unit, mod:is_career_enabled(self:career_name()) and (self.show or self:is_special_state()))
	apply_trinket_placement(self, unit, mod.trinkets[self:get_player_mesh()])
end

ThirdPersonEquipmentExtension.set_trinket_visibility = function(self, trinket_unit, visible)
	if Unit.alive(trinket_unit) then
		Unit.set_unit_visibility(trinket_unit, visible and mod.item_visible(mod.trinkets[self:get_player_mesh()]))
	end
end

ThirdPersonEquipmentExtension.remove_trinket = function(self)
	local unit_spawner = Managers.state.unit_spawner --needs to be a class variable
	local trinket_unit = self.attached_trophies["trinket"]
	if Unit.alive(trinket_unit) then
		unit_spawner:mark_for_deletion(trinket_unit)
	end
	self.attached_trophies.trinket = nil
	self.trinket_nodes = nil
end

ThirdPersonEquipmentExtension.remove_all = function(self)
    self:remove_weapons()
	self:remove_trinket()
end

ThirdPersonEquipmentExtension.remove_weapons = function(self)
	self.gk_secondary = nil
	self.shield_unit, self.shield_clearance_available = nil, nil
	local equiped_weapons = self.weapons
	for unit, slot_name in pairs(equiped_weapons) do
		equiped_weapons[unit] =  nil
		if Unit.alive(unit) then
			Managers.state.unit_spawner:mark_for_deletion(unit)
		end
	end
end

ThirdPersonEquipmentExtension.clear_slot = function(self, slot)
	local grail = self.gk_gameplay and (slot == "slot_melee" or slot == "slot_ranged")
	if grail then
		if self.shield_unit and self.weapons[self.shield_unit] == slot then
			self.shield_unit, self.shield_clearance_available = nil, nil
		end
	elseif slot == "slot_melee" then
		self.shield_unit, self.shield_clearance_available = nil, nil
	elseif slot == "slot_ranged" and self.shield_unit then
		set_shield_clearance(self, false)
	end
	local equiped_weapons = self.weapons
	for unit, slot_name in pairs(equiped_weapons) do
		if slot == slot_name then
			equiped_weapons[unit] =  nil
			if Unit.alive(unit) then
				Managers.state.unit_spawner:mark_for_deletion(unit)
			end
		end
	end
	if grail and Unit.alive(self.unit) then self:set_equipment_visibility() end
end

ThirdPersonEquipmentExtension.career_name = function(self)
    local career_extension = ScriptUnit.extension(self.unit, "career_system")
    local career_name = career_extension._career_data.name
    return career_name
end

ThirdPersonEquipmentExtension.character_skin = function(self)
    local cosmetic_extension = ScriptUnit.extension(self.unit, "cosmetic_system")
    local skin = cosmetic_extension:get_equipped_skin().name
    return skin
end

ThirdPersonEquipmentExtension.is_local_player = function(self)
    local player = Managers.player:local_player()
    if player and player.player_unit and self.unit == player.player_unit then
		return true
    end
    return false
end

ThirdPersonEquipmentExtension.find_profile = function(self)
	if Managers and Managers.state and Managers.state.network then
        local players = Managers.player:players()
		for _, player in pairs(players) do
			if player.player_unit == self.unit then
				local index = player.profile_index
				local name = SPProfiles[index].display_name
				return name
			end
		end
	end
	return nil
end
