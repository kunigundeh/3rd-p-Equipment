local mod = get_mod("third_person_equipment")

local destroy = function(func, self, ...)
	if self.tpe_extension then
		self.tpe_extension:destroy()
	else
		-- mod:echo("destroy not executed")
	end
	return func(self, ...)
end
mod:hook(SimpleInventoryExtension, "destroy", destroy)
mod:hook(SimpleHuskInventoryExtension, "destroy", destroy)

local function remote_status_changed(status)
	if not status.is_husk then return end
	local extension = mod.extensions[status.unit]
	if extension then
		extension:refresh_remote_special_state(status)
	end
end

for _, method in ipairs({
	"set_pounced_down", "set_knocked_down", "set_dead", "set_ready_for_assisted_respawn",
	"set_grabbed_by_tentacle", "set_grabbed_by_chaos_spawn", "set_grabbed_by_corruptor",
	"set_pack_master", "set_in_vortex", "set_overpowered", "set_is_ledge_hanging",
	"set_is_on_ladder", "set_catapulted", "set_overcharge_exploding", "set_in_hanging_cage",
}) do
	mod:hook_safe(GenericStatusExtension, method, remote_status_changed)
end

local function remote_interaction_changed(interactor)
	local extension = mod.extensions[interactor.unit]
	if not extension then return end
	local active = interactor:is_interacting()
	if extension.remote_interacting == active then return end
	extension.remote_interacting = active
	extension.delayed_visibility_check = true
end

mod:hook_safe(GenericHuskInteractorExtension, "interaction_approved", remote_interaction_changed)
mod:hook_safe(GenericHuskInteractorExtension, "set_interaction_context", remote_interaction_changed)
mod:hook_safe(GenericHuskInteractorExtension, "_stop_interaction", remote_interaction_changed)

local wield = function(self, slot_name)
    if self.tpe_extension then
		local is_engineer_minigun = slot_name == "slot_career_skill_weapon"
			and mod.is_engineer_minigun_slot(slot_name, self:get_slot_data(slot_name))
		local is_tracked_slot = table.contains(self.tpe_extension.slots, slot_name)
			or is_engineer_minigun

		if slot_name == "slot_packmaster_claw" and self.tpe_extension.remote_special_state ~= nil then
			self.tpe_extension.delayed_visibility_check = true
		elseif is_tracked_slot then
			self.tpe_extension:wield(slot_name)
		end
	else
		-- mod:echo("wield not executed")
	end
end
mod:hook_safe(SimpleInventoryExtension, "wield", wield)
mod:hook_safe(SimpleHuskInventoryExtension, "wield", wield)

local add_additional_item = function(self, slot_name, item_data, skip_resync)
    if self.tpe_extension then
		self.tpe_extension:add_all()
	else
		-- mod:echo("Additional item not executed")
	end
end
mod:hook_safe(SimpleInventoryExtension, "store_additional_item", add_additional_item)
mod:hook_safe(SimpleInventoryExtension, "remove_additional_item", add_additional_item)

local pickup_slots = {
    slot_healthkit = true,
    slot_potion = true,
    slot_grenade = true,
}

local main_slots = {
	slot_melee = "slot_melee",
	slot_ranged = "slot_ranged",
	slot_trinket_1 = "slot_trinket_1",
}
mod:hook_safe(LoadoutUtils, "sync_loadout_slot", function(player, slot_name, item, sync_to_specific_peer_id)
	if pickup_slots[slot_name] or main_slots[slot_name] then
		local player_unit = player.player_unit
		if player_unit then
			local tpe_ext = mod.extensions[player_unit]
			if tpe_ext and pickup_slots[slot_name] and not sync_to_specific_peer_id then
				tpe_ext:refresh_pickup_slot(slot_name)
				return
			end
			local item_name = item.key or item.skin
			if tpe_ext and item_name then
				if string.find(item_name, "trinket") then
					tpe_ext:queue_trinket(item_name)
					tpe_ext:add_all()
				else
					tpe_ext:add_all()
				end
			else
				mod.tpe_init_w_trinket[player_unit] = item.key
				mod.tpe_unit_init_queue[#mod.tpe_unit_init_queue + 1] = player_unit
			end
		end
	end
end)


--[[
    Sync general equipment slots on equipment change
--]]
mod:hook_safe(InventorySystem, "rpc_add_equipment", function(self, channel_id, go_id, slot_id, item_name_id, weapon_skin_id)
	local unit = self.unit_storage:unit(go_id)

	if unit == nil or not ALIVE[unit] then
		return
	end

	local tpe_ext = mod.extensions[unit]
	if tpe_ext then
		local slot_name = NetworkLookup.equipment_slots[slot_id]
		if pickup_slots[slot_name] then
			tpe_ext:refresh_pickup_slot(slot_name)
		elseif main_slots[slot_name] then
			local item_name = NetworkLookup.item_names[item_name_id]
			local skin_name = NetworkLookup.weapon_skins[weapon_skin_id]
			tpe_ext:add_item_to_slot(slot_name, item_name, skin_name)
			tpe_ext:add_additional_slots(slot_name)
		elseif slot_name == "slot_career_skill_weapon" then
			tpe_ext:refresh_career_skill_weapon()
		end
	end
end)

--[[
    add units to queue for trinkets when swapping them
--]]
mod:hook_safe(PlayerManager, "rpc_sync_loadout_slot", function(self, channel_id, peer_id, local_player_id, slot_id, item_id, ...)
	local slot_name, item = LoadoutUtils.create_loadout_item_from_rpc_data(slot_id, item_id, ...)
	if slot_name == "slot_trinket_1" then
		local unique_id = PlayerUtils.unique_player_id(peer_id, local_player_id)
		local player = self._players[unique_id]
		local player_unit = player.player_unit

		local item_name = NetworkLookup.item_names[item_id]

		local tpe_ext = mod.extensions[player_unit]
		if tpe_ext then
			if string.find(item_name, "trinket") then
				tpe_ext:queue_trinket(item_name)
			else
				tpe_ext:add_all()
			end
		else
			if player_unit then
				mod.tpe_init_w_trinket[player_unit] = item_name
				mod.tpe_unit_init_queue[#mod.tpe_unit_init_queue + 1] = player_unit
			else
				if string.find(item_name, "trinket") then
					mod.tpe_player_init_queue[#mod.tpe_player_init_queue + 1] = {
						local_player_id = local_player_id,
						peer_id = peer_id,
						item_name = item_name,
					}
				end
			end
		end
	end
end)

--[[
    add player units to ThirdPersonEquipmentExtension init queue when a new player/character unit is spawned in
--]]
mod:hook(PlayerManager, "assign_unit_ownership", function(func, self, unit, player, is_player_unit)
	if is_player_unit then
		if not mod.extensions[unit] then
			mod.tpe_unit_init_queue[#mod.tpe_unit_init_queue + 1] = unit
		else
			mod.extensions[unit]:destroy()
			mod.tpe_unit_init_queue[#mod.tpe_unit_init_queue + 1] = unit
		end
	end
	return func(self, unit, player, is_player_unit)
end)


--[[
    These two hooks allow control of emote/special state for a connected player's unit's tpe
--]]
local update_emote_state = function(tpe_ext, anim_event)
	if type(anim_event) ~= "string" then
		return
	end

	local is_emoting = tpe_ext.is_emoting
	if string.find(anim_event, "pose") then
		is_emoting = string.find(anim_event, "unarmed") ~= nil
	end
	if string.find(anim_event, "cancel") then
		is_emoting = false
	end

	if tpe_ext.is_emoting ~= is_emoting then
		tpe_ext.is_emoting = is_emoting
		tpe_ext:set_equipment_visibility()
	end
end

--for hosts
mod:hook_safe(CharacterStateHelper, "play_animation_event", function(unit, anim_event)
	local tpe_ext = mod.extensions[unit]
	if tpe_ext then
		update_emote_state(tpe_ext, anim_event)
	end
end)

--for clients
mod:hook_safe(AnimationSystem, "rpc_anim_event", function(self, channel_id, anim_id, go_id)
	local event = NetworkLookup.anims[anim_id]
	local unit = self.unit_storage:unit(go_id)
	if unit then
		local tpe_ext =  mod.extensions[unit]
		if tpe_ext then
			update_emote_state(tpe_ext, event)
		end
	end
end)


local function refresh_pickup_editor(inventory, slot_name, ...)
    local menu = mod.settings_menu
    if menu and menu._is_open and pickup_slots[slot_name] and inventory._unit == menu.player_unit then
        menu:sync_pickup_nodes(inventory, slot_name)
    end
    return ...
end

local destroy_slot = function(func, self, slot_name, ...)
	if self.tpe_extension then
		local is_engineer_minigun = slot_name == "slot_career_skill_weapon"
			and self.tpe_extension.career_skill_weapon_item_type ~= nil

		if table.contains(self.tpe_extension.slots, slot_name) or is_engineer_minigun then
			-- self.tpe_extension:remove_weapons()
			self.tpe_extension:clear_slot(slot_name)
			if is_engineer_minigun then
				self.tpe_extension.career_skill_weapon_item_type = nil
			end
		end
	else
		-- mod:echo("destroy_slot not executed")
	end
	return refresh_pickup_editor(self, slot_name, func(self, slot_name, ...))
end
mod:hook(SimpleInventoryExtension, "destroy_slot", destroy_slot)
mod:hook(SimpleHuskInventoryExtension, "destroy_slot", destroy_slot)

local update = function(self)
	if self.tpe_extension then
		self.tpe_extension:update()
	-- else
		-- mod:echo("update not executed")
	end
end
mod:hook_safe(SimpleInventoryExtension, "update", update)
mod:hook_safe(SimpleHuskInventoryExtension, "update", update)

mod:hook_safe(SimpleInventoryExtension, "add_equipment", function(self, slot_name)
	if slot_name == "slot_career_skill_weapon" and self.tpe_extension then
		self.tpe_extension:refresh_career_skill_weapon()
	else
		refresh_pickup_editor(self, slot_name)
	end
end)

--[[
	Catch first / third person changes
--]]
local show_third_person_inventory = function(self, show)
	if self.tpe_extension then
		self.tpe_extension.show = show
		self.tpe_extension.delayed_visibility_check = true
	else
		-- mod:echo("show_third_person_inventory not executed")
	end
end
mod:hook_safe(SimpleInventoryExtension, "show_third_person_inventory", show_third_person_inventory)
mod:hook_safe(SimpleHuskInventoryExtension, "show_third_person_inventory", show_third_person_inventory)