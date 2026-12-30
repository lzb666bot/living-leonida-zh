--!strict
-- Living Leonida: a follower taking the wheel, and orders while they drive.
--
-- Hold T: first a member list (every companion around, with their state), then the
-- picked member's command panel. Both work remotely; the list moves with UP/DOWN
-- and confirms with SHIFT. Keys while the panel is up are switched off in the game.
--   On foot:            F 分头行动, SHIFT 你来开 (a spare car near them),
--                       R 交出包 / 取回包 (close by)
--   In your car:        G 留守 (they stay locked in it while you leave)
--   At the wheel:       SPACE 启动 / 加速 / 减速, SHIFT 停下, G 留守
--   In a car, remote:   G 跟着我 (they take the wheel and escort your car),
--                       F 回来跟上, SPACE 启动 (a marked destination)
--   Escorting you:      SHIFT 停下; getting out of your car ends it automatically
-- Every order is handed to the game's own driver AI: GTA VI's RydeMe-style autopilot
-- _TASK_VEHICLE_AUTOPILOT_TO_COORD (pace 2 normal / 3 hurry, styles 0x104087 traffic
-- and 0x00110003 fast), the native cruise TASK_VEHICLE_DRIVE_WANDER, and the native
-- escort TASK_VEHICLE_ESCORT for following your car (behind, never overtaking).

local L = require("leonida_core")
local UI = require("ui_kit")
local Draw = UI.draw
local VehicleHelpers = require("vehicle_helpers")

local call, crew, distance, exists = L.call, L.crew, L.distance, L.exists
local is_dead, log, player_ped, pos_of = L.is_dead, L.log, L.player_ped, L.pos_of
type Live = L.Live
type Pos = L.Pos

local Drive = {}
L.Drive = Drive

local CAR_REACH_M = 6.0 -- spare car near enough for "你来开"
-- Three speed gears: it starts in gear 2; SPACE speeds up to gear 3 (hurry / shaking
-- the police), where the same key becomes the slowdown.
local SPEED_LEVELS = { 12.0, 18.0, 26.0 }
local LEVEL_DEFAULT, LEVEL_MAX = 2, #SPEED_LEVELS
local RETARGET_M = 25.0 -- a waypoint moved this far: drive to the new one
-- GTA VI's own driver AI (kerosene-convoy, traced on 1.0.2.1): 0x104087 is the
-- verified traffic style; 0x00110003 is the captured RydeMe fast style; pace 2
-- normal, 3 hurry. Escort: mode -1 = follow behind.
local STYLE_VI_TRAFFIC = 0x104087
local STYLE_VI_HURRY = 0x00110003
local PACE_NORMAL, PACE_HURRY = 2, 3
local CHAUFFEUR_SPEED = 120.0
local ESC_SPEED = 26.0 -- escort speed cap (~94 km/h): keeps them behind you
local HOLD_T_S = 0.25 -- hold T this long and the list comes up
local BLOCK_AFTER_S = 0.3 -- keep the game's keys off this long after the panel closes
local ENTER_TIMEOUT_MS = 20000 -- TASK_ENTER_VEHICLE timeout (crew.luau's board())
local ENTER_RUN = 2.0
local ENTER_FLAG = 1 -- resume if interrupted
local ENTER_TIMEOUT_S = 25.0 -- give up walking to the driver's seat after this long
local RETRY_LEAVE_S = 1.5 -- ask again while getting in or leaving the seat
local HOLD_T_S = 0.25 -- hold T this long and the list comes up
local BRAKE_ACTION = 27 -- TASK_VEHICLE_TEMP_ACTION: handbrake brake straight (stops the car)
local BRAKE_MS = 5000
local BRAKE_NEXT_S = 4.0 -- how often the parked handbrake is refreshed
local HOLD_ACTION = 1 -- TASK_VEHICLE_TEMP_ACTION: wait (no UI prompt, stays put)

-- Game controls the panel's keys would otherwise also fire (hashes from ui_kit_game):
-- enter / exit vehicle, handbrake (Space), jump (Space on foot), sprint (Shift),
-- interact (F), reload (R), weapon draw, phone, and the list's Up/Down.
local BLOCK = {
    0xCEFD9220, -- enter vehicle
    0xFEFAB9B4, -- vehicle exit
    0x65D24C98, -- handbrake
    0xD9D0E1C0, -- jump
    0x8FFC75D6, -- sprint
    0xF6BB7378, -- interact
    0x424BD2D2, -- interact
    0xE30CD707, -- reload (R)
    0x9469BE68, -- draw weapon
    0x4CF871D0, -- phone
    0x911CB09E, -- up
    0x0DC15ADD, -- up
    0x6319DB71, -- up
    0x4403F97F, -- down
    0xB1DA5574, -- down
    0x05CA7C52, -- down
}

type DriveState = {
    veh: string,
    level: number,
    stop: boolean, -- true: no task (parked / pulled over)
    target: Pos?, -- the waypoint the native autopilot is driving to
    need_task: boolean?,
    entering: boolean?, -- walking to the driver's seat (TASK_ENTER_VEHICLE)
    enter_until: number?,
    enter_next: number?,
    waiting: boolean?, -- at the wheel (or in their seat), waiting for you
    wait_until: number?,
    held: boolean?, -- the keep-the-wheel task is on
    wait_wp: Pos?, -- the map's waypoint when the wait began (a moved one is the new target)
    escort: boolean?, -- TASK_VEHICLE_ESCORT on your car
    esc_target: string?, -- the car they're escorting (yours)
    escort_after: boolean?, -- take the wheel next, then escort your car
    holding: boolean?, -- 留守 handover: waiting for you to leave the driver's seat
    braked: boolean?, -- the handbrake task is on
    brake_next: number?, -- when to refresh it (5 s runs, refreshed every 4 s)
    esc_next: number?, -- when the chase autopilot is re-aimed at your car
    esc_diag: number?, esc_diag_n: number?, -- escort trace for the log
}

type Row = { key: string, label: string, hp: number? }
type ListItem = { l: Live?, player: boolean, status: string, hp: number? }

local panel = {
    open = false,
    mode = "list", -- "list" | "member"
    sel = 1,
    list = {} :: { ListItem },
    player = false, -- the member panel is on you (your bag)
    list_at = 0.0, -- next one-second refresh of the list's statuses
    name = "",
    face = nil :: string?,
    rows = {} :: { Row },
    footer = nil :: string?,
}
local hold_t = 0.0
local block_until = 0.0
local confirm_at = 0.0 -- a list confirm must not leak into the member panel's keys

local function same_entity(a: string?, b: string?): boolean
    return a ~= nil and b ~= nil and a == b
end

local function key_pressed(name: string): boolean
    local ok, v = pcall(vise.input.just_pressed, name)
    return ok and v == true
end

local function key_down(name: string): boolean
    local ok, v = pcall(vise.input.is_down, name)
    return ok and v == true
end

local function quiet(me: string): boolean
    return is_dead(me) or L.on_mission() or L.screen_busy() or L.app.open or L.phone_out()
        or UI.is_open(L.page) or UI.busy()
end

local function fighting(ped: string): boolean
    local ok, yes = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, L.NO_ENTITY_HANDLE)
    return ok and yes == true
end

local function flat_dist(a: Pos, b: Pos): number
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

-- Health bar ratio (0..1) read straight from the ped; nil when unavailable.
local function health_ratio(ped: string): number?
    local okh, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    local okm, max = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    if okh and okm and type(hp) == "number" and type(max) == "number" and max > 0 then
        return math.clamp(hp / max, 0, 1)
    end
    return nil
end

-- Full health green, half yellow, near zero red.
local function health_color(ratio: number): { number }
    local function mix(a: number, b: number, t: number): number
        return math.floor(a + (b - a) * t + 0.5)
    end
    if ratio >= 0.5 then
        local t = (ratio - 0.5) * 2
        return { mix(228, 74, t), mix(184, 200, t), mix(64, 92, t), 1.0 }
    end
    local t = ratio * 2
    return { mix(224, 228, t), mix(62, 184, t), mix(54, 64, t), 1.0 }
end

local function speed_of(d: DriveState): number
    return SPEED_LEVELS[math.clamp(d.level, 1, LEVEL_MAX)]
end

local function kmh_of(d: DriveState): number
    return math.floor(speed_of(d) * 3.6 + 0.5)
end

-- Top gear doubles as the hurry/escape setting; lower gears drive politely.
local function top_gear(d: DriveState): boolean
    return d.level >= LEVEL_MAX
end

local function aggro_of(d: DriveState): number
    return if top_gear(d) then 0.5 else 0.3
end

local function vi_style(d: DriveState): number
    return if top_gear(d) then STYLE_VI_HURRY else STYLE_VI_TRAFFIC
end

local function pace_of(d: DriveState): number
    return if top_gear(d) then PACE_HURRY else PACE_NORMAL
end

local function driver_of(veh: string): string?
    local ok, who = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, -1, false)
    if ok and type(who) == "string" and vise.native.handle_valid(who) and exists(who) then
        return who
    end
    return nil
end

local function seat_free(veh: string, seat: number): boolean
    local ok, free = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", veh, seat)
    return ok and free == true
end

-- First free passenger seat of a car (0 front passenger, then the back...).
local function free_passenger_seat(veh: string): number?
    local ok, n = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh)
    n = if ok and type(n) == "number" and n > 0 then math.min(n, 15) else 0
    for seat = 0, n - 1 do
        local okt, turret = call("VEHICLE::IS_TURRET_SEAT", "h,i32->b", veh, seat)
        if not (okt and turret == true) and seat_free(veh, seat) then
            return seat
        end
    end
    return nil
end

-- Vehicles near a ped, from the game's nearby list (same array layout as leonida_dance).
local function nearby_vehicles(ped: string): { string }
    local out: { string } = {}
    local slot = buffer.create(8)
    if not call("PED::GET_PED_NEARBY_VEHICLES", "h,buf->", ped, slot) then
        return out
    end
    local arr = buffer.readu32(slot, 0) + buffer.readu32(slot, 4) * 4294967296
    local head = if arr ~= 0 then vise.memory.read(arr, 0x28) else nil
    if head == nil then
        return out
    end
    local n, size = buffer.readu32(head, 8), buffer.readu32(head, 0x10)
    if n == 0 or n > 64 or size < 16 or size > 64 then
        return out
    end
    local body = vise.memory.read(arr + 0x28, n * size)
    if body == nil then
        return out
    end
    for k = 0, n - 1 do
        local veh = buffer.readstring(body, k * size, 16)
        if vise.native.handle_valid(veh) then
            table.insert(out, veh)
        end
    end
    return out
end

local function waypoint(): Pos?
    local ok, active = call("MAP::IS_WAYPOINT_ACTIVE", "->b")
    if not (ok and active == true) then
        return nil
    end
    local okc, x, y, z = call("MAP::_GET_WAYPOINT_COORDS", "->v3")
    if not okc or type(x) ~= "number" or x ~= x or y ~= y or z ~= z then
        return nil
    end
    if x == 0 and y == 0 and z == 0 then
        return nil
    end
    return { x = x, y = y, z = z }
end

local function clear_tasks(ped: string)
    call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
end

-- A locked car: door lock status >= 2 (0 none, 1 unlocked; kerosene-convoy), or
-- locked for the player (VI's name for GET_VEHICLE_DOORS_LOCKED_FOR_PLAYER).
local function vehicle_locked(veh: string, near: string): boolean
    local ok, lock = call("VEHICLE::GET_VEHICLE_DOOR_LOCK_STATUS", "h->i32", veh)
    if ok and type(lock) == "number" and lock >= 2 then
        return true
    end
    local okl, locked = call("VEHICLE::_GET_VEHICLE_DOORS_LOCKED_FOR_PED", "h,h->b", veh, near)
    return okl and locked == true
end

-- The game's own walk-up-and-get-in task (same call crew.luau's board() uses).
local function enter_vehicle(ped: string, veh: string)
    call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, veh, ENTER_TIMEOUT_MS, -1, ENTER_RUN,
        ENTER_FLAG)
end

-- Follow/escort tasks never moved the car on 1.0.2.1. Rockstar's own Clip A
-- companion-chase handover (kerosene-convoy mirrors it live as their working escort)
-- does drive: the game's AI chases you as a ped, keeps its distance and weaves
-- traffic on its own; stopped by turning the racing flag back off and clearing.
local function escort_start(ped: string, veh: string, target_ped: string)
    -- Stagger the follow distance per already-escorting car so two cars don't fight
    -- for the same spot behind you: 1st 8 m, 2nd 14 m, 3rd 20 m...
    local lane = 0
    for _, c in crew do
        if c.driving ~= nil and c.driving.escort then
            lane += 1
        end
    end
    local dist = 8.0 + lane * 6.0
    call("AITRANSPORT::SET_TRANSPORT_CONFIG_FLAG", "h,i32,b->", veh, 86, false)
    call("AITRANSPORT::SET_TRANSPORT_CONFIG_FLAG", "h,i32,b->", veh, 3, false)
    call("TASK::_CLEAR_SCRIPT_TASK", "h,i32,b->", ped, 48, true)
    call("TASK::_CLEAR_SCRIPT_TASK", "h,i32,b->", ped, 176, true)
    call("VEHICLE::_SET_RANDOM_VEHICLE_WANDER_ENABLED", "h,b->", veh, false)
    call("TASK::TASK_VEHICLE_CHASE", "h,h,i32->", ped, target_ped, 0x00051B7B)
    call("TASK::SET_TASK_VEHICLE_CHASE_IDEAL_PURSUIT_DISTANCE", "h,f32->", ped, dist)
    call("TASK::_SET_SCRIPTED_VEHICLE_CHASE_PARAMS", "h,i32,f32->", veh, 2500.0, 30.0)
    call("VEHICLE::SET_VEHICLE_IS_RACING", "h,b->", veh, true)
    log(string.format("drive: %s chase starts (follow distance %.0f m, lane %d)", ped, dist, lane))
end

-- The native "follow me" task: kerosene-convoy uses FOLLOW (target = a ped) when the
-- leader is on foot and ESCORT (target = their car) when they're driving.
local function follow_start(ped: string, veh: string, target_ped: string)
    call("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh)
    call("TASK::TASK_VEHICLE_FOLLOW", "h,h,h,f32,u32,i32,b->", ped, veh, target_ped, ESC_SPEED,
        STYLE_VI_TRAFFIC, ESC_DIST, false)
end

local function set_driver(ped: string, aggro: number)
    call("PED::SET_DRIVER_ABILITY", "h,f32->", ped, 1.0)
    call("PED::SET_DRIVER_AGGRESSIVENESS", "h,f32->", ped, aggro)
end

local function set_cruise(ped: string, speed: number)
    call("TASK::SET_DRIVE_TASK_CRUISE_SPEED", "h,f32->", ped, speed)
end

-- GTA VI's own RydeMe-style waypoint autopilot (kerosene-convoy's Clip B): their
-- exact hand-over sequence, which clears the old vehicle task first so a new
-- waypoint replaces the previous trip instead of leaving it wandering.
local function give_chauffeur(veh: string, at: Pos, pace: number, style: number)
    call("VEHICLE::_SET_VEHICLE_SMOOTH_STEERING", "h,b->", veh, false)
    call("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh)
    call("VEHICLE::STOP_BRINGING_VEHICLE_TO_HALT", "h->", veh)
    call("VEHICLE::_SET_RANDOM_VEHICLE_WANDER_ENABLED", "h,b->", veh, false)
    call("TASK::_TASK_VEHICLE_AUTOPILOT_TO_COORD", "h,i32,v3,f32,u32->", veh, pace, at.x, at.y, at.z,
        CHAUFFEUR_SPEED, style)
    call("VEHICLE::_SET_VEHICLE_SMOOTH_STEERING", "h,b->", veh, true)
end

-- The game's own cruise task with a GTA VI driving style (no waypoint).
local function give_wander(ped: string, veh: string, speed: number, style: number)
    call("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,i32,b->", ped, veh, speed, style, false)
    call("TASK::SET_DRIVE_TASK_DRIVING_STYLE", "h,u32->", ped, style)
    set_cruise(ped, speed)
end

local function turn_off_stay(l: Live)
    if l.ped ~= nil and exists(l.ped) and not is_dead(l.ped) and L.stay_in_fights ~= nil then
        L.stay_in_fights(l, l.ped, false)
    end
end

local function end_drive(l: Live)
    if l.driving == nil then
        return
    end
    l.driving = nil
    l.seated, l.seat, l.seat_veh, l.held_out = false, nil, nil, nil
    l.stay_put = nil
    turn_off_stay(l)
end
Drive.cancel = end_drive

local function new_state(veh: string): DriveState
    return { veh = veh, level = LEVEL_DEFAULT, stop = true, target = nil, need_task = nil }
end

local function start(l: Live, me: string, veh: string, now: number, from_car: boolean): boolean
    local ped = l.ped
    if ped == nil or not exists(ped) or is_dead(ped) then
        return false
    end
    local drv = driver_of(veh)
    if drv ~= nil and drv ~= me and drv ~= ped then
        return false -- someone else is driving
    end
    local state = new_state(veh)
    -- Drop the follow task: a ped driving needs the wheel task as its main task.
    l.drive_follow_back = true
    l.driving = state
    l.seat, l.seat_veh, l.seated, l.held_out = nil, nil, nil, nil
    l.enter_retry_s = 0
    if L.stay_in_fights ~= nil then
        L.stay_in_fights(l, ped, true)
    end
    clear_tasks(ped)
    state.entering, state.enter_until, state.enter_next = true, now + ENTER_TIMEOUT_S, 0
    if from_car then
        -- Beside you in the passenger seat: out of the car first, then round to the door.
        log(string.format("drive: %s coming round to the driver's door", l.m.id))
        L.Notice.show(string.format("%s 留守主驾 你下车", l.m.name), 6)
    else
        enter_vehicle(ped, veh)
        log(string.format("drive: %s walking to the driver's seat", l.m.id))
        L.Notice.show(string.format("%s 去主驾 · 你按 F 上副驾", l.m.name), 6)
    end
    return true
end
Drive.start = start

-- A follower already at the wheel with you aboard (you got back in as passenger):
-- pick the driving back up (no task until an order again).
local function adopt(l: Live, veh: string)
    l.driving = new_state(veh)
    if l.ped ~= nil and exists(l.ped) and not is_dead(l.ped) then
        clear_tasks(l.ped)
        l.drive_follow_back = true
    end
    l.seat, l.seat_veh, l.seated, l.held_out = nil, nil, true, nil
    if l.ped ~= nil and L.stay_in_fights ~= nil then
        L.stay_in_fights(l, l.ped, true)
    end
    log(string.format("drive: %s already at the wheel; carrying on", l.m.id))
    L.Notice.show(string.format("%s 开车 你坐副驾(F)", l.m.name), 6)
end

-- Nearest spare car near a follower (driver seat free, a passenger seat free, unlocked,
-- a car not a boat).
local function usable_car(near: string): (string?, number?)
    local best, best_d, best_seat = nil :: string?, CAR_REACH_M, nil :: number?
    for _, veh in nearby_vehicles(near) do
        if exists(veh) then
            local p = pos_of(veh)
            local d = if p ~= nil then distance(pos_of(near) or p, p) else math.huge
            if d <= best_d and seat_free(veh, -1) and not vehicle_locked(veh, near) then
                local okt, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
                local okc, iscar = false, false
                if okt then
                    okc, iscar = call("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", model)
                end
                if (okc and iscar == true) or (not okc) then
                    local seat = free_passenger_seat(veh)
                    if seat ~= nil then
                        best, best_d, best_seat = veh, d, seat
                    end
                end
            end
        end
    end
    return best, best_seat
end

local function companion_in_car(veh: string): (Live?, number?)
    local ok, n = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh)
    n = if ok and type(n) == "number" and n > 0 then math.min(n, 15) else 0
    for _, l in crew do
        if l.m.dog then continue end
        local ped = l.ped
        if l.driving == nil and ped ~= nil and exists(ped) and not is_dead(ped) then
            for seat = 0, n - 1 do
                local okp, who = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, seat, false)
                if okp and same_entity(who, ped) then
                    return l, seat
                end
            end
        end
    end
    return nil, nil
end

-- Hands the current order to the game's driver AI: the native waypoint autopilot
-- when there is a waypoint, the native cruise task otherwise.
local function dispatch(l: Live, d: DriveState, ped: string, veh: string)
    d.need_task = nil
    clear_tasks(ped) -- end any hold/brake task so the new order actually runs
    call("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh) -- the old autopilot lives here
    set_driver(ped, aggro_of(d))
    local st = vi_style(d)
    if d.target == nil then
        local speed = speed_of(d)
        give_wander(ped, veh, speed, st)
        log(string.format("drive: %s cruising at %d km/h (style 0x%X)", l.m.id, kmh_of(d), st))
    else
        local pace = pace_of(d)
        give_chauffeur(veh, d.target, pace, st)
        log(string.format("drive: %s autopilot to waypoint (%.0f, %.0f, %.0f) pace %d style 0x%X", l.m.id,
            d.target.x, d.target.y, d.target.z, pace, st))
    end
end

local function tick_drive(l: Live, me: string, now: number)
    local d = l.driving
    if d == nil then
        return
    end
    local ped = l.ped
    if ped == nil or not exists(ped) or is_dead(ped) then
        end_drive(l)
        return
    end
    local veh = d.veh
    if not exists(veh) then
        log("drive: vehicle gone; stop driving")
        end_drive(l)
        return
    end
    -- Walking round to the driver's door: out of their seat, over, in. Then they wait
    -- for you to get in.
    if d.entering then
        if same_entity(driver_of(veh), ped) then
            d.entering, d.enter_until, d.enter_next = nil, nil, nil
            if d.escort_after then
                -- They took the wheel for a "跟着我": the Clip A chase follows you
                -- (ped), whether you're walking or driving.
                d.escort_after = nil
                d.escort, d.esc_target = true, nil
                d.stop = false
                d.braked = nil
                escort_start(ped, veh, me)
                log(string.format("drive: %s following you (Clip A chase)", l.m.id))
                L.Notice.show(string.format("%s 跟着你", l.m.name), 5)
                return
            end
            d.waiting, d.held = true, nil
            d.wait_wp = waypoint() -- a moved/new waypoint later is what starts the drive
            log(string.format("drive: %s took the wheel; waiting for you", l.m.id))
            L.Notice.show(string.format("%s 就位 上副驾(F)", l.m.name), 5)
        else
            local ped_veh = VehicleHelpers.current_vehicle(ped)
            if now >= (d.enter_until or 0) then
                log(string.format("drive: %s couldn't get in; cancelled", l.m.id))
                clear_tasks(ped)
                end_drive(l)
                L.Notice.show(string.format("%s 没能上车", l.m.name), 5)
                return
            end
            if now >= (d.enter_next or 0) then
                d.enter_next = now + RETRY_LEAVE_S
                if ped_veh ~= nil then
                    -- Still in a seat (beside you): hop out first, then walk round.
                    call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", ped, ped_veh, 0, L.NO_ENTITY_HANDLE, 0, 0)
                else
                    enter_vehicle(ped, veh)
                end
            end
            return
        end
    end
    -- Escorting you (the game's own Clip A chase follows you as a ped): ends when you
    -- stop it from the panel; the diag shows whether they're actually closing in.
    if d.escort then
        if not same_entity(driver_of(veh), ped) then
            log("drive: no longer in the driver's seat; stop driving")
            end_drive(l)
            return
        end
        -- Trace for the log: are they actually closing in on you?
        if now >= (d.esc_diag or 0) and (d.esc_diag_n or 0) < 6 then
            d.esc_diag = now + 2.0
            d.esc_diag_n = (d.esc_diag_n or 0) + 1
            local okv, sp = VehicleHelpers.get_speed_mps(veh)
            local away = -1.0
            local tp, vp = pos_of(me), pos_of(veh)
            if tp ~= nil and vp ~= nil then
                away = distance(tp, vp)
            end
            log(string.format("drive: %s escort diag: %.0f m away, speed %.1f m/s", l.m.id, away,
                if okv then sp else -1.0))
        end
        l.seated = true
        return
    end
    -- 留守 handover: you're still aboard; the TA_WAIT task keeps everything still (it
    -- also runs through the handover, so switching to locked-in waiting never drops
    -- the task that keeps them seated).
    if d.holding then
        if not same_entity(VehicleHelpers.current_vehicle(me), veh) then
            d.holding = nil
            d.waiting = true
            log(string.format("drive: %s holds the wheel on their own (留守)", l.m.id))
        else
            if not d.held then
                d.held = true
                call("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", ped, veh, HOLD_ACTION, -1)
                log(string.format("drive: %s holds the wheel (waiting)", l.m.id))
            end
            return
        end
    end
    -- Waiting at the wheel (or locked in their seat): keep them there until you get
    -- in — no timeout, they stay as long as it takes. A live TA_WAIT task keeps them
    -- seated; no task and the group's own follow calls them out again.
    if d.waiting then
        if same_entity(VehicleHelpers.current_vehicle(ped), veh) then
            if same_entity(VehicleHelpers.current_vehicle(me), veh) then
                -- You got in: back to the normal ride/drive flow.
                d.waiting, d.held, d.wait_wp = nil, nil, nil
                clear_tasks(ped)
                call("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh)
                l.seated = true
            else
                local wp = waypoint()
                -- Only a waypoint that's new or moved since they sat down is remembered
                -- as the destination; it doesn't start the drive (SPACE does).
                if wp ~= nil and (d.wait_wp == nil or flat_dist(wp, d.wait_wp) > RETARGET_M) then
                    d.target = wp
                    d.wait_wp = wp
                    log(string.format("drive: %s destination set (%.0f, %.0f, %.0f)", l.m.id, wp.x, wp.y, wp.z))
                end
                if not d.held then
                    d.held = true
                    call("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", ped, veh, HOLD_ACTION, -1)
                    log(string.format("drive: %s holds the wheel (waiting)", l.m.id))
                end
            end
        else
            -- Pulled out by the group's follow: send them back to the wheel.
            d.held = nil
            clear_tasks(ped)
            enter_vehicle(ped, veh)
        end
        return
    end
    if not same_entity(driver_of(veh), ped) then
        log("drive: no longer in the driver's seat; stop driving")
        end_drive(l)
        return
    end
    if not same_entity(VehicleHelpers.current_vehicle(me), veh) then
        log("drive: you left the car")
        end_drive(l)
        return
    end
    l.seated = true
    -- Waypoint bookkeeping: while driving a new waypoint turns the car at once; while
    -- parked it's just the destination, and SPACE starts the drive. A waypoint that
    -- goes away (you removed it) drops the order.
    local wp = waypoint()
    if wp ~= nil and (d.target == nil or flat_dist(wp, d.target) > RETARGET_M) then
        d.target = wp
        if d.stop then
            log(string.format("drive: %s destination set (%.0f, %.0f, %.0f)", l.m.id, wp.x, wp.y, wp.z))
        else
            d.braked = nil
            clear_tasks(ped)
            log(string.format("drive: %s driving to waypoint (%.0f, %.0f, %.0f)", l.m.id, wp.x, wp.y, wp.z))
            L.Notice.show(string.format("%s 去导航点", l.m.name), 4)
            dispatch(l, d, ped, veh)
        end
    elseif wp == nil and d.target ~= nil then
        d.target = nil
        d.stop = true
        d.braked = nil
        clear_tasks(ped)
        log(string.format("drive: %s waypoint gone; parked", l.m.id))
    end
    if d.need_task then
        dispatch(l, d, ped, veh)
    end
    -- Parked (SHIFT 停下): a handbrake action holds the car; run it in 5 s slices so an
    -- endless one never pins the game's traffic AI.
    if d.stop then
        if d.need_task then
            d.stop = false
            d.braked = nil
        else
            if not d.braked or now >= (d.brake_next or 0) then
                d.braked = true
                d.brake_next = now + BRAKE_NEXT_S
                call("TASK::TASK_VEHICLE_TEMP_ACTION", "h,h,i32,i32->", ped, veh, BRAKE_ACTION, BRAKE_MS)
            end
            return
        end
    end
end

local function press_split(l: Live)
    L.send_off(l, "split up")
    L.Notice.show(string.format("%s 分头行动 App可召回", l.m.name), 5)
end

local function set_panel(l: Live, rows: { Row }, footer: string?)
    panel.mode = "member"
    panel.name = l.m.name
    panel.face = l.m.face
    panel.rows = rows
    panel.footer = footer
end

-- What the picked member can do right now (remote; no need to walk to them), and the
-- keys pressed while the panel is up. True when the panel stays up.
local function member_menu(l: Live, me: string, now: number, pressed: { [string]: boolean }): boolean
    local ped = l.ped
    if ped == nil or not exists(ped) or is_dead(ped) then
        return false
    end
    if l.m.dog then
        set_panel(l, { { key = "F", label = "回到我身边" } }, nil)
        if pressed.f and L.dog_return_to_me ~= nil then
            L.dog_return_to_me(l)
        end
        return true
    end
    local d = l.driving
    if d ~= nil and d.holding then
        -- 留守 handover: keys would fight the handover; just show the state.
        set_panel(l, { { key = "G", label = "留守交接" } }, "留守交接 下车即可")
        return true
    end
    if d == nil then
        local in_car = VehicleHelpers.current_vehicle(ped)
        if in_car ~= nil then
            if same_entity(in_car, VehicleHelpers.current_vehicle(me)) then
                -- Riding with you in the same car: 留守 has them take the wheel while
                -- you get out (you clear the driver's seat; they retry until seated).
                set_panel(l, {
                    { key = "G", label = "留守车内" },
                    { key = "F", label = "分头行动" },
                }, nil)
                if pressed.g then
                    l.stay_put = nil
                    l.driving = new_state(in_car)
                    local nd = l.driving
                    nd.entering, nd.enter_until, nd.enter_next = true, now + ENTER_TIMEOUT_S, 0
                    clear_tasks(ped)
                    log(string.format("drive: %s taking the wheel to stay (留守)", l.m.id))
                    L.Notice.show(string.format("%s 留守主驾 你下车", l.m.name), 5)
                end
                if pressed.f then
                    press_split(l)
                    return false
                end
                return true
            end
            -- They're locked in another car while you drive yours: G 跟着我.
            set_panel(l, {
                { key = "G", label = "跟着我" },
                { key = "F", label = "分头行动" },
            }, nil)
            if pressed.g then
                l.stay_put = nil
                l.driving = new_state(in_car)
                local nd = l.driving
                nd.escort_after = true
                nd.entering, nd.enter_until, nd.enter_next = true, now + ENTER_TIMEOUT_S, 0
                clear_tasks(ped)
                log(string.format("drive: %s coming round to drive, then following", l.m.id))
                L.Notice.show(string.format("%s 去开车跟你的车", l.m.name), 5)
            end
            if pressed.f then
                press_split(l)
                return false
            end
            return true
        end
        -- On foot.
        local rows: { Row } = {}
        local car, car_seat = usable_car(ped)
        if car ~= nil and car_seat ~= nil then
            table.insert(rows, { key = "SHIFT", label = "你来开" })
        end
        -- F is the one key for bags: 交出包 when you carry one (a ped can hold
        -- several), 取回包 when a follower holds one, 分头行动 when neither does.
        local offer: string? = nil
        if L.Give.giving == nil then
            local who, kind = L.Give.taker(me)
            if who == l and (kind == "drink" or kind == "bag" or kind == "back") then
                offer = kind
            end
        end
        table.insert(rows, 1, { key = "F", label = if offer == "drink" then "递给"
            elseif offer == "bag" then "交出包"
            elseif offer == "back" then "取回包" else "分头行动" })
        set_panel(l, rows, nil)
        if pressed.f then
            if offer ~= nil then
                if offer == "drink" then
                    L.Give.give_drink(l, me, now)
                else
                    L.Give.hand_over(l, me, now, offer)
                end
                return true -- the panel stays; the next look shows the new state
            end
            press_split(l)
            return false
        end
        if pressed.shift and car ~= nil and car_seat ~= nil then
            return start(l, me, car, now, false)
        end
        return true
    end
    local veh = d.veh
    -- Following you (Clip A chase).
    if d.escort then
        set_panel(l, {
            { key = "SHIFT", label = "停下" },
            { key = "F", label = "分头行动" },
        }, "跟着你")
        if pressed.shift then
            d.escort, d.esc_target = nil, nil
            d.stop, d.braked = true, nil
            clear_tasks(ped)
            call("VEHICLE::SET_VEHICLE_IS_RACING", "h,b->", veh, false)
            call("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh)
            log(string.format("drive: %s stops following", l.m.id))
            L.Notice.show(string.format("%s 停下了", l.m.name), 4)
        end
        if pressed.f then
            end_drive(l)
            press_split(l)
            return false
        end
        return true
    end
    -- They're at the wheel.
    local you_aboard = same_entity(VehicleHelpers.current_vehicle(me), veh)
        and same_entity(driver_of(veh), ped)
    if you_aboard then
        local top = d.level >= LEVEL_MAX
        local state_txt: string
        if d.stop then
            state_txt = "停稳"
        elseif d.target ~= nil then
            state_txt = "去导航点"
        else
            state_txt = "自由行驶"
        end
        local oks, sp = VehicleHelpers.get_speed_mps(veh)
        local kmh_now = if oks then math.floor(sp * 3.6 + 0.5) else kmh_of(d)
        set_panel(l, {
            { key = "SPACE", label = if d.stop then "启动" elseif top then "减速" else "加速" },
            { key = "SHIFT", label = "停下" },
            { key = "G", label = "留守" },
        }, string.format("%d km/h %s", kmh_now, state_txt))
        if pressed.space then
            if d.stop then
                -- Starting: a deliberate keypress re-sends the order clean.
                d.stop = false
                d.braked = nil
                d.holding = nil
                d.need_task = true
                if l.ped ~= nil then
                    clear_tasks(l.ped)
                end
                log(string.format("drive: %s starting (gear %d)", l.m.id, d.level))
            else
                local was_top = d.level >= LEVEL_MAX
                if d.level < LEVEL_MAX then
                    d.level += 1
                    log(string.format("drive: %s speeds up (gear %d)", l.m.id, d.level))
                else
                    d.level -= 1
                    log(string.format("drive: %s slows down (gear %d)", l.m.id, d.level))
                end
                local now_top = d.level >= LEVEL_MAX
                if l.ped ~= nil and was_top ~= now_top then
                    d.need_task = true
                    log(string.format("drive: %s gear %d (pace %d, style 0x%X)", l.m.id, d.level, pace_of(d), vi_style(d)))
                end
            end
        end
        if pressed.shift and not d.stop then
            d.stop, d.need_task = true, nil
            d.braked = nil
            clear_tasks(ped)
            call("TASK::_CLEAR_VEHICLE_TASKS_IMMEDIATELY", "h->", veh)
            log(string.format("drive: %s stopping", l.m.id))
            L.Notice.show(string.format("%s 停下了", l.m.name), 4)
        end
        if pressed.g then
            -- 留守 handover: they hold the wheel; the moment you get out, locked-in
            -- waiting takes over.
            d.holding, d.stop, d.braked = true, true, nil
            d.wait_wp = waypoint()
            log(string.format("drive: %s holding for your exit (留守)", l.m.id))
            L.Notice.show(string.format("%s 留守 · 你下车吧", l.m.name), 5)
        end
        if pressed.f then
            end_drive(l)
            press_split(l)
            return false
        end
        return true
    end
    -- Remote: they're at the wheel (waiting, parked, or stopped) and you're elsewhere.
    local rows: { Row } = {
        { key = "G", label = "跟着我" },
        { key = "SPACE", label = "启动" },
    }
    if not d.stop then
        table.insert(rows, 2, { key = "SHIFT", label = "停下" })
    end
    table.insert(rows, { key = "F", label = "分头行动" })
    local oks, sp = VehicleHelpers.get_speed_mps(veh)
    set_panel(l, rows, if oks then string.format("%d km/h 车里等你", math.floor(sp * 3.6 + 0.5))
        else "车里等你")
    if pressed.g then
        -- 跟着我: you driving → they drive behind your car; you on foot → they get
        -- out and walk with you.
        local drv = driver_of(veh)
        local my_veh = VehicleHelpers.current_vehicle(me)
        local driving_you = my_veh ~= nil and exists(my_veh) and not same_entity(my_veh, veh)
        if driving_you then
            if same_entity(drv, ped) then
                -- At the wheel: the Clip A chase follows you right away.
                d.waiting, d.held = nil, nil
                d.stop = false
                d.braked = nil
                d.escort, d.esc_target = true, nil
                escort_start(ped, veh, me)
                log(string.format("drive: %s following you (Clip A chase)", l.m.id))
                L.Notice.show(string.format("%s 跟着你", l.m.name), 5)
            else
                -- Locked in a seat: out and round to the wheel first, then chase.
                d.waiting, d.held = nil, nil
                d.escort_after = true
                d.entering, d.enter_until, d.enter_next = true, now + ENTER_TIMEOUT_S, 0
                clear_tasks(ped)
                log(string.format("drive: %s coming round to drive, then following", l.m.id))
                L.Notice.show(string.format("%s 去开车跟你的车", l.m.name), 5)
            end
        else
            -- You're on foot: they get out and walk with you.
            end_drive(l)
            log(string.format("drive: %s getting out to walk with you", l.m.id))
            L.Notice.show(string.format("%s 下车跟着你", l.m.name), 4)
            return true
        end
        return true
    end
    if pressed.space then
        d.stop = false
        d.braked = nil
        d.holding = nil
        d.need_task = true
        if d.target ~= nil then
            L.Notice.show(string.format("%s 去导航点", l.m.name), 4)
        else
            L.Notice.show(string.format("%s 自由行驶", l.m.name), 4)
        end
        log(string.format("drive: %s starting (gear %d)", l.m.id, d.level))
    end
    if pressed.f then
        end_drive(l)
        press_split(l)
        return false
    end
    return true
end

-- The "you" panel was removed: you can sell at a shop yourself; the fence is for the
-- crew, who can't think for themselves.

-- The member list: everyone around with their state.
local function build_list(me: string, now: number)
    local list: { ListItem } = {}
    for _, l in crew do
        local ped = l.ped
        if ped ~= nil and exists(ped) and not is_dead(ped) then
            local status: string
            local d = l.driving
            if l.m.dog then
                local p = l.phase
                if p == "called" or p == "spawning" or p == "coming" then
                    status = "正在赶来"
                elseif VehicleHelpers.current_vehicle(ped) ~= nil
                    or (l.dog_ride_state ~= nil and l.dog_ride_state.attached) then
                    status = "同车随行"
                else
                    status = "同行中"
                end
            elseif d == nil then
                if l.stay_put then
                    status = "留守车内"
                elseif VehicleHelpers.current_vehicle(ped) ~= nil then
                    status = "坐在车里"
                else
                    status = "同行中"
                end
            elseif d.escort then
                status = "跟着你"
            elseif d.entering then
                status = "正在上车"
            elseif d.waiting then
                status = "在车里等你"
            elseif d.stop then
                status = "停稳"
            elseif d.target ~= nil then
                status = "前往导航点"
            else
                status = "自由行驶"
            end
            if L.Give.has_bag ~= nil and L.Give.has_bag(ped) then
                status = "带着包"
            end
            table.insert(list, { l = l, player = false, status = status, hp = health_ratio(ped) })
        end
    end
    panel.mode = "list"
    panel.player = false
    panel.list_at = now
    panel.list = list
    panel.name = "选择同伴"
    panel.face = nil
    panel.rows = {}
    for _, item in list do
        table.insert(panel.rows, { key = "", label = item.l.m.name .. " " .. item.status, hp = item.hp })
    end
    panel.footer = "↑↓选 SHIFT确认"
    if panel.sel > #list or panel.sel < 1 then
        panel.sel = 1
    end
end

-- Screen-space panel in the game's partner style: portrait, name, key chips + words.
local function draw_panel()
    if not panel.open or UI.busy() then
        return
    end
    local u = 1.0
    local w = 320 * u
    local pad = 18 * u
    local d = 44 * u
    local row_h = 36 * u
    local header_gap = 12 * u
    local footer_gap = 10 * u
    local footer_cap = 12 * u
    local rows = panel.rows
    local footer_h = if panel.footer ~= nil then footer_gap + footer_cap * 1.5 else 0
    local credit_h = 15 * u
    local h = pad + d + header_gap + math.max(1, #rows) * row_h + footer_h + credit_h + pad * 0.8
    local x = Draw.width() - 48 * u - w
    local y = (Draw.height() - h) * 0.5
    Draw.shadow(x, y, w, h, 18 * u, { 0, 0, 0, 0.45 })
    Draw.round_rect(x, y, w, h, 16 * u, { 16, 16, 21, 0.95 })
    local pic = if panel.face ~= nil then Draw.picture(panel.face) else nil
    local px, py = x + pad, y + pad
    Draw.shape("circle", px, py, d, d, { 255, 255, 255, 0.16 })
    if pic ~= nil then
        Draw.image(pic, px + 2 * u, py + 2 * u, d - 4 * u, d - 4 * u)
    else
        -- First character, UTF-8 safe (string.sub counts bytes and would cut a
        -- Chinese character in half).
        local b0 = string.byte(panel.name, 1) or 0
        local len = if b0 < 0x80 then 1 elseif b0 < 0xE0 then 2 elseif b0 < 0xF0 then 3 else 4
        UI.text(string.sub(panel.name, 1, len), px + d / 2, py + d * 0.26, { size = Draw.cap_size(d * 0.4, "bold"),
            face = "bold", color = { 249, 249, 249 }, align = "center", capline = true })
    end
    UI.text(panel.name, px + d + header_gap, py + (d - 19 * u) / 2, { size = Draw.cap_size(19 * u, "bold"),
        face = "bold", color = { 249, 249, 249 }, capline = true })
    -- Header divider under the portrait row.
    Draw.round_rect(x + pad, y + pad + d + (header_gap - 2 * u) / 2, w - pad * 2, 2 * u, 1 * u,
        { 255, 255, 255, 0.12 })
    local ry = y + pad + d + header_gap
    local key_cap = 12 * u
    local key_size = Draw.cap_size(key_cap, "bold")
    local label_size = Draw.cap_size(16 * u, "bold")
    local tx = x + pad + 100 * u
    for idx, row in rows do
        local selected = panel.mode == "list" and idx == panel.sel
        if selected then
            Draw.round_rect(x + pad - 6 * u, ry - 3 * u, w - pad * 2 + 12 * u, row_h, 8 * u,
                { 90, 140, 235, 0.4 })
        end
        if panel.mode == "list" and row.hp ~= nil then
            local bx, by = x + pad, ry + (row_h - 8 * u) / 2
            local bw, bh = 84 * u, 8 * u
            Draw.round_rect(bx, by, bw, bh, bh / 2, { 255, 255, 255, 0.14 })
            if row.hp > 0 then
                Draw.round_rect(bx, by, math.max(bh, bw * row.hp), bh, bh / 2, health_color(row.hp))
            end
        end
        local kw = math.max(30 * u, Draw.measure(row.key, key_size, "bold") + 14 * u)
        local kh = 24 * u
        local ky = ry + (row_h - kh) / 2
        if row.key ~= "" then
            Draw.round_rect(x + pad, ky, kw, kh, 6 * u, { 235, 235, 238, 0.96 })
            UI.text(row.key, x + pad + kw / 2, ky + (kh - key_cap) / 2, { size = key_size, face = "bold",
                color = { 22, 22, 28 }, align = "center", capline = true })
        end
        UI.text(row.label, tx, ry + (row_h - 16 * u) / 2, { size = label_size, face = "bold",
            color = { 249, 249, 249 }, capline = true, max_width = w - pad - 100 * u })
        ry += row_h
    end
    if panel.footer ~= nil then
        Draw.round_rect(x + pad, ry + (footer_gap - 2 * u) / 2, w - pad * 2, 2 * u, 1 * u,
            { 255, 255, 255, 0.08 })
        UI.text(panel.footer, x + pad, ry + footer_gap, { size = Draw.cap_size(footer_cap, "plain"),
            color = { 160, 160, 170 }, capline = true, max_width = w - pad * 2 })
    end
    -- In-game credit asked by WorldSmith's licence (NOTICE.md): Rocco's guard method is theirs.
    UI.text("worldsmith by worldsmithh", x + pad, ry + footer_h + 2 * u, { size = Draw.cap_size(10 * u, "plain"),
        color = { 140, 140, 150 }, capline = true, max_width = w - pad * 2 })
end

UI.hud(function(_dt: number)
    draw_panel()
end)

function Drive.tick(dt: number)
    local me = player_ped()
    if me == nil then
        panel.open = false
        return
    end
    local now = vise.time.clock()
    local busy = quiet(me)
    -- Poll the panel's keys every tick, so one already held when the panel opens
    -- doesn't read as a fresh press.
    local pressed = {
        f = key_pressed("F"), r = key_pressed("R"), g = key_pressed("G"), c = key_pressed("C"),
        space = key_pressed("SPACE"), shift = key_pressed("SHIFT"),
        up = key_pressed("UP"), down = key_pressed("DOWN"),
    }

    -- Keep every driving follower up to date.
    local driving_count = 0
    for _, l in crew do
        if l.m.dog then continue end
        if l.driving ~= nil then
            tick_drive(l, me, now)
            if l.driving ~= nil then
                driving_count += 1
            end
        end
    end

    -- A follower already at the wheel (you got back in as passenger): carry on.
    local mine = VehicleHelpers.current_vehicle(me)
    if mine ~= nil then
        local drv = driver_of(mine)
        if drv ~= nil and drv ~= me then
            for _, c in crew do
                if not c.m.dog and c.driving == nil and same_entity(c.ped, drv) and not is_dead(drv) then
                    adopt(c, mine)
                    break
                end
            end
        end
    end

    -- Hold T for the member list, then the picked member's panel.
    local t_down = not busy and key_down("T")
    if t_down then
        hold_t += dt
    else
        hold_t = 0.0
    end
    local want = t_down and hold_t >= HOLD_T_S
    if want then
        if not panel.open then
            build_list(me)
        end
        block_until = now + BLOCK_AFTER_S
    end
    if now < block_until then
        for _, h in BLOCK do
            call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
        end
    end
    if not want then
        panel.open = false
        panel.mode = "list"
        return
    end
    panel.open = true
    if panel.mode == "list" then
        -- Refresh the list's statuses once a second (sel is kept by build_list).
        if now >= (panel.list_at or 0) then
            panel.list_at = now + 1.0
            build_list(me)
        end
        local n = #panel.list
        if n == 0 then
            panel.rows = { { key = "", label = "周围没有同伴" } }
            return
        end
        if pressed.up then
            panel.sel = if panel.sel <= 1 then n else panel.sel - 1
            log(string.format("drive: list up -> sel %d (%s)", panel.sel,
                if panel.list[panel.sel] ~= nil then panel.list[panel.sel].l.m.name else "?"))
        end
        if pressed.down then
            panel.sel = if panel.sel >= n then 1 else panel.sel + 1
            log(string.format("drive: list down -> sel %d (%s)", panel.sel,
                if panel.list[panel.sel] ~= nil then panel.list[panel.sel].l.m.name else "?"))
        end
        if pressed.shift then
            local item = panel.list[panel.sel]
            if item ~= nil then
                confirm_at = now
                log(string.format("drive: list confirm %s", item.l.m.name))
                -- The same SHIFT must not fire a command: hand the panel an empty press.
                local empty = { f = false, r = false, g = false, c = false, space = false, shift = false,
                    up = false, down = false }
                local ok: boolean
                if item.player then
                    ok = player_menu(me, empty)
                else
                    ok = member_menu(item.l, me, now, empty)
                end
                if ok then
                    return
                end
            end
            build_list(me)
        end
        return
    end
    -- Member panel: while the list confirm is still fresh, pass an empty keypress so
    -- the same SHIFT that opened it can't fire a command.
    local item = panel.list[panel.sel]
    if item == nil then
        build_list(me)
        return
    end
    local pass = pressed
    if now - confirm_at < 0.5 then
        pass = { f = false, r = false, g = false, c = false, space = false, shift = false, up = false, down = false }
    end
    if not member_menu(item.l, me, now, pass) then
        build_list(me)
    end
end

return Drive
