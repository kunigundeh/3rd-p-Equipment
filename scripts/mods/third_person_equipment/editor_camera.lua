local mod = get_mod("third_person_equipment")
local editor
local hooked = false
local no_devices = {}
local pitch_limit = math.pi / 2 - math.pi / 15

function mod.toggle_camera_lock()
    if editor then editor.unlocked = not editor.unlocked end
end

local function third_person_active()
    local third_person = get_mod("ThirdPerson")
    return third_person and third_person.third_person_active and third_person:is_enabled()
end

local function available(s)
    local ext = s.extension
    return not ext.external_state_change and not ext._delayed_state_change
        and not ext.override_follow_unit and not s.machine.state_next
end

local function owns_camera(s)
    return s.owned and Unit.alive(s.camera) and s.machine.state_current == s.owned
        and s.owned._follow_unit == s.unit
        and Unit.get_data(s.camera, "camera", "settings_node") == "emotes"
end

-- Run after normal follow has had the first chance to select another state.
local function after_follow(state, unit)
    local s = editor
    if not s or unit ~= s.camera or not available(s) then return end
    if state.name == "follow" and Unit.alive(s.unit) and s.player.player_unit == s.unit
        and not s.status:is_disabled() and not s.player.respawning
        and s.first_person:first_person_mode_active() and not s.first_person.toggle_visibility_timer
        and Unit.get_data(unit, "camera", "settings_node") == "first_person_node"
        and not third_person_active() then
        state.csm:change_state("follow_third_person", s.request)
    end
end

local function on_enter(state, unit, input, dt, context, t, previous, params)
    local s = editor
    if not s or unit ~= s.camera then return end
    s.owned = params == s.request and state or nil
    if s.owned then
        s.first_person:set_first_person_mode(false)
        s.zoom, s.target = 0, 0.7
        Managers.state.camera:set_variable(s.player.viewport_name, "emote_zoom", 1)
    end
end

-- Mark delayed takeovers when queued, since the editor may close before they run.
local function request_state(func, extension, name, params, ...)
    local s = editor
    if s and extension == s.extension and name == "follow_third_person" and owns_camera(s)
        and not (params and params.force_state_change) then
        params = params and table.clone(params) or {}
        params.force_state_change = true
    end
    return func(extension, name, params, ...)
end

local function rotate(s, gamepad)
    local look = s.axes:get(gamepad and "look_controller_3p" or "look")
    if not look or (look.x == 0 and look.y == 0) then return end
    local manager, viewport = Managers.state.camera, s.player.viewport_name
    local sensitivity = manager:has_viewport(viewport) and manager:fov(viewport) / 0.785 or 1
    local rotation = Unit.local_rotation(s.camera, 0)
    local yaw = Quaternion.yaw(rotation) - look.x * sensitivity
    local pitch = math.clamp(Quaternion.pitch(rotation) + look.y * sensitivity, -pitch_limit, pitch_limit)
    Unit.set_local_rotation(s.camera, 0, Quaternion.multiply(
        Quaternion(Vector3.up(), yaw), Quaternion(Vector3.right(), pitch)))
end

local function zoom_delta(axes, gamepad)
    if gamepad then
        return (axes:get("emote_camera_zoom_in") - axes:get("emote_camera_zoom_out")) * 0.03
    end
    return axes:get("emote_camera_zoom").y * 0.05
end

local function active_emote(s, state)
    if state.name ~= "follow_third_person" or not state._allow_camera_movement
        or state._follow_unit ~= s.unit or Unit.get_data(s.camera, "camera", "settings_node") ~= "emotes" then
        return
    end
    local extension = ScriptUnit.has_extension(s.unit, "character_state_machine_system")
    local character = extension and extension.state_machine.state_current
    if character and character.name == "emote" then return character end
end

-- Input vectors are valid here, after the game's input update.
local function after_third_person(state, unit, input, dt)
    local s = editor
    if not s or unit ~= s.camera or not available(s) or not Unit.alive(s.unit)
        or s.player.player_unit ~= s.unit or s.status:is_dead() then return end

    local owned = owns_camera(s)
    if not owned and not s.unlocked then return end
    if third_person_active() then
        if owned then CharacterStateHelper.change_camera_state(s.player, "follow") end
        return
    end

    local delta = 0
    if s.unlocked and s.input.disabled_input_group and not s.input.service_is_blocked and not state.calculate_lerp then
        local emote = not owned and active_emote(s, state)
        if not owned and not emote then return end
        local gamepad = s.manager:is_device_active("gamepad")
        rotate(s, gamepad)
        delta = zoom_delta(s.axes, gamepad)
        if emote and delta ~= 0 and emote._current_zoom_target then
            emote._current_zoom_target = math.clamp(emote._current_zoom_target + delta, 0, 1)
        end
    end
    if not owned then return end

    s.locomotion:set_disable_rotation_update()
    if delta ~= 0 then s.target = math.clamp(s.target + delta, 0, 1) end
    if s.zoom == s.target then return end
    local zoom = math.lerp(s.zoom, s.target, math.min(dt * 5, 1))
    s.zoom = math.abs(s.target - zoom) < 0.0001 and s.target or zoom
    Managers.state.camera:set_variable(s.player.viewport_name, "emote_zoom", 1 - s.zoom)
end

function mod.editor_player()
    local player = Managers.player and Managers.player:local_player()
    local unit = player and player.player_unit
    if editor or not unit or not Unit.alive(unit) or player.respawning then return end
    local status = ScriptUnit.has_extension(unit, "status_system")
    if status and not status:is_dead() then return player end
end

function mod.enter_editor_camera(player)
    local unit = player.player_unit
    local entity = Managers.state and Managers.state.entity
    local system = entity and entity:system("camera_system")
    local camera = system and system.camera_units[player]
    local manager = Managers.input
    local input = manager and manager:get_service("Player")
    if not camera or not Unit.alive(camera) or not input then return false end

    if not hooked then
        mod:hook_safe(CameraStateFollow, "update", after_follow)
        mod:hook_safe(CameraStateFollowThirdPerson, "on_enter", on_enter)
        mod:hook_safe(CameraStateFollowThirdPerson, "update", after_third_person)
        mod:hook(GenericCameraExtension, "set_external_state_change", request_state)
        mod:hook(GenericCameraExtension, "set_delayed_external_state_change", request_state)
        hooked = true
    end

    -- Read only camera axes through the player's mappings without registering another service.
    local axes = InputService:new(input.name, input.keymaps_name, input.filters_name)
    axes.mapped_devices = input.mapped_devices
    axes.input_devices_data = input.input_devices_data
    axes.blocked_input = input.blocked_input
    editor = {
        unit = unit, player = player, camera = camera,
        status = ScriptUnit.extension(unit, "status_system"),
        extension = ScriptUnit.extension(camera, "camera_system"),
        machine = ScriptUnit.extension(camera, "camera_state_machine_system").state_machine,
        first_person = ScriptUnit.extension(unit, "first_person_system"),
        locomotion = ScriptUnit.extension(unit, "locomotion_system"),
        manager = manager, input = input, axes = axes,
        request = {
            camera_node = "emotes", override_follow_unit = unit,
            override_node_name = "camera_attach", follow_unit_rotation = false,
        },
    }
    -- Take modal priority without modifying any service's device blocks.
    manager:capture_input(no_devices, 1, "text_input", editor)
    if not input.disabled_input_group then
        mod.leave_editor_camera()
        return false
    end
    return true
end

function mod.editor_camera_valid()
    local s = editor
    return s and Unit.alive(s.unit) and Unit.alive(s.camera) and s.player.player_unit == s.unit
        and not s.status:is_dead() and not s.player.respawning and Managers.input == s.manager
        and s.manager:get_service("Player") == s.input and s.input.disabled_input_group
end

function mod.leave_editor_camera()
    local s = editor
    if not s then return end
    editor = nil
    if Managers.input == s.manager then
        s.manager:release_input(no_devices, 1, "text_input", s)
    end
    if Unit.alive(s.camera) and Unit.alive(s.unit) and s.player.player_unit == s.unit
        and not s.status:is_dead() and Managers.state and Managers.state.entity
        and available(s) and owns_camera(s) then
        CharacterStateHelper.change_camera_state(s.player, "follow")
        if not third_person_active() and not s.first_person:first_person_mode_active()
            and not s.first_person.toggle_visibility_timer then
            s.first_person:toggle_visibility(CameraTransitionSettings.perspective_transition_time)
        end
    end
end
