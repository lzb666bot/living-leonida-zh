--!strict
-- Living Leonida: the crew (main script).
--
-- A "Crew" tile on the phone opens Crew on the phone's own screen. It lists your
-- crew with where each one is. Pick someone to call them over or send them home.
--
-- When called, they make their own way to you: they show up out of sight a short
-- walk away and come to you. If you're driving, they wait until you stop, then
-- come and get in. While with you they're in your group, the game's own
-- companion system: they follow you, ride along, and fight whoever you fight.
-- They're tough (twice a normal person's health, healing between fights), but
-- they can go down. Calling someone costs a fee that drops as your relationship
-- with them grows.
--
-- They leave on their own when a mission starts, when you leave them far behind,
-- or when they go down (hospital for HOSPITAL_MINUTES, and the relationship takes
-- a hit). Sent home, they walk off and are gone once out of sight.
--
-- Files (scripts/lib), loaded in this order:
--   leonida_core       shared helpers, types, saved data, the crew list, the objective line
--   leonida_roster     who's in the crew: models, bios, faces, outfits
--   leonida_bonds      relationship levels, fees, paying from the bank
--   leonida_abilities  each member's ability (Karim, Andrea, Raul...)
--   leonida_places     where residents live and what they do there (routines, spots)
--   leonida_chatter    residents talking to each other
--   leonida_secure     the encrypted line (Niko's messages and offers)
--   leonida_story      story beats: lore texts on the secure line by chapter (Raul's return)
--   leonida_texts      text conversations with the crew, written in leonida_chats
--   leonida_pickup     someone waiting to be picked up (spots: leonida_spots)
--   leonida_cover      backup when you draw on someone: crew cover the people around; robbery roles
--   leonida_reply      followers answering when you lock on and talk to them
--   leonida_give       handing a follower the drink in your hand, or a bag (and taking one back)
--   leonida_drive      a follower taking the wheel; split up, drive orders while they drive
--   leonida_dance      followers dancing when you do
--   leonida_jobs       Niko's contracts
--   leonida_app        the Crew app on the phone, notification cards, the fallback page
--   leonida_devtools   temporary test tools (left out of releases)
-- This file: calling, arriving, following, riding, fighting, hospital, the main tick.
--
-- Shared between files: `L` (leonida_core). Something another file defines is
-- reached as L.name (for example L.despawn(l)), so the load order never matters.
--
-- Event bus:
--   Sends: "crew.arrived" { id }, "crew.left" { id, why }

local L = require("leonida_core")

require("leonida_roster")
require("leonida_bonds")
require("leonida_abilities")
require("leonida_places")
require("leonida_chatter")
require("leonida_who")
require("leonida_secure")
require("leonida_story")
require("leonida_texts")
require("leonida_pickup")
require("leonida_cover")
require("leonida_reply")
require("leonida_give")
require("leonida_drive")
require("leonida_dance")
require("leonida_jobs")
require("leonida_app")
-- Test tools: not in releases.
local has_dev, Dev = pcall(require, "leonida_devtools")
if not has_dev then
    Dev = nil
end

local GameUI = require("game_ui")
local NpcDirector = require("npc_director")
local UI = require("ui_kit")
local VehicleHelpers = require("vehicle_helpers")
local ViseHelpers = require("vise_helpers")
local WeaponNames = require("leonida_weapon_names")

local COMPANION_GROUP, NO_ENTITY_HANDLE, Notice, call = L.COMPANION_GROUP, L.NO_ENTITY_HANDLE, L.Notice, L.call
local crew, director, distance, exists = L.crew, L.director, L.distance, L.exists
local heading_of, is_dead, load_saved, log = L.heading_of, L.is_dead, L.load_saved, L.log
local now_s, on_mission, on_screen, player_ped = L.now_s, L.on_mission, L.on_screen, L.player_ped
local pos_of, refresh_page, screen_busy, store = L.pos_of, L.refresh_page, L.screen_busy, L.store
local Ability, CREW, Jobs, Secure = L.Ability, L.CREW, L.Jobs, L.Secure
local app, scr, talk = L.app, L.scr, L.talk

type Live = L.Live
type Phase = L.Phase
type Pos = L.Pos

local ARRIVE_DELAY_S = 6.0 -- from the call to them showing up
local SPAWN_DISTANCES = { 45.0, 55.0, 38.0, 65.0 } -- metres behind you
local SPAWN_ANGLES = { 0, 30, -30, 60, -60, 90, -90 } -- degrees off straight behind
local STOPPED_SPEED = 1.5 -- m/s: under this, a car counts as stopped
local STOPPED_FOR_S = 1.5
local WITH_YOU_M = 10.0 -- closer than this and they're "With you"
local LEFT_BEHIND_M = 220.0
local GONE_M = 60.0 -- a leaving member is removed past this, once out of sight
local GONE_ALWAYS_M = 150.0 -- ...and past this even if on screen (far too small to see)
local HOSPITAL_MINUTES = 10

-- Crew -------------------------------------------------------------------------------

local join_group: (ped: string, me: string) -> string
local start_follow: (ped: string, me: string) -> ()
local make_blip: (l: any, ped: string) -> (number?, boolean)
local leave_buddy: (ped: string, me: string?) -> ()
local clear_talk_target: (why: string) -> ()
local watch_frames: (dt: number) -> ()
local mark: (name: string) -> ()
local start_partner_follow: (ped: string, me: string) -> boolean
local mark_weapons_changed: (id: string) -> ()
local snapshot_gear: (l: Live) -> boolean
-- (dress: shared, set later as L.dress)
for _, m in CREW do
    if m.hidden then continue end
    local saved = load_saved(m)
    table.insert(crew, {
        m = m,
        saved = saved,
        phase = if saved.hospital_until > now_s() then "hospital" else "home",
        wait_s = 0,
        stopped_s = 0,
        ped = nil,
        blip = nil,
        blip_moves = false,
        blip_s = 0,
        follow = false,
        diag_s = 0,
    })
end
-- Everywhere the crew is listed, it's by name.
table.sort(crew, function(a: any, b: any)
    return string.lower(a.m.name) < string.lower(b.m.name)
end)

local function set_phase(l: Live, phase: Phase)
    if l.phase ~= phase then
        l.phase = phase
        refresh_page()
    end
end
L.set_phase = set_phase

local function remove_blip(l: Live)
    if l.blip ~= nil then
        GameUI.remove_blip(l.blip)
        l.blip = nil
    end
end

-- Takes them out of the world for good (only ever out of sight).
local function despawn(l: Live)
    if L.Drive ~= nil then
        L.Drive.cancel(l)
    end
    if talk.owner == l then L.remove_talk() end
    remove_blip(l)
    if l.ped ~= nil then
        director:delete(l.ped)
        l.ped = nil
    end
end
L.despawn = despawn

-- Leaves the group and walks off; `despawn` follows once out of sight.
local function send_off(l: Live, why: string)
    if L.Drive ~= nil then
        L.Drive.cancel(l)
    end
    L.Cover.settle(l)
    remove_blip(l)
    if l.ped ~= nil and exists(l.ped) and not is_dead(l.ped) then
        l.partner_follow = false
        leave_buddy(l.ped, player_ped())
        if l.m.dog then
            call("PED::_REMOVE_MOOD_FROM_PED", "h,u32->", l.ped, 0xE0D2835F)
        end
        ViseHelpers.set_ped_never_leaves_group(l.ped, false)
        call("PED::REMOVE_PED_FROM_GROUP", "h->", l.ped)
        if VehicleHelpers.current_vehicle(l.ped) ~= nil then
            -- Told to leave from a car seat: out of it first (immediate clear is the
            -- one VISE found takes a ped out of a car).
            call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", l.ped, false, false)
        end
        call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", l.ped, 10.0, 0)
        set_phase(l, "leaving")
    else
        despawn(l)
        set_phase(l, "home")
    end
    vise.events.emit("crew.left", { id = l.m.id, why = why })
    log(l.m.id .. " leaving: " .. why .. (if l.low_hp then string.format("; lowest health this outing %d", l.low_hp) else ""))
    l.low_hp = nil
end
L.send_off = send_off

-- Tough but mortal. A ped's health here is 0 to 100; ours get Tough.HP, twice
-- times that, and headshots don't kill them outright (PCF_NoCriticalHits). Your
-- own shots and crashes don't hurt them, and they heal up between fights. If
-- they still go down, it's hospital and the relationship takes a hit.
-- (_SET_TOTAL_PED_DAMAGE_MODIFIER didn't hold once they joined you, 2026-12-18.)
local DOG_HP = 400 -- Rocco's base HP (认识); bond levels raise it via L.dog_hp: 550/700/850/1000
local Tough = L.fill(L.Tough, {
    HP = 200,
    HEAL_AFTER_S = 20, HEAL_PER_S = 0.02, -- unhurt this long, then 2% of their health a second
})
function Tough.max_health(ped: string): number?
    local ok, max = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    return if ok and type(max) == "number" then max else nil
end

function Tough.apply(ped: string, who: string, hp_want: number?)
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    ViseHelpers.set_no_critical_hits(ped, true)
    local want = hp_want or Tough.HP
    local before = Tough.max_health(ped)
    call("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", ped, want)
    if (Tough.max_health(ped) or 0) < want then
        call("PED::SET_PED_MAX_HEALTH", "h,i32->", ped, want)
    end
    local after = Tough.max_health(ped)
    ViseHelpers.set_entity_health(ped, after or want)
    local me = player_ped()
    if me ~= nil then
        local ok, group = call("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
        if ok and type(group) == "number" then
            call("ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", ped, false, group)
        end
    end
    log(string.format("%s toughened: max health %s -> %s", who, tostring(before), tostring(after)))
end

function Tough.heal(l: Live, ped: string, dt: number)
    l.heal_s = (l.heal_s or 0) - dt
    if l.heal_s > 0 then return end
    local step = 0.5 - l.heal_s
    l.heal_s = 0.5
    local want = if l.m.dog then L.dog_hp(l) else Tough.HP
    local max = Tough.max_health(ped)
    if max ~= nil and max > 0 and (max < want or (l.m.dog and max > want))
        and now_s() - (l.tough_at or 0) >= 10 then
        l.tough_at = now_s()
        Tough.apply(ped, l.m.id, want) -- something put them back to normal health
        l.hp_seen = nil
        return
    end
    local ok, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    if not ok or type(hp) ~= "number" or max == nil or max <= 0 then return end
    -- Rocco's health reads back one below the max we set: treat that as full, or every
    -- heal tick would be logged as a fresh hit and keep resetting the hurt timer.
    if l.m.dog and hp >= max - 1 then
        l.hp_seen = hp
        l.heal_acc = 0
        return
    end
    local now = now_s()
    if l.hp_seen ~= nil and hp < l.hp_seen then
        l.hurt_at, l.heal_acc = now, 0
        log(string.format("%s hurt: %d / %d", l.m.id, hp, max))
    end
    l.hp_seen = hp
    if hp < (l.low_hp or math.huge) then l.low_hp = hp end
    local wait = if l.m.dog then 2.0 else Tough.HEAL_AFTER_S
    local rate = if l.m.dog then L.dog_heal_rate(l) else Tough.HEAL_PER_S
    if hp >= max or now - (l.hurt_at or 0) < wait then return end
    l.heal_acc = (l.heal_acc or 0) + max * rate * step
    local add = math.floor(l.heal_acc :: number)
    if add < 1 then return end
    l.heal_acc = (l.heal_acc :: number) - add
    hp = math.min(max, hp + add)
    ViseHelpers.set_entity_health(ped, hp)
    l.hp_seen = hp
end

local function to_hospital(l: Live)
    if L.Drive ~= nil then
        L.Drive.cancel(l)
    end
    if talk.owner == l then L.remove_talk() end
    if l.phase == "with_you" or l.phase == "coming" then
        L.add_bond(l, L.BOND_DOWN, "went down")
        L.Texts.happened(l.m.id, "hurt")
        Notice.show(string.format("%s 倒下了，%d 分钟内无法行动。", l.m.name, HOSPITAL_MINUTES), 5)
    end
    l.paid = nil
    l.take, l.take_ped = nil, nil -- their bag is where they fell
    l.hp_seen, l.hurt_at, l.heal_acc = nil, nil, nil
    l.saved.hospital_until = now_s() + HOSPITAL_MINUTES * 60
    store(l.m, l.saved)
    remove_blip(l)
    -- The body stays where it fell; the game cleans it up like any other.
    -- Leave the buddy/group first: the game's buddy marker would otherwise stay on the body.
    if l.ped ~= nil then
        if exists(l.ped) then
            leave_buddy(l.ped, player_ped())
            if l.m.dog then
                call("PED::_REMOVE_MOOD_FROM_PED", "h,u32->", l.ped, 0xE0D2835F)
            end
            call("PED::REMOVE_PED_FROM_GROUP", "h->", l.ped)
        end
        director:release(l.ped)
        l.ped = nil
    end
    set_phase(l, "hospital")
    vise.events.emit("crew.left", { id = l.m.id, why = "down" })
    log(l.m.id .. " went down; in hospital for " .. HOSPITAL_MINUTES .. " min")
    l.low_hp = nil
end
L.to_hospital = to_hospital

-- Your group, tried in turn until they're really in it (each step logged):
-- your current group, then that group with you made its leader. Returns how
-- they joined, or "follow task" when no group took them. (A new group of our
-- own didn't take them either, 2026-12-15, so it isn't tried.)
local function is_member(ped: string, group: string): boolean
    local ok, v = call("PED::IS_PED_GROUP_MEMBER", "h,h,b->b", ped, group, false)
    return ok and v == true
end

-- GTA VI's own companion system (how Lucia follows): the "buddy" natives.
-- Shapes from the game binary via ragetools/vi-natives (arg cells: a ped
-- handle is 2, a bool 1). _SET_BLOCK_EVENTS_FOR_BUDDY_PEDS (alias
-- _SET_AS_COMPANION_OF_PED) joins a ped to the player's buddy component and
-- companion group; the game calls it as (player, character, 1/0, 1/0).
-- _BUDDY_ADD_PED (alias _BLOCK_PED_REACTIONS_TO_PED) stops a ped reacting to
-- another: the companion to you, so a stray hit never turns them on you.
local function buddy_state(a: string, b: string): (boolean?, boolean?)
    local ok1, has = call("PED::_HAS_BUDDY_GROUP", "h->b", b)
    local ok2, same = call("PED::_ARE_BOTH_PEDS_IN_SAME_BUDDY_GROUP", "h,h->b", a, b)
    return if ok1 then has == true else nil, if ok2 then same == true else nil
end

-- What Lucia (the game's partner ped) looks like, for comparison in the log.
local function log_partner(me: string)
    local ok, partner = call("PLAYER::_GET_PARTNER_PED", "->h")
    if not ok or not vise.native.handle_valid(partner) or not exists(partner) then
        log("partner (Lucia/Jason) not in the world to compare with")
        return
    end
    local has, same = buddy_state(me, partner)
    local group = ViseHelpers.get_ped_group_index(me)
    local member = if group ~= nil then call("PED::IS_PED_GROUP_MEMBER", "h,h,b->b", partner, group, false) else nil
    local okst, st = call("TASK::GET_SCRIPT_TASK_STATUS", "h,u32,b->i32", partner, 0x3C, false)
    local okidle, idle = call("TASK::_IS_IDLE_IN_FOLLOW_TASK", "h->b", partner)
    log(string.format("partner: has buddy group %s, same buddy group as you %s, in your group %s, follow-and-converse status %s, idle in it %s",
        tostring(has), tostring(same), tostring(member), if okst then tostring(st) else "?",
        if okidle then tostring(idle) else "?"))
end

local function join_buddy(ped: string, me: string): boolean
    call("PED::_SET_ENABLE_BUDDY_MODE", "h,b->", ped, true)
    local ok, err = call("PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS", "h,h,b,b->", me, ped, true, true)
    if not ok then
        log("buddy join refused: " .. tostring(err))
    end
    call("PED::_BUDDY_ADD_PED", "h,h->", ped, me)
    local has, same = buddy_state(me, ped)
    log(string.format("buddy: has buddy group %s, same buddy group as you %s", tostring(has), tostring(same)))
    return has == true or same == true
end

-- The player's walk-and-talk target (the player side of follow-and-converse).
-- Left pointing at a companion who's gone, it can keep you from starting
-- conversations with anyone else.
clear_talk_target = function(why: string)
    local okp, player = call("PLAYER::PLAYER_ID", "->u64")
    if not okp then
        return
    end
    local ok, err = call("PLAYER::_CLEAR_PLAYER_WALK_AND_TALK_TARGET", "u64->", player)
    log("cleared your walk-and-talk target (" .. why .. ")" .. (if ok then "" else ": refused " .. tostring(err)))
end

leave_buddy = function(ped: string, me: string?)
    if me ~= nil then
        call("PED::_BUDDY_REMOVE_PED", "h,h->", ped, me)
        -- The inverse of the join (_REMOVE_COMPANION_FROM_PED), called as the
        -- game's scripts do: (player, ped, 1, 1). The join itself only ever
        -- adds; calling it with false pairs them again.
        local ok, err = call("PED::_REMOVE_FOLLOWER_FROM_PED", "h,h,b,b->", me, ped, true, true)
        if not ok then
            log("companion removal refused: " .. tostring(err))
        end
        clear_talk_target("sent home")
    end
    call("PED::_SET_ENABLE_BUDDY_MODE", "h,b->", ped, false)
end

-- How Lucia keeps pace: GTA VI's follow-and-converse task (task type 0xDD,
-- script task 0x3C), which walks beside you and starts when you do. Worked
-- out from the game's code (the native, its helper and the task's defaults):
--   ped, target, [2 unread slots], p4 -1 (default), p5 -1 (default),
--   flags (the native adds bit 2 itself; 0x10..0x40 switch on an x,y offset),
--   offset x, offset y, p9 1.5 (default), p10 2.0 (default), int 0, entity.
-- The defaults are the ones the task's constructor writes itself.
local FOLLOW_TASK_NO = 0x3C
local NO_ENTITY = string.rep("\0", 16)

local function follow_status(ped: string): number?
    local ok, st = call("TASK::GET_SCRIPT_TASK_STATUS", "h,u32,b->i32", ped, FOLLOW_TASK_NO, false)
    return if ok and type(st) == "number" then st else nil
end

start_partner_follow = function(ped: string, me: string): boolean
    local ok, err = call("TASK::TASK_FOLLOW_AND_CONVERSE_WITH_PED",
        "h,h,b,b,f32,f32,u64,f32,f32,f32,f32,i32,h->",
        ped, me, false, false, -1.0, -1.0, 0, 0.0, 0.0, 1.5, 2.0, 0, NO_ENTITY)
    if not ok then
        log("follow-and-converse refused: " .. tostring(err))
        return false
    end
    return true
end

join_group = function(ped: string, me: string): string
    log_partner(me)
    local buddy = join_buddy(ped, me)
    local group = ViseHelpers.get_ped_group_index(me)
    if buddy then
        -- Lucia is in both your buddy group and your group; the group is what
        -- keeps her close (formation following). Try the same for them.
        if group ~= nil then
            ViseHelpers.set_ped_as_group_member(ped, group)
            if is_member(ped, group) then
                ViseHelpers.set_ped_never_leaves_group(ped, true)
                return "the game's buddy system and your group"
            end
            log("buddy joined, but your group still won't take " .. ped)
        end
        return "the game's buddy system"
    end
    if group ~= nil then
        ViseHelpers.set_ped_as_group_member(ped, group)
        if is_member(ped, group) then
            ViseHelpers.set_ped_never_leaves_group(ped, true)
            return "your group"
        end
        log("not taken by your group; making you its leader and trying again")
        ViseHelpers.set_ped_as_group_leader(me, group, false)
        ViseHelpers.set_ped_as_group_member(ped, group)
        if is_member(ped, group) then
            ViseHelpers.set_ped_never_leaves_group(ped, true)
            return "your group (you as leader)"
        end
    else
        log("you have no group")
    end
    return "follow task"
end

-- TASK_FOLLOW_TO_OFFSET_OF_ENTITY, binary-verified signature (vise.d.luau):
-- ped, target, offset, speed (2 = run), timeout (-1 none), stop range,
-- persist, then four more flags.
start_follow = function(ped: string, me: string)
    local ok, err = call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->",
        ped, me, 0.8, -1.2, 0.0, 2.0, -1, 2.5, true, false, false, false, false)
    if not ok then
        log("follow task refused: " .. tostring(err))
    end
end

-- Their blip: the game's own companion dot (BLIP_STYLE_BUDDY, Lucia's),
-- found in the game's style table (parent BLIP_STYLE_COMPANION). On them if
-- the game takes it; else a map point we move along with them.
local BLIP_STYLE_BUDDY = 0x811F9939

make_blip = function(l: Live, ped: string): (number?, boolean)
    local id, why = GameUI.blip({ entity = ped, style = BLIP_STYLE_BUDDY, text = l.m.name })
    if id ~= nil then
        return id, false
    end
    log("blip on " .. l.m.id .. " refused (" .. tostring(why) .. "); using a moving map point")
    local p = pos_of(ped)
    if p == nil then
        return nil, false
    end
    local pid, pwhy = GameUI.blip({ coords = { p.x, p.y, p.z }, style = BLIP_STYLE_BUDDY, text = l.m.name })
    if pid == nil then
        log("no map point either: " .. tostring(pwhy))
        return nil, false
    end
    return pid, true
end

-- Puts the pairing back after a talk (leonida_reply), and their place in your
-- group if the pause cost them it. True once they're paired with you again.
L.pair_again = function(ped: string, me: string): boolean
    if not join_buddy(ped, me) then
        return false
    end
    local group = ViseHelpers.get_ped_group_index(me)
    if group ~= nil and not is_member(ped, group) then
        ViseHelpers.set_ped_as_group_member(ped, group)
        ViseHelpers.set_ped_never_leaves_group(ped, true)
        log("back in your group after a talk: " .. tostring(is_member(ped, group)))
    end
    return true
end

-- Weapons --------------------------------------------------------------------------------
-- Semi-random loadouts: each time they join you they carry a sidearm and one
-- main gun, its kind picked by ARMS_ODDS, the gun itself at random within it.
-- Groups as the game reports them (WEAPON::GET_WEAPONTYPE_GROUP); names from
-- config/names.json. Snipers, launchers and explosives are left out: no good up
-- close, and they'd hurt you. Given with VISE::_GIVE_ITEM_TO_PED (ped, weapon,
-- ammo; ready per vise.log, though tools/validate-luau-scripts.py does not list
-- it yet), and they never run dry, like the game's own companions.
type Gun = { hash: number, name: string }
local SIDEARMS: { Gun } = {
    { hash = 0x7F0243FE, name = "手枪" }, { hash = 0x362C337E, name = "吉拉迪ES9" },
    { hash = 0xB46F4EFE, name = "吉拉迪ES18" }, { hash = 0x5875B5DC, name = "克洛泽K17" },
    { hash = 0x58A6DAA2, name = "克洛泽K17 MCD" }, { hash = 0x63701876, name = "公爵1922" },
    { hash = 0x9FCAD864, name = "施拉姆DRX" }, { hash = 0x29EB8AE0, name = "美景卡林加.50" },
    { hash = 0xA0F6D6A7, name = "天蝎座尼珀.38" }, { hash = 0xCECD88AB, name = "阿拉斯闪光" },
    { hash = 0x40C2BFB8, name = "沃瑟姆WCR1" }, { hash = 0x63900E61, name = "公爵野马.357" },
    { hash = 0x796A1F2A, name = "霍克与立德摩根" }, { hash = 0xA96D4140, name = "天蝎座阿库鲁斯" },
    { hash = 0xB0942FB7, name = "霍克与立德.38" },
}
local MAIN_GUNS: { [string]: { Gun } } = {
    rifle = {
        { hash = 0xA13BCF8E, name = "突击步枪" }, { hash = 0x01B42DD9, name = "科兹洛夫雌鹿" },
        { hash = 0x1CDD313E, name = "希林格异教徒" }, { hash = 0x298D4E30, name = "公爵556" },
        { hash = 0x5694B416, name = "沃瑟姆W-22" }, { hash = 0x5DD5E66D, name = "科兹洛夫KZ-59" },
        { hash = 0x77080F3E, name = "沃瑟姆W-14" }, { hash = 0xACBF3E81, name = "希林格M306" },
        { hash = 0xB371B958, name = "冯·伏厄VF-G1" }, { hash = 0xCF339C0D, name = "希林格M306 TMR" },
        { hash = 0xD20C3144, name = "AdB FRA" }, { hash = 0xE685E32F, name = "霍克与立德调停者" },
    },
    smg = {
        { hash = 0x241C85A2, name = "沃瑟姆W-10" }, { hash = 0x3B209582, name = "迪弗科技DSG" },
        { hash = 0x42A2194A, name = "施拉姆DW-9" }, { hash = 0x5EA6E528, name = "BZI瓦特拉" },
        { hash = 0x78F78BAD, name = "AdB PD-90" }, { hash = 0x817F229B, name = "掌武9型" },
        { hash = 0x9B877501, name = "冯·伏厄VF5" }, { hash = 0xEDDA1BF8, name = "冯·伏厄VF5C" },
    },
    shotgun = {
        { hash = 0xE33BF980, name = "霰弹枪" }, { hash = 0x218CBD7D, name = "吉拉迪维罗" },
        { hash = 0x2E40179C, name = "吉拉迪AZ1200" }, { hash = 0x3A7F4DE1, name = "舒兹伯利漂泊者" },
        { hash = 0x62315124, name = "科兹洛夫KVGA-12" }, { hash = 0x6EE185AC, name = "梅森与基恩远射" },
        { hash = 0x73C0E6BD, name = "福穹金雀花425" }, { hash = 0x8A47693C, name = "古德温爆射管12" },
        { hash = 0xA4C51AAE, name = "吉拉迪超级400" }, { hash = 0xDD26FA33, name = "梅森与基恩短管" },
        { hash = 0xF238661C, name = "福穹莫兰德850" }, { hash = 0xF6A49C8C, name = "舒兹伯利流浪汉" },
    },
    lmg = {
        { hash = 0xF2FB85F4, name = "古德温LMG 6" }, { hash = 0xD1882243, name = "AdB M350" },
    },
}

local ARMS_ODDS: { { kind: string, weight: number } } = {
    { kind = "rifle", weight = 35 }, { kind = "smg", weight = 25 },
    { kind = "shotgun", weight = 25 }, { kind = "lmg", weight = 15 },
}

local function pick_main_kind(): string
    local total = 0
    for _, o in ARMS_ODDS do
        total += o.weight
    end
    local r = math.random() * total
    for _, o in ARMS_ODDS do
        r -= o.weight
        if r <= 0 then
            return o.kind
        end
    end
    return ARMS_ODDS[1].kind
end

local function give_gun(ped: string, gun: Gun): boolean
    -- count is a count of items, not ammo (300 copies made the ped's slots thrash and dropped guns);
    -- fit 2 = swap and remove the replaced item (never drops it as a pickup).
    local ok, given = call("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32,i32->i32", ped, gun.hash, 1, 2)
    if ok and given == 1 then
        call("WEAPON::SET_PED_INFINITE_AMMO", "h,b,u32->", ped, true, gun.hash)
        return true
    end
    return false
end

-- Weapons the Crew App can pick (kept per member in `l.saved.weapon`):
--   nil     the original random loadout (sidearm + main gun)
--   "copy"  the weapons the player carries right now, shown as "按我的装备配发"
local function gun_name(hash: number): string
    for _, g in SIDEARMS do
        if g.hash == hash then
            return g.name
        end
    end
    for _, list in MAIN_GUNS do
        for _, g in list do
            if g.hash == hash then
                return g.name
            end
        end
    end
    return string.format("0x%08X", hash)
end

local function weapon_choice(s: any): string?
    if s == "copy" then
        return "copy"
    end
    return nil
end

-- What a weapon choice is called, for the Crew App.
function L.weapon_choice_text(s: any): string
    if weapon_choice(s) == "copy" then
        return "按我的装备配发"
    end
    return "随机"
end

-- The rows of the Crew App's weapon picker: just the one choice.
function L.weapon_menu(): { any }
    return {
        { kind = "copy", label = "按我的装备配发", value = "copy" },
    }
end

-- Compact SMGs the game lets you carry in a sidearm slot (the gun store's Sidearms > Machine Guns).
local SIDEARM_SMGS: { [number]: boolean } = {
    [0x241C85A2] = true, -- Wortham W-10
    [0x817F229B] = true, -- Zhang Wu Type 9
    [0x3B209582] = true, -- Deever Tech DSG
}

-- The guns "按我的装备配发" gives them: the snapshot taken when the player picked it.
function L.gear_list(l: Live): { any }
    local out: { any } = {}
    local snap = l.saved.snap
    if snap == nil or snap.guns == nil then
        return out
    end
    for _, hex in snap.guns do
        local h = tonumber(hex, 16)
        if h ~= nil then
            local okg, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", h)
            if okg and isgun == true then
                local side = SIDEARM_SMGS[h] == true
                if not side then
                    for _, g in SIDEARMS do
                        if g.hash == h then
                            side = true
                            break
                        end
                    end
                end
                -- a unique variant that is worn shows its own name instead of the base gun's
                local name = gun_name(h)
                local klist = if snap.kits ~= nil then snap.kits[hex] else nil
                if klist ~= nil then
                    for _, e in ipairs(klist) do
                        local vn = if e.w == true and type(e.v) == "string" then WeaponNames.variants[e.v] else nil
                        if vn ~= nil then
                            name = vn
                            break
                        end
                    end
                end
                out[#out + 1] = { name = name, slot = if side then "副武器" else "主武器" }
            end
        end
    end
    return out
end

-- The gun the player has equipped (in hand or on the back; the phone being open reads as unarmed:
-- with the phone open only _GET_WIELDED_PED_WEAPON still says which gun it is).
-- Tries GET_SELECTED_PED_WEAPON, GET_CURRENT_PED_WEAPON (slot 0), the current weapon GUID's type,
-- then _GET_WIELDED_PED_WEAPON. nil when nothing is equipped or unarmed.
local function held_weapon(ped: string): number?
    local okd, bare = call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", ped)
    local bare_hash = if okd and type(bare) == "number" then bit32.band(bare, 0xFFFFFFFF) else 0
    local ok1, h1 = call("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped)
    if ok1 and type(h1) == "number" then
        local h = bit32.band(h1, 0xFFFFFFFF)
        if h ~= 0 and h ~= bare_hash then
            return h
        end
    end
    local out = buffer.create(8)
    local ok2, got2 = call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, out, 0, true)
    if ok2 and got2 == true then
        local h = buffer.readu32(out, 0)
        if h ~= 0 and h ~= bare_hash then
            return h
        end
    end
    local guid = buffer.create(16)
    local ok3, got3 = call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", ped, guid)
    if ok3 and got3 == true then
        local ok4, t4 = call("WEAPON::_GET_WEAPONTYPE_OF_PED_WEAPON_GUID", "h,buf->i32", ped, guid)
        if ok4 and type(t4) == "number" then
            local h = bit32.band(t4, 0xFFFFFFFF)
            if h ~= 0 and h ~= bare_hash then
                return h
            end
        end
    end
    local ok5, h5 = call("WEAPON::_GET_WIELDED_PED_WEAPON", "h,b->u32", ped, false)
    if ok5 and type(h5) == "number" then
        local h = bit32.band(h5, 0xFFFFFFFF)
        if h ~= 0 and h ~= bare_hash then
            return h
        end
    end
    log(string.format("held weapon: none (selected=%s/%s current=%s/%s guid=%s/%s bare=0x%08X)",
        tostring(ok1), tostring(h1), tostring(ok2), tostring(got2), tostring(ok3), tostring(got3), bare_hash))
    return nil
end

-- Every weapon `ped` carries (WEAPON::_GET_CARRIED_WEAPONS: a script array of entries, the weapon
-- hash one of its 32-bit fields; IS_WEAPON_VALID finds it).
local function carried_weapons(ped: string): { number }
    local out: { number } = {}
    local ok, raw = call("WEAPON::_GET_CARRIED_WEAPONS", "h->u64", ped)
    if not ok then
        return out
    end
    local ptr: number? = nil
    if type(raw) == "number" then
        ptr = raw
    elseif type(raw) == "string" then
        ptr = tonumber(raw) or tonumber(string.match(raw, "0[xX](%x+)") or "", 16)
    end
    if ptr == nil or ptr == 0 then
        log("carried weapons: no list (" .. type(raw) .. " " .. tostring(raw) .. ")")
        return out
    end
    local head = vise.memory.read(ptr, 0x28)
    if head == nil then
        log("carried weapons: unreadable list at " .. tostring(ptr))
        return out
    end
    local n, size = buffer.readu32(head, 8), buffer.readu32(head, 0x10)
    if n == 0 or n > 32 or size == 0 or size > 128 then
        log(string.format("carried weapons: odd header n=%d size=%d ptr=%s", n, size, tostring(ptr)))
        return out
    end
    local body = vise.memory.read(ptr + 0x28, n * size)
    if body == nil then
        return out
    end
    -- the raw fields of each entry, to learn the layout from the log
    for i = 0, math.min(n - 1, 5) do
        local parts: { string } = {}
        for off = 0, size - 4, 4 do
            parts[#parts + 1] = string.format("%08X", buffer.readu32(body, i * size + off))
        end
        log(string.format("carried[%d] %s", i + 1, table.concat(parts, " ")))
    end
    for i = 0, n - 1 do
        local found: number? = nil
        for off = 0, size - 4, 4 do
            local v = buffer.readu32(body, i * size + off)
            if v ~= 0 then
                local okv, valid = call("WEAPON::IS_WEAPON_VALID", "u32->b", v)
                if okv and valid == true then
                    found = v
                    break
                end
            end
        end
        if found ~= nil then
            out[#out + 1] = found
        end
    end
    log(string.format("carried weapons: %d of %d entries (size=%d)", #out, n, size))
    return out
end

-- Gives them their weapons and puts one in their hands.
-- "copy": the weapons the player carries right now, the held one in hand.
-- Otherwise: the random loadout.
local function arm(l: Live, ped: string)
    mark_weapons_changed(l.m.id)
    local pick_kind = weapon_choice(l.saved.weapon)
    if pick_kind == "copy" then
        local snap = l.saved.snap
        if snap ~= nil and snap.guns ~= nil and #snap.guns > 0 then
            local given = 0
            local first_gun: number? = nil
            local gun_set: { [number]: boolean } = {}
            for _, hex in snap.guns do
                local h = tonumber(hex, 16)
                if h ~= nil then
                    local okg, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", h)
                    if okg and isgun == true then -- melee comes to a ped with no base part (no model, grips air)
                        local gun: Gun = { hash = h, name = gun_name(h) }
                        if give_gun(ped, gun) then
                            given += 1
                            gun_set[h] = true
                            if first_gun == nil then
                                first_gun = h
                            end
                        end
                    end
                end
            end
            local mh: number? = if snap.main ~= nil then tonumber(snap.main, 16) else first_gun
            if mh ~= nil and not gun_set[mh] then
                mh = first_gun
            end
            if mh ~= nil then
                call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, mh, true, 0, false, false, 0)
            end
            local main_name = if mh ~= nil then gun_name(mh) else "按我的装备配发"
            l.weapons = { main = main_name, side = "", main_hash = mh }
            log(string.format("%s armed: copy snapshot (%d given of %d, in hand 0x%08X)", l.m.id, given, #snap.guns, mh or 0))
            return
        end
        local me = player_ped()
        if me ~= nil then
            local list = carried_weapons(me)
            local held = held_weapon(me)
            if held ~= nil and not table.find(list, held) then
                list[#list + 1] = held
            end
            local given = 0
            for _, hash in list do
                if hash ~= 0 then
                    local okg, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", hash)
                    if okg and isgun == true then
                        local gun: Gun = { hash = hash, name = gun_name(hash) }
                        if give_gun(ped, gun) then
                            given += 1
                        end
                    end
                end
            end
            local main_hash: number? = nil
            if held ~= nil then
                local okh, isgunh = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", held)
                if okh and isgunh == true then
                    main_hash = held
                end
            end
            if main_hash == nil then
                -- no gun read in their hands: put the first gun of what was copied there (not the knife)
                for _, hash in list do
                    local okg, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", hash)
                    if okg and isgun == true then
                        main_hash = hash
                        break
                    end
                end
            end
            if main_hash == nil and #list > 0 then
                main_hash = list[1]
            end
            if main_hash ~= nil then
                call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, main_hash, true, 0, false, false, 0)
            end
            l.weapons = { main = "按我的装备配发", side = "", main_hash = main_hash }
            log(string.format("%s armed: copy of your gear (%d given of %d, held %s, in hand 0x%08X)",
                l.m.id, given, #list, tostring(held), main_hash or 0))
            snapshot_gear(l)
            store(l.m, l.saved)
            return
        end
    end
    local side = SIDEARMS[math.random(1, #SIDEARMS)]
    local kind = pick_main_kind()
    local list = MAIN_GUNS[kind]
    local main = list[math.random(1, #list)]
    local side_ok = give_gun(ped, side)
    local main_ok = give_gun(ped, main)
    local equipped = false
    if main_ok then
        local ok = call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, main.hash, true, 0, false, false, 0)
        equipped = ok
    end
    l.weapons = { main = main.name, side = side.name, main_hash = main.hash }
    log(string.format("%s armed: %s (%s, given %s, in hand %s), %s (given %s)", l.m.id, main.name, kind,
        tostring(main_ok), tostring(equipped), side.name, tostring(side_ok)))
end

-- The Crew App's weapon pick for a member: saved on the member and applied at once when they are
-- with you (armed again with the new choice).
function L.set_weapon(l: Live, choice: any)
    if l.m.dog then
        return
    end
    local kind = weapon_choice(choice)
    local norm: string? = nil
    if kind == "copy" then
        norm = "copy"
    end
    l.saved.weapon = norm
    if norm == "copy" then
        snapshot_gear(l)
    end
    store(l.m, l.saved)
    if l.ped ~= nil and exists(l.ped) and not is_dead(l.ped) then
        arm(l, l.ped)
    end
    log(string.format("%s weapon choice: %s", l.m.id, L.weapon_choice_text(norm)))
    refresh_page()
end

-- The position of their saved outfit in their list (1 when it isn't there).
local function outfit_index(l: Live): number
    local list = l.m.outfits
    if list ~= nil and l.saved.outfit ~= nil then
        for i, o in list do
            if o.hash == l.saved.outfit then
                return i
            end
        end
    end
    return 1
end
L.outfit_index = outfit_index

-- WorldSmith's bodyguard setup for Rocco only (human companions untouched): guard() + fighter()
-- from worldsmith (https://git.gtahub.st/WorldSmith/WorldSmithTrainerVI, GPL-3.0-or-later;
-- credit shown on the T panel and in PET_COMPANION_PROGRESS.md).
L.guard_ally_group = vise.joaat("rel_player_ally")
L.guard_mood = 0xE0D2835F

L.guard_setup = function(ped: string, me: string, group: string?)
    local ally = L.guard_ally_group
    -- fighter()
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ped, true, true)
    call("PED::SET_PED_DIES_WHEN_INJURED", "h,b->", ped, false)
    call("PED::_SET_PED_IS_INTERRUPTIBLE", "h,b->", ped, false)
    call("PED::_SET_ENEMY_AWARENESS_LEVEL", "h,i32->", ped, 4)
    call("PED::_SET_PED_ACCURACY_PROFILE", "h,u32->", ped, vise.joaat("militaryaccuracy"))
    call("PED::_SET_PED_COMBAT_INFO", "h,u32->", ped, vise.joaat("aggressive"))
    call("PED::SET_PED_COMBAT_ABILITY", "h,i32->", ped, 2)
    call("WEAPON::SET_PED_CHANCE_OF_FIRING_BLANKS", "h,f32,f32->", ped, 0.0, 0.0)
    call("PED::SET_PED_TO_PLAYER_WEAPON_DAMAGE_MODIFIER", "h,f32->", ped, 2.0)
    if not ViseHelpers.set_ped_relationship_group_hash(ped, ally) then
        ViseHelpers.set_ped_relationship_group_hash(ped, COMPANION_GROUP)
    end
    call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 7, true)
    call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 8, false)
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
    for seg = 0, 3 do
        call("PED::_SET_PED_HEALTH_SEGMENT_LOCKED", "h,i32,b->", ped, seg, true)
    end
    for _, enemy_name in { "rel_player_enemy", "hates_player" } do
        local enemy = vise.joaat(enemy_name)
        ViseHelpers.set_relationship_between_groups(5, ally, enemy)
        ViseHelpers.set_relationship_between_groups(5, enemy, ally)
    end
    -- guard()
    local okb, errb = call("PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS", "h,h,b,b->", me, ped, true, false)
    if not okb then
        log("rocco guard: buddy events refused: " .. tostring(errb))
    end
    call("PED::_PUSH_MOOD_ON_PED", "h,u32->", ped, L.guard_mood)
    call("PED::_SET_ENABLE_BUDDY_MODE", "h,b->", ped, true)
    if group ~= nil then
        call("PED::_SET_ENABLE_GROUP_FOLLOW", "h,b->", group, true)
        call("PED::SET_PED_CAN_TELEPORT_TO_GROUP_LEADER", "h,h,b->", ped, group, true)
    end
    local has, same = buddy_state(me, ped)
    log(string.format("rocco guard setup: buddy group %s, same as you %s", tostring(has), tostring(same)))
end

-- Joining you: your group, the game's companion relationship group, kit, blip.
local function join(l: Live, ped: string)
    local t0 = vise.perf.now_ms()
    local me = player_ped()
    l.ped = ped
    -- Always the picked outfit, the first one included: a model's own default
    -- look can be anything (Cal's is his underwear).
    local pick = outfit_index(l)
    if l.m.outfits ~= nil and l.m.outfits[pick] ~= nil then
        L.dress(l, l.m.outfits[pick].hash)
    end
    if not l.m.dog then
        l.wear_pending, l.wear_delay, l.wear_on, l.wear_redo = true, 0, nil, false
        l.wear_base = nil
        l.wear_put = nil
        l.wear_tries = nil
        l.wear_check_said = nil
        l.wear_drop = nil
        l.wear_coll = nil
        l.wear_check_err = nil
        l.wear_armor_broken = nil
    end
    if l.m.dog and me ~= nil then
        local group = ViseHelpers.get_ped_group_index(me)
        if group == nil then
            local okc, g2 = call("PED::CREATE_GROUP", "i32->h", 0)
            if okc and vise.native.handle_valid(g2) then
                group = g2
                call("PED::SET_PED_AS_GROUP_LEADER", "h,h,b->", me, g2, true)
                call("PED::SET_GROUP_SEPARATION_RANGE", "h,f32->", g2, 999.0)
            end
        end
        if group ~= nil then
            call("PED::SET_PED_AS_GROUP_MEMBER", "h,h->", ped, group)
        end
        L.guard_setup(ped, me, group)
    else
        ViseHelpers.set_ped_relationship_group_hash(ped, COMPANION_GROUP)
    end
    ViseHelpers.set_ped_config_flag(ped, ViseHelpers.PedConfigFlag.KeepRelationshipGroupAfterCleanUp, true)
    ViseHelpers.set_ped_config_flag(ped, ViseHelpers.PedConfigFlag.DisableExitThroughWindscreen, true)
    ViseHelpers.set_ped_config_flag(ped, ViseHelpers.PedConfigFlag.DrownsInWater, false)
    -- No friendly fire: you can't lock on to them, and running into them
    -- doesn't knock them down. (Toughened at the end, after joining you.)
    ViseHelpers.set_ped_config_flag(ped, ViseHelpers.PedConfigFlag.DisablePlayerLockon, true)
    call("PED::SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT", "h,b->", ped, false)
    local t1 = vise.perf.now_ms()
    local t2 = t1
    if not l.m.dog then
        NpcDirector.give_loadout(ped, NpcDirector.LOADOUTS.POLICE_OFFICER)
        arm(l, ped)
        t2 = vise.perf.now_ms()
    end
    local how
    if l.m.dog then
        -- Rocco: no buddy/conversation, no weapons, no gear slots. dog_pet_tick (PetMenu
        -- port) drives follow, riding and protecting; a fresh state applies the mode.
        l.follow, l.partner_follow = true, me ~= nil
        l.dog_ride_state = nil
        how = "follow task"
    else
        local how_group = if me ~= nil then join_group(ped, me) else "no player"
        if me ~= nil and string.find(how_group, "group", 1, true) ~= nil then
            if start_partner_follow(ped, me) then
                l.partner_follow = true
                how_group ..= ", walking with you"
            end
        end
        l.follow = how_group == "follow task"
        if l.follow and me ~= nil then
            start_follow(ped, me)
        end
        how = how_group
    end
    local t3 = vise.perf.now_ms()
    -- A buddy gets the game's own companion marker (on their head and the
    -- map), as Lucia does; a second one of ours would double it.
    local game_blip = nil
    local okb, b = call("MAP::GET_BLIP_FROM_ENTITY", "h->i32", ped)
    if okb then game_blip = b end
    log("game's own blip on " .. l.m.id .. ": " .. tostring(game_blip))
    if string.find(how, "buddy", 1, true) ~= nil then
        l.blip, l.blip_moves = nil, false
    else
        l.blip, l.blip_moves = make_blip(l, ped)
    end
    local t4 = vise.perf.now_ms()
    log(string.format("join took %.1f ms (setup %.1f, weapons %.1f, joining %.1f, blip %.1f)",
        t4 - t0, t1 - t0, t2 - t1, t3 - t2, t4 - t3))
    l.blip_s = 0
    l.diag_s = 0
    Tough.apply(ped, l.m.id, if l.m.dog then L.dog_hp(l) else nil)
    l.hp_seen, l.hurt_at, l.heal_acc = nil, nil, nil
    -- Called over from a walk away: close the distance at a run, then walk at your side.
    -- A long cap plus a no-progress check: winding terrain may take minutes, so only
    -- being stuck in place ends the run.
    local at, here = pos_of(ped), if me ~= nil then pos_of(me) else nil
    if at ~= nil and here ~= nil and distance(at, here) > 10.0 then
        l.run_to_you, l.run_until, l.run_next = true, vise.time.clock() + 300.0, 0
        l.run_last, l.run_prog_at = distance(at, here), vise.time.clock()
    end
    set_phase(l, "coming")
    log(string.format("%s joined: %s; blip %s", l.m.id, how,
        if l.blip == nil then "the game's own" elseif l.blip_moves then "on the map (moved by the script)" else "on " .. l.m.him))
end

-- A spot behind you, out of the camera's view, preferring roads and pavements.
local function arrival_spot(): (Pos?, number)
    local me = player_ped()
    if me == nil then
        return nil, 0
    end
    local at = pos_of(me)
    local heading = heading_of(me)
    if at == nil or heading == nil then
        return nil, 0
    end
    local fallback: Pos? = nil
    for _, dist in SPAWN_DISTANCES do
        for _, deg in SPAWN_ANGLES do
            local behind = heading + math.rad(180 + deg)
            local x = at.x - math.sin(behind) * dist
            local y = at.y + math.cos(behind) * dist
            local ok_h, gz = call("PATH::GET_APPROX_HEIGHT_FOR_POINT", "f32,f32->f32", x, y)
            local z = if ok_h and type(gz) == "number" and gz > -100 and gz < 2000 then gz else at.z
            if math.abs(z - at.z) < 12 then
                local ok_r, road = call("PATH::IS_POINT_ON_ROAD", "v3->b", x, y, z)
                local p = { x = x, y = y, z = z + 0.5 }
                if ok_r and road == true then
                    return p, heading
                end
                fallback = fallback or p
            end
        end
    end
    return fallback, heading
end

local function arrive(l: Live)
    local spot, facing = arrival_spot()
    if spot == nil then
        l.wait_s = 3.0 -- nowhere sensible yet; try again shortly
        return
    end
    set_phase(l, "spawning")
    mark("spawn requested")
    director:spawn_async({
        model = l.m.model,
        x = spot.x,
        y = spot.y,
        z = spot.z,
        heading = facing,
        snap_ground = true,
        mission_entity = true,
        block_non_temp_events = false,
        behavior = "none",
        tag = l.m.id,
        timeout_ms = 10000, -- the game can take a few seconds; a retry too soon makes a second one
    }, function(ped: string?, err: string?)
        if l.phase ~= "spawning" then
            if ped ~= nil then
                director:delete(ped) -- cancelled meanwhile
            end
            return
        end
        if ped == nil then
            -- A VISE that can't make people (0.8.0's VISE::_CREATE_PED returns 0 for
            -- everything) would leave them "on the way" for ever: give up after a few
            -- tries, hand the fee back and say so.
            l.place_fails = (l.place_fails or 0) + 1
            if l.place_fails >= 4 then
                log(string.format("%s couldn't be placed %d times (%s); call called off. If VISE::_CREATE_PED "
                    .. "is what refuses, this VISE version can't spawn people (0.8.0 can't; 0.6.2 can)",
                    l.m.id, l.place_fails, tostring(err)))
                l.place_fails = nil
                L.refund_fee(l)
                set_phase(l, "home")
                refresh_page()
                Notice.show(l.m.name .. " 现在来不了。", 4)
                return
            end
            log(l.m.id .. " couldn't be placed: " .. tostring(err) .. "; trying again")
            set_phase(l, "called")
            l.wait_s = 3.0
            return
        end
        l.place_fails = nil
        mark("ped placed")
        join(l, ped)
        mark("joined")
        log(string.format("%s on the way from (%.0f, %.0f, %.0f)", l.m.id, spot.x, spot.y, spot.z))
    end)
end

-- Crew's sounds: our own short files in crew_assets/, played by VISE (the
-- game's own UI sound names aren't known for this build). A new sound replaces
-- the one playing, which suits quick clicks.
local SOUNDS = {
    call = "crew_assets/call.wav", -- a call goes out
    move = "crew_assets/move.wav", -- the selection moves
    select = "crew_assets/select.wav", -- open a card, press its button
    back = "crew_assets/back.wav", -- go back
    spend = "crew_assets/spend.wav", -- money leaves the bank (a fee, an unlock, an ability)
    earn = "crew_assets/earn.wav", -- money comes in (Raul's cut)
    secure = "crew_assets/secure.wav", -- a secure message lands
}

local function play_sound(name: string)
    local a = (vise :: any).audio
    local path = SOUNDS[name]
    if type(a) ~= "table" or type(a.play) ~= "function" or path == nil then
        return
    end
    local ok, played = pcall(a.play, path)
    if not ok or played ~= true then
        log(name .. " sound not played: " .. tostring(played))
    end
end
L.play_sound = play_sound

-- Home NPCs belong to the same director as phone companions. Transfer the
-- existing handle on recruitment so the phone and room cannot create twins.
local function take_resident(l: Live): boolean
    local ped = l.ped
    if l.phase ~= "home" or ped == nil or not exists(ped) or is_dead(ped) then return false end
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
    call("TASK::CLEAR_PED_TASKS", "h,b->", ped, true)
    if talk.owner == l then L.remove_talk() end
    talk.wait=1.1
    l.hqCheck,l.hqSlot,l.hqUntil=nil,nil,nil
    l.job,l.peer,l.step,l.jobCheck,l.greeted,l.hqStart=nil,nil,nil,nil,nil,nil
    join(l, ped)
    log("HQ recruited " .. l.m.id)
    return true
end
L.take_resident = take_resident

local function call_over(l: Live)
    if l.phase == "waiting" then
        L.Pickup.called(l)
    end
    if l.phase ~= "home" then
        return
    end
    if not L.pay_fee(l) then
        play_sound("back")
        return
    end
    play_sound("call")
    if l.paid ~= nil and l.paid > 0 then
        -- The fee's sound just after the call's, so the two don't run together.
        pcall(vise.timer.after, 450, function() play_sound("spend") end)
    end
    l.saved.calls += 1
    L.add_bond(l, L.BOND_CALL, "call") -- saves the call count too
    -- A distant resident cannot reliably walk across town to the caller.
    if L.away_from_hq(l) and l.ped and exists(l.ped) then
        local me=player_ped()
        local here=if me then pos_of(me) else nil
        local at=pos_of(l.ped)
        if here and at and distance(here,at)>40 and not on_screen(l.ped) then despawn(l) end
    end
    if take_resident(l) then return end
    if l.ped ~= nil then despawn(l) end
    l.wait_s = ARRIVE_DELAY_S
    l.stopped_s = 0
    set_phase(l, "called")
    log(l.m.id .. " called")
    -- Stream him in during the wait, not the moment he's placed.
    local hash = NpcDirector.resolve_model_hash(l.m.model)
    if hash ~= nil then
        call("STREAMING::REQUEST_MODEL", "u64->", hash)
    end
    l.model_hash = hash
    l.model_ready = false
    mark("model requested")
end
L.call_over = call_over

-- Riding along. The walk-with-you task keeps them on foot, so the game's own
-- "climb in after the leader" never happens: when you get into a car they're
-- sent to a free passenger seat, and when you get out they follow you out.
local ENTER_TIMEOUT_MS = 20000
local ENTER_RUN = 2.0
local ENTER_RESUME_IF_INTERRUPTED = 1

-- Passenger seats per car: 0 is the front passenger, then the back, then any
-- extra ones (a pickup's bed). -1 is the driver. Turret seats are left out.
local car_seats: { [string]: { seats: { number }, warp: { [number]: boolean } } } = {}
local function passenger_seats(veh: string): { number }
    local known = car_seats[veh]
    if known ~= nil then
        return known.seats
    end
    local ok, n = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh)
    n = if ok and type(n) == "number" and n > 0 then math.min(n, 15) else 3
    local seats, warp, notes = {}, {}, {}
    for seat = 0, n - 1 do
        local okt, turret = call("VEHICLE::IS_TURRET_SEAT", "h,i32->b", veh, seat)
        if not (okt and turret == true) then
            table.insert(seats, seat)
            local okw, only = call("VEHICLE::IS_SEAT_WARP_ONLY", "h,i32->b", veh, seat)
            warp[seat] = okw and only == true
            if warp[seat] then
                table.insert(notes, tostring(seat))
            end
        end
    end
    car_seats[veh] = { seats = seats, warp = warp }
    log(string.format("car: %d passenger seats (%s)%s", #seats, table.concat(seats, ", "),
        if #notes > 0 then "; warp-only " .. table.concat(notes, ", ") else ""))
    return seats
end

-- Sends them to their seat: walking round to the door, or, for a seat with no
-- way in on foot (warp-only, like some truck beds), over to the car first and
-- then straight in once they're beside it (asked again every few seconds).
local function board(l: Live, ped: string, veh: string, seat: number)
    local known = car_seats[veh]
    if known ~= nil and known.warp[seat] then
        local at, car = pos_of(ped), pos_of(veh)
        if at ~= nil and car ~= nil and distance(at, car) > 4 then
            call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->",
                ped, car.x, car.y, car.z, ENTER_RUN, NO_ENTITY, false, 0, 0.0)
            return
        end
        call("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, veh, seat)
        return
    end
    call("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", ped, veh, ENTER_TIMEOUT_MS, seat,
        ENTER_RUN, ENTER_RESUME_IF_INTERRUPTED)
end

local function same_entity(a: string?, b: string?): boolean
    return a ~= nil and b ~= nil and a == b
end

-- Each rider gets a seat of their own in this car and keeps it: picking "the
-- first free seat" each time sent two of them to the same one, and the loser was
-- re-sent elsewhere, climbing out and shuffling round until everyone settled.
local function free_passenger_seat(l: Live, veh: string, me: string): number?
    local ok_t, my_seat = call("PED::GET_SEAT_PED_IS_TRYING_TO_ENTER", "h->i32", me)
    local function taken(seat: number): boolean
        if ok_t and my_seat == seat then
            return true
        end
        for _, other in crew do
            if other ~= l and other.seat == seat and same_entity(other.seat_veh, veh)
                and other.phase == "with_you" and other.ped ~= nil and exists(other.ped) then
                return true -- someone else's, even while they're still walking to it
            end
        end
        local ok, free = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", veh, seat)
        return not (ok and free == true)
    end
    if l.seat ~= nil and same_entity(l.seat_veh, veh) and not taken(l.seat) then
        return l.seat
    end
    for _, seat in passenger_seats(veh) do
        if not taken(seat) then
            return seat
        end
    end
    return nil
end

-- In a fight the game's combat puts them in your car itself, in a seat it picks. Sending
-- them to another one then cancels the climb: they get in, get out, and round again. So
-- the seat they're already making for becomes theirs. True: leave them to it.
local CLIMB_S = 20
local function making_for_a_seat(l: Live, ped: string, veh: string): boolean
    local function heading(who: string): number?
        local ok, seat = call("PED::GET_SEAT_PED_IS_TRYING_TO_ENTER", "h->i32", who)
        return if ok and type(seat) == "number" and seat >= 0 then seat else nil -- below 0: none, or the driver's
    end
    local seat = heading(ped)
    if seat == nil or table.find(passenger_seats(veh), seat) == nil then
        l.climbing_s = nil
        return false
    end
    if l.seat == seat and same_entity(l.seat_veh, veh) then
        return true
    end
    local okv, which = call("PED::GET_VEHICLE_PED_IS_ENTERING", "h,b->h", ped, false)
    if okv and type(which) == "string" and exists(which) and not same_entity(which, veh) then
        return false -- some other car
    end
    l.climbing_s = (l.climbing_s or 0) + 0.5
    if (l.climbing_s :: number) > CLIMB_S then
        return false -- stuck: sent again the usual way
    end
    for _, other in crew do
        if other ~= l and other.seat == seat and same_entity(other.seat_veh, veh) and other.ped ~= nil then
            if other.seated then
                return false -- taken: they need a free one
            end
            if heading(other.ped) == seat then
                return true -- both want it: the game sorts that out, better than being pulled back
            end
            other.seat, other.seat_veh = nil, nil -- hasn't started for it: gets another
        end
    end
    log(string.format("%s climbing into seat %d (the game's pick): theirs", l.m.id, seat))
    l.seat, l.seat_veh, l.climbing_s = seat, veh, nil
    return true
end

-- Which passenger seat of `veh` this ped sits in (nil: none of them).
local function seat_of(veh: string, ped: string): number?
    for _, seat in passenger_seats(veh) do
        local ok, who = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, seat, false)
        if ok and same_entity(who, ped) then
            return seat
        end
    end
    return nil
end

-- While seated, a fight mustn't take them out of your car: the game's combat
-- setting for leaving vehicles is turned off, and back on when they get out
-- with you. GTA V numbers it 3; this game renumbered some ped settings, so the
-- log shows whether it took (read back before and after).
local LEAVE_VEHICLES = 3
local function stay_in_fights(l: Live, ped: string, stay: boolean)
    if (l.stays_in == true) == stay then
        return
    end
    local _, before = call("PED::_GET_PED_COMBAT_ATTRIBUTE", "h,i32->b", ped, LEAVE_VEHICLES)
    call("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, LEAVE_VEHICLES, not stay)
    local _, after = call("PED::_GET_PED_COMBAT_ATTRIBUTE", "h,i32->b", ped, LEAVE_VEHICLES)
    l.stays_in = stay
    log(string.format("%s leave-vehicle combat setting %d: %s -> %s", l.m.id, LEAVE_VEHICLES,
        tostring(before), tostring(after)))
end
L.stay_in_fights = stay_in_fights

-- In a boat, or standing on one.
local function on_boat(ped: string): boolean
    local ok, yes = call("PED::IS_PED_IN_ANY_BOAT", "h->b", ped)
    return ok and yes == true
end

-- Boats: nobody can walk over water, and some have no way in on foot at all. They get
-- this long to climb in themselves (from a dock, say), then they're put in their seat.
local BOAT_WALK_S, BOAT_NO_WAY_S, BOAT_CLIMB_S = 6, 1.5, 14

-- True once they've been put in.
local function into_boat(l: Live, ped: string, me: string, boat: string): boolean
    l.boat_s = (l.boat_s or 0) + 0.5
    local seat = free_passenger_seat(l, boat, me)
    if seat == nil then
        return false
    end
    local known = car_seats[boat]
    local wait = if known ~= nil and known.warp[seat] then BOAT_NO_WAY_S
        elseif making_for_a_seat(l, ped, boat) then BOAT_CLIMB_S else BOAT_WALK_S
    if (l.boat_s :: number) < wait then
        return false
    end
    l.boat_s, l.enter_retry_s = 0, 3.0
    l.seat, l.seat_veh = seat, boat
    local ok, err = call("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, boat, seat)
    log(string.format("%s put in your boat (seat %d)%s", l.m.id, seat, if ok then "" else " refused: " .. tostring(err)))
    return true
end

-- On deck: they can't find their way onto a boat you're standing on, or off it again. When
-- one of you is on a boat and the other isn't, and they've stopped or it's gone on a while,
-- they're put beside you. Only with you steady on your feet (or at the wheel, going slowly).
local BESIDE = { { 0, -1.2 }, { -1.0, -0.8 }, { 1.0, -0.8 }, { -1.0, -1.8 }, { 1.0, -1.8 }, { 0, -2.4 } }
local function beside_you(l: Live, ped: string, me: string): boolean
    local here, there = on_boat(me), on_boat(ped)
    if here == there then
        l.apart_s, l.still_s = nil, nil
        if not here then
            l.brought = nil
        end
        return false
    end
    local function speed(who: string): number
        local ok, v = call("ENTITY::GET_ENTITY_SPEED", "h->f32", who)
        return if ok and type(v) == "number" then v else math.huge
    end
    l.apart_s = (l.apart_s or 0) + 0.5
    l.still_s = if speed(ped) < 0.5 then (l.still_s or 0) + 0.5 else 0
    if (l.still_s :: number) < 2.5 and (l.apart_s :: number) < 8 then
        return false
    end
    local boat = VehicleHelpers.current_vehicle(me)
    local now = vise.time.clock()
    local tries = l.brought or 0
    if boat == nil and tries >= 3 and now - (l.brought_at or 0) > 60 then
        tries = 0
    end
    if tries >= (if boat ~= nil then 2 else 3) or speed(me) > 2 then
        return false -- keeps ending up in the water, or no time for it
    end
    for _, busy in { "ENTITY::IS_ENTITY_IN_WATER", "PED::IS_PED_CLIMBING", "PED::IS_PED_JUMPING", "PED::IS_PED_FALLING" } do
        local ok, yes = call(busy, "h->b", me)
        if boat == nil and ok and yes == true then
            return false
        end
    end
    local place = 0
    for i, other in crew do
        if other == l then
            place = i
        end
    end
    local at = BESIDE[(place + tries) % #BESIDE + 1]
    local ok, x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", me, at[1], at[2],
        if boat ~= nil then 0.4 else 0.05)
    if not ok or type(x) ~= "number" then
        return false
    end
    ViseHelpers.teleport_entity(ped, x, y, z)
    if boat ~= nil then
        call("PED::_SET_PED_GROUND_VEHICLE", "h,h->", ped, boat) -- so they move with it
    end
    l.brought, l.brought_at, l.apart_s, l.still_s = tries + 1, now, nil, nil
    log(string.format("%s couldn't get %s the boat: brought to you", l.m.id, if here then "onto" else "off"))
    return true
end

-- Returns true while a car ride is being handled (so walking isn't given back).
-- Once someone sits down in your car the seat is theirs until you get out or send
-- them home: if the game's group logic pushes them out to fit someone else in,
-- they're put straight back, and whoever has no seat of their own is stopped at
-- the door instead of climbing in (more of you than seats: they stay on foot).
local function ride_with_you(l: Live, ped: string, me: string): boolean
    if l.driving ~= nil then
        return true -- at the wheel of your car (leonida_drive)
    end
    if l.stay_put then
        return true -- locked in their seat on purpose (leonida_drive 留守)
    end
    local mine = VehicleHelpers.current_vehicle(me) -- the car you're in or getting into
    local theirs = VehicleHelpers.current_vehicle(ped)
    if mine ~= nil then
        l.leave_wait_s = nil
        local own = l.seat ~= nil and same_entity(l.seat_veh, mine)
        if same_entity(mine, theirs) then
            local ok_in, sitting = call("PED::IS_PED_SITTING_IN_VEHICLE", "h,h->b", ped, mine)
            if ok_in and sitting == true then
                local s = seat_of(mine, ped)
                if s ~= nil and not (own and l.seat == s) then
                    -- Sat down somewhere else: that seat is theirs now, unless it
                    -- belongs to someone who was sitting in it (then out they go).
                    for _, other in crew do
                        if other ~= l and other.seat == s and same_entity(other.seat_veh, mine) then
                            if other.seated then
                                call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", ped, mine, 16, NO_ENTITY, 0, 0)
                                log(string.format("%s took %s's seat %d: out again", l.m.id, other.m.id, s))
                                l.seat, l.seat_veh, l.seated = nil, nil, false
                                return true
                            end
                            other.seat, other.seat_veh = nil, nil
                        end
                    end
                    l.seat, l.seat_veh = s, mine
                end
                if not l.seated then
                    l.seated = true
                    log(string.format("%s sitting in your car (seat %s)", l.m.id, tostring(l.seat)))
                end
                stay_in_fights(l, ped, true)
                l.reseat_tries, l.climbing_s, l.boat_s = 0, nil, nil
                return true
            end
            if own and l.seated then
                -- Not sitting, but in the car's hands: climbing out. If you're
                -- sitting in it, that's the game taking them out (a fight): back in.
                local ok_me, me_in = call("PED::IS_PED_SITTING_IN_VEHICLE", "h,h->b", me, mine)
                if ok_me and me_in == true and (l.reseat_tries or 0) < 6 then
                    l.reseat_tries = (l.reseat_tries or 0) + 1
                    call("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, mine, l.seat)
                    log(string.format("%s started getting out of seat %d: kept in", l.m.id, l.seat))
                end
                return true
            end
            if own then
                return true -- on the way in to their own seat
            end
            if making_for_a_seat(l, ped, mine) then
                return true -- on the way in to their own seat
            end
            -- Climbing in without a seat of their own (the game sent them): give
            -- them a free one, or stop them at the door.
            local seat = free_passenger_seat(l, mine, me)
            if seat == nil then
                NpcDirector.clear_tasks(ped, false)
                if not l.held_out then
                    l.held_out = true
                    log(l.m.id .. " stopped at the door: no seat left")
                end
                return true
            end
            l.seat, l.seat_veh = seat, mine
            board(l, ped, mine, seat)
            l.enter_retry_s = 3.0
            log(string.format("%s getting in with you (seat %d, re-sent)", l.m.id, seat))
            return true
        end
        local ok_me, me_in = call("PED::IS_PED_SITTING_IN_VEHICLE", "h,h->b", me, mine)
        if l.seated and own and ok_me and me_in == true then
            -- Pushed out of their seat while you're still in the car: straight back.
            l.reseat_tries = (l.reseat_tries or 0) + 1
            if theirs == nil and l.reseat_tries <= 4 then
                local ok_f, free = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", mine, l.seat)
                if ok_f and free == true then
                    call("TASK::TASK_WARP_PED_INTO_VEHICLE", "h,h,i32->", ped, mine, l.seat)
                    log(string.format("%s pushed out of seat %d: back in", l.m.id, l.seat))
                end
                return true
            end
            if l.reseat_tries > 4 then
                l.seated = false -- couldn't get them back: they board the usual way
            end
            return true
        end
        if theirs ~= nil then
            return true -- still getting out of another car; next check
        end
        if not (ok_me and me_in == true and on_boat(me)) then
            l.boat_s = nil
        elseif into_boat(l, ped, me, mine) then
            return true
        end
        if making_for_a_seat(l, ped, mine) then
            return true -- already on the way in
        end
        if (l.enter_retry_s or 0) > 0 then
            return true
        end
        local seat = free_passenger_seat(l, mine, me)
        if seat == nil then
            l.seat, l.seat_veh = nil, nil
            return false -- no room: they stay on foot with you
        end
        l.held_out = nil
        l.seat, l.seat_veh = seat, mine
        board(l, ped, mine, seat)
        l.enter_retry_s = 3.0
        log(string.format("%s getting in with you (seat %d)", l.m.id, seat))
        return true
    end
    l.seated, l.held_out = false, nil -- you're out: seats are given out afresh next time
    stay_in_fights(l, ped, false)
    if theirs ~= nil then
        -- You're out; give the game a moment to bring them out itself.
        l.leave_wait_s = (l.leave_wait_s or 1.5) - 0.5
        if l.leave_wait_s <= 0 then
            l.leave_wait_s = 3.0
            call("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", ped, theirs, 0, NO_ENTITY, 0, 0)
            log(l.m.id .. " getting out with you")
        end
        return true
    end
    l.leave_wait_s, l.climbing_s, l.boat_s = nil, nil, nil
    l.seat, l.seat_veh = nil, nil
    return false
end

-- Rocco: PetMenu's ride-along and follow upkeep (donsmods-gta6/petmenu PetMenu.cpp):
-- riding along (a real seat first, else attached inside the cabin) and the follow upkeep
-- (tickPets). No defending: he never picks fights. Only Rocco's modes are needed:
-- "follow", and "stay" while hunger is 0 (PetMenu's M_STAY: no riding).
local DOG_RIDE = true
local DOG_RIDE_RANGE = 60.0
local DOG_RIDE_Z = -0.2

local function dog_health(ped: string): number
    local ok, hp = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
    return if ok and type(hp) == "number" then hp else 0
end

local function dog_max_health(ped: string): number
    local ok, m = call("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
    local max = if ok and type(m) == "number" then m else 0
    if max > 0 then
        return max
    end
    local hp = dog_health(ped)
    return if hp > 1 then hp else 1
end

-- Killed peds are often left at a few HP and not flagged dead; a low-health ped with a
-- normal pool counts as dead (PetMenu isDead). Rocco's pool is L.dog_hp (400 at 认识 up to 1000 at 家人).
local function dog_is_dead(ped: string): boolean
    local ok, dead = call("ENTITY::IS_ENTITY_DEAD", "h->b", ped)
    if ok and dead == true then
        return true
    end
    local hp = dog_health(ped)
    return hp <= 0 or (hp <= 20 and dog_max_health(ped) > 60)
end

local function dog_offset_of(ent: string, right: number, fwd: number, up: number): Pos?
    local ok, x, y, z = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ent, right, fwd, up)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return { x = x, y = y, z = z }
    end
    return nil
end

local function dog_teleport(ped: string, v: Pos)
    ViseHelpers.teleport_entity(ped, v.x, v.y, v.z)
end

local function dog_in_any_vehicle(ped: string): boolean
    local ok, riding = call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false)
    return ok and riding == true
end

-- IS_PED_IN_ANY_VEHICLE first: GET_VEHICLE_PED_IS_USING can still name the car after
-- the ped got out (PetMenu vehicleOf).
local function dog_vehicle_of(ped: string): string?
    if not dog_in_any_vehicle(ped) then
        return nil
    end
    local ok, v = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok and type(v) == "string" and v ~= NO_ENTITY and exists(v) then
        return v
    end
    return nil
end

local function dog_occupied(veh: string, seat: number, except: string): boolean
    local ok, o = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, seat, false)
    if not ok or type(o) ~= "string" or o == NO_ENTITY then
        return false
    end
    return exists(o) and o ~= except
end

-- Is the ped in this vehicle? Either the seat lookup or the ped's own vehicle counts.
local function dog_is_inside(p: string, veh: string, seat: number): boolean
    local ok, o = call("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32,b->h", veh, seat, false)
    if ok and type(o) == "string" and o ~= NO_ENTITY and o == p then
        return true
    end
    if not dog_in_any_vehicle(p) then
        return false
    end
    local okv, cur = call("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", p, false)
    return okv and type(cur) == "string" and cur == veh
end

local function dog_max_passengers(veh: string): number
    if not exists(veh) then
        return -1
    end
    local ok, n = call("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh)
    return if ok and type(n) == "number" then n else -1
end

-- Puts Rocco straight into a passenger seat: seats the game calls free first, then any
-- seat nobody sits in (PetMenu seatInto).
local function dog_seat_into(l: Live, ped: string, veh: string, write_log: boolean): boolean
    if not exists(veh) then
        return false
    end
    if write_log then
        log(string.format("%s ride: vehicle max passengers %d", l.m.id, dog_max_passengers(veh)))
    end
    for pass = 0, 1 do
        for s = 0, 7 do
            local okf, flagged = call("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", veh, s)
            local is_free = okf and flagged == true
            if (pass == 0) == is_free then
                if dog_occupied(veh, s, ped) then
                    if write_log and pass == 0 then
                        log(string.format("%s ride: seat %d taken", l.m.id, s))
                    end
                else
                    call("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, veh, s)
                    local inside = dog_is_inside(ped, veh, s)
                    if write_log then
                        log(string.format("%s ride: seat %d (flagged free %d): SET_PED_INTO_VEHICLE -> %s",
                            l.m.id, s, if is_free then 1 else 0, if inside then "inside" else "not inside"))
                    end
                    if inside then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function dog_is_attached(p: string): boolean
    local ok, yes = call("ENTITY::IS_ENTITY_ATTACHED", "h->b", p)
    return ok and yes == true
end

-- GTA VI won't seat animal models, so Rocco rides attached inside the cabin at an offset
-- from where you sit (PetMenu attachInside): across from you first, then the rear seats;
-- a rider on the centre line (bike) gets the pillion spot behind.
local function dog_attach_inside(l: Live, ped: string, veh: string, me: string, slot: number,
    write_log: boolean): boolean
    if not exists(veh) then
        return false
    end
    local mp = pos_of(me)
    if mp == nil then
        return false
    end
    local oko, ox, oy, oz = call("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3",
        veh, mp.x, mp.y, mp.z)
    if not oko or type(ox) ~= "number" or type(oy) ~= "number" or type(oz) ~= "number" then
        if write_log then
            log(string.format("%s ride: attach offset read failed", l.m.id))
        end
        return false
    end
    local centred = math.abs(ox) < 0.15
    local across = if centred then 0.0 else -ox
    local off_x, off_y = 0.0, oy
    local off_z = oz + DOG_RIDE_Z
    local which = ((slot % 4) + 4) % 4
    if which == 0 then
        off_x, off_y = across, (if centred then oy - 0.7 else oy)
    elseif which == 1 then
        off_x, off_y = across, oy - (if centred then 1.4 else 0.95)
    elseif which == 2 then
        off_x, off_y = (if centred then 0.0 else ox), oy - (if centred then 2.1 else 0.95)
    else
        off_x, off_y = 0.0, oy - 0.95
    end
    call("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
        ped, veh, 0, off_x, off_y, off_z, 0.0, 0.0, 0.0, false, false, false, false, 2)
    local ok = dog_is_attached(ped)
    if write_log then
        log(string.format("%s ride: attach to the vehicle at (%.2f, %.2f, %.2f), slot %d: %s",
            l.m.id, off_x, off_y, off_z, slot, if ok then "attached" else "NOT attached"))
    end
    return ok
end

local function dog_detach(p: string)
    if dog_is_attached(p) then
        call("ENTITY::DETACH_ENTITY", "h,b,b->", p, true, true)
    end
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", p, true, true, false)
end

local function dog_leave_vehicle(p: string)
    call("TASK::TASK_LEAVE_ANY_VEHICLE", "h,i32,i32->", p, 0, 0)
end

local function dog_clear_tasks(p: string)
    call("TASK::CLEAR_PED_TASKS", "h,b->", p, false)
end

local function dog_stay(p: string)
    call("TASK::CLEAR_PED_TASKS", "h,b->", p, false)
    call("TASK::TASK_STAND_STILL", "h,i32->", p, -1)
end

-- PetMenu follow: 1.5 m behind you, pace 3, no timeout, stop within 0.75 m, keep following.
local function dog_follow(p: string, who: string)
    call("TASK::CLEAR_PED_TASKS", "h,b->", p, false)
    call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->",
        p, who, 0.0, -1.5, 0.0, 3.0, -1, 0.75, true, false, false, false, false)
end

-- Rocco's ride state (PetMenu's Pet fields), kept in l.dog_ride_state.
local function dog_state(l: Live): any
    local st = l.dog_ride_state
    if st == nil then
        st = {
            mode = if (l.hunger or L.hunger_value(l)) > 0 then "follow" else "stay",
            fresh = true,
            attached = false,
            attached_to = nil,
            ride = nil,
            seat_since = 0,
            last_try = 0,
            tries = 0,
            told_no_seat = false,
            seat_refused = false,
            exit_since = 0,
            last_follow = 0,
            dead = false,
        }
        l.dog_ride_state = st
    end
    return st
end

-- PetMenu applyMode, for Rocco's two modes: "follow" and "stay".
local function dog_set_mode(l: Live, ped: string, me: string?, m: string, now: number)
    local st = dog_state(l)
    st.mode = m
    st.last_follow = now
    st.fresh = false
    if me == nil then
        me = player_ped()
    end
    if st.attached or dog_in_any_vehicle(ped) then
        return
    end
    if m == "follow" and me ~= nil then
        dog_follow(ped, me)
    elseif m == "stay" then
        dog_stay(ped)
    else
        dog_clear_tasks(ped)
    end
end

-- WorldSmith's bodyguard combat for Rocco only: combat_tick() + cop_hate() + attack() from
-- worldsmith (credit: "worldsmith by worldsmithh"; GPL-3.0-or-later). Rocco goes for the ped
-- you aim at (free aim, lock-on or melee) once you shoot or have just hurt that ped, and
-- fights the police while you are wanted.
L.dog_guard_step = 1.0
L.dog_guard_next = 0
L.dog_cop_hate = false
L.dog_guard_target = nil

L.dog_aim_target = function(me: string): string?
    local out = L.dog_aim_buf or buffer.create(16)
    L.dog_aim_buf = out
    local target: string? = nil
    local okp, pid = call("PLAYER::PLAYER_ID", "->u64")
    if okp and type(pid) == "number" then
        for _, native in { "PLAYER::GET_ENTITY_PLAYER_IS_FREE_AIMING_AT", "PLAYER::GET_PLAYER_TARGET_ENTITY" } do
            buffer.fill(out, 0, 0)
            local ok, got = call(native, "u64,buf->b", pid, out)
            if ok and got == true then
                local h = buffer.readstring(out, 0, 16)
                if h ~= NO_ENTITY and vise.native.handle_valid(h) then
                    target = h
                    break
                end
            end
        end
    end
    if target == nil then
        local okm, mt = call("PED::GET_MELEE_TARGET_FOR_PED", "h->h", me)
        if okm and mt ~= nil and mt ~= NO_ENTITY and vise.native.handle_valid(mt) then
            target = mt
        end
    end
    if target == nil or target == me or not exists(target) or is_dead(target) then
        return nil
    end
    for _, o in crew do
        if o.ped ~= nil and o.ped == target then
            return nil
        end
    end
    local okped, isped = call("ENTITY::IS_ENTITY_A_PED", "h->b", target)
    if not okped or isped ~= true then
        return nil
    end
    local oks, shooting = call("PED::IS_PED_SHOOTING", "h->b", me)
    if oks and shooting == true then
        return target
    end
    local okh, hurt = call("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", target, me, true, true)
    if okh and hurt == true then
        return target
    end
    return nil
end

L.dog_set_cop_hate = function(on: boolean)
    local r = if on then 5 else 3
    local cop = vise.joaat("cop")
    for _, name in { "rel_player_ally", "worldsmith_gang_friends" } do
        local ally = vise.joaat(name)
        ViseHelpers.set_relationship_between_groups(r, ally, cop)
        ViseHelpers.set_relationship_between_groups(r, cop, ally)
    end
    L.dog_cop_hate = on
end

L.dog_guard_fighting = function(ped: string): boolean
    local ok, st = call("TASK::GET_SCRIPT_TASK_STATUS", "h,u32,b->i32", ped, 0x15, false)
    return ok and type(st) == "number" and (st == 0 or st == 1)
end

L.dog_guard_attack = function(ped: string, target: string): boolean
    call("PED::REGISTER_TARGET", "h,h,b->", ped, target, true)
    return call("TASK::TASK_COMBAT_PED", "h,h,u32,i32,u32,i32->", ped, target, 0, 0, 0xffffffff, 0)
end

L.dog_guard_tick = function(now: number)
    if now < (L.dog_guard_next or 0) then
        return
    end
    L.dog_guard_next = now + L.dog_guard_step
    local me = player_ped()
    if me == nil then
        return
    end
    local ped: string? = nil
    local ready = false
    for _, l in crew do
        if l.m.dog then
            -- WorldSmith's guards are only the ones not dismissed: Rocco is in his list from the
            -- moment he is out (on his way, "coming", as well as "with you").
            if l.phase == "coming" or l.phase == "with_you" then
                local p = l.ped
                if p ~= nil and vise.native.handle_valid(p) and exists(p) and not is_dead(p) then
                    ped = p
                    local st = l.dog_ride_state
                    local attached = st ~= nil and st.attached == true
                    ready = not attached and not dog_in_any_vehicle(p)
                end
            end
            break
        end
    end
    if ped == nil then
        if L.dog_cop_hate then
            L.dog_set_cop_hate(false)
        end
        L.dog_guard_target = nil
        return
    end
    local okw, wl = call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
    local wanted = okw and type(wl) == "number" and wl > 0
    if wanted ~= L.dog_cop_hate then
        L.dog_set_cop_hate(wanted)
        if ready then
            if wanted then
                call("TASK::TASK_COMBAT_HATED_TARGETS", "h,i32,i32,f32,u32,i32,i32,i32,f32->",
                    ped, 0, 0, 100.0, 0xffffffff, 0, 0, 0, -1.0)
            elseif L.dog_guard_fighting(ped) then
                call("TASK::CLEAR_PED_TASKS", "h,b,b->", ped, true, false)
            end
        end
        log("rocco " .. (if wanted then "fights" else "stops fighting") .. " the police")
    end
    local last = L.dog_guard_target
    if last ~= nil and (not exists(last) or is_dead(last)) then
        last = nil
        L.dog_guard_target = nil
    end
    local target = L.dog_aim_target(me)
    if target ~= nil and target ~= last then
        if ready and L.dog_guard_attack(ped, target) then
            log("rocco at your target: sent")
        end
        L.dog_guard_target = target
    end
end

-- T panel "回到我身边": put Rocco beside you at once (teleport only).
function L.dog_return_to_me(l: Live): boolean
    if l == nil or not l.m.dog then
        return false
    end
    local ped, me = l.ped, player_ped()
    if ped == nil or not exists(ped) or is_dead(ped) or me == nil then
        return false
    end
    local st = dog_state(l)
    local my_veh, dog_veh = dog_vehicle_of(me), dog_vehicle_of(ped)
    if my_veh ~= nil and ((st.attached and st.attached_to == my_veh) or dog_veh == my_veh) then
        return true -- already riding with you
    end
    if dog_is_attached(ped) then
        dog_detach(ped)
    end
    if dog_in_any_vehicle(ped) then
        dog_leave_vehicle(ped)
    end
    local v = dog_offset_of(me, 1.5, 0.0, 0.0) or pos_of(me)
    if v == nil then
        return false
    end
    dog_teleport(ped, v)
    st.attached, st.attached_to, st.ride = false, nil, nil
    st.seat_since, st.tries, st.seat_refused, st.told_no_seat, st.exit_since = 0, 0, false, false, 0
    log(string.format("%s forced back to you (T panel)", l.m.id))
    return true
end

local function dog_attached_riding(st: any, ped: string, veh: string?): boolean
    return st.attached and st.attached_to ~= nil and st.attached_to == veh and veh ~= nil
        and exists(veh) and dog_is_attached(ped)
end

-- How many dogs ride attached in this vehicle ahead of Rocco (PetMenu slotOf).
local function dog_slot_of(l: Live, veh: string?): number
    local n = 0
    for _, o in crew do
        if o == l then
            break
        end
        local os = o.dog_ride_state
        if o.m.dog and os ~= nil and os.attached and os.attached_to == veh then
            n += 1
        end
    end
    return n
end

-- Attached riding ends: set down beside you, and carry on (PetMenu getOut).
local function dog_get_out(l: Live, ped: string, me: string, now: number, dead: boolean)
    local st = dog_state(l)
    dog_detach(ped)
    local v = dog_offset_of(me, 1.5, 0.0, 0.0)
    if v ~= nil then
        dog_teleport(ped, v)
    end
    st.attached, st.attached_to, st.ride, st.exit_since = false, nil, nil, 0
    if st.mode == "follow" and not dead then
        dog_follow(ped, me)
        st.last_follow = now
    end
    log(string.format("%s hops out", l.m.id))
end

-- Ride along (PetMenu rideStep): in when you get in, out when you get out.
local function dog_ride_step(l: Live, ped: string, my_veh: string?, me: string, now: number, dead: boolean)
    local st = dog_state(l)
    -- ---- riding attached ----
    if st.attached then
        if my_veh == nil or st.attached_to == nil or not exists(st.attached_to) then
            dog_get_out(l, ped, me, now, dead)
            return
        end
        if dog_attached_riding(st, ped, my_veh) then
            return
        end
        dog_detach(ped) -- you changed vehicle, or the game let go
        st.attached = false
        st.attached_to = nil
    end

    local in_veh = dog_in_any_vehicle(ped)
    local cur = if in_veh then dog_vehicle_of(ped) else nil
    local wants_ride = DOG_RIDE and my_veh ~= nil and not dead and st.mode ~= "stay"

    if wants_ride then
        st.exit_since = 0
        if cur ~= nil and cur == my_veh then -- really seated
            st.seat_since, st.tries, st.ride = 0, 0, my_veh
            return
        end
        if in_veh and not (cur ~= nil and cur == st.ride) then
            return -- in some other vehicle: not ours to move
        end
        if (st.seat_since or 0) == 0 then
            st.seat_since = now -- give it a moment first
        end
        if now - (st.seat_since or 0) < 1.5 or now - (st.last_try or 0) < 1.0 then
            return
        end
        if (st.tries or 0) >= 4 then
            if not st.told_no_seat then
                st.told_no_seat = true
                Notice.show(l.m.name .. " 没挤进车里，等会儿再试。", 4)
            end
            return
        end
        local pp, mp = pos_of(ped), pos_of(me)
        if pp == nil or mp == nil or distance(pp, mp) > DOG_RIDE_RANGE then
            return
        end
        st.last_try = now
        st.tries = (st.tries or 0) + 1
        if st.tries == 1 then
            dog_clear_tasks(ped) -- an active follow task can fight a change of place
        end
        if not st.seat_refused then -- a real seat first, once
            if dog_seat_into(l, ped, my_veh, true) then
                st.ride, st.seat_since, st.tries = my_veh, 0, 0
                return
            end
            st.seat_refused = true
            log(string.format("%s ride: the game won't seat %s; it rides attached inside instead",
                l.m.id, l.m.name))
        end
        if dog_attach_inside(l, ped, my_veh, me, dog_slot_of(l, my_veh), true) then
            st.attached, st.attached_to, st.ride = true, my_veh, my_veh
            st.seat_since, st.tries = 0, 0
            dog_stay(ped) -- sit still while carried
            Notice.show(l.m.name .. " 上车了。", 3)
        elseif (st.tries or 0) >= 4 then
            log(string.format("%s ride: gave up for this vehicle", l.m.id))
        end
        return
    end

    -- ---- not riding with you (on foot, staying, dead, or the option is off) ----
    st.seat_since, st.tries = 0, 0
    if my_veh == nil then
        st.told_no_seat = false
    end
    if in_veh and st.ride ~= nil and cur == st.ride and my_veh == nil then
        -- seated for real and you got out: it gets out too; still inside after 4 s: put
        -- it beside you
        if (st.exit_since or 0) == 0 then
            st.exit_since = now
            dog_leave_vehicle(ped)
        elseif now - (st.exit_since or 0) > 4.0 then
            local v = dog_offset_of(me, 1.5, 0.0, 0.0)
            if v ~= nil then
                dog_teleport(ped, v)
            end
            st.exit_since = 0
        end
    elseif not in_veh and st.ride ~= nil then
        -- it is out: carry on with what it was doing
        st.ride, st.exit_since = nil, 0
        if st.mode == "follow" and not dead then
            dog_follow(ped, me)
            st.last_follow = now
        end
    end
end

-- Per-frame upkeep for Rocco (PetMenu tickPets): ride along and follow upkeep.
-- Called from the main tick while he is in the world with you.
local function dog_pet_tick(l: Live)
    if not l.m.dog then
        return
    end
    local ped = l.ped
    if ped == nil or not exists(ped) then
        return
    end
    if l.phase ~= "coming" and l.phase ~= "with_you" then
        return
    end
    local me = player_ped()
    if me == nil then
        return
    end
    local now = vise.time.clock()
    local st = dog_state(l)
    local dead = dog_is_dead(ped)
    st.dead = dead
    if st.fresh then
        dog_set_mode(l, ped, me, st.mode, now)
    end
    local my_veh = dog_vehicle_of(me)
    dog_ride_step(l, ped, my_veh, me, now, dead)
    if not dead and st.mode == "follow" and now - (st.last_follow or 0) > 1.0
        and not st.attached and not dog_in_any_vehicle(ped) then
        st.last_follow = now
        local okc, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, NO_ENTITY_HANDLE)
        if not (okc and fighting == true) then
            local pp, mp = pos_of(ped), pos_of(me)
            if pp ~= nil and mp ~= nil and distance(pp, mp) > 30.0 then
                dog_follow(ped, me)
            end
        end
    end
end


local function resume_follow(l: Live, ped: string, me: string): boolean
    if l.m.dog then
        dog_follow(ped, me)
        return true
    end
    return start_partner_follow(ped, me)
end

local function keep_walking_with_you(l: Live, ped: string, me: string, dt: number)
    if not l.partner_follow then
        return
    end
    if l.m.dog then
        return -- dog_pet_tick (PetMenu port) drives follow and riding
    end
    if l.covering ~= nil and L.Cover ~= nil and L.Cover.target ~= nil then
        return -- holding someone at gunpoint while you aim (leonida_cover)
    end
    if (l.engaged_until or 0) > vise.time.clock() then
        return -- just sent into a fight (leonida_cover): let the game's combat take hold
    end
    if L.Reply.holds(l) then
        return -- you're talking (leonida_reply): the game has them facing you
    end
    if L.Dance.holds(l) then
        return -- dancing with you (leonida_dance)
    end
    -- Called over: close the distance at a run, then walk at your side.
    if l.run_to_you then
        local now = vise.time.clock()
        local at, here = pos_of(ped), pos_of(me)
        local away = if at ~= nil and here ~= nil then distance(at, here) else nil
        if away == nil or away <= 2.5 or now - (l.run_prog_at or now) >= 150.0 or now >= (l.run_until or 0) then
            l.run_to_you, l.run_until, l.run_next = nil, nil, nil
            l.run_last, l.run_prog_at = nil, nil
            resume_follow(l, ped, me)
        else
            if (l.run_last or 999.0) - away >= 0.5 then
                l.run_last, l.run_prog_at = away, now -- closing in; keep the run alive
            end
            if now >= (l.run_next or 0) then
                l.run_next = now + 1.5
                call("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, here.x, here.y, here.z,
                    3.5, NO_ENTITY, false, 0, 0.0)
            end
        end
        return
    end
    l.enter_retry_s = (l.enter_retry_s or 0) - dt
    l.follow_check_s = (l.follow_check_s or 0) - dt
    if l.follow_check_s > 0 then
        return
    end
    l.follow_check_s = 0.5
    if l.phase ~= "with_you" then
        l.seated, l.stays_in = false, nil -- a later ped starts with the game's own setting
    elseif ride_with_you(l, ped, me) then
        return
    elseif beside_you(l, ped, me) then
        if VehicleHelpers.current_vehicle(me) == nil then
            resume_follow(l, ped, me)
        end
        return
    end
    if l.drive_follow_back then
        -- Their walking task was cleared for them to take the wheel: both on foot again.
        l.drive_follow_back = nil
        if resume_follow(l, ped, me) then
            l.partner_follow = true
            l.follow = false
            log(l.m.id .. " walking with you again after the drive")
        end
    end
    local st = follow_status(ped)
    if st == nil or st == 0 or st == 1 then
        return -- still walking with you (or the status can't be read)
    end
    if VehicleHelpers.current_vehicle(me) ~= nil or VehicleHelpers.current_vehicle(ped) ~= nil then
        return
    end
    local okc, fighting = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, NO_ENTITY_HANDLE)
    if okc and fighting == true then
        return
    end
    if resume_follow(l, ped, me) then
        log(string.format("%s walking with you again (task status was %d)", l.m.id, st))
    end
end

-- Weapon attachments: copies the player's worn parts (same model) onto each crew gun through
-- the inventory natives, the request Open Carry verified on 1.0.2.1.
type WornGun = { version: number, parts: { [number]: number } }
type ModsState = { at: number, sigs: { [string]: string }, dirty: { [string]: boolean } }
type ModsRefresh = { hash: number, bare: number, step: number, at: number }

local CHARACTER_ITEM = 0x4F31C2D3
local LOCKER_ITEM = 0x7A2BBA25
local PART_TYPE_OFF = 0x3EAE9DD
local IMAGE_STAMP, IMAGE_SIZE = 0x6AF783D4, 184995840
local REASON_GIVEN, REASON_EQUIP = 0x931119C0, 0xC2BB4AFA
local PARTS_MAX = 64

local mods_clock = 0.0
local mods_image: number? = nil
local mods_image_tried = false
local mods_state: { [string]: ModsState } = {}
local mods_pending: { [string]: { n: number, next: number } } = {}
local mods_said: { [string]: boolean } = {}
mark_weapons_changed = function(id: string)
    mods_state[id] = { at = 0.0, sigs = {}, dirty = {} }
end

local function mods_note(id: string, gun_hash: number, text: string)
    local line = string.format("[weaponmods] %s 0x%08X %s", id, gun_hash, text)
    if mods_said[line] then
        return
    end
    mods_said[line] = true
    log(line)
end

local function item_rec(inv: number, guid: buffer): buffer?
    local rec = buffer.create(128)
    local ok, got = call("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", inv, guid, rec, false)
    if ok and got == true then
        return rec
    end
    return nil
end

local function item_children(inv: number, parent: buffer, cap: number): { buffer }
    local out: { buffer } = {}
    local rec = item_rec(inv, parent)
    if rec == nil then
        return out
    end
    local n = buffer.readu32(rec, 0x38)
    if n > cap then
        n = cap
    end
    for i = 0, n - 1 do
        local child = buffer.create(128)
        local ok, got = call("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", inv, parent, i, child)
        if ok and got == true then
            table.insert(out, child)
        end
    end
    return out
end

local function rec_guid(rec: buffer): buffer
    local g = buffer.create(32)
    buffer.copy(g, 0, rec, 0, 16)
    return g
end

local function guid_key(g: buffer): string
    return string.format("%08X%08X%08X%08X", buffer.readu32(g, 0), buffer.readu32(g, 4),
        buffer.readu32(g, 8), buffer.readu32(g, 12))
end

local function is_worn(rec: buffer): boolean
    return buffer.readu8(rec, 0x28) ~= 0
end

local function inventory_of(ped: string): number?
    local ok, inv = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
    if ok and type(inv) == "number" and inv ~= -1 then
        return inv
    end
    return nil
end

local function inventory_root(inv: number): buffer?
    local zero = buffer.create(32)
    local g = buffer.create(32)
    local ok, got = call("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv, zero, 0x350BCC77, 0x3DABBFA7, g)
    if not (ok and got == true) then
        local ok2, got2 = call("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv, zero, 0x7C407083, 0xF8248DC6, g)
        if not (ok2 and got2 == true) then
            return nil
        end
    end
    local rec = item_rec(inv, g)
    for _ = 1, 16 do
        if rec == nil then break end
        local p0, p1, p2, p3 = buffer.readu32(rec, 0x14), buffer.readu32(rec, 0x18),
            buffer.readu32(rec, 0x1C), buffer.readu32(rec, 0x20)
        if p0 == 0 and p1 == 0 and p2 == 0 and p3 == 0 then break end
        buffer.copy(g, 0, rec, 0x14, 16)
        rec = item_rec(inv, g)
    end
    if rec == nil then
        return nil
    end
    return g
end

local function locker_of(inv: number): buffer?
    local root = inventory_root(inv)
    if root == nil then
        return nil
    end
    local char: buffer? = nil
    for _, c in item_children(inv, root, 64) do
        if buffer.readu32(c, 0x10) == CHARACTER_ITEM then
            char = rec_guid(c)
            break
        end
    end
    if char == nil then
        return nil
    end
    for _, c in item_children(inv, char, 48) do
        if buffer.readu32(c, 0x10) == LOCKER_ITEM or buffer.readu32(c, 0x24) == LOCKER_ITEM then
            return rec_guid(c)
        end
    end
    return nil
end

-- The gun item GUID (16 bytes, bytes 8..23) of every weapon the ped carries; works with the phone open
-- (the held weapon GUID does not).
local function carried_guid_keys(ped: string): { string }
    local out: { string } = {}
    local ok, raw = call("WEAPON::_GET_CARRIED_WEAPONS", "h->u64", ped)
    if not ok then
        return out
    end
    local ptr: number? = nil
    if type(raw) == "number" then
        ptr = raw
    elseif type(raw) == "string" then
        ptr = tonumber(raw) or tonumber(string.match(raw, "0[xX](%x+)") or "", 16)
    end
    if ptr == nil or ptr == 0 then
        return out
    end
    local head = vise.memory.read(ptr, 0x28)
    if head == nil then
        return out
    end
    local n, size = buffer.readu32(head, 8), buffer.readu32(head, 0x10)
    if n == 0 or n > 32 or size < 40 or size > 128 then
        return out
    end
    local body = vise.memory.read(ptr + 0x28, n * size)
    if body == nil then
        return out
    end
    for i = 0, n - 1 do
        local base = i * size
        local key = string.format("%08X%08X%08X%08X", buffer.readu32(body, base), buffer.readu32(body, base + 4),
            buffer.readu32(body, base + 8), buffer.readu32(body, base + 12))
        if not string.match(key, "^0+$") then
            out[#out + 1] = key
        end
    end
    return out
end

-- The save inventory holds one character node per story character; the first one is not always
-- the one you are playing. The guns you carry (their item GUIDs) name the right node.
local player_locker_said: string? = nil
local function player_locker(inv: number, ped: string): (buffer?, string?)
    local root = inventory_root(inv)
    if root == nil then
        return nil, nil
    end
    local wants: { [string]: boolean } = {}
    local hg = buffer.create(16)
    local okh, goth = call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", ped, hg)
    if okh and goth == true then
        wants[guid_key(hg)] = true
    end
    local carried_keys = carried_guid_keys(ped)
    for _, k in carried_keys do
        wants[k] = true
    end
    local first: buffer? = nil
    local withguns: buffer? = nil
    local notes: { string } = {}
    local firstgun: { string } = {}
    for _, c in item_children(inv, root, 128) do
        if buffer.readu32(c, 0x10) == CHARACTER_ITEM then
            local slot = buffer.readu32(c, 0x24)
            local lk: buffer? = nil
            for _, k in item_children(inv, rec_guid(c), 48) do
                if buffer.readu32(k, 0x10) == LOCKER_ITEM or buffer.readu32(k, 0x24) == LOCKER_ITEM then
                    lk = rec_guid(k)
                    break
                end
            end
            if lk ~= nil then
                if first == nil then
                    first = lk
                end
                local guns = 0
                local hit = false
                for _, gun in item_children(inv, lk, 512) do
                    guns += 1
                    local gk = guid_key(rec_guid(gun))
                    if firstgun[#firstgun + 1] == nil then
                        firstgun[#firstgun + 1] = gk
                    end
                    if wants[gk] then
                        hit = true
                    end
                end
                notes[#notes + 1] = string.format("%08X:guns=%d%s", slot, guns, if hit then ":CARRIED" else "")
                if hit then
                    local note = table.concat(notes, " ")
                    if player_locker_said ~= note then
                        player_locker_said = note
                        log("player locker: " .. note .. " (picked the one carrying your guns)")
                    end
                    return lk, if okh and goth == true then guid_key(hg) else nil
                end
                if withguns == nil and guns > 0 then
                    withguns = lk
                end
            end
        end
    end
    local note = table.concat(notes, " ")
    if player_locker_said ~= note then
        player_locker_said = note
        log("player locker: " .. note .. " (no carried gun match, fallback; carried0=" .. tostring(carried_keys[1])
            .. " nodes0=" .. table.concat(firstgun, ",") .. ")")
    end
    return withguns or first, nil
end

-- What the player's copy of each gun wears: hash -> worn version and slot -> part hash.
local function player_gun_wants(me: string): { [number]: WornGun }?
    local inv = inventory_of(me)
    if inv == nil then
        return nil
    end
    local locker = player_locker(inv, me)
    if locker == nil then
        return nil
    end
    local out: { [number]: WornGun } = {}
    local counts: { [number]: number } = {}
    for _, gun in item_children(inv, locker, 512) do
        local hash = buffer.readu32(gun, 0x10)
        if hash ~= 0 then
            for _, ver in item_children(inv, rec_guid(gun), 8) do
                if is_worn(ver) then
                    local ver_hash = buffer.readu32(ver, 0x10)
                    local parts: { [number]: number } = {}
                    local n = 0
                    for _, part in item_children(inv, rec_guid(ver), PARTS_MAX) do
                        if is_worn(part) then
                            parts[buffer.readu32(part, 0x24)] = buffer.readu32(part, 0x10)
                            n += 1
                        end
                    end
                    local best = counts[hash]
                    if best == nil or n > best then
                        out[hash] = { version = ver_hash, parts = parts }
                        counts[hash] = n
                    end
                end
            end
        end
    end
    return out
end

local function peek(addr: number, n: number): buffer?
    local ok, b = pcall(vise.memory.read, addr, n)
    return if ok and b ~= nil then b :: buffer else nil
end

local function game_image(): number?
    if mods_image ~= nil then
        return mods_image
    end
    if mods_image_tried then
        return nil
    end
    mods_image_tried = true
    local ok, raw = call("VISE::_GAME_IMAGE_BASE", "->u64")
    local base: number? = nil
    if ok then
        if type(raw) == "number" then
            base = raw
        elseif type(raw) == "string" then
            base = tonumber(raw) or tonumber(string.match(raw, "0[xX](%x+)") or "", 16)
        end
    end
    if base == nil or base == 0 then
        log("[weaponmods] game image base unavailable: " .. tostring(raw))
        return nil
    end
    local head = peek(base, 0x40)
    local pe = if head ~= nil and buffer.readu32(head, 0) ~= 0 then peek(base + buffer.readu32(head, 0x3C), 0x54) else nil
    if head == nil or buffer.readu16(head, 0) ~= 0x5A4D or pe == nil or buffer.readu32(pe, 0) ~= 0x4550
        or buffer.readu32(pe, 8) ~= IMAGE_STAMP or buffer.readu32(pe, 0x50) ~= IMAGE_SIZE then
        log(string.format("[weaponmods] game image base 0x%X is not 1.0.2.1", base))
        return nil
    end
    mods_image = base
    log(string.format("[weaponmods] game image base 0x%X", base))
    return base
end

local function equip_part(inv: number, part_guid: buffer, on: boolean): (boolean, any)
    local ok, res = call("INVENTORY::_INVENTORY_EQUIP_ITEM_WITH_GUID", "i32,buf,b,u32->i32", inv, part_guid, on, REASON_EQUIP)
    return ok, res
end

-- Request layout as Open Carry builds it: type pointer, reason, item, count, parent GUID, slot.
local function add_part(inv: number, parent_guid: buffer, slot: number, hash: number): (boolean, any)
    local base = game_image()
    if base == nil then
        return false, "no image base"
    end
    local kind = base + PART_TYPE_OFF
    local add = buffer.create(0x50)
    buffer.writeu32(add, 0, kind % 0x100000000)
    buffer.writeu32(add, 4, kind // 0x100000000)
    buffer.writeu32(add, 8, REASON_GIVEN)
    buffer.writeu32(add, 0x24, hash)
    buffer.writeu32(add, 0x28, 1)
    buffer.copy(add, 0x2C, parent_guid, 0, 16)
    buffer.writeu32(add, 0x3C, slot)
    local ok, res = call("INVENTORY::_INVENTORY_ADD_ITEM_BY_GUID", "i32,buf->i32", inv, add)
    return ok, res
end

local function held_hash(ped: string): number
    local out = buffer.create(8)
    local ok, got = call("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, out, 0, true)
    if ok and got == true then
        return buffer.readu32(out, 0)
    end
    return 0
end

-- Freezes what the player carries right now (guns, held one, the worn kit and worn parts of every
-- kit) into the member's saved data: the crew keep this copy until the player picks "按我的装备配发" again.
snapshot_gear = function(l: Live): boolean
    local me = player_ped()
    if me == nil then
        return false
    end
    local list = carried_weapons(me)
    local held = held_weapon(me)
    if held ~= nil and not table.find(list, held) then
        list[#list + 1] = held
    end
    local inv = inventory_of(me)
    if inv == nil then
        return false
    end
    local locker, held_guid = player_locker(inv, me)
    if locker == nil then
        return false
    end
    local guns: { string } = {}
    for _, hash in list do
        if hash ~= 0 then
            local okg, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", hash)
            if okg and isgun == true then -- melee isn't copied (a ped given one has no model and grips air)
                local hex = string.format("%08x", hash)
                if not table.find(guns, hex) then
                    guns[#guns + 1] = hex
                end
            end
        end
    end
    -- the gun's kit rows exactly as they are (order, worn flags, fitted parts per kit); when the
    -- player owns two rows of one gun the one in their hands is taken, else the one with more kits
    local kits: { [string]: { any } } = {}
    local kslots: { [string]: string } = {}
    local picked: { [string]: number } = {}
    local picked_carried: { [string]: boolean } = {}
    for _, gun in item_children(inv, locker, 512) do
        local gh = buffer.readu32(gun, 0x10)
        local hex = string.format("%08x", gh)
        if table.find(guns, hex) ~= nil then
            local carried = held_guid ~= nil and guid_key(rec_guid(gun)) == held_guid
            local row: { any } = {}
            local desc: { string } = {}
            local kslot = 0
            for _, ver in item_children(inv, rec_guid(gun), 8) do
                local vh = buffer.readu32(ver, 0x10)
                if kslot == 0 then
                    kslot = buffer.readu32(ver, 0x24)
                end
                local vp: { [string]: string } = {}
                local np = 0
                for _, part in item_children(inv, rec_guid(ver), PARTS_MAX) do
                    if is_worn(part) then
                        vp[string.format("%08X", buffer.readu32(part, 0x24))] = string.format("%08X", buffer.readu32(part, 0x10))
                        np += 1
                    end
                end
                row[#row + 1] = { v = string.format("%08x", vh), w = is_worn(ver), p = vp }
                desc[#desc + 1] = string.format("%08x:%s:%d", vh, if is_worn(ver) then "W" else "-", np)
            end
            log(string.format("%s snapshot gun %s kits: %s%s", l.m.id, hex, table.concat(desc, " "),
                if carried then " (carried)" else ""))
            if carried or (picked_carried[hex] ~= true and #row > (picked[hex] or 0)) then
                picked[hex] = #row
                picked_carried[hex] = carried
                kits[hex] = row
                if kslot ~= 0 then
                    kslots[hex] = string.format("%08X", kslot)
                end
            end
        end
    end
    local main_hex: string? = nil
    if held ~= nil then
        local hx = string.format("%08x", held)
        local okh, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", held)
        if okh and isgun == true and table.find(guns, hx) ~= nil then
            main_hex = hx
        end
    end
    l.saved.snap = { guns = guns, main = main_hex, kits = kits, kslots = kslots }
    log(string.format("%s snapshot: %d guns, held %s", l.m.id, #guns, tostring(held)))
    return true
end

-- Makes the crew version node wear the player's parts, slot by slot. Done once nothing is left to do.
local function sync_version(id: string, inv: number, ver_guid: buffer, gun_hash: number, want: WornGun, st: ModsState): (boolean, boolean)
    local done = true
    local acted = false
    local gave_up = false
    local key = guid_key(ver_guid)
    local have: { [number]: boolean } = {}
    for _, part in item_children(inv, ver_guid, PARTS_MAX) do
        local ph = buffer.readu32(part, 0x10)
        local slot = buffer.readu32(part, 0x24)
        local worn = is_worn(part)
        local target = want.parts[slot]
        if target ~= nil and target == ph then
            have[slot] = true
            if not worn then
                local ok, res = equip_part(inv, rec_guid(part), true)
                mods_note(id, gun_hash, string.format("equip slot=0x%08X hash=0x%08X ok=%s res=%s", slot, ph, tostring(ok), tostring(res)))
                acted = true
                done = false
            end
        elseif worn then
            local ok, res = equip_part(inv, rec_guid(part), false)
            mods_note(id, gun_hash, string.format("unequip slot=0x%08X hash=0x%08X ok=%s res=%s", slot, ph, tostring(ok), tostring(res)))
            acted = true
            done = false
        end
    end
    local slots: { string } = {}
    for slot, ph in want.parts do
        slots[#slots + 1] = string.format("%08X=%08X", slot, ph)
        if not have[slot] then
            done = false
            local pk = string.format("%d:%s:%08X:%08X", inv, key, slot, ph)
            local p = mods_pending[pk]
            if p == nil then
                p = { n = 0, next = 0.0 }
                mods_pending[pk] = p
            end
            if p.n >= 5 then
                gave_up = true
                mods_note(id, gun_hash, string.format("could not add slot=0x%08X hash=0x%08X after %d tries", slot, ph, p.n))
            elseif mods_clock >= p.next then
                p.n += 1
                p.next = mods_clock + 1.0
                acted = true
                local ok, res = add_part(inv, ver_guid, slot, ph)
                mods_note(id, gun_hash, string.format("add slot=0x%08X hash=0x%08X ok=%s res=%s", slot, ph, tostring(ok), tostring(res)))
                if not ok then
                    p.n = 5
                end
            end
        end
    end
    if acted then
        st.dirty[key] = true
    end
    if not done then
        return false, false
    end
    table.sort(slots)
    local sig = table.concat(slots, ",")
    if st.sigs[key] == sig then
        return true, false
    end
    st.sigs[key] = sig
    local just = st.dirty[key] == true
    st.dirty[key] = nil
    if not gave_up then
        log(string.format("[weaponmods] %s 0x%08X synced: %d worn parts", id, gun_hash, #slots))
    end
    return true, just
end

local function sync_member(l: Live, ped: string, wants: { [number]: WornGun }): boolean
    local inv = inventory_of(ped)
    if inv == nil then
        return true
    end
    local locker = locker_of(inv)
    if locker == nil then
        return true
    end
    local st = mods_state[l.m.id]
    if st == nil then
        st = { at = 0.0, sigs = {}, dirty = {} }
        mods_state[l.m.id] = st
    end
    local pending = false
    local seen: { [string]: boolean } = {}
    local function after_sync(hash: number, done: boolean, just: boolean)
        if not done then
            pending = true
        end
    end
    local snap_now = l.saved.snap
    local found_hex: { [string]: boolean } = {}
    for _, gun in item_children(inv, locker, 512) do
        local hash = buffer.readu32(gun, 0x10)
        local hex = string.format("%08x", hash)
        found_hex[hex] = true
        local snap = l.saved.snap
        local in_snap = snap ~= nil and snap.guns ~= nil and table.find(snap.guns, hex) ~= nil
        if in_snap then
            local own = item_children(inv, rec_guid(gun), 8)
            local klist = if snap.kits ~= nil then snap.kits[hex] else nil
            local kitslot = 0
            local byhash: { [number]: buffer } = {}
            local desc: { string } = {}
            for _, ver in own do
                local vh = buffer.readu32(ver, 0x10)
                if kitslot == 0 then
                    kitslot = buffer.readu32(ver, 0x24)
                end
                byhash[vh] = ver
                desc[#desc + 1] = string.format("%08x:%s", vh, if is_worn(ver) then "W" else "-")
            end
            if kitslot == 0 and snap.kslots ~= nil and snap.kslots[hex] ~= nil then
                -- a gun given without any kit (Hawk & Little Morgan comes without its base part)
                kitslot = tonumber(snap.kslots[hex], 16) or 0
            end
            mods_note(l.m.id, hash, string.format("snapshot kits=[%s] slot=0x%08X", table.concat(desc, " "), kitslot))
            if klist ~= nil and kitslot ~= 0 then
                -- 1) every kit the player's gun has (added in the player's order, so the list matches)
                local missing = false
                for _, e in ipairs(klist) do
                    local vn = tonumber(e.v, 16)
                    if vn ~= nil and byhash[vn] == nil then
                        local pk = string.format("kit:%d:%s:%08x", inv, hex, vn)
                        local p = mods_pending[pk]
                        if p == nil then
                            p = { n = 0, next = 0.0 }
                            mods_pending[pk] = p
                        end
                        if p.n < 5 then
                            if mods_clock >= p.next then
                                p.n += 1
                                p.next = mods_clock + 1.0
                                local ok, res = add_part(inv, rec_guid(gun), kitslot, vn)
                                mods_note(l.m.id, hash, string.format("add kit 0x%08X ok=%s res=%s", vn, tostring(ok), tostring(res)))
                            end
                            missing = true
                        end
                    end
                end
                if missing then
                    pending = true
                else
                    -- 2) the same worn flags
                    local flipped = false
                    for _, e in ipairs(klist) do
                        local vn = tonumber(e.v, 16)
                        local child = if vn ~= nil then byhash[vn] else nil
                        if child ~= nil and is_worn(child) ~= (e.w == true) then
                            equip_part(inv, rec_guid(child), e.w == true)
                            mods_note(l.m.id, hash, string.format("kit 0x%08X %s", vn, if e.w then "equip" else "unequip"))
                            flipped = true
                        end
                    end
                    local sig = ""
                    for _, e in ipairs(klist) do
                        sig = sig .. tostring(e.v) .. (if e.w then "W" else "-") .. ","
                    end
                    local sigkey = "v:" .. hex
                    if flipped then
                        st.sigs[sigkey] = sig
                        after_sync(hash, true, true)
                    elseif st.sigs[sigkey] ~= sig then
                        st.sigs[sigkey] = sig
                        after_sync(hash, true, true)
                    end
                end
                -- 3) the fitted parts of each kit, by kit hash
                for _, e in ipairs(klist) do
                    local vn = tonumber(e.v, 16)
                    local child = if vn ~= nil then byhash[vn] else nil
                    if child ~= nil and e.p ~= nil then
                        local cparts: { [number]: number } = {}
                        for sl, it in pairs(e.p) do
                            local sn, inn = tonumber(sl, 16), tonumber(it, 16)
                            if sn ~= nil and inn ~= nil then
                                cparts[sn] = inn
                            end
                        end
                        if next(cparts) ~= nil then
                            local ver_guid = rec_guid(child)
                            local key = guid_key(ver_guid)
                            if not seen[key] then
                                seen[key] = true
                                local wantc: WornGun = { version = 0, parts = cparts }
                                local done, just = sync_version(l.m.id, inv, ver_guid, hash, wantc, st)
                                after_sync(hash, done, just)
                            end
                        end
                    end
                end
            end
        else
            local want = wants[hash]
            if want ~= nil then
                local matched = false
                for _, ver in item_children(inv, rec_guid(gun), 8) do
                    if is_worn(ver) and buffer.readu32(ver, 0x10) == want.version then
                        matched = true
                        local ver_guid = rec_guid(ver)
                        local key = guid_key(ver_guid)
                        if not seen[key] then
                            seen[key] = true
                            local done, just = sync_version(l.m.id, inv, ver_guid, hash, want, st)
                            after_sync(hash, done, just)
                        end
                    end
                end
                if not matched then
                    mods_note(l.m.id, hash, string.format("no worn version 0x%08X to match the player's", want.version))
                end
            end
        end
    end
    if snap_now ~= nil and snap_now.guns ~= nil then
        for _, hex in snap_now.guns do
            if not found_hex[hex] then
                local h = tonumber(hex, 16) or 0
                local okg, isgun = call("WEAPON::IS_WEAPON_A_GUN", "u32->b", h)
                if okg and isgun == true then
                    mods_note(l.m.id, h, "snapshot gun is not among the locker's guns")
                end
            end
        end
    end
    return pending
end

local function tick_weaponmods(dt: number)
    mods_clock += dt
    local me = player_ped()
    if me == nil then
        return
    end
    local wants: { [number]: WornGun }? = nil
    local wants_read = false
    for _, l in crew do
        if l.m.dog then continue end
        local ped = l.ped
        if ped ~= nil and exists(ped) and not is_dead(ped) then
            local st = mods_state[l.m.id]
            if st == nil then
                st = { at = 0.0, sigs = {}, dirty = {} }
                mods_state[l.m.id] = st
            end
            if mods_clock >= st.at then
                if not wants_read then
                    wants = player_gun_wants(me)
                    wants_read = true
                end
                if wants ~= nil then
                    local pending = sync_member(l, ped, wants)
                    st.at = mods_clock + (if pending then 0.6 else 3.0)
                else
                    st.at = mods_clock + 3.0
                end
            end
        end
    end
end

-- Rocco's hunger: decays over a real-world day (core.hunger_value). Warns once below 30,
-- stops him following at 0 (PetMenu's M_STAY: waits where he is, guards within 10 m), and
-- puts him back on follow after he is fed.
-- Rocco only gets hungry while he is out (summoned: called / on the way / with you);
-- at home, waiting or in hospital the timer is pinned and his hunger stays put.
local function dog_out(l: Live): boolean
    local p = l.phase
    return p == "called" or p == "spawning" or p == "coming" or p == "with_you"
end

local function tick_hunger(l: Live, dt: number)
    if not l.m.dog then
        return
    end
    local s = l.saved
    if dog_out(l) then
        l.hunger_out = true
        l.hunger = L.hunger_value(l)
        l.hunger_save_s = (l.hunger_save_s or 0) + dt
        if l.hunger_save_s >= 30 then
            l.hunger_save_s = 0
            L.hunger_set(l, l.hunger)
        end
    elseif l.hunger_out then
        l.hunger_out = false
        l.hunger = if type(l.hunger) == "number" then l.hunger else L.hunger_value(l)
        L.hunger_set(l, l.hunger)
    else
        s.hunger_at = now_s()
        l.hunger = if type(s.hunger) == "number" then s.hunger else 100
    end
    local v = l.hunger
    if v <= 0 then
        if not l.hunger_warned_zero then
            l.hunger_warned_zero = true
            L.Notice.show("洛可饿坏了，走不动了。拿点食物靠近喂他。", 6)
        end
        if not l.hunger_down then
            l.hunger_down = true
            local st = dog_state(l)
            st.mode = "stay"
            local ped = l.ped
            local me = player_ped()
            if ped ~= nil and exists(ped) and not is_dead(ped) and me ~= nil
                and (l.phase == "with_you" or l.phase == "coming") then
                dog_set_mode(l, ped, me, "stay", vise.time.clock())
                log("rocco hungry: staying")
            end
        end
        return
    end
    if v >= 30 then
        l.hunger_warned = nil
    end
    if l.hunger_down then
        l.hunger_down = false
        l.hunger_warned_zero = nil
        local st = dog_state(l)
        st.mode = "follow"
        local ped = l.ped
        local me = player_ped()
        if ped ~= nil and exists(ped) and not is_dead(ped) and me ~= nil
            and (l.phase == "with_you" or l.phase == "coming") then
            dog_set_mode(l, ped, me, "follow", vise.time.clock())
            log("rocco fed: following again")
        end
    elseif v < 30 and not l.hunger_warned then
        l.hunger_warned = true
        L.Notice.show("洛可饿了，记得喂他吃东西。", 5)
    end
end

local function tick_member(l: Live, dt: number)
    local phase = l.phase
    if phase == "hospital" then
        if now_s() >= l.saved.hospital_until then
            set_phase(l, "home")
        end
        return
    end
    if phase == "home" or phase == "spawning" or phase == "waiting" then
        return
    end
    if phase == "with_you" then
        l.paid = nil -- they came: no refund now
        l.bond_s = (l.bond_s or 0) + dt
        if l.bond_s >= L.BOND_TIME_S then
            l.bond_s -= L.BOND_TIME_S
            L.add_bond(l, 1, "time together")
        end
    end

    local me = player_ped()
    local my_pos = if me ~= nil then pos_of(me) else nil
    if me == nil or my_pos == nil then
        return
    end

    if phase == "called" then
        if l.model_hash ~= nil and not l.model_ready then
            local ok, loaded = call("STREAMING::HAS_MODEL_LOADED", "u64->b", l.model_hash)
            if ok and loaded == true then
                l.model_ready = true
                mark("model loaded")
            end
        end
        if on_mission() then
            L.refund_fee(l)
            set_phase(l, "home") -- the page says why; their fee goes back
            return
        end
        if screen_busy() then
            return
        end
        -- In a car: wait for it to stop, so they can walk up and get in.
        local car = VehicleHelpers.current_vehicle(me)
        if car ~= nil then
            local ok_s, speed = VehicleHelpers.get_speed_mps(car)
            if ok_s and speed < STOPPED_SPEED then
                l.stopped_s += dt
            else
                l.stopped_s = 0
            end
            if l.stopped_s < STOPPED_FOR_S then
                return
            end
        end
        l.wait_s -= dt
        if l.wait_s <= 0 then
            arrive(l)
        end
        return
    end

    -- From here on they're in the world.
    local ped = l.ped
    if ped == nil or not exists(ped) then
        despawn(l)
        set_phase(l, "home")
        return
    end
    if is_dead(ped) then
        to_hospital(l)
        return
    end
    Tough.heal(l, ped, dt)
    local their_pos = pos_of(ped)
    if their_pos == nil then
        return
    end
    local d = distance(my_pos, their_pos)

    if l.blip ~= nil and l.blip_moves then
        l.blip_s -= dt
        if l.blip_s <= 0 then
            l.blip_s = 0.2
            call("MAP::SET_BLIP_COORDS", "i32,v3->b", l.blip, their_pos.x, their_pos.y, their_pos.z)
        end
    end

    if phase == "leaving" then
        if (d > 5 and not on_screen(ped) and (L.away_from_hq(l) or distance(their_pos,{x=-339,y=1672,z=4}) < 24))
            or d > GONE_ALWAYS_M or (d > GONE_M and not on_screen(ped)) then
            despawn(l)
            set_phase(l, "home")
        end
        return
    end

    -- "coming" or "with_you"
    if phase == "coming" then
        l.diag_s -= dt
        if l.diag_s <= 0 then
            l.diag_s = 3.0
            local ok_v, visible = call("ENTITY::IS_ENTITY_VISIBLE", "h->b", ped)
            log(string.format("%s coming: %.0f m away at (%.0f, %.0f, %.0f), you at (%.0f, %.0f, %.0f), on screen %s, visible %s",
                l.m.id, d, their_pos.x, their_pos.y, their_pos.z, my_pos.x, my_pos.y, my_pos.z,
                tostring(on_screen(ped)), if ok_v then tostring(visible) else "?"))
        end
    end
    if on_mission() then
        send_off(l, "mission")
        return
    end
    if d > LEFT_BEHIND_M then
        send_off(l, "left behind")
        return
    end
    if phase == "coming" and d < WITH_YOU_M then
        set_phase(l, "with_you")
        vise.events.emit("crew.arrived", { id = l.m.id })
        log(l.m.id .. " is with you")
    end
    keep_walking_with_you(l, ped, me, dt)
end

-- The Crew page ---------------------------------------------------------------------------

-- The game keeps the world when you switch character: the members walking with you are still
-- there, but their buddy/group/follow task still names the character you left. Pair them again
-- with the one you are now (the 220 m left-behind rule stays as it is). Only the group and the
-- follow task are used for the new character: adding them to the new player's companion (buddy)
-- component on a switch left a stray companion marker on the map, out of the map.
local function repartner(ped: string, l: Live, old_me: string, me: string)
    if L.Drive ~= nil then
        L.Drive.cancel(l)
    end
    call("PED::REMOVE_PED_FROM_GROUP", "h->", ped)
    if l.m.dog then
        local st = l.dog_ride_state
        if st ~= nil and st.attached then
            dog_detach(ped)
        end
        if vise.native.handle_valid(old_me) and exists(old_me) then
            call("PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS", "h,h,b,b->", old_me, ped, false, false)
        end
        local group = ViseHelpers.get_ped_group_index(me)
        if group ~= nil then
            call("PED::SET_PED_AS_GROUP_MEMBER", "h,h->", ped, group)
        end
        L.guard_setup(ped, me, group)
        l.follow, l.partner_follow = true, true
        l.dog_ride_state = nil
        set_phase(l, "coming")
        log(string.format("%s switched with you (follow task, dog)", l.m.id))
        return
    end
    if vise.native.handle_valid(old_me) and exists(old_me) then
        call("PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS", "h,h,b,b->", old_me, ped, false, false)
        call("PED::_BUDDY_REMOVE_PED", "h,h->", ped, old_me)
    end
    local how = "follow task"
    local group = ViseHelpers.get_ped_group_index(me)
    if group ~= nil then
        ViseHelpers.set_ped_as_group_member(ped, group)
        local okm, ismem = call("PED::IS_PED_GROUP_MEMBER", "h,h,b->b", ped, group, false)
        if okm and ismem == true then
            ViseHelpers.set_ped_never_leaves_group(ped, true)
            how = "your group"
        end
    end
    l.follow = how == "follow task"
    l.partner_follow = start_partner_follow(ped, me)
    if l.follow then
        start_follow(ped, me)
    end
    set_phase(l, "coming")
    log(string.format("%s switched with you (%s)", l.m.id, how))
end

local function restore(reason: string)
    L.remove_talk()
    app.open, app.hold_back = false, false
    L.release_previews()
    -- Give the phone its own screen back now: there is no later tick to settle in.
    if scr.phase == "on" and scr.phone ~= nil and scr.original ~= nil and vise.native.handle_valid(scr.phone) then
        L.set_screen(scr.phone, scr.original)
    end
    L.free_target()
    if UI.is_open(L.page) then
        UI.close_all()
    end
    for _, l in crew do
        l.hqPending=false
        if l.phase ~= "hospital" then
            despawn(l)
            l.phase = "home"
        end
    end
    director:cleanup("delete")
    if reason ~= "restore_all" and L.tile_id ~= nil then
        pcall(GameUI.phone.remove, "app", L.tile_id)
        L.tile_id = nil
    end
end

vise.events.on("vise.mods.restore_all", function()
    L.Pickup.cancel("restore all")
    restore("restore_all")
    log("restore_all: crew sent away")
end)

vise.on_unload(function(reason: string)
    if Dev then
        Dev.unload()
    end
    Notice.clear()
    -- VISE keeps a picture until it's let go, even past a reload: an outfit
    -- picture still held here would otherwise take up picture memory for good.
    L.release_previews()
    -- A job in progress ends with the script (its blips and target go too).
    Jobs.finish("off")
    L.Pickup.unload()
    -- Niko's Contacts row goes with the script.
    local phone = type(vise.gameui) == "table" and (vise.gameui :: any).phone
    if type(phone) == "table" and type(phone.contact_clear) == "function" then
        pcall(phone.contact_clear)
    end
    if reason ~= "shutdown" then
        for _, l in crew do
            if l.wear_coll ~= nil then
                call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", l.wear_coll)
                l.wear_coll = nil
            end
            if l.wear_job ~= nil then
                call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", l.wear_job.coll)
                l.wear_job = nil
            end
        end
        restore(reason)
    end
end)

local refresh_s = 0.0

-- Hitch watch (temporary): real time between frames (the game's own dt is
-- capped, so it can't show a stall). From a call until 20 s after arrival,
-- a gap over 150 ms is logged with the last arrival step and how long ago.
local watch_s = 0.0
local last_work_ms = 0.0
local last_dir_ms = 0.0
local last_frame_ms: number? = nil
local mark_name = "none"
local mark_ms = 0.0
mark = function(name: string)
    mark_name = name
    mark_ms = vise.perf.now_ms()
    local wall = now_s()
    log(string.format("step: %s at %.0f ms (UTC %02d:%02d:%02d)", name, mark_ms,
        math.floor(wall / 3600) % 24, math.floor(wall / 60) % 60, math.floor(wall) % 60))
end
watch_frames = function(_dt: number)
    local now = vise.perf.now_ms()
    local gap = if last_frame_ms ~= nil then now - last_frame_ms else 0
    last_frame_ms = now
    local busy_phase: string? = nil
    for _, l in crew do
        if l.phase == "called" or l.phase == "spawning" or l.phase == "coming" then
            busy_phase = l.phase
            watch_s = 20.0
        end
    end
    if watch_s <= 0 then
        return
    end
    watch_s -= gap / 1000
    if gap > 150 then
        log(string.format("STALL %.0f ms (phase %s; %.0f ms after '%s'; crew work %.2f ms, spawner %.2f ms)",
            gap, busy_phase or "with you", now - mark_ms, mark_name, last_work_ms, last_dir_ms))
    end
end

local OUTFIT_TIMEOUT_S = 6.0

local function release_outfit_req(l: Live)
    if l.outfit_req ~= nil then
        call("MISC::_RELEASE_OUTFIT_REQUEST", "h->", l.outfit_req)
    end
    l.outfit_req, l.outfit_req_hash, l.outfit_req_s = nil, nil, nil
end

-- Starts loading an outfit for them; tick_outfit puts it on once it's in.
L.dress = function(l: Live, hash: number): boolean
    if l.ped == nil or not exists(l.ped) then
        return false
    end
    release_outfit_req(l)
    local okm, model = call("ENTITY::GET_ENTITY_MODEL", "h->u64", l.ped)
    if not okm or model == nil then
        return false
    end
    local ok, req = call("VISE::_REQUEST_MODEL_OUTFIT", "u64,u32->h", model, hash)
    if not ok or type(req) ~= "string" or req == NO_ENTITY_HANDLE then
        log(string.format("outfit 0x%08X refused for %s: %s", hash, l.m.id, tostring(req)))
        return false
    end
    l.outfit_req, l.outfit_req_hash, l.outfit_req_s = req, hash, 0
    return true
end

local function tick_outfit(l: Live, dt: number)
    if l.outfit_req == nil then
        return
    end
    if l.ped == nil or not exists(l.ped) then
        release_outfit_req(l)
        return
    end
    l.outfit_req_s = (l.outfit_req_s or 0) + dt
    local ok, loaded = call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", l.outfit_req)
    if ok and loaded == true then
        local oka, applied = call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", l.ped, l.outfit_req, false)
        log(string.format("outfit 0x%08X on %s after %.1f s: %s %s", l.outfit_req_hash or 0, l.m.id,
            l.outfit_req_s or 0, tostring(oka), tostring(applied)))
        release_outfit_req(l)
    elseif (l.outfit_req_s or 0) > OUTFIT_TIMEOUT_S then
        log(string.format("outfit 0x%08X for %s didn't load in %.0f s", l.outfit_req_hash or 0, l.m.id, OUTFIT_TIMEOUT_S))
        release_outfit_req(l)
    end
end

-- Gear a companion is given (saved.wear: slot -> "0x<state><kit>"): worn when they appear and
-- the player has that kind on, and mirrored on/off while the player wears or takes it off.
-- Only slots with a piece given change; armour comes with 150 armour, and 0 once taken off.
local Wear: any = {}
Wear.slots = { "glasses", "hat", "face", "armor", "top", "outer", "vest", "bottoms", "fullbody", "shoes", "socks", "gloves",
    "watch", "necklace", "headphones", "earring", "bracelet" }
Wear.slot_name = { glasses = "眼镜", hat = "帽子", face = "面巾", armor = "防弹衣", top = "上衣", outer = "外套", vest = "马甲", bottoms = "下装", fullbody = "连体衣", shoes = "鞋", socks = "袜子", gloves = "手套",
    watch = "手表", necklace = "项链", headphones = "耳机", earring = "耳饰", bracelet = "手链" }
Wear.slot_list = {
    { "glasses", "眼镜" },
    { "hat", "帽子" },
    { "face", "面巾" },
    { "armor", "防弹衣" },
    { "top", "上衣" },
    { "outer", "外套" },
    { "vest", "马甲" },
    { "bottoms", "下装" },
    { "fullbody", "连体衣" },
    { "shoes", "鞋" },
    { "socks", "袜子" },
    { "gloves", "手套" },
    { "watch", "手表" },
    { "necklace", "项链" },
    { "headphones", "耳机" },
    { "earring", "耳饰" },
    { "bracelet", "手链" },
}
-- Kit categories of 1.0.2.1, merged by what the game wears one at a time: tops (tshirts/tanktops/
-- basetops/shirts/sweatshirts/hoodies/bras/lingerie), outer (jackets/coats), vest, bottoms
-- (pants/shorts/skirts/undies), fullbody (dress/fullbody/swimsuit/costume/cycling), shoes
-- (shoes/boots), socks, gloves and the four accessory kinds.
Wear.cat_slot = {
    [0x05028601] = "top", [0x05DCC7A8] = "top", [0x0818A780] = "top", [0x0F8C1911] = "socks",
    [0x12E116B2] = "fullbody", [0x156C4292] = "top", [0x1B3E549C] = "top", [0x1C1DD8CE] = "glasses",
    [0x1D36A415] = "top", [0x1D4C528A] = "bottoms", [0x1D79B81C] = "hat", [0x1FA32872] = "fullbody",
    [0x20AAFA4D] = "fullbody", [0x2406AF37] = "face", [0x2530336D] = "top", [0x2CAA4535] = "top",
    [0x332E92D8] = "top", [0x34596CE1] = "top", [0x398A31B5] = "face", [0x3E3E663E] = "bottoms",
    [0x3F50F104] = "top", [0x485EE834] = "vest", [0x49C12CE0] = "bottoms", [0x52B16A2E] = "vest",
    [0x53D302D9] = "outer", [0x5519B61A] = "face", [0x58FED40C] = "vest", [0x596DBAB8] = "fullbody",
    [0x5E03C64B] = "fullbody", [0x6034E61E] = "socks", [0x67C09EC8] = "armor", [0x690FFEE0] = "top",
    [0x69BE105F] = "vest", [0x70D4BE6A] = "top", [0x7505EF42] = "face", [0x768BC00A] = "bottoms",
    [0x777EC6EF] = "shoes", [0x7B420F92] = "socks", [0x7C3C43E7] = "top", [0x8947A41C] = "gloves",
    [0x8BE5B104] = "top", [0x917311A8] = "bottoms", [0x98647411] = "fullbody", [0x9925C067] = "hat",
    [0x995B4F19] = "vest", [0x9DEBFCC2] = "outer", [0xA0E3AB7F] = "bottoms", [0xA997270C] = "top",
    [0xABDEF141] = "shoes", [0xAC641C9A] = "vest", [0xAC82AD6B] = "fullbody", [0xAD29236E] = "face",
    [0xAD664D61] = "outer", [0xAED56539] = "bottoms", [0xB094E700] = "top", [0xB26E035D] = "top",
    [0xB7174333] = "top", [0xB82D0DBA] = "outer", [0xB8F8D0AE] = "face", [0xBE054C73] = "glasses",
    [0xBF41715D] = "gloves", [0xBF718B3A] = "face", [0xC18815D6] = "top", [0xC4F25EB5] = "top",
    [0xC694E875] = "shoes", [0xC78A7E1B] = "bottoms", [0xC9A23663] = "bottoms", [0xCDC8E407] = "top",
    [0xD06BD5B2] = "face", [0xD0C4E8D3] = "top", [0xD2F55047] = "face", [0xD49A5421] = "glasses",
    [0xD61925EE] = "armor", [0xD7C6BADD] = "shoes", [0xDAB87ACE] = "bottoms", [0xDBF778A1] = "fullbody",
    [0xE067789F] = "fullbody", [0xE06D30CE] = "outer", [0xEABE0032] = "gloves", [0xECE2D351] = "outer",
    [0xF5D208E9] = "bottoms", [0xF6D4976D] = "fullbody", [0xF6DA9DB6] = "fullbody", [0xF861E7CA] = "shoes",
    [0xF8B760F6] = "top", [0xF8BB65BE] = "armor", [0xF9C3EB12] = "hat", [0xFC364CF7] = "bottoms",
    [0x7FE84E9E] = "watch", [0x5B72184A] = "watch", [0xFA35111F] = "watch",
    [0x284F1925] = "necklace", [0x357638EA] = "necklace", [0xC9789984] = "necklace",
    [0xBCC9A791] = "headphones", [0x29972BF5] = "headphones", [0xC721C2AB] = "headphones",
    [0x1B2AE76C] = "earring", [0x0F334493] = "earring", [0x4835F342] = "earring",
    [0xE42FA6F7] = "bracelet", [0x192E2C0B] = "bracelet",
    [0xAA762282] = "glasses", [0x4E347DC1] = "bottoms", [0x6EDE472E] = "bottoms", [0x121D2B2B] = "bottoms",
    [0x96B79275] = "top",
}
Wear.poll_s = 0.0
Wear.poll_err = nil :: string?
Wear.player_on = nil :: { [string]: boolean }?
Wear.NONE = "0x0000000000000000"
Wear.slot_order = { glasses = 1, hat = 2, face = 3, armor = 4, top = 5, outer = 6, vest = 7, bottoms = 8, fullbody = 9, shoes = 10, socks = 11, gloves = 12,
    watch = 13, necklace = 14, headphones = 15, earring = 16, bracelet = 17 }
Wear.who_l =
    "008eb657008ef27d00aa985400da247c00e06ebf00eb36e5011d5983011ebbef013384710139258401627bee01732501018d43c401a6168601c7428001e2019e0220b21f023ee41d0263cef902d135cb" ..
    "02dad88b032ee7fd034b989d0366d6ea037c98430383bb7803a335c503a5157403ce9cdb03e1df4b042099d8045cc76a047798fc04ba48f004d8060704f7db81051239f9055136c3056aadfa058d22f6" ..
    "0595ad5a05aaf38d063cb46b063f7dd9068c4c9906ac526e06cda1e606ce9b2706f3a32506fb5025070ce5d70711095307393e680767b679076e310807c25f9d07e3474a080c7449080c9f970862e299" ..
    "08bbecea08d808c1090033260963341709927bde0996581209add53209e45b8f0a01f6730a3f09940a9272300a9b9ec90aa403ff0ac2b5030b0192a20b451c210b5058230b59a7fd0b733d3e0b8df001" ..
    "0ba6b0130bb17d980c66d9740c6e1c090c774cdf0cb4dc5b0ced55cd0db1f7240db60faf0ded08910e3283640e7588130e8a9c300e99bf600ecebfac0ee34faa0f85c4680fb30fe70fdbd03b1016725b" ..
    "104f0b36106e5174107480881077e1991080942b10a46ad810b0d58b111bb2a011d90aa112218da4126abf6c129d5f2b12c0004512c90d32132aa2ac134b3b9813774e5e13788de5140b933b141147a2" ..
    "14309c00147077f414b2719f14f3220714fa3a011540269a154503dc1546d86b154842261553821f159a52de161fe7d116243bc61627434d164803691684794d169288e916a8246116d3dd7c16f57f7c" ..
    "17451fe9174f4dee1770ee5d178e531f17bb063b17dbe60217eb2cb017ec71af180ebc3c182546fc187c331418cd978d18d0d2f218f4a81f1942adb219508860199d550919c0bda919d7304d19f15707" ..
    "1a0e602d1a4c29781ad69cf51afa3f861b12ea0b1b63d7ed1b72fd101b79e8d71b8cfee01b90c4ab1b95f2671bc2bab21bf9ad091bf9d8081c121a931ccf08bd1cfc20f71d057a541d1aaa6b1d4a0e4a" ..
    "1d5039bb1d5192cc1d9e44581db460c51dbc24ac1ddbb1951e015dba1e35c3681e63a7ef1e8866041e8b042d1e9971231eb630961ec345b01f1c00e31f4130231f63e35f1f6a82111faaac0c1fbc98dd" ..
    "1feae2022015500f201ca7282021ce50204bab2f206ea7cb20786040209e959520ac92ea214769312165e15621679149219574e1222284ee223335d7227bf921228a1d97228ad49d2324eef22385115e" ..
    "23e8368b23f60cd123fd2eee240fdc5a243a54e4244052122442b906244dfc902474f25a249d1f2824aa250c24c0a1a024cc56b024d9bb1224dda094250779e3251fec5a253032742532f80b253e5c8a" ..
    "2561d313258122d12582964f2585b8f825ac7b5a25b04d6a25bac08b25dea5212624a70e2662c78926acdd6626c6f3e5275cf66327b7c5a527b839442819e732282511cc2837b2da283af39a2877dba9" ..
    "288d9fcd28cd25e228d0059428e6ea9728f3cfc12928c694295fd6ea299ac49429af054129c7452c29f12aa72a4ded612a91a8d52b1bd3112b21528b2b2a5e7a2b3932692b67c7b22b7f90ff2b98aae7" ..
    "2ba464b32bc065062bcc301b2bccc7b52beab3212beeb3a12c0127212c072dcd2c0e15272c18c2c92c653a692c868a972cb6e4272cbdc5d92cf677ca2cfde87e2d1e84d42d1f8ad62d366a6f2d840b8b" ..
    "2db3d2282dfa57762e253f6e2e3a27422e686add2ee664f42f146a8d2f393d642f70ee792f8608592f87aada2ff2680e2ffdd329301503e0306788ad30a9150630af5db5315c9c283160594431656aec" ..
    "317f783c318df29931a8199e31b3039231b9a43931c0176131c8df1031d5a7e231eaa8ba3245ed89324ecb8c3265f4b032733677337896db3385e91533b535e433c695c733e37b00341810e03421f55b" ..
    "345a5fc5349714e034d89b6034ec2ff734fcb44d35035d3035072046356dd6ec3586bd24365b44d5366752bc369e571036e85f4136f8c249371c0cc237326c3e3747deaf3765d6df376b7f3f378fa304" ..
    "3793fb4637a0844237b0647637c2c75438400a7838743191389b0473391ea471392934803938ac71395aede6397a030439ac33fe39e0fc2f3a388c3b3a5f16753aa107473acc24043afb10233affccc4" ..
    "3b0d2a0e3b2475203b3c8e1c3b3f74be3bd201353bd7493f3c1b1f993c34f3eb3c7515723cc685f53d17ffc63d35a9e83d3b81173d676b953d7feb1b3e4f39a93e552e343e5bf9563e9a52653ec38d8f" ..
    "3ef32e7d3f5507c13f79af763f9bf11c3fd9a92b408aeab140bf0c3540f542b04109c9d9410a292f41197e7b412d163b41c88ac541d225c84226ca6c4244b86a425db06d42606fb8428cefb142a26c33" ..
    "42d8773842d8992142fe94e84341f9ad4365f09f4376966a43bcf80b43d0bdef4451ffb444721ef4447c6f0e448a2acb449e192444adfacc450c22dd4526856c4544717c45a54e8645b8d96445bc1505" ..
    "45c3bb7145e381a0464577ae4651b55346e927ca46f7ed8247656280478f0b664793492647cbc3c047e6394048314b754837ad5b48ed1019490cc29c4947d1554949086f49646b4b49b004d449b92d9f" ..
    "4a0351194a075f584a1303a34a32f6d04a44d5324a682c734aea826d4b1c48274b22e7e74b3e6e9b4b4336f34c5414fe4c56adae4cd975624cdfa7e84d3b83464d4a44084d4b09df4d6818a94d784a6d" ..
    "4d8e2ab34dafc1c64dceeff54df48b494dff7c274e0ba5a84e0bcda14e3d85b14e434cb74e62e0fc4e880bb24edca34f4f490bf64f4a12464f5e249b4fd5cabd5046e6ac50724f1e508537bb50cf12bd" ..
    "50d7b98a50f4184251009d31510245ba51125bea5159b31751d612f9522cba69525bfc2f52763997528f323552b0905052b9900a52bad82852d86d76536c21f7539c9a6653ad361753c872da5463c2bf" ..
    "54763c5c54b8982754ba890754c57c1754db90a554e3b8b254f8458655001546551365395555e524555defa0555f5eb2555fbaa7556e986e55d75570565566aa565e666d566d9d6c567fa8525695b6b8" ..
    "56cecf5456d5aeb657091078572496a35727a1785768e64157a9c2e557cd8b52580978f95918c76e5941a17c5970049659a572b559bbda1959dd65a95a0172c85a0a22045a23474d5a5f98f25a666880" ..
    "5a6acbe25a86b1635a98b7545ab4c5275acb99c05b16a8155b5104a35b59348b5c1fa7085c80e2755c92cd065cc6a0145cd4209b5d27d5065d6a4f8c5d8591e75d97f5155dda37fc5df2cdca5e278d09" ..
    "5ea4eb835eb871515ee07ad35eeff9745f1195a95f4739be5f6728355f6b6a885f75d9185fad1b6c5fbe64135ff8b2d85ffd9afb601680f260740e836091bfd360bdcf9f6118e2fa617ad17b61dc3fea" ..
    "61f0e797620315f76227b4d36237b79c62d2e13b62f49fd36310b740631531516332bcbf633c252a634b5f5b6393b67464187fb3644087ce645515846487d1ed6491111f64ecfe9d6511cc32651f5f3f" ..
    "6539db4965540ede65c8609165efd84766155aac661c0d106627373d6692140d67192814672ba0696732b7ec67529cc3676c52cc67ba550a67ea713f67f501cc67fec4dc681493646845b4086851e279" ..
    "6897b24d68aae0d268ee619a693183086970846a6976bd8469e4c5b16a1199076a51115d6ab504ea6ab9230d6ac18ef16afe2bff6b04349f6b0ec1446b6971896b7cc48a6c1c06716c5af73f6c933d4f" ..
    "6cac4f356cc7f38b6ccd67716d1a35836d29b0886d3b06ac6d81d15d6de935236df76a126e0dc30e6e2a9db76e3733f46e3749806e425b346e9a26e96ec569aa6f6ef2be6ffaf0ae7010264d705f51a4" ..
    "708cb30a70c2d51371004ff07139fb387157c161715f6fd571fd6990722872d672314c98724f65c972879f57728dc19172a6b90272e4d70b73694289739b054673c480d173fd66aa741290d47425d2e6" ..
    "7473a9bf7496486e7524728f75c4820475ff14ea7641dda276a1f4b176d331dc772adda7777c2c02779c908877c74a6a77d5865b77eeec25780483ed78331986784dfa2c787bdc3d7884f21478ab5e5c" ..
    "78b5145f78e025f478f3340e797659da79cecb147a49a2cc7a6deab87a7f5a247a8203857a9577bb7aaf97d67aba16d07aed56f87b0f8c4a7b4b6daa7b5294e57b81bd217b9080c17ba5a3007bafd722" ..
    "7bd91a257bdcc9cb7bfeb2457c0f552b7c1e190c7c21d1947c29d1b67c2fe4b07c4cc1b17c665ee17c834a497cdae1547d68054e7d7eccee7d8094c97d8eeba17d92b7e07db5a7b57dc09ceb7dc78daf" ..
    "7ddfa3217e11cc527e24bd0e7e4c4de77e53a5f77e6c8ee97e95eb1b7eaf3c237ecc178f7ed8f4297f4bede47f6617847fb375c0801094c78018ed4380282e1080418c4380c75958810cddfd81227386" ..
    "815e5587818f14d48190efb981c39e1981c83bb781e6394e81e911fa823d061582c81a2482e6ef3183113a15833df1c1834ac17e835e0c5e83865e9283af591483b2b80383e2d60a8400703684054c40" ..
    "840f48ac8462752184807af7850e74b3854e5478855230c4855365a08595ca3785c10cd285cb7ec38609420186530f3686907e3f86afec1186bcbfb886d309e38705ac2c875340e58761da48876c20c0" ..
    "8770378f87c1259187f2dcbf8815f45488390d3d88458d0288485706887bdc2688a1d47e88c40eb988e482eb890001508907283989386e278968a662898d03b989ca59b28a18fa6c8a5344938a5fff5a" ..
    "8a84efe58a9335f68ae7a9b38b2803e48b3161ab8b3649f48b3738248b5928688b6b76998b8129228b8334ab8b9e2b518bad8d938baf51578bce02868c0141528c116f998c32e9b48c4cb9658c5f3bb3" ..
    "8d1af9858d2478da8d2fbcf58d5b76c88d5de8568d655b8f8da08c268da498168dfeb5f48e22beb88e4270398e55aae78e8728ce8e90803f8e967c998ea27e468ead57598ec98e168f23675e8f342ce9" ..
    "8f7ae9488fa8187b8fa946b48fc8b43f900e2e44916e7de6918af9f191a745c191e61f50921a1d5d924596859251ebb992d3d2bd9305fdd59319ea69938cdb4d93f2210d93f757909427155394a5a47a" ..
    "94a9815894bc036d94dc8fc694e68180950abea9951dd6b695aedf4195b4268a95b67846960dec7c9687d926968b298d969da23d96b69f1096ce0863972905d797345a1d973c3086977b169497885fb5" ..
    "9791975897b29bb997d1d07397e3270f97eee21c9802c36c981ddfbb9875be76989459d798a3197b98d147cd9903a28a991d5deb996c190f99a874159a006df99a1f432c9a5477e39a6b0f869a9a2656" ..
    "9b19354f9b3aa7149bbd51719bdb42349c0da76b9c3f71ec9c42da8a9c490a369c7afc349d080c679d0869fd9d359a2d9d8ddcd19d8f4b059ddd595f9e8a50fc9eb281559ebee37b9ed1cc669ed3195c" ..
    "9f022ee99f20292a9f35101f9f9374ac9f9df32ea0367d27a0b4c476a0bb721ba0cd7be2a0d3c73ca0eac6b2a0ff33f8a15c2189a15e8ae4a160f241a18a0ea5a19e6c8ca1beb279a1e59519a20a9626" ..
    "a23140d9a23f0e0ba245d86ba27bb336a2866c52a33189a1a3d061d4a3ea7caba3fa5c09a425130aa4543a8fa4a7c278a4e57279a534b207a548c7c2a58c1d15a5ac3cfba5c67fc0a60bce23a6779a8d" ..
    "a684aef6a695e5f7a6daf966a6e53acfa6edf990a7013327a707bd6ea71f1eb8a757c504a76826d5a76cb8aba86884d4a8b2d707a8bec6fea901b152a90dd138a9115bb2a9a944afa9abea0ba9b46385" ..
    "aa4393dcaa4567f1aa7b6eedaa9a3750ab052162ab29232bab389382ab51fb35ab8e0c0dabd158acabddba20abefd234ac3f730fac4ae783ac75d41aac9be75facab43ecacee29f6ad3c0caaad480381" ..
    "adbceac0adc24cf8ae31274eae6120f7ae9353e9aea8aef5af0960a2af1c80abaf27cfabafd3d04baff71fa3b005fdb0b0310297b0319c82b04c2d10b06a4339b0e525bab0e82355b13b33c4b193aeb1" ..
    "b1bf5ac7b1d0f5b1b20e9fb0b217020db22b5d81b274ea8bb28949e0b31b16deb32752a2b327f9e0b336b86ab348c562b382b1c5b3ba75f5b3d031dfb3ee0945b40c6455b41cfb79b49856c4b4ced8ed" ..
    "b5623f1ab57b5a6cb5efd5b1b5f0dc80b613d9aab614f943b6420735b67dea2cb6ba92d3b6d766d7b718d91bb74a17a3b762e022b82d9c7db83f4883b84e6d13b86a021fb86a3e72b96f5915b9ae7279" ..
    "b9d0a892ba020f3fba12cbeeba2f08f1ba7d5449ba8a6a0ebad170d1bb3342acbb461ffebb523b33bb637e12bb7cae5bbb8bc8aebbef3cc5bc56a0a0bcc0abb3bcd3aa44bd120a32bd1cca53bd5cd82e" ..
    "bd9bfc41bda42a9fbea4c8d1bee5f599bf0ee24dbf692144bf81e2e5c0a6f1ecc0af643dc0def5cbc0df2e14c0e61050c1778c7ec19824e1c1ad6678c22e80f5c2515adac28ba9a8c2aee7c2c2be864d" ..
    "c2cd0eb3c30fdf1bc32c10d5c3377285c33e0785c36e632cc3a087dcc3b33db2c3c3af5bc3eb6cfbc3f9bbd6c40c8399c45267d7c4d5737cc5240d76c52f1a50c5d5c78cc64dc3fdc6679786c67386f1" ..
    "c68c5e66c6c8095cc7008a77c781ea51c7917e72c7c09526c7c4eb4bc7e5ff5cc7ffb6a3c80deeacc80f00cbc8306aeec83cacb1c8472009c87c3a47c87c7d4cc87f9baac8e155f7c91a42b5c9441e43" ..
    "c9667db6c9b17b00c9db2102ca04ec0eca16c860ca1e3d2dca65e545ca8a2779ca9c200bcb099454cba51525cbbd77bbcbc49eb2cbe5ac5ecc4bf060cc4c41a7cce4d608cd0d822ccd1606e4cd418e98" ..
    "cd456c21cd71cb0dcdaa0aaecddfc841cdfc1171ce38ac7fce4e989cce4f518fce54d6f0ce588e11ceac2d03ceb57d03cec146d1cf20ca53cf232f91cf2a4ef1cf6e4eb2cf91278dcf982000cfc541a6" ..
    "d00cfecad074b8f6d0c60d9ed0e80102d104f223d17e3a94d17e4eb4d19134d7d1b059aad1ed18a9d220d673d222a6d4d2240e19d22e35abd23fb8bbd24b93e6d2970b64d2d10bb9d2d5481cd2e1c774" ..
    "d312202ed3233cf5d35a8925d37f096ad39a8edcd3a6f89bd3b3b812d3b71c60d3f21e17d42e5dddd4a25566d4a9fb64d4abd12bd4e933b9d4ffd87fd5102b29d5351b04d565a90cd59310a4d59d86ae" ..
    "d5c22704d5ce9fe1d5e0af6bd5fff6bfd64ed341d65e5a15d6a68c25d6c229fad7099130d70d80d1d7476291d76cf918d789baced7af164bd7e4213ad7f92168d8001d93d83caf95d84ec107d888d9bb" ..
    "d88c531cd8a1ad0fd8a59be4d8d033abd8d0ab2ad8e3dab8d94b7f92d9536343d9540e9cda69bf8ada7f0d1eda92f3d7dac1c4fedad619dddae4e64adae69af9daf6ac13db01e489db0a3d3ddb670846" ..
    "dbb8f304dc3247aedc3f3dc2dc56d04adc6147abdc83b231dc8a1089dc93db37dd11ce7bdd5e94a1dd6d4ef2df190fc4df4070b2df5269a6df709aa2df785383df8dae75dfac8ae9dfc6b69fdffbbcc7" ..
    "e0101fc0e0282686e044705ee0723ce3e07ed10be088ad64e0e0ab92e1390f0de16256afe185bf47e1881f42e1f5e620e23a40bee23c5c85e24dd101e25abae8e2b532fde2b6d722e31707b1e3369686" ..
    "e39cfebae3c03e42e3f0b72fe460c7dde461df72e4b4eabbe4e0ac2de4e6ec3fe4f45301e4ff680de54125f5e54f9bece5569274e5732c86e59d2daae5c0485be6174849e6205369e6aeee84e6bb01a8" ..
    "e6e13a7ae6e379e8e7055eb5e707e756e7097c92e742ee9be75209b5e7723979e784a35ee7d8da2ee81453d2e81d4700e832a1b2e83bf508e89c5f5fe8c0f3afe920dc0be92280cae971e30fe9903e41" ..
    "e9fc5726ea01734bea646920ea653bb7ea92ed21eaa61613eab7618eeac21500eb02335aeb09bc87eb28698feb4a5c39eb5f1085eb6051b8eb9b07d6ebbac146ebd2b7d5ec27a5ecec4c9280ec767f0a" ..
    "ec90aa99eca2e192eca38558ecac6fceecf5262fed16ebe2ed458aeaed56ba4ded590e98ed64ad7fed6b51e8eda64cbeedb94a31edbb4cecedbd3931edc7b304ee2ca284eecf8b97ef50c229ef525f74" ..
    "efdd8fbdf03f7129f07cd72cf08fdefaf0a1d77af0b04300f0e27c75f0ec9058f183cfbff19c7346f1bb0cc4f1c856bdf1e96213f21b6352f2a9dc15f31f7a17f35708c9f3c2282ef3d6736bf41cffd6" ..
    "f4591690f45ee009f4bc19fcf5231e70f53b2587f577bb08f59aa08cf5b2fcb4f5d31a3ff5d52f60f5db24bef5ecfa00f5f852ddf655a72ff68da49ff6907344f6953210f72c361ff75b3a0df766468a" ..
    "f7911cc8f800af82f85b6d00f85ced51f8a5eb55f8e57c47f8eae5faf91368ecf92f9309f987925ff98d132ffa01d66ffa5941a6fa77580bfab32f2dfaeb0090fb1d6598fb25e303fb4e2551fb963d4c" ..
    "fbc14c6efbfee65efc34f939fc5ffe64fc7c62c9fd5c7893fdce7ad1fe46ac8efe59f3f4fec773c5fee273f7fee2a9d6ff1d7a39ff3bcc08ff7b17bcff8da869ff90f365"
Wear.who_j =
    "0008a1ae0051bc8c00cf3d69014002380186221c0211d64c02202800022987c7024fa33c026c654302c11ce803205cdb033b84800343719703e5a476042fc61b04aadddd0560fd49058c8f6905bbf12e" ..
    "05ca370e05ce7a16063f058e0691474e06b90f1306c0c6d006d645b606e4c8380799902d0809993a082967b1088192ed08d0e1f608d7fe0308e4b12c0908afb809b1f48109c6db230a2333190a42a156" ..
    "0a6bf24b0a6dd6780a7953ee0a7a4c110a9eb1940aa9f1b20b1bce4d0b7408010b83a3f00c2bc9260c2f23d30c6bc76f0ccdf7170cce72ab0cf831560d0b2a1a0d3cb18a0d755b1c0d778a040d7bed20" ..
    "0da64a050dc216ea0e0d04490e4ce3c30e70f4fd0eb4140c0ed296180ed512190ef649320f1baa960f4a27470f4cc9f40f7d70250f9d621f0fca168410a729e210ba3094111b203f114ef9381151bf69" ..
    "1157a267115cf66711873f7711a534af11c1b7c511eb277e124bbc01127dde2e12ca58ed137f6f9a1476347c14bdba8d14d3075a14e7d4cd14f5b87414f7633d151ea25d153a382715e3fbda166cc942" ..
    "166dc98616f9c03a17334d0317eee6fa18151ea31818b66f1834216018350895183ffc971875cdfb1881174218a076ca1915b21619a2627519df6e2d1a1edd1c1a403da71a4cbff01aabc3e01ada87a2" ..
    "1b36978a1b3b55d91b91c4d61bfc1cff1c23f4121c90f1371d213be71d3a32e71d93cc561d9401f91decacf21dedadec1e3379551ea20d9c1f1e3ca31f2684951f3db3351f3ffeb11f45ce8f1f69b4a3" ..
    "1f6d5dea2037f9f420603c9120836c1520a0deca20e1092b20e529f920fdc5ff210438f821b4c86b21d291f821d8cc4521e7ad2921f6098422795b4b229c39a722e2568e231cf814239be3cc23c0cdbf" ..
    "23cc5454243b7347245e37352468b0c7248bfc7024b8a21325233bfe252e869b257cc9f8258b784e259a2d0525d5d99725e56a67264f94302693040f26c924782722f943275acfaf278f446527d19fc1" ..
    "27e1447c2815cfe3281621fb285679db286220a92995741629adcb7b29ca12e22a05431f2a37402b2b06e9f32b9563892bca64922bce640e2bdb91912be6afc32c4957b32c6a9ba72c7b6d382d0167b5" ..
    "2d21146d2d6cf66e2e3324032e6e0a662e8f4e372e954ba32ecbe6be2ed4a07b2ee206ee2f026d242f3c502c2f4017a82f42edaa2f6a64b62f92b95f2fb3a6382fc042912fd6e3fd2ff8fff73001ee8c" ..
    "304a5503304b0c0f30512d97307081a330daed45310a1c543174734531757e3931bd6365321aa4ad321f075832372b4b3240d8423266b406327fa53032badbc032c1cdb23317f41b3320197433ae83cd" ..
    "33b8ad0933ba6db233e084d033e696893407bc523436e09a34428aa734719f9f34c437db34cc5ba93554529d35ad9c5435c4146635c46b4035c9b1dc362fd96e3637fdd436875e0636f9469437979ff0" ..
    "37bb6f32386c5e27386cad17386eb6c43874b7f7388f96dd38b3064e3922492a39f5287339fef31e3a24d03b3a2ea7b93a4ef57c3a8aaeef3b1182de3b48e5a63b4db0c63b52bc2e3b8789513bc7bc9c" ..
    "3c30b7cc3ca005183ce7f01a3d05485d3d3b3d5a3d4be20e3e535ecb3e5b383a3e985e4d3ecf2f6c3ed7ec283ef743773ef8012c3f1e74143f303c493f410e853f4cb8d93f90104a3ff8bcdf40038dbd" ..
    "40950ac340a1347640a5508340e1eeb4410c2b4241258b75412b3b5e41b4fbdc41f8cac24215264c42a3553642a8120a43247b02432f8d3643420234436606b6439808f043d9c34143e838c94444fac0" ..
    "446da60c4476c8c8448fcffc44977cef44c0c9b244f21c2e4508d45d4518f2604539ea1f459978a5460204764636b7cd467c46a1468e500c46b047a046bbd13d46cefaec46f84a764757456a475afcce" ..
    "476da3c3477948cc4780554947b41af747f27cf347f6f7e2480485a148508c064874a52a488790c648a1616048fc81114914fb384936a023494fafae4960d90949d5322e4a2d13584a46c7c14a4c9454" ..
    "4a78036c4a80b5db4ab20b334b29df274b7e9f904c299f494c3e5c804c5a3d1a4c5e2afe4cde554c4d2da0004de8a2c74dfc55464e57ba3f4e68a0014e907d034ee1300c4f02560d4f39c8784fc3e9d3" ..
    "4fdb59cf4fe62ba45054794a50631714507530ed5081184e50f04c46516d93f75173dd12517a783451a9c1be51b0d59151c069c951e161ab522b554f5287e0d952c41b2b52d292b3531556eb5353cfd1" ..
    "5356c6b253d7380e543b1db85446f75f5459e81e54eb05c054f5b27e55202a2a553b645055489785557fb7b9559de1f755c9d86056606cef5669e5db566db91d56a86d2b5707bef0570e59da572082d2" ..
    "572e507e578d72e057a79a9a57cdba0e58015ebe5842303f5842515e588726dd589e9cce58cce18158ebb0d558fdf22c590d2dca59119de3591711d95922eecb5933376f594d7b7a59cc8dd25a38f743" ..
    "5ae853585af1f65f5af8c2d65b76ce565b9b62405bf895a45c0567d45c33deb05c4ef1eb5d1a200e5dc83a9b5dcc8baa5dded85f5e0efb275e3349455e662da05eb98caf5efe8de55f02af5b5f6e710c" ..
    "5f7f85365fe979fd600b2b42603a7ae26042df356068dd7b606e6e37607cf1f2608a5f9860d0a18360da357860dec0236135eb45614a7a586195ef98620c3dec62258810629b7d3f629d301662ae0a73" ..
    "62d46413630a3308635f267563a017a063d5d0d5641e50cf645234286452bff16492db6064c3dc1764c7565964d617b964dd5a9b64f1c9cd65271a3d65578d9e659ceb3e65d86dd265dfe328660fd204" ..
    "665284bd6684af7166a18cad66c9f3dc6735036867be753a67c03bee67d9cb18681774946829dd0d683e9b0a683ea5c5684cddeb685b655e6874dc7869652a2769a0931f69b9934d6a0ef0c76a4fcd11" ..
    "6a658c146b0c3d1a6b9ee2d96bcb56a16be78b026c028f246c5488726d2ef7e56db097e66dc169386dcb9fcf6dd221db6dda00e06df8cfe76e04d3556e5e2c0a6e728da96e7f7bae6ec63d376f30c457" ..
    "6f3811cb6f407b226f5045b86fa72e9870254e6670734e9170a2c3a570a8f86570b0e0a170b3d73670bbc12e70e89f9d711ebc427169e1ff71a6b15a723ff14a727044c2732d78ea734b85f8735ad275" ..
    "736348f27386601b7394658e73aa7ba57409edf874522eeb74c337f074fb30d675142ded753d0b3875579cde75835758758b2de7759f746876017954761e546a7641dbfb76ba5e9076d371b176f4540d" ..
    "778d2732778e9a9977acf7ec77e9bfc277f9610e78c86a0278f47ea27972422e79eeebd379fed6397a3f6fe37ac802097ae331ad7b8e374a7ba2cea27beb37b47c0437e27c4a60be7c5a29a77c5b810f" ..
    "7c847a2b7cfbefc67d0648767d1487827d39ab347d581cd17d5954eb7d7c408f7d9272137d943a927dcfb6c37dd7e2c77de114997e50cbdd7e5eead97e9bb9017eac439f7ed040717f18c3487f6e9b4c" ..
    "7f78bcdd7f99a45f7faa11a17fb67e6a8028edfc8043ca76806467878073e6dd80d70adb8130866b814c137c81a1656e81e072d8820c42048211522f8214c3f78243f04782c42254831a386383707eff" ..
    "83a994a483d4f3fb840c8c508459f6c884cde3a084ee7e8b85bb6b5885cde78585ef3e09861b3dd186a0445f86a2df1386bad45587018711873d47a28788afd2878ec14887ddef72882c729488da602e" ..
    "88f0365988f2a244899d52a889a1391789cf715189e3db5f8a3f05998a5bfaf68a74326f8a8c020b8ae423218aef46d18afe06f68b2cb87a8b4e776f8b6e84f88b968e788babf0628bb119a88bb5b042" ..
    "8bce12e08bf724a78c0ecb758c27d1568c73a9e88cd5d9158ce4e0108cfeda238d415a608d67a5ae8d8553068d88af918da048b58dec41958e52bb0f8e63dee78e75888e8ea892158ed95de08f1f172d" ..
    "8f35d9808f35e4028f51ed0d8f771e198fc917c190000c51900c1f579050da7a9068e496909909299105e4dc9109a50f9130b478913e416b9146ab1f916767e59177303f91e08f7591e0d92f9220d0a2" ..
    "9240483e929dad9392ee591f9319f3ea9362e24893ed5ec694af362c94d4ba759519b99295434b47955f61aa95955ccb95edc8a3960ae56296178be596a5c18f96bcbc6a96ca337c975b8fd297b01ecf" ..
    "97b1de9b97c1f723981906ce9853e9de98560e29986062eb98aaf8f198f34eb299170d209930a35b993b558f9982ff2f99874f5f9998019999b93ecb99eff3499aeba3f29af1413b9b155a8f9b1e2d87" ..
    "9b56fd8d9c4880c99c9095809c9230169cbd9bb69d286d839d58b3a09d60b3329d6273eb9d75c1c19dc5e49b9deea82e9e1c09ea9e2f73199e43009e9e44bbc89e4549439eeace349f01c6999f06f7e6" ..
    "9f2b55c29f53559e9f58fe8f9f697ef89f6fbf979fc02b239fc7f78ba01e4c13a0bb0395a0c081aea0ee4a34a11033d6a1183a5fa17a453aa1cad9e1a1d686e0a20f338da3201269a322d711a363d2c6" ..
    "a36be5c6a39c3beaa3e4afc0a431652ea43baefca482045fa483e5cfa4cf18e7a50c4163a55aa8bba5eaa271a60049e7a60159eca66d06e4a686d402a6f343b8a6fb1d31a704f122a714aba6a7a8387d" ..
    "a7d98dcba81036b8a86bf822a8cb0881a8cd0d66a9de8703a9efb61aaa2e5d6aaa3d323faa41def9aa791c1dab349e08ab749652ab96d66cabc18b9cac5855f5ac9d3dc1acaed6bdacbb6284acbc3814" ..
    "acbf5c35ace9ce5dacec60efad8ba80eadae6bbbae080664ae266ad3ae609731ae615fe9ae6e6572aea1ff64aeb49580aeb810c7aec558f3aee56e48aeed4cf1af0a01d1af6467f1af70107cafec22c6" ..
    "b01b97a8b02c20c2b06082e9b06e17eeb086d0a4b08b8b4bb0a1edfcb0b330afb0bab3f2b0c39babb17d49fbb244e386b2722511b27298ffb2c8256db2fbd7adb3187c7cb355dedab3721c17b39bc53d" ..
    "b3d7869db40cd010b42c79c3b540b9bcb54b30f4b5eedcd7b6262a64b6de39e5b719768ab735a898b74d29bdb7511f98b825f7b9b895d246b8a4248eb8b782d5b8c5b8b6b8d6c42aba043ba7ba1d2d8a" ..
    "ba48ab7cba4cfb8eba5b341fbaa06fdcbab6f894bad1b72dbb0dc309bb0e12e3bb5ae258bbc98a9ebc0f2a4cbc66cfb1bc71ad83bc75e802bc87e4cebcb21c84bccce68cbd16349cbd4df054bd62256e" ..
    "bd9d85b0bdfd1079be01b627be110804be3372b3be4a0197be93ffdebeab6457bed5c9d4beec3933bef6c137bf293a33bf66b203bf94d965c00a5ff5c0159bb9c019b5a0c04b24aac06d0400c07212fa" ..
    "c0883152c0d193ebc0e623f4c0eac5b3c0ed168fc1e90b3fc2087f54c24fbeb7c287d458c28b7e26c30adf25c332a2bdc3b8786ac3cc5b3bc44f43f9c45c17cdc46f2c9bc4b12183c4e9c9f8c5995e5f" ..
    "c5d05a09c5f64c56c609ab01c6928412c6d127e8c73699c1c87b2d07c94a8a45c9970566c9bf0b89c9ddcb2cca966c14caa4b869caca76afcadb52c9cb468507cb5314accb9de185cbc643efcc0ed340" ..
    "cc330494cc3f2187cc803476cc915034cc94550ecca1dbf9cd353a86cd46f4c9cdb00a12ce72ae4bce737f21ceaf2f74cf0aa21acf822149d064acabd0986d59d0a3e2e9d12f9c6cd17e27ffd1839400" ..
    "d1a88339d209675cd22eb460d22f6a94d2378a67d2b3e37fd2ba9108d320d998d39bb5c1d3c72d71d3d076e9d43f4b5ad44b50eed4d7ea19d54afdc2d5593efad5e007c4d637e7cad673ee71d6fdb0b1" ..
    "d71652acd74b96c7d787d2c8d7c83d79d7caa1cdd7e126afd86f6dced8dd95a6d8f19181d94cb09fd9dae922da233d76da2b891cda4980bfdab21d5bdace9eaddbc1afb1dc079929dc60c336dc70a1f1" ..
    "dc95739adca0f654dcf17b80dd10f442dd444beedd9e98eeddc86addde09825dde0cc522de6746eedea658c2dec97a83deee9478df24c08edf5ca0f3df9adbfcdfc0035ddfc59cffdff47c04dffb9d73" ..
    "e03a316de055d3cee063e588e0bd1f7fe0c64535e159569de1e565f2e25e5d92e2690a5ce3625100e3908e4be3b001cfe3e1ff3ce3f8c1fee46f7c35e46fdd94e48fd922e57b4e08e5b653c3e5bf859b" ..
    "e5d9cfbce630ca6be64eef79e662b919e6c30db8e733a197e74cc9dce7847a6be7d495e2e7e65821e8338d79e83b098fe84696dee854953de891b760e929a20be9afbb8fe9bdc30de9eb4c04e9fbd290" ..
    "ea0310b8ea679c6cea6ca759eac40c41eae0b372eb346edfeb404d6deb6657c7eb882888eb8b177feba27835ec032432ec4fd9eaecae0cb1ecb0cb99ecb63007ecbff646ecdc9233ece3eb2ded1c2082" ..
    "ed802095ed843525edc5ff44edd918f6edf4ab35edfe3970ee324574ee32f11aee5c9012ee9fe66feeb31f03eed088b0efa389f0efcfaed9f02bf92df03ef4fcf06dc5bff0dbfd2df1676513f16e518e" ..
    "f1a9f6b2f1b3b1d3f1f4a7c6f2038834f207aa60f2180bbef232ad1bf258974bf260240ff2ba5e62f2bc732cf30e2038f3189102f31e0d49f327ef58f32d1fa9f344ac13f34a664df3922468f3c18693" ..
    "f3c33af1f40d9395f451cbb9f454bfe1f46e8c9df47ba101f49307c3f4aff404f53a8c12f58dd995f5a52e93f5ca14c3f5e1ae96f5ed0224f5eec33cf5f369f0f622a7d4f661a732f678b73af6d78e6f" ..
    "f73804c9f767b83df81cf70ef820770bf8511dd0f879328ff921a8fcf927f34af9320839f9dc2bcefa5e8704fa64e67efa7795e7fa7c816bfa813907fab4ec5afaea3606fb30238efb36335bfb5f68f6" ..
    "fbc0227efbc65500fbd65fdcfc1455a4fc570c94fc5813fffca9407cfcd5a28afd0f8001fd0fa52efd416bdafd6f70ecfd894a4cfd8e278afda37374fe5ce4affed108bcfee3c0acfeebaf5aff131537" ..
    "ff263eb5ff3009f0ffbeee93"

-- Which protagonist a kit belongs to from the gta6map.io wardrobe data (2026-12-21, zh-CN):
-- "l" Lucia only, "j" Jason only. Shared ("jl") and unlisted kits stay available to both.
Wear.who_sets = nil
function Wear.kit_who(kit: number): string?
    local s = Wear.who_sets
    if s == nil then
        s = { l = {}, j = {} }
        for _, def in { { "l", Wear.who_l }, { "j", Wear.who_j } } do
            local packed: string = def[2]
            for i = 1, #packed, 8 do
                local h = tonumber(string.sub(packed, i, i + 7), 16)
                if h ~= nil then
                    s[def[1]][h] = true
                end
            end
        end
        Wear.who_sets = s
    end
    if s.l[kit] then
        return "l"
    end
    if s.j[kit] then
        return "j"
    end
    return nil
end
Wear.names = {} :: { [number]: string }
Wear.name_type = {} :: { [number]: number }
Wear.colors = {} :: { [number]: string }
Wear.glyphs = nil :: { [number]: boolean }?
Wear.names_logged = false
Wear.name_said = {} :: { [number]: boolean }
Wear.kit_item = {} :: { [number]: number }
Wear.owned_cache = nil :: { any }?
Wear.owned_want = "jason"
Wear.face_state = "off"
Wear.states = nil :: { [number]: { string } }?
Wear.states_dirty = false
Wear.owned_at = 0.0
Wear.owned_said = nil :: string?
Wear.diag_said = nil :: string?
Wear.compared = true
Wear.diag_queue = {} :: { string }

function Wear.cat(kit: number): number
    local ok, cat = call("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
    if ok and type(cat) == "number" then
        return bit32.band(cat, 0xFFFFFFFF)
    end
    return 0
end

-- The items of a collection as { item = "0x<state><kit>", kit = <low 32 bits> }.
function Wear.list(coll: number): ({ { item: string, kit: number } }?)
    local out: { { item: string, kit: number } } = {}
    for i = 0, 255 do
        local ok, item = call("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", coll, i)
        if not ok then
            return nil
        end
        if item == nil or item == Wear.NONE or item == "0X0000000000000000" or tonumber(item) == 0 then
            break
        end
        if type(item) ~= "string" then
            return nil
        end
        local kh = string.match(item, "^0[xX]%x%x%x%x%x%x%x%x(%x%x%x%x%x%x%x%x)$")
        out[#out + 1] = { item = item, kit = if kh ~= nil then (tonumber(kh, 16) or 0) else 0 }
    end
    return out
end

-- The ped's current look copied into a fresh collection, with its items listed (the caller releases).
function Wear.copy(ped: string): (number?, { { item: string, kit: number } }?, string?)
    local ok_req, coll = call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if not ok_req or type(coll) ~= "number" or (coll % 65536) == 65535 then
        return nil, nil, "no collection: " .. tostring(coll)
    end
    local ok_cp, copied = call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, coll)
    if not ok_cp or copied ~= true then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
        return nil, nil, "copy failed: " .. tostring(copied)
    end
    local list = Wear.list(coll)
    if list == nil then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
        return nil, nil, "could not list look"
    end
    return coll, list, nil
end

-- Which of the four kinds a ped wears right now: slot -> "0x<state><kit>" (first item of that kind).
function Wear.scan(ped: string): ({ [string]: string }?, string?)
    local coll, list, err = Wear.copy(ped)
    if coll == nil or list == nil then
        return nil, err
    end
    call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
    local out: { [string]: string } = {}
    for _, it in list do
        local slot = Wear.cat_slot[Wear.cat(it.kit)]
        if slot ~= nil and out[slot] == nil then
            out[slot] = it.item
        end
    end
    return out, nil
end

-- The game's words for a text label hash, or nil.
function Wear.text_label(hash: number): string?
    if hash == 0 then
        return nil
    end
    local buf = buffer.create(256)
    local ok, n = call("VISE::_GET_TEXT_LABEL", "u32,buf,i32->i32", hash, buf, 255)
    if not ok or type(n) ~= "number" or n <= 0 then
        return nil
    end
    local text = buffer.readstring(buf, 0, math.min(n, 255))
    text = string.gsub(text, "%z+$", "")
    if text == "" then
        return nil
    end
    return text
end

-- A text of the item's UI labels of the given type (a label hash, or nil).
function Wear.label_of(hash: number, want: number): string?
    local okn, ntypes = call("ITEMDATABASE::_ITEMDATABASE_LOCALIZATION_GET_NUM_LABEL_TYPES", "u32,i32->u32", hash, 0)
    if not (okn and type(ntypes) == "number" and ntypes > 0 and ntypes <= 16) then
        return nil
    end
    for i = 0, ntypes - 1 do
        local okt, ty = call("ITEMDATABASE::_ITEMDATABASE_LOCALIZATION_GET_TYPE", "u32,i32,i32->i32", hash, i, 0)
        if okt and type(ty) == "number" and bit32.band(ty, 0xFFFFFFFF) == want then
            for _, pick in { want, i } do
                local okv, nv = call("ITEMDATABASE::_ITEMDATABASE_LOCALIZATION_GET_NUM_VALUES",
                    "u32,i32,i32->u32", hash, pick, 0)
                if okv and type(nv) == "number" and nv > 0 then
                    local okg, v = call("ITEMDATABASE::_ITEMDATABASE_LOCALIZATION_GET_VALUE",
                        "u32,i32,u32,i32->i32", hash, pick, 0, 0)
                    if okg and type(v) == "number" then
                        local h = bit32.band(v, 0xFFFFFFFF)
                        local txt = if h ~= 0 then Wear.text_label(h) else nil
                        if txt ~= nil then
                            return txt
                        end
                    end
                end
            end
        end
    end
    return nil
end

-- A UI label that is only a prompt or markup rather than a piece's name, e.g.
-- "颜色 1/2 · ~INPUT_FRONTEND_SOCIAL_CLUB~" (Novelty Mask 4 in 1.0.2.1).
function Wear.bad_label(text: string): boolean
    if string.find(text, "~", 1, true) ~= nil then
        return true
    end
    if string.find(text, "INPUT_", 1, true) ~= nil then
        return true
    end
    if string.find(text, "?", 1, true) ~= nil then
        return true
    end
    if string.match(text, "^%s*颜色%s*%d+%s*/%s*%d+") ~= nil then
        return true
    end
    return false
end

-- The item's display name from the item database's UI labels, cached (nil when it has none).
function Wear.item_name(hash: number): string?
    local hit = Wear.names[hash]
    if hit ~= nil then
        return if hit ~= "" then hit else nil
    end
    local text: string? = nil
    -- clothing carries its colour under 0x73186832 and its name under 0x00DCA6E6 / 0x1E32A1BB
    for _, ty in { 0x00DCA6E6, 0x1E32A1BB, 0x73186832 } do
        local got = Wear.label_of(hash, ty)
        if got ~= nil and not Wear.bad_label(got) then
            text = got
            Wear.name_type[hash] = ty
            break
        end
    end
    if text == nil and not Wear.name_said[hash] then
        Wear.name_said[hash] = true
        log(string.format("wear name: 0x%08X has none", hash))
    end
    Wear.names[hash] = text or ""
    return text
end

-- The colour/style suffix the game gives the item next to its name (e.g. "抽象砖块").
function Wear.item_color(hash: number): string?
    local hit = Wear.colors[hash]
    if hit ~= nil then
        return if hit ~= "" then hit else nil
    end
    local name = Wear.item_name(hash)
    local nt = Wear.name_type[hash]
    local text: string? = nil
    for _, ty in { 0x73186832, 0x1E32A1BB, 0x00DCA6E6 } do
        if ty ~= nt then
            local got = Wear.label_of(hash, ty)
            if got ~= nil and got ~= name and not Wear.bad_label(got) then
                text = got
                break
            end
        end
    end
    Wear.colors[hash] = text or ""
    return text
end

-- True when every non-ASCII character of the text is in the crew CJK atlases.
function Wear.text_fits(text: string): boolean
    local set = Wear.glyphs
    if set == nil then
        set = {}
        local ok, mod = pcall(require, "ui_kit_cjk")
        if ok and type(mod) == "table" and type(mod.fonts) == "table" then
            for _, f in ipairs(mod.fonts) do
                local g = f.glyphs
                if type(g) == "table" then
                    for k = 1, #g, 7 do
                        set[g[k]] = true
                    end
                end
            end
        end
        local okf, kit = pcall(require, "ui_kit_font")
        if okf and type(kit) == "table" and type(kit.fonts) == "table" then
            for _, f in ipairs(kit.fonts) do
                local g = f.glyphs
                if type(g) == "table" then
                    for k = 1, #g, 7 do
                        set[g[k]] = true
                    end
                end
            end
        end
        Wear.glyphs = set
    end
    local i, n = 1, #text
    while i <= n do
        local b = string.byte(text, i)
        local cp, len = b, 1
        if b >= 0xF0 then
            cp, len = b - 0xF0, 4
        elseif b >= 0xE0 then
            cp, len = b - 0xE0, 3
        elseif b >= 0xC0 then
            cp, len = b - 0xC0, 2
        end
        for k = 1, len - 1 do
            local c = string.byte(text, i + k)
            if c ~= nil then
                cp = cp * 64 + (c - 0x80)
            end
        end
        if cp >= 128 and not set[cp] then
            return false
        end
        i += len
    end
    return true
end

Wear.JASON = 0x072B3FF4
Wear.LUCIA = 0xD058819F

local function wardrobe_containers(inv: number, node: buffer): { buffer }
    local out: { buffer } = {}
    for _, c in item_children(inv, node, 64) do
        if buffer.readu32(c, 0x10) == 0x350BCC77 or buffer.readu32(c, 0x24) == 0x350BCC77 then
            out[#out + 1] = rec_guid(c)
        end
    end
    return out
end

function Wear.find_wardrobe(inv: number, node: buffer): buffer?
    return wardrobe_containers(inv, node)[1]
end

-- Both protagonists' wardrobe containers: the played character's from the carried weapons' node,
-- the other character's from the other node. Male companions use Jason's, female ones Lucia's.
function Wear.wardrobes(me: string): { jason: buffer?, lucia: buffer? }
    local out: { jason: buffer?, lucia: buffer? } = { jason = nil, lucia = nil }
    local inv = inventory_of(me)
    local root = if inv ~= nil then inventory_root(inv :: number) else nil
    if inv == nil or root == nil then
        return out
    end
    local wants: { [string]: boolean } = {}
    local hg = buffer.create(16)
    local okh, goth = call("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", me, hg)
    if okh and goth == true then
        wants[guid_key(hg)] = true
    end
    for _, k in carried_guid_keys(me) do
        wants[k] = true
    end
    local nodes: { buffer } = {}
    local cur_node: buffer? = nil
    for _, c in item_children(inv, root, 128) do
        if buffer.readu32(c, 0x10) == CHARACTER_ITEM then
            local g = rec_guid(c)
            nodes[#nodes + 1] = g
            if cur_node == nil then
                local lk: buffer? = nil
                for _, k in item_children(inv, g, 48) do
                    if buffer.readu32(k, 0x10) == LOCKER_ITEM or buffer.readu32(k, 0x24) == LOCKER_ITEM then
                        lk = rec_guid(k)
                        break
                    end
                end
                if lk ~= nil then
                    for _, gun in item_children(inv, lk, 512) do
                        if wants[guid_key(rec_guid(gun))] then
                            cur_node = g
                            break
                        end
                    end
                end
            end
        end
    end
    if cur_node == nil and #nodes > 0 then
        cur_node = nodes[1]
    end
    local other: buffer? = nil
    for _, g in nodes do
        if cur_node == nil or guid_key(g) ~= guid_key(cur_node :: buffer) then
            other = g
            break
        end
    end
    local okc, ch = call("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
    local cur_is_jason = okc and type(ch) == "number" and bit32.band(ch, 0xFFFFFFFF) == Wear.JASON
    local cur_w = if cur_node ~= nil then Wear.find_wardrobe(inv, cur_node :: buffer) else nil
    local oth_w = if other ~= nil then Wear.find_wardrobe(inv, other) else nil
    if cur_is_jason then
        out.jason = cur_w
        out.lucia = oth_w
    else
        out.lucia = cur_w
        out.jason = oth_w
    end
    local function probe(g: buffer?): string
        if g == nil then
            return "none"
        end
        local kids = item_children(inv, g, 1024)
        local body = ""
        for _, c in kids do
            local h = buffer.readu32(c, 0x10)
            if h == 0x28B9713F and string.find(body, "+male", 1, true) == nil then
                body ..= "+male"
            end
            if h == 0xF31883A7 and string.find(body, "+female", 1, true) == nil then
                body ..= "+female"
            end
        end
        return string.format("%d%s", #kids, body)
    end
    local parts: { string } = {}
    for i, g in nodes do
        local cs = wardrobe_containers(inv, g)
        local desc = ""
        for _, c in cs do
            desc ..= (if desc == "" then "" else ",") .. probe(c)
        end
        parts[#parts + 1] = string.format("node%d[%d:%s]", i, #cs, if desc == "" then "none" else desc)
    end
    local said = string.format("player=%s cur=%s other=%s nodes=%d %s",
        if cur_is_jason then "jason" else "lucia", probe(cur_w), probe(oth_w), #nodes,
        table.concat(parts, " "))
    if said ~= Wear.diag_said then
        Wear.diag_said = said
        log("wear diag: " .. said)
    end
    return out
end

-- Every owned piece of the four given kinds in the player's locker: { slot, kit, item, name }.
-- The item string takes the state the player wears it in when it is on now, else the base state.
function Wear.owned(force: boolean?, want: string?): { any }
    local now = vise.time.clock()
    local side = if want == "jason" or want == "lucia" then want else "jason"
    if not force and Wear.owned_cache ~= nil and Wear.owned_want == side and now - Wear.owned_at < 5.0 then
        return Wear.owned_cache
    end
    local out: { any } = {}
    local me = player_ped()
    local inv = if me ~= nil then inventory_of(me) else nil
    if inv == nil or me == nil then
        Wear.owned_cache = out
        Wear.owned_want = side
        Wear.owned_at = now
        return out
    end
    local wards = Wear.wardrobes(me)
    local wardrobe = if side == "jason" then wards.jason else wards.lucia
    if wardrobe == nil then
        log(string.format("wear owned %s: no wardrobe container under %s's node", side, side))
        Wear.owned_cache = out
        Wear.owned_want = side
        Wear.owned_at = now
        return out
    end
    local worn_item: { [number]: string } = {}
    local gear = Wear.scan(me)
    if gear ~= nil then
        for _, slot in Wear.slots do
            local item = gear[slot]
            if item ~= nil then
                Wear.learn(item)
                local kh = string.match(item, "^0[xX]%x%x%x%x%x%x%x%x(%x%x%x%x%x%x%x%x)$")
                if kh ~= nil then
                    worn_item[tonumber(kh, 16) or 0] = item
                end
            end
        end
    end
    local seen: { [number]: boolean } = {}
    local info = buffer.create(128)
    for _, c in item_children(inv, wardrobe, 1024) do
        local hash = buffer.readu32(c, 0x10)
        if hash ~= 0 then
            local okf, filled = call("ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_INFO", "u32,buf->b", hash, info)
            local kit = if okf and filled == true then buffer.readu32(info, 0x18) else 0
            if kit == 0 then
                kit = hash
            end
            local slot = Wear.cat_slot[Wear.cat(kit)]
            -- A piece only the other protagonist can wear is left out of this wardrobe's list
            -- (gta6map.io wardrobe data; shared and unlisted pieces stay in both).
            local who = if slot ~= nil then (Wear.kit_who(kit) or (if hash ~= kit then Wear.kit_who(hash) else nil)) else nil
            local wrong = (side == "jason" and who == "l") or (side == "lucia" and who == "j")
            if slot ~= nil and not wrong and not seen[kit] then
                seen[kit] = true
                Wear.kit_item[kit] = hash
                local label = Wear.item_name(hash)
                if label == nil and kit ~= hash then
                    label = Wear.item_name(kit)
                end
                if label ~= nil and not Wear.text_fits(label) then
                    label = nil
                end
                local nm = label or string.format("%s %08X", Wear.slot_name[slot], kit)
                local color = Wear.item_color(hash)
                if color == nil and kit ~= hash then
                    color = Wear.item_color(kit)
                end
                if color ~= nil and color ~= label then
                    if Wear.text_fits(color) then
                        nm ..= " " .. color
                    else
                        nm ..= string.format(" #%04X", kit % 0x10000)
                    end
                end
                local variants = Wear.forms(kit, worn_item[kit])
                out[#out + 1] = { slot = slot, kit = kit, item = variants[1], forms = variants, name = nm }
            end
        end
    end
    table.sort(out, function(x: any, y: any): boolean
        local sx, sy = Wear.slot_order[x.slot] or 0, Wear.slot_order[y.slot] or 0
        if sx ~= sy then
            return sx < sy
        end
        return x.name < y.name
    end)
    Wear.owned_cache = out
    Wear.owned_want = side
    Wear.owned_at = now
    local counts: { string } = {}
    for _, slot in Wear.slots do
        local n = 0
        local sample = ""
        for _, e in out do
            if e.slot == slot then
                n += 1
                if sample == "" then
                    sample = e.name
                elseif slot == "fullbody" and n <= 6 then
                    sample ..= ", " .. e.name
                end
            end
        end
        if n > 0 then
            counts[#counts + 1] = string.format("%s=%d%s", slot, n, if sample ~= "" then "(" .. sample .. ")" else "")
        end
    end
    local said = side .. " " .. table.concat(counts, " ")
    if said ~= Wear.owned_said then
        Wear.owned_said = said
        log("wear owned: " .. said)
    end
    if not Wear.names_logged then
        Wear.names_logged = true
        for _, slot in Wear.slots do
            local line = ""
            for _, e in out do
                if e.slot == slot then
                    local base = Wear.item_name(e.kit)
                    local ih = Wear.kit_item[e.kit]
                    if base == nil and ih ~= nil then
                        base = Wear.item_name(ih)
                    end
                    local color = Wear.item_color(e.kit)
                    if color == nil and ih ~= nil then
                        color = Wear.item_color(ih)
                    end
                    local raw = (base or string.format("%08X", e.kit)) .. (if color ~= nil then "|" .. color else "")
                    local piece = (if line == "" then "" else " / ") .. raw
                    if #line + #piece > 150 then
                        log("wear names " .. slot .. ": " .. line)
                        line = raw
                    else
                        line ..= piece
                    end
                end
            end
            if line ~= "" then
                log("wear names " .. slot .. ": " .. line)
            end
        end
    end
    return out
end

-- One-shot survey (for deciding how to keep female cut clothes out of the male list):
-- compares the kits of the two wardrobes and lists Jason's full-body outfits plus any piece whose
-- name looks female. Lines are queued and written slowly from Wear.poll so the log never throttles.
local WEAR_FEMALE_WORDS = { "女", "裙", "比基尼", "吊带", "露背", "蕾丝", "胸罩", "文胸", "内衣",
    "泳", "高跟", "塑身", "丝袜", "连裤", "单肩", "抹胸", "旗袍", "连体" }

local function female_hint(name: string): boolean
    for _, kw in WEAR_FEMALE_WORDS do
        if string.find(name, kw, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- One-shot survey spread over poll ticks (never runs a full wardrobe scan in one tick):
-- compares the kit sets of the two wardrobes, lists Jason's full-body outfits and any piece whose
-- name looks female. Lines are queued and written slowly from Wear.poll so nothing is throttled.
function Wear.cmp_tick(): ()
    if not Wear.compared then
        Wear.compared = true
        local me = player_ped()
        local inv = if me ~= nil then inventory_of(me) else nil
        if me == nil or inv == nil then
            Wear.diag_queue[#Wear.diag_queue + 1] = "wear cmp: no player or inventory"
            return
        end
        local wards = Wear.wardrobes(me)
        local jset: { [number]: any } = {}
        local lset: { [number]: any } = {}
        local info = buffer.create(128)
        local function collect(w: buffer?, set: { [number]: any })
            if w == nil then
                return
            end
            for _, c in item_children(inv, w, 1024) do
                local hash = buffer.readu32(c, 0x10)
                if hash ~= 0 then
                    local okf, filled = call("ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_INFO", "u32,buf->b", hash, info)
                    local kit = if okf and filled == true then buffer.readu32(info, 0x18) else 0
                    if kit == 0 then
                        kit = hash
                    end
                    if set[kit] == nil then
                        set[kit] = { hash = hash, slot = Wear.cat_slot[Wear.cat(kit)] }
                    end
                end
            end
        end
        collect(wards.jason, jset)
        collect(wards.lucia, lset)
        local both, jonly, lonly = 0, 0, 0
        for k in jset do
            if lset[k] ~= nil then
                both += 1
            else
                jonly += 1
            end
        end
        for k in lset do
            if jset[k] == nil then
                lonly += 1
            end
        end
        local q = Wear.diag_queue
        q[#q + 1] = string.format("wear cmp: jason=%d lucia=%d both=%d jonly=%d lonly=%d",
            #jset, #lset, both, jonly, lonly)
        for _, slot in Wear.slots do
            local b, jo, lo = 0, 0, 0
            for k, e in jset do
                if e.slot == slot then
                    if lset[k] ~= nil then
                        b += 1
                    else
                        jo += 1
                    end
                end
            end
            for k, e in lset do
                if e.slot == slot and jset[k] == nil then
                    lo += 1
                end
            end
            if b + jo + lo > 0 then
                q[#q + 1] = string.format("wear cmp %s: both=%d j=%d l=%d", slot, b, jo, lo)
            end
        end
        local jobs: { any } = {}
        for k, e in jset do
            if e.slot ~= nil then
                jobs[#jobs + 1] = { kit = k, hash = e.hash, slot = e.slot, both = lset[k] ~= nil }
            end
        end
        table.sort(jobs, function(x: any, y: any): boolean
            return (Wear.slot_order[x.slot] or 0) < (Wear.slot_order[y.slot] or 0)
        end)
        Wear.cmp_jobs = jobs
        Wear.cmp_f = 0
        return
    end
    local jobs = Wear.cmp_jobs
    if jobs == nil then
        return
    end
    for _ = 1, 6 do
        if #jobs == 0 then
            break
        end
        local e = table.remove(jobs, 1)
        local nm = Wear.item_name(e.hash)
        if nm == nil and e.kit ~= e.hash then
            nm = Wear.item_name(e.kit)
        end
        local label = nm or string.format("#%08X", e.kit)
        if e.slot == "fullbody" then
            if (Wear.cmp_full or 0) < 40 then
                Wear.cmp_full = (Wear.cmp_full or 0) + 1
                Wear.diag_queue[#Wear.diag_queue + 1] = string.format("wear cmp jfull: %s 0x%08X %s",
                    label, e.kit, if e.both then "both" else "jonly")
            end
        end
        if nm ~= nil and female_hint(nm) then
            Wear.cmp_f = (Wear.cmp_f or 0) + 1
            if Wear.cmp_f <= 60 then
                Wear.diag_queue[#Wear.diag_queue + 1] = string.format("wear cmp f: %s %s 0x%08X %s",
                    if e.both then "both" else "jonly", e.slot, e.kit, label)
            end
        end
    end
    if #jobs == 0 then
        Wear.diag_queue[#Wear.diag_queue + 1] = string.format("wear cmp: female-hint jason=%d done", Wear.cmp_f or 0)
        Wear.cmp_jobs = nil
    end
end

function L.owned_gear(force: boolean?, want: string?): { any }
    return Wear.owned(force, want)
end

-- The kinds the menu lists, in order: { key, label }.
function L.wear_slot_list(): { any }
    return Wear.slot_list
end

-- The kinds this companion's wardrobe actually has a piece for, in menu order (empty rows are hidden).
function L.wear_slots_for(l: Live): { any }
    local side = if l.m.him == "him" then "jason" else "lucia"
    local has: { [string]: boolean } = {}
    for _, e in L.owned_gear(true, side) do
        has[e.slot] = true
    end
    local out: { any } = {}
    for _, s in Wear.slot_list do
        if has[s[1]] then
            out[#out + 1] = s
        end
    end
    if #out == 0 then
        return Wear.slot_list
    end
    return out
end

-- What a given piece is called for the menu: its item name, or its short hash when it has none.
function L.wear_name(item: string): string
    local kh = string.match(item, "^0[xX]%x%x%x%x%x%x%x%x(%x%x%x%x%x%x%x%x)$")
    local kit = if kh ~= nil then (tonumber(kh, 16) or 0) else 0
    if kit == 0 then
        return item
    end
    local nm = Wear.item_name(kit)
    if nm == nil then
        local ih = Wear.kit_item[kit]
        if ih ~= nil and ih ~= kit then
            nm = Wear.item_name(ih)
        end
    end
    if nm ~= nil and not Wear.text_fits(nm) then
        nm = nil
    end
    return nm or string.format("#%08X", kit)
end

-- "solo": the given piece stays on them whatever the player wears (default for a given kind).
-- "follow": only while the player wears that kind; body armour always follows.
function Wear.mode_of(l: Live, slot: string): string
    if slot == "armor" then
        return "follow"
    end
    if slot ~= "glasses" and slot ~= "hat" and slot ~= "face" then
        return "solo"
    end
    local m = l.saved.wear_mode
    if m ~= nil and m[slot] == "follow" then
        return "follow"
    end
    return "solo"
end

-- The wearing styles known for a kit, in order: form 1 is the neck style (the pulled-down state),
-- form 2 the face one (the base state). Other learned states keep the order the player was seen in.
function Wear.forms(kit: number, fallback: string?): { string }
    Wear.load_states()
    local out: { string } = {}
    local seen: { [string]: boolean } = {}
    local function add(it: string?)
        if it ~= nil and not seen[it] then
            seen[it] = true
            out[#out + 1] = it
        end
    end
    local base = string.format("0x44E21C90%08X", kit)
    local learned = Wear.states[kit]
    if learned ~= nil and #learned > 0 then
        local has_base = false
        for _, it in learned do
            if it == base then
                has_base = true
            end
        end
        -- form 1 is the neck style: the non-base state; the base state is the face-covering one (form 2)
        for _, it in learned do
            if it ~= base then
                add(it)
            end
        end
        if has_base then
            add(base)
        end
    else
        add(base)
    end
    add(fallback)
    return out
end

function Wear.forms_of_item(item: string): { string }
    local kh = string.match(item, "^0[xX]%x%x%x%x%x%x%x%x(%x%x%x%x%x%x%x%x)$")
    if kh == nil then
        return { item }
    end
    local kit = tonumber(kh, 16) or 0
    if kit == 0 then
        return { item }
    end
    return Wear.forms(kit, item)
end

-- What this companion should wear in `slot` now, or nil for nothing. Kinds follow the player's
-- on/off in follow mode (armour always does); a face piece in follow mode also matches the
-- player's wearing style: off -> none, neck -> form 1 (or none for a one-form mask), face -> form 2.
function Wear.want_item(l: Live, slot: string, presence: { [string]: boolean }?): string?
    local assigned = l.saved.wear
    if assigned == nil then
        return nil
    end
    local item = assigned[slot]
    if item == nil then
        return nil
    end
    if slot == "armor" and l.wear_armor_broken == true then
        return nil
    end
    if slot ~= "face" then
        if Wear.mode_of(l, slot) == "follow" then
            if presence == nil or presence[slot] ~= true then
                return nil
            end
        end
        return item
    end
    if Wear.mode_of(l, "face") ~= "follow" then
        return item
    end
    local state = Wear.face_state
    if state == "off" then
        return nil
    end
    local forms = Wear.forms_of_item(item)
    if state == "neck" then
        if #forms >= 2 then
            return forms[1]
        end
        return nil
    end
    if #forms >= 2 then
        return forms[2]
    end
    return item
end

function L.wear_mode(l: Live, slot: string): string
    return Wear.mode_of(l, slot)
end

function L.set_wear_mode(l: Live, slot: string, mode: string): ()
    if Wear.slot_name[slot] == nil or (slot ~= "glasses" and slot ~= "hat" and slot ~= "face")
        or (mode ~= "solo" and mode ~= "follow") then
        return
    end
    local m = l.saved.wear_mode
    if m == nil then
        m = {}
        l.saved.wear_mode = m
    end
    m[slot] = mode
    store(l.m, l.saved)
    log(string.format("%s wear mode %s = %s", l.m.id, slot, mode))
    refresh_page()
    if l.phase == "with_you" or l.phase == "coming" then
        Wear.sync(l)
    end
end

-- Stores a given piece for `slot` and puts the new piece on straight away if it should be on them.
function Wear.assign(l: Live, slot: string, item: string): ()
    local w = l.saved.wear
    if w == nil then
        w = {}
        l.saved.wear = w
    end
    w[slot] = item
    if slot == "armor" then
        l.wear_armor_broken = nil
    end
    store(l.m, l.saved)
    if l.wear_on ~= nil and l.wear_on[slot] == true then
        l.wear_on[slot] = nil
        if l.wear_put ~= nil then
            l.wear_put[slot] = nil
        end
    end
    if l.wear_tries ~= nil then
        l.wear_tries[slot] = nil
    end
    if l.wear_check_said ~= nil then
        l.wear_check_said[slot] = nil
    end
    if l.phase == "with_you" or l.phase == "coming" then
        Wear.sync(l)
    end
    log(string.format("%s wear %s = %s", l.m.id, slot, item))
    refresh_page()
end

-- Give the companion the player's current piece of `slot` (snapshot "0x<state><kit>").
function L.set_wear(l: Live, slot: string): (boolean, string?)
    if Wear.slot_name[slot] == nil then
        return false, nil
    end
    local me = player_ped()
    if me == nil then
        return false, nil
    end
    local gear, err = Wear.scan(me)
    if gear == nil then
        log("wear scan: " .. tostring(err))
        return false, "读不到主角的穿着"
    end
    local item = gear[slot]
    if item == nil then
        if slot == "armor" then
            return false, "主角现在没穿防弹衣"
        end
        return false, "主角现在没戴" .. Wear.slot_name[slot]
    end
    Wear.assign(l, slot, item)
    return true, nil
end

function L.set_wear_item(l: Live, slot: string, item: string): boolean
    if Wear.slot_name[slot] == nil or type(item) ~= "string" or string.match(item, "^0[xX]%x+$") == nil then
        return false
    end
    Wear.assign(l, slot, item)
    return true
end

function L.clear_wear(l: Live, slot: string): ()
    local w = l.saved.wear
    if w == nil then
        return
    end
    w[slot] = nil
    if next(w) == nil then
        l.saved.wear = nil
    end
    if slot == "armor" then
        l.wear_armor_broken = nil
    end
    -- Taking a piece away by hand puts their own roster look of that kind back on (not bare); the
    -- base-look piece only stays out when it was taken off by following the player.
    if l.wear_on ~= nil and l.wear_on[slot] == true then
        l.wear_on[slot] = nil
        if l.wear_put ~= nil then
            l.wear_put[slot] = nil
        end
    end
    if l.wear_drop ~= nil then
        l.wear_drop[slot] = nil
    end
    if l.phase == "with_you" or l.phase == "coming" then
        Wear.sync(l, true)
    end
    store(l.m, l.saved)
    log(string.format("%s wear %s cleared", l.m.id, slot))
    refresh_page()
end

-- Starts a look update for what this companion should be wearing now: kinds whose slot is given
-- and the player has on (and the companion has not on yet) go on; given kinds the player took off
-- come off. Nothing to do for a slot with nothing given.
function Wear.sync(l: Live, force: boolean?): ()
    if l.m.dog then
        return
    end
    if l.wear_pending then
        l.wear_redo = true
        return
    end
    if l.wear_job ~= nil then
        l.wear_redo = true
        return
    end
    local ped = l.ped
    if ped == nil or not exists(ped) or is_dead(ped) then
        return
    end
    local assigned = l.saved.wear
    if assigned == nil or next(assigned) == nil then
        return
    end
    local presence = Wear.player_on
    if presence == nil then
        return
    end
    local on = l.wear_on or {}
    local put = l.wear_put or {}
    local want_items: { [string]: string } = {}
    local want_on: { string } = {}
    local want_off: { string } = {}
    for _, slot in Wear.slots do
        local want_detail = Wear.want_item(l, slot, presence)
        if want_detail ~= nil then
            want_items[slot] = want_detail
            if on[slot] ~= true or put[slot] ~= want_detail then
                want_on[#want_on + 1] = slot
            end
        elseif on[slot] == true then
            want_off[#want_off + 1] = slot
        end
    end
    -- First time this call: a given kind the player has off right now keeps its base-look piece
    -- out too (a roster hat or glasses is not the given one, and when the player has none on they
    -- should show none). The base copy still gets built so those pieces are stripped.
    local stripped: { [string]: boolean } = l.wear_drop or {}
    local fresh = l.wear_drop == nil
    if fresh then
        for _, slot in Wear.slots do
            if assigned[slot] ~= nil and want_items[slot] == nil then
                stripped[slot] = true
            end
        end
    end
    if want_items["fullbody"] ~= nil then
        for _, skip in { "top", "bottoms" } do
            if want_items[skip] ~= nil then
                want_items[skip] = nil
                local kept_on: { string } = {}
                for _, s in want_on do
                    if s ~= skip then
                        kept_on[#kept_on + 1] = s
                    end
                end
                want_on = kept_on
                if on[skip] == true then
                    want_off[#want_off + 1] = skip
                end
            end
        end
    end
    -- Nothing to put on or take off: only rebuild when the saved base look holds a kind that must
    -- stay stripped. Otherwise leave the look alone (a rebuild right after the roster outfit went
    -- on can drop the roster look; that is what turned a companion back to the model's bare look).
    if #want_on == 0 and #want_off == 0 and not force then
        local needed = false
        local base0 = l.wear_base
        if base0 ~= nil then
            for _, it in base0 do
                if it.slot ~= nil and stripped[it.slot] == true then
                    needed = true
                    break
                end
            end
        end
        if not needed then
            l.wear_drop = stripped
            return
        end
    end
    -- Copy their roster look once, before any gear goes on: every later change is rebuilt from it
    -- (re-copying a look an earlier gear collection put on came back without the body and clothes).
    local base = l.wear_base
    if base == nil then
        local bc, blist, berr = Wear.copy(ped)
        if bc == nil or blist == nil then
            log(string.format("wear base for %s: %s", l.m.id, tostring(berr)))
            return
        end
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", bc)
        base = {}
        local counts: { [string]: number } = {}
        for _, it in blist do
            local slot = Wear.cat_slot[Wear.cat(it.kit)]
            base[#base + 1] = { item = it.item, slot = slot }
            if slot ~= nil then
                counts[slot] = (counts[slot] or 0) + 1
            end
        end
        local parts: { string } = {}
        for _, slot in Wear.slots do
            if counts[slot] ~= nil then
                parts[#parts + 1] = string.format("%s=%d", slot, counts[slot])
            end
        end
        local core = (counts["top"] or 0) + (counts["fullbody"] or 0) + (counts["bottoms"] or 0)
            + (counts["shoes"] or 0)
        if core == 0 then
            -- The model's bare default look: never rebuild from it.
            log(string.format("wear base for %s: %d items with no clothes, skipped", l.m.id, #blist))
            return
        end
        l.wear_base = base
        log(string.format("wear base for %s: %d items (%s)", l.m.id, #base, table.concat(parts, " ")))
    end
    -- Every given kind the player still has on goes into the rebuilt look, not only the ones
    -- turning on now: built from the base look with only those, the other given pieces fell off.
    -- A kind taken off stays without its base-look piece too until the next call (no old hat back).
    for _, slot in want_on do
        stripped[slot] = true
    end
    for _, slot in want_off do
        stripped[slot] = true
    end
    l.wear_drop = stripped
    local keep_on: { string } = {}
    local drop: { [string]: boolean } = {}
    local fullbody_on = want_items["fullbody"] ~= nil
    for _, slot in Wear.slots do
        if want_items[slot] ~= nil then
            keep_on[#keep_on + 1] = slot
            drop[slot] = true
        elseif (fullbody_on and (slot == "top" or slot == "bottoms")) or stripped[slot] == true then
            drop[slot] = true
        end
    end
    local ok_req, coll = call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if not ok_req or type(coll) ~= "number" or (coll % 65536) == 65535 then
        log(string.format("wear for %s: no collection (%s)", l.m.id, tostring(coll)))
        return
    end
    local kept = 0
    for _, it in base do
        if it.slot == nil or not drop[it.slot] then
            local ok_b, ins_b = call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "u32,u64->b", coll, it.item)
            if not ok_b or ins_b ~= true then
                call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", coll)
                log(string.format("wear for %s: insert base failed (%s)", l.m.id, tostring(ins_b)))
                return
            end
            kept += 1
        end
    end
    for _, slot in keep_on do
        local ok_i, ins = call("MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "u32,u64->b", coll,
            want_items[slot] or assigned[slot])
        if not ok_i or ins ~= true then
            call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", coll)
            log(string.format("wear for %s: insert %s failed (%s)", l.m.id, slot, tostring(ins)))
            return
        end
    end
    local ok_ld, loaded = call("VISE::_LOAD_OUTFIT_COLLECTION", "u32->b", coll)
    if not ok_ld or loaded ~= true then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", coll)
        log(string.format("wear for %s: load refused (%s)", l.m.id, tostring(loaded)))
        return
    end
    l.wear_job = { coll = coll, s = 0, on = want_on, off = want_off, base = #base, kept = kept, items = want_items }
    l.wear_redo = false
end

function Wear.step(l: Live, dt: number): ()
    local job = l.wear_job
    if job == nil then
        return
    end
    local ped = l.ped
    if ped == nil or not exists(ped) or is_dead(ped) then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", job.coll)
        l.wear_job = nil
        return
    end
    job.s += dt
    local ok_app, req = call("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "u32->h", job.coll)
    local ready = false
    if ok_app and req ~= nil and req ~= 0 and req ~= NO_ENTITY_HANDLE then
        local ok_has, has = call("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", req)
        ready = ok_has and has == true
    end
    if ready then
        local ok_ap, applied = call("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, req, false)
        l.wear_job = nil
        if ok_ap and applied == true then
            -- Keep the collection (and with it the request) alive while it is on them: releasing
            -- it once dressed dropped the request and their look fell back to the base one later.
            local prev = l.wear_coll
            l.wear_coll = job.coll
            if prev ~= nil then
                call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", prev)
            end
            local on = l.wear_on or {}
            local put = l.wear_put or {}
            local armour_on, armour_off = false, false
            for _, slot in job.on do
                on[slot] = true
                put[slot] = job.items and job.items[slot] or (l.saved.wear and l.saved.wear[slot])
                if slot == "armor" then
                    armour_on = true
                end
            end
            for _, slot in job.off do
                on[slot] = nil
                put[slot] = nil
                if slot == "armor" then
                    armour_off = true
                end
            end
            l.wear_on = on
            l.wear_put = put
            if l.wear_tries ~= nil then
                for _, slot in job.on do
                    l.wear_tries[slot] = nil
                end
            end
            if armour_on then
                ViseHelpers.set_ped_armour_all_zones(ped, 150)
            elseif armour_off then
                ViseHelpers.set_ped_armour_all_zones(ped, 0)
            end
            log(string.format("wear on %s: +%s -%s (base %d kept %d)", l.m.id, table.concat(job.on, ","),
                table.concat(job.off, ","), job.base or 0, job.kept or 0))
        else
            call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", job.coll)
            log(string.format("wear on %s: apply failed (%s %s)", l.m.id, tostring(ok_ap), tostring(applied)))
        end
        if l.wear_redo then
            l.wear_redo = false
            Wear.sync(l)
        end
    elseif job.s > 5.0 then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", job.coll)
        l.wear_job = nil
        l.wear_redo = false
        log(string.format("wear for %s didn't load in 5 s", l.m.id))
    end
end

-- Every second: does the look still hold what was put on them? A look the game put back (the gear
-- gone again) is logged with what the look looks like now, then put on again from the base look.
function Wear.check(l: Live): ()
    if l.wear_pending or l.wear_job ~= nil then
        return
    end
    local ped = l.ped
    if ped == nil or not exists(ped) or is_dead(ped) then
        return
    end
    if l.phase ~= "with_you" and l.phase ~= "coming" then
        return
    end
    local on = l.wear_on
    local assigned = l.saved.wear
    if assigned == nil then
        return
    end
    local want = 0
    if on ~= nil then
        for _, slot in Wear.slots do
            if on[slot] == true and assigned[slot] ~= nil then
                want += 1
            end
        end
    end
    if want == 0 and l.wear_base == nil then
        return
    end
    local coll, list, err = Wear.copy(ped)
    if coll == nil or list == nil then
        if l.wear_check_err ~= err then
            l.wear_check_err = err
            log(string.format("wear check %s: scan failed: %s", l.m.id, tostring(err)))
        end
        return
    end
    call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
    l.wear_check_err = nil
    local gear: { [string]: string } = {}
    for _, it in list do
        local slot = Wear.cat_slot[Wear.cat(it.kit)]
        if slot ~= nil and gear[slot] == nil then
            gear[slot] = it.item
        end
    end
    -- Catch the model's bare default look (a rebuild in a store's try-on view did this once):
    -- any clothing kind the base look has, not given as gear and not meant to stay out, must show.
    local base = l.wear_base
    if base ~= nil then
        local now = vise.time.clock()
        if l.wear_recover_at == nil or now >= l.wear_recover_at then
            local base_has: { [string]: boolean } = {}
            for _, it in base do
                local slot = it.slot
                if slot == "top" or slot == "outer" or slot == "vest" or slot == "bottoms"
                    or slot == "fullbody" or slot == "shoes" or slot == "socks" or slot == "gloves" then
                    base_has[slot] = true
                end
            end
            local lost: { string } = {}
            local dropped = l.wear_drop or {}
            for _, slot in Wear.slots do
                if base_has[slot] == true and assigned[slot] == nil and dropped[slot] ~= true
                    and gear[slot] == nil then
                    lost[#lost + 1] = slot
                end
            end
            if #lost > 0 then
                l.wear_recover_at = now + 4.0
                log(string.format("wear check %s: look lost clothes %s (look has %d items); putting the roster outfit back",
                    l.m.id, table.concat(lost, ","), #list))
                l.wear_base = nil
                l.wear_on = nil
                l.wear_put = nil
                l.wear_drop = nil
                l.wear_tries = nil
                l.wear_check_said = nil
                if l.wear_coll ~= nil then
                    call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", l.wear_coll)
                    l.wear_coll = nil
                end
                local pick = outfit_index(l)
                if l.m.outfits ~= nil and l.m.outfits[pick] ~= nil and L.dress(l, l.m.outfits[pick].hash) then
                    l.wear_pending = true
                    l.wear_delay = 0
                end
                return
            end
        end
    end
    if want == 0 then
        return
    end
    local put = l.wear_put
    local force_strip_armor = false
    if on ~= nil and on["armor"] == true and assigned["armor"] ~= nil then
        local expected = if put ~= nil and put["armor"] ~= nil then put["armor"] else assigned["armor"]
        local cur = gear["armor"]
        local okv, armour = ViseHelpers.get_ped_total_armour(ped)
        local empty = okv == true and type(armour) == "number" and armour <= 0.0
        if cur == nil or cur ~= expected or empty then
            l.wear_armor_broken = true
            on["armor"] = nil
            if put ~= nil then
                put["armor"] = nil
            end
            l.wear_on = on
            l.wear_put = put
            force_strip_armor = cur ~= nil
            log(string.format("wear check %s: armor used up or gone (look has %d items, armour %s); leaving it off",
                l.m.id, #list, tostring(armour)))
        end
    end
    if force_strip_armor then
        Wear.sync(l, true)
    end
    local missing: { string } = {}
    if on ~= nil then
        for _, slot in Wear.slots do
            if on[slot] == true and assigned[slot] ~= nil then
                local cur = gear[slot]
                local expected = if put ~= nil and put[slot] ~= nil then put[slot] else assigned[slot]
                if cur == nil or cur ~= expected then
                    missing[#missing + 1] = slot
                end
            end
        end
    end
    if #missing == 0 then
        return
    end
    local tries = l.wear_tries or {}
    local said = l.wear_check_said or {}
    local retry: { string } = {}
    for _, slot in missing do
        tries[slot] = (tries[slot] or 0) + 1
        if tries[slot] >= 3 then
            if not said[slot] then
                said[slot] = true
                log(string.format("wear check %s: %s will not stay on them; leaving it off", l.m.id, slot))
            end
        else
            retry[#retry + 1] = slot
        end
    end
    l.wear_tries = tries
    l.wear_check_said = said
    if #retry == 0 then
        return
    end
    log(string.format("wear check %s: lost %s (look has %d items, %s now %s); putting back on", l.m.id,
        table.concat(retry, ","), #list, retry[1], tostring(gear[retry[1]])))
    for _, slot in retry do
        on[slot] = nil
        if put ~= nil then
            put[slot] = nil
        end
    end
    Wear.sync(l)
end

function Wear.tick(l: Live, dt: number): ()
    if l.m.dog then
        return
    end
    l.wear_check_s = (l.wear_check_s or 0) - dt
    if l.wear_check_s <= 0 then
        l.wear_check_s = 1.0
        Wear.check(l)
    end
    if l.wear_coll ~= nil then
        local ped = l.ped
        if ped == nil or not exists(ped) or is_dead(ped) then
            call("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", l.wear_coll)
            l.wear_coll = nil
        end
    end
    if l.wear_pending then
        local ped = l.ped
        if ped == nil or not exists(ped) or is_dead(ped) then
            l.wear_pending = false
        elseif l.outfit_req == nil then
            l.wear_delay = (l.wear_delay or 0) + dt
            if l.wear_delay >= 0.3 then
                l.wear_pending = false
                Wear.sync(l)
            end
        else
            l.wear_delay = 0
        end
    end
    if l.wear_job ~= nil then
        Wear.step(l, dt)
    end
end

-- Wearing styles seen on the player for each kit: a scarf has two ways to wear it (around the neck or
-- over the face), and the way is the state hash in the look entry ("0x<state><kit>"). Learned when the
-- player wears one, kept in storage so the menu can give a companion either way.
function Wear.load_states(): ()
    if Wear.states ~= nil then
        return
    end
    Wear.states = {}
    local ok, raw = pcall(vise.storage.get, "wear.states")
    if ok and type(raw) == "table" then
        for k, v in pairs(raw) do
            local kit = tonumber(tostring(k), 16)
            if kit ~= nil and type(v) == "table" then
                local arr: { string } = {}
                for _, it in ipairs(v) do
                    if type(it) == "string" and string.match(it, "^0[xX]%x+$") then
                        arr[#arr + 1] = it
                    end
                end
                if #arr > 0 then
                    Wear.states[kit] = arr
                end
            end
        end
    end
    -- Wearing styles seen in earlier game readings (the pulled-down state 0x026594CD is shared by
    -- the wraps: it was seen on kit C7363498 in the outfit probe logs).
    local seed: { [number]: { string } } = {
        [0xC7363498] = { string.format("0x026594CD%08X", 0xC7363498),
            string.format("0x44E21C90%08X", 0xC7363498) },
    }
    for kit, arr in seed do
        local have = Wear.states[kit] or {}
        local present: { [string]: boolean } = {}
        for _, it in have do
            present[it] = true
        end
        for _, it in arr do
            if not present[it] then
                have[#have + 1] = it
                present[it] = true
            end
        end
        Wear.states[kit] = have
    end
end

function Wear.save_states(): ()
    if Wear.states == nil or not Wear.states_dirty then
        return
    end
    Wear.states_dirty = false
    local raw: { [string]: { string } } = {}
    for kit, arr in Wear.states do
        raw[string.format("%08X", kit)] = arr
    end
    pcall(vise.storage.set, "wear.states", raw)
end

function Wear.learn(item: string): ()
    local kh = string.match(item, "^0[xX]%x%x%x%x%x%x%x%x(%x%x%x%x%x%x%x%x)$")
    if kh == nil then
        return
    end
    local kit = tonumber(kh, 16) or 0
    if kit == 0 then
        return
    end
    Wear.load_states()
    local arr = Wear.states[kit]
    if arr == nil then
        arr = {}
        Wear.states[kit] = arr
    end
    for _, it in arr do
        if it == item then
            return
        end
    end
    if #arr < 4 then
        arr[#arr + 1] = item
        Wear.states_dirty = true
        Wear.save_states()
        log(string.format("wear style: kit 0x%08X = %s (%d seen)", kit, item, #arr))
    end
end

-- Watches the player's four kinds every 0.5 s; when one goes on or comes off, companions in the
-- field are brought in line.
function Wear.poll(dt: number): ()
    Wear.poll_s -= dt
    if Wear.poll_s > 0 then
        return
    end
    Wear.poll_s = 0.5
    for _ = 1, 2 do
        local q = Wear.diag_queue
        if q == nil or #q == 0 then
            break
        end
        log(table.remove(q, 1))
    end
    Wear.cmp_tick()
    if Wear.other_tick ~= nil then
        Wear.other_tick()
    end
    local me = player_ped()
    if me == nil then
        return
    end
    local ok_run, err = pcall(function()
        local gear, err2 = Wear.scan(me)
        if gear == nil then
            if err2 ~= Wear.poll_err then
                Wear.poll_err = err2
                log("wear poll: " .. tostring(err2))
            end
            return
        end
        Wear.poll_err = nil
        for _, slot in Wear.slots do
            local worn = gear[slot]
            if worn ~= nil then
                Wear.learn(worn)
            end
        end
        local presence: { [string]: boolean } = {}
        for _, slot in Wear.slots do
            presence[slot] = gear[slot] ~= nil
        end
        local face_item = gear["face"]
        local fs = "off"
        if face_item ~= nil then
            local forms = Wear.forms_of_item(face_item)
            fs = if #forms >= 2 and face_item == forms[1] then "neck" else "face"
        end
        local old_face = Wear.face_state
        if fs ~= old_face then
            Wear.face_state = fs
            log("wear face: " .. fs)
        end
        local prev = Wear.player_on
        Wear.player_on = presence
        if prev == nil then
            return
        end
        if prev["armor"] ~= true and presence["armor"] == true then
            for _, l in crew do
                l.wear_armor_broken = nil
            end
        end
        local changed = fs ~= old_face
        for _, slot in Wear.slots do
            if prev[slot] ~= presence[slot] then
                changed = true
            end
        end
        if changed then
            for _, l in crew do
                local ped = l.ped
                if ped ~= nil and exists(ped) and not is_dead(ped)
                    and (l.phase == "with_you" or l.phase == "coming") then
                    Wear.sync(l)
                end
            end
        end
    end)
    if not ok_run then
        log("wear poll error: " .. tostring(err))
    end
end

-- TEMP gear probe (remove after readings): logs the player's outfit kits by category when the
-- look changes, so the four gear categories (glasses, hat, mask, armour) show up as names.
local PROBE_GEAR_ON = false
local PROBE_GEAR_EVERY_S = 0.5
local PROBE_GEAR_LINES_PER_TICK = 8
local PROBE_GEAR_QUEUE_MAX = 200
local PROBE_GEAR_NONE = "0x0000000000000000"
local probe_gear_s = 0.0
local probe_gear_err: string? = nil
local probe_gear_last: { [string]: boolean }? = nil
local probe_gear_lines: { string } = {}

local function probe_push(line: string)
    if #probe_gear_lines >= PROBE_GEAR_QUEUE_MAX then
        table.remove(probe_gear_lines, 1)
    end
    probe_gear_lines[#probe_gear_lines + 1] = line
end

local function probe_joaat(s: string): number
    local h = 0
    for i = 1, #s do
        local c = string.byte(s, i)
        if c >= 65 and c <= 90 then
            c += 32
        end
        h = (h + c) % 4294967296
        h = (h + (h * 1024) % 4294967296) % 4294967296
        h = bit32.bxor(h, bit32.rshift(h, 6))
    end
    h = (h + (h * 8) % 4294967296) % 4294967296
    h = bit32.bxor(h, bit32.rshift(h, 11))
    h = (h + (h * 32768) % 4294967296) % 4294967296
    return h
end

-- MetaPed category names of 1.0.2.1 (Kerosene's metaped_categories.txt) so MISC::_GET_KIT_CATEGORY
-- hashes print as names; anything not listed stays hex.
local PROBE_CAT_NAMES: { [number]: string } = {}
for name in string.gmatch(
    "proxybeltbuckles altbras proxybasetops althoodies altpiercings altsocks helmets proxybasebottoms proxyeyecaps proxyarmorarm altswimsuit altlingerie altbagstraps piercings shirts althaircaps proxyshades proxybackpacks proxytshirts pants proxyaprons althats parachutes swimsuit altfullbody armorarm altbandanas alttshirts proxywings necklaces proxyheadphones beltbuckles altholstersshoulder altsweatshirts proxyfingernails proxysweatshirts basetops proxynecklaces proxygoggles altbadges altaprons proxypins bagstraps heads hairstrands proxywraps proxybadges proxyhairstrands altundies proxylights proxyholstersshoulder tanktops badges proxyholstersleg beard altwings proxypiercings vests altshorts basebottoms proxysuspenders althairaccessories altvests patches proxyeyes proxyjackets proxybandanas proxyhaircaps proxygilets costume proxywatches altteeth proxyfullbody proxyhandbags neckwear proxysocks proxyheads proxyarmortorso sweatshirts altgilets proxydufflebags proxyhelmets altlights altbasebottoms hoodies altbeltbuckles masks altparachutes undies aprons boots rings goggles altTags socks proxyrings althair proxyhoodies watches altrings altsuspenders proxyholstersarm hairaccessories proxybeard hair altbackpacks suspenders alteyes proxygloves proxylingerie handbags armorleg shorts altholstersarm teeth proxydress proxyparachutes altpatches hats proxyvests altdufflebags holstersshoulder proxycoats alteyelashes backpacks skirts lights bras proxyboots gilets fullbody altmasks altjackets proxypatches proxypants altbasetops lingerie dufflebags althandbags proxyslings tshirts fingernails jackets altbeard bandanas proxybagstraps slings headphones altgoggles altshades altgloves wraps proxytanktops proxyteeth altheads proxyshirts altshoes altheadphones proxyundies altnecklaces altfingernails altpants alttanktops haircaps althairstrands proxymasks altshirts proxyhairaccessories altwraps shades altarmortorso shoes proxyarmorleg proxyTags altskirts proxyswimsuit proxyhair proxyeyelashes eyelashes altarmorarm dress coats holstersleg bracelets proxyneckwear eyes gloves holstersarm altcoats alteyecaps wings z_z altarmorleg altpins proxyshorts altholstersleg cycling altdress pins proxyshoes eyecaps proxybras armortorso altslings Tags proxyhats altwatches althelmets proxyskirts altneckwear",
    "%S+"
) do
    PROBE_CAT_NAMES[probe_joaat(name)] = name
end
for name in string.gmatch(
    "glasses sunglasses eyewear specs eyeglasses bandana mask hat wrap scarf scarves balaclava facemask halfmask fullmask armor armour bodyarmor bodyarmour armorvest vest mouth headwear",
    "%S+"
) do
    if PROBE_CAT_NAMES[probe_joaat(name)] == nil then
        PROBE_CAT_NAMES[probe_joaat(name)] = name
    end
end

-- Categories that may be one of the four gear kinds, for the first dump.
local PROBE_GEAR_CATS: { [number]: boolean } = {}
for h, name in PROBE_CAT_NAMES do
    if string.find(name, "shade") ~= nil or string.find(name, "hat") ~= nil
        or string.find(name, "mask") ~= nil or string.find(name, "bandana") ~= nil
        or string.find(name, "wrap") ~= nil or string.find(name, "armor") ~= nil
        or string.find(name, "vest") ~= nil or string.find(name, "gilet") ~= nil
        or string.find(name, "goggle") ~= nil or string.find(name, "helmet") ~= nil
        or string.find(name, "glass") ~= nil or string.find(name, "balaclava") ~= nil
        or string.find(name, "scarf") ~= nil or string.find(name, "neckwear") ~= nil then
        PROBE_GEAR_CATS[h] = true
    end
end

-- One-shot survey of wardrobe pieces the wear menu does not cover yet (to pick the next kinds):
-- counts each uncovered MetaPed category in both wardrobes (after the who-can-wear filter) and
-- lists two sample names. Spread over poll ticks; lines go through Wear.diag_queue.
Wear.other_started = nil
Wear.other_jobs = nil

function Wear.other_tick(): ()
    if Wear.other_started == nil then
        Wear.other_started = true
        local me = player_ped()
        local inv = if me ~= nil then inventory_of(me) else nil
        if me == nil or inv == nil then
            return
        end
        local wards = Wear.wardrobes(me)
        local stats: { [string]: { [number]: any } } = { jason = {}, lucia = {} }
        local info = buffer.create(128)
        local function collect(side: string, w: buffer?): ()
            if w == nil then
                return
            end
            local seen: { [number]: boolean } = {}
            for _, c in item_children(inv, w, 1024) do
                local hash = buffer.readu32(c, 0x10)
                if hash ~= 0 then
                    local okf, filled = call("ITEMDATABASE::ITEMDATABASE_FILLOUT_ITEM_INFO", "u32,buf->b", hash, info)
                    local kit = if okf and filled == true then buffer.readu32(info, 0x18) else 0
                    if kit == 0 then
                        kit = hash
                    end
                    if not seen[kit] then
                        seen[kit] = true
                        local cat = Wear.cat(kit)
                        local slot = Wear.cat_slot[cat]
                        local who = Wear.kit_who(kit) or (if hash ~= kit then Wear.kit_who(hash) else nil)
                        local wrong = (side == "jason" and who == "l") or (side == "lucia" and who == "j")
                        if slot == nil and not wrong then
                            local s = stats[side][cat]
                            if s == nil then
                                s = { n = 0, samples = {} }
                                stats[side][cat] = s
                            end
                            s.n += 1
                            if #s.samples < 2 then
                                s.samples[#s.samples + 1] = { kit = kit, hash = hash }
                            end
                        end
                    end
                end
            end
        end
        collect("jason", wards.jason)
        collect("lucia", wards.lucia)
        local jobs: { any } = {}
        local qtot: { [string]: number } = { jason = 0, lucia = 0 }
        local ctot: { [string]: number } = { jason = 0, lucia = 0 }
        for _, side in { "jason", "lucia" } do
            for cat, s in stats[side] do
                ctot[side] += 1
                qtot[side] += s.n
                jobs[#jobs + 1] = {
                    side = side, cat = cat, n = s.n, samples = s.samples,
                    cname = PROBE_CAT_NAMES[cat] or string.format("0x%08X", cat),
                }
            end
        end
        table.sort(jobs, function(a: any, b: any): boolean
            if a.side ~= b.side then
                return a.side < b.side
            end
            if a.n ~= b.n then
                return a.n > b.n
            end
            return a.cat < b.cat
        end)
        Wear.diag_queue[#Wear.diag_queue + 1] = string.format("wear other: jason %d cats/%d kinds, lucia %d cats/%d kinds",
            ctot.jason, qtot.jason, ctot.lucia, qtot.lucia)
        Wear.other_jobs = jobs
        return
    end
    local jobs = Wear.other_jobs
    if jobs == nil then
        return
    end
    for _ = 1, 3 do
        if #jobs == 0 then
            break
        end
        local job = table.remove(jobs, 1)
        local parts: { string } = {}
        for _, s in job.samples do
            local nm = Wear.item_name(s.kit)
            if nm == nil and s.hash ~= s.kit then
                nm = Wear.item_name(s.hash)
            end
            parts[#parts + 1] = nm or string.format("#%08X", s.kit)
        end
        Wear.diag_queue[#Wear.diag_queue + 1] = string.format("wear other %s %s n=%d [%s]",
            if job.side == "jason" then "j" else "l", job.cname, job.n, table.concat(parts, " / "))
    end
    if #jobs == 0 then
        Wear.diag_queue[#Wear.diag_queue + 1] = "wear other: done"
        Wear.other_jobs = nil
    end
end

local function probe_u32(v: number): number
    return bit32.band(v, 0xFFFFFFFF)
end

local function probe_kit_category(kit: number): number
    local ok_c, cat = call("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
    if ok_c and type(cat) == "number" then
        return probe_u32(cat)
    end
    return 0
end

local function probe_item_text(item: string): string
    local st_hex, kit_hex = string.match(item, "^0[xX](%x%x%x%x%x%x%x%x)(%x%x%x%x%x%x%x%x)$")
    if st_hex == nil or kit_hex == nil then
        return item
    end
    local ch = probe_kit_category(tonumber(kit_hex, 16) or 0)
    return string.format(
        "%s kit=%s st=%s cat=%08X %s",
        item,
        string.upper(kit_hex),
        string.upper(st_hex),
        ch,
        PROBE_CAT_NAMES[ch] or "?"
    )
end

-- Every item in the ped's current look as VISE::_GET_OUTFIT_COLLECTION_ITEM gives it ("0x<state><kit>").
local function probe_outfit_items(ped: string): ({ string }?, string?)
    local ok_req, coll = call("MISC::_REQUEST_OUTFIT_COLLECTION", "->i32")
    if not ok_req or type(coll) ~= "number" or (coll % 65536) == 65535 then
        return nil, "no collection: " .. tostring(coll)
    end
    local ok_cp, copied = call("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,i32->b", ped, coll)
    if not ok_cp or copied ~= true then
        call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
        return nil, "copy failed: " .. tostring(copied)
    end
    local out: { string } = {}
    local failure: string? = nil
    for i = 0, 255 do
        local ok_it, item = call("VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", coll, i)
        if not ok_it then
            failure = "item read failed: " .. tostring(item)
            break
        end
        if item == nil or item == PROBE_GEAR_NONE or item == "0X0000000000000000" or tonumber(item) == 0 then
            break
        end
        if type(item) ~= "string" then
            failure = "item not a string: " .. type(item) .. " " .. tostring(item)
            break
        end
        out[#out + 1] = item
    end
    call("MISC::_RELEASE_OUTFIT_COLLECTION", "i32->", coll)
    if failure ~= nil then
        return nil, failure
    end
    return out, nil
end

local function probe_gear(dt: number)
    if not PROBE_GEAR_ON then
        return
    end
    if #probe_gear_lines > 0 then
        for _ = 1, math.min(PROBE_GEAR_LINES_PER_TICK, #probe_gear_lines) do
            log("[gearprobe] " .. table.remove(probe_gear_lines, 1))
        end
    end
    probe_gear_s -= dt
    if probe_gear_s > 0 then
        return
    end
    probe_gear_s = PROBE_GEAR_EVERY_S
    local me = player_ped()
    if me == nil then
        return
    end
    local ok_run, run_err = pcall(function()
        local items, err = probe_outfit_items(me)
        if items == nil then
            if err ~= probe_gear_err then
                probe_gear_err = err
                probe_push("read: " .. tostring(err))
            end
            return
        end
        probe_gear_err = nil
        local now: { [string]: boolean } = {}
        for _, it in items do
            now[it] = true
        end
        local last = probe_gear_last
        probe_gear_last = now
        if last == nil then
            local base: { string } = {}
            for _, it in items do
                local kit_hex = string.match(it, "^0[xX]%x%x%x%x%x%x%x%x(%x%x%x%x%x%x%x%x)$")
                local kit = if kit_hex ~= nil then (tonumber(kit_hex, 16) or 0) else 0
                if PROBE_GEAR_CATS[probe_kit_category(kit)] then
                    base[#base + 1] = it
                end
            end
            table.sort(base)
            probe_push(string.format("base n=%d gear_ish=%d", #items, #base))
            for _, it in base do
                probe_push("= " .. probe_item_text(it))
            end
            return
        end
        local added: { string } = {}
        local removed: { string } = {}
        for it in now do
            if last[it] == nil then
                added[#added + 1] = it
            end
        end
        for it in last do
            if now[it] == nil then
                removed[#removed + 1] = it
            end
        end
        if #added == 0 and #removed == 0 then
            return
        end
        table.sort(added)
        table.sort(removed)
        local _, armour = ViseHelpers.get_ped_total_armour(me)
        probe_push(string.format("change n=%d +%d -%d armour=%s", #items, #added, #removed, tostring(armour)))
        for _, it in added do
            probe_push("+ " .. probe_item_text(it))
        end
        for _, it in removed do
            probe_push("- " .. probe_item_text(it))
        end
    end)
    if not ok_run then
        probe_gear_s = 3.0
        probe_push("error: " .. tostring(run_err))
    end
end

local repaired = false
local last_player_ped: string? = nil

vise.on_tick(function(dt: number)
    local work_t0 = vise.perf.now_ms()
    local now_ped = player_ped()
    if now_ped ~= nil and last_player_ped ~= nil and now_ped ~= last_player_ped then
        for _, l in crew do
            local ped = l.ped
            if ped ~= nil and vise.native.handle_valid(ped) and exists(ped) and not is_dead(ped)
                and (l.phase == "with_you" or l.phase == "coming") then
                repartner(ped, l, last_player_ped, now_ped)
            end
        end
    end
    last_player_ped = now_ped
    -- Once per load, with nobody from the crew around: clear a walk-and-talk
    -- target an earlier version could leave on you.
    if not repaired then
        repaired = true
        local anyone = false
        for _, l in crew do
            if l.ped ~= nil then anyone = true end
        end
        if not anyone then
            clear_talk_target("tidying up on load")
        end
    end
    UI.tick(dt)
    GameUI.update()
    Notice.update()
    Ability.watch(dt)
    L.Who.tick()
    Secure.tick(dt)
    L.Story.tick(dt)
    L.Texts.tick()
    L.Pickup.tick()
    L.Cover.tick(dt)
    L.Reply.tick()
    L.Give.tick()
    local drive_ok, drive_err = pcall(L.Drive.tick, dt)
    if not drive_ok and not L.Drive.error_said then
        L.Drive.error_said = true
        log("drive tick error: " .. tostring(drive_err))
    end
    L.Dance.tick()
    Jobs.tick(dt)
    local dir_t0 = vise.perf.now_ms()
    director:tick(dt)
    last_dir_ms = vise.perf.now_ms() - dir_t0
    L.try_tile()
    if L.poll_tile ~= nil then
        L.poll_tile()
    end
    L.tick_app(dt)
    L.tick_hq(dt)
    Wear.poll(dt)
    for _, l in crew do
        if not l.m.line then
            tick_hunger(l, dt)
            tick_member(l, dt)
            dog_pet_tick(l)
            tick_outfit(l, dt)
            Wear.tick(l, dt)
        end
    end
    L.dog_guard_tick(vise.time.clock())
    probe_gear(dt)
    tick_weaponmods(dt)
    if Dev then
        Dev.tick(dt) -- test tools
    end
    last_work_ms = vise.perf.now_ms() - work_t0
    watch_frames(dt)
    -- Live statuses while the page is up (riding along, hospital minutes).
    refresh_s -= dt
    if refresh_s <= 0 then
        refresh_s = 1.0
        refresh_page()
    end
end)

do
    local names = {} :: { string }
    for _, l in crew do
        table.insert(names, l.m.name)
    end
    L.Pickup.resume()
    log(string.format("loaded: %d in the crew (%s)", #crew, table.concat(names, ", ")))
    -- One-off: peds an earlier build left standing around on a script reload (it kept them for a
    -- re-adopt that no longer exists; a character switch doesn't reload the scripts after all).
    local okk, keep = pcall(vise.storage.get, "crew.keep")
    if okk and type(keep) == "table" and next(keep) ~= nil then
        pcall(vise.storage.set, "crew.keep", {})
        local n = 0
        for id, k in pairs(keep) do
            local ped = if type(k) == "table" then k.ped else nil
            if type(ped) == "string" and vise.native.handle_valid(ped) and exists(ped) then
                director:track(ped, id)
                director:delete(ped)
                n += 1
            end
        end
        if n > 0 then
            log(string.format("removed %d leftover crew peds from the earlier reload", n))
        end
    end
end


