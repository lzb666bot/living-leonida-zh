--!strict
-- Living Leonida: the Crew app.
--
-- Drawn on the phone's own screen: the crew list, member cards, outfits, the
-- secure tab and the status bar; taking over the phone's screen and controls,
-- the home-screen tile, notification cards, and the full-screen fallback page.

local L = require("leonida_core")

local Cash = require("cash")
local Draw = require("ui_kit_draw")
local GameUI = require("game_ui")
local UI = require("ui_kit")
local VehicleHelpers = require("vehicle_helpers")

local Notice, call, crew, log = L.Notice, L.call, L.crew, L.log
local now_s, on_mission, player_ped, store = L.now_s, L.on_mission, L.player_ped, L.store
local Ability, BOND_LEVELS, Brian, Secure = L.Ability, L.BOND_LEVELS, L.Brian, L.Secure

type Live = L.Live
type Outfit = L.Outfit

local APP_ID = "crew"
local APP_TITLE = "团队"
local ICON_PATH = "crew_assets/app_icon.png" -- round, like the game's own app icons

-- Tuning ------------------------------------------------------------------------

local function riding_with_you(l: Live): boolean
    return l.ped ~= nil and VehicleHelpers.current_vehicle(l.ped) ~= nil
end

local function hunger_pct(l: Live): number
    local v = if type(l.hunger) == "number" then l.hunger else L.hunger_value(l)
    return math.floor(math.clamp(v, 0, 100) + 0.5)
end

-- Rocco's idle card statuses (home / waiting, hunger 30% or more): flavour lines that
-- roll over every few seconds.
local DOG_IDLE_STATUS = {
    "在附近转悠",
    "趴着打盹",
    "嗅来嗅去",
    "盯着海鸥看",
    "叼着球等你",
    "听见口哨就来",
    "乖乖等着出门",
}
local DOG_IDLE_SECONDS = 6

local function status_text(l: Live): string
    local p = l.phase
    if l.m.line then
        return "安全线路"
    end
    if l.m.dog then
        local h = hunger_pct(l)
        if p == "with_you" then
            return (if riding_with_you(l) then "同车随行" else "同行中")
                .. (if h < 30 then " · 饿了" else "")
        elseif p == "waiting" then
            return "在等你"
        elseif p == "home" then
            if h < 30 then
                return "饿了 · 可召唤"
            end
            local i = math.floor(vise.time.clock() / DOG_IDLE_SECONDS) % #DOG_IDLE_STATUS + 1
            return DOG_IDLE_STATUS[i]
        elseif p == "called" or p == "spawning" or p == "coming" then
            return "正在赶来"
        end
    end
    if p == "hospital" then
        local mins = math.max(1, math.ceil((l.saved.hospital_until - now_s()) / 60))
        return string.format("住院中（%d 分钟）", mins)
    elseif p == "called" or p == "spawning" or p == "coming" then
        return "正在赶来"
    elseif p == "waiting" then
        return "在等你"
    elseif p == "with_you" then
        local role = L.Cover.role(l)
        return (if riding_with_you(l) then "同车随行" else "同行中")
            .. (if role.id ~= "backup" then "  ·  " .. role.name else "")
    elseif p == "leaving" then
        return "正在回家"
    elseif on_mission() then
        return "忙碌中"
    end
    if l.m.id=="brian" then
        return if Brian.location(l)=="marina" then "在码头" else "在后院"
    end
    if l.m.id=="pete" or l.m.id=="drequan" then return "在老地方" end
    if l.m.id=="vicki" then return "在快感歌舞俱乐部" end
    if l.m.id=="cal" then return "在锈锚酒吧" end
    if l.m.id=="lori" or l.m.id=="mandy" then return "在家" end
    return if l.ped ~= nil then "在据点" else "可联系"
end

local function detail_body(l: Live): string
    local lines = { l.m.role, "", l.m.bio, "" }
    local p = l.phase
    if p == "home" and on_mission() then
        table.insert(lines, "任务期间无法联系。")
    elseif p == "home" or p == "waiting" then
        table.insert(lines, "按选择键叫 " .. l.m.name .. " 过来。")
    elseif p == "with_you" or p == "coming" or p == "called" or p == "spawning" then
        table.insert(lines, "按选择键送 " .. l.m.name .. " 回家。")
    elseif p == "hospital" then
        table.insert(lines, "正在恢复，很快回来。")
    end
    if l.m.dog then
        table.insert(lines, string.format("饥饿度：%d%%", hunger_pct(l)))
        table.insert(lines, "拿着食物靠近，在选项里选「喂食」。")
    end
    table.insert(lines, "")
    local _, lv = L.bond_level(l.saved)
    local fee = L.recruit_fee(l)
    table.insert(lines, lv.name .. (if fee > 0 then "，同行费用 " .. Cash.format(fee) else ""))
    table.insert(lines, string.format("已呼叫 %d 次", l.saved.calls))
    return table.concat(lines, "\n")
end

local function select_member(l: Live)
    local p = l.phase
    if (p == "home" or p == "waiting") and not on_mission() then
        UI.choose(l.m.name, "叫 " .. l.m.name .. " 过来？", { "呼叫" }, function(i: number?)
            if i == 1 then
                L.call_over(l)
                UI.close_all()
            end
        end, { back = "返回" })
    elseif p == "called" or p == "spawning" then
        UI.choose(l.m.name, "让 " .. l.m.name .. " 别过来了？", { "取消呼叫" }, function(i: number?)
            if i == 1 then
                L.refund_fee(l)
                L.set_phase(l, "home")
            end
        end, { back = "返回" })
    elseif p == "coming" or p == "with_you" then
        if riding_with_you(l) then
            UI.choose(l.m.name, "先停车并下车；" .. l.m.name .. " 会和你一起下车。",
                { "好的" }, function(_i: number?) end, { back = "返回" })
            return
        end
        UI.choose(l.m.name, "送 " .. l.m.name .. " 回家？", { "送回家" }, function(i: number?)
            if i == 1 then
                L.send_off(l, "sent home")
                UI.close_all()
            end
        end, { back = "返回" })
    end
end

local crew_list: any = nil

local function rows(): { any }
    local out: { any } = { UI.header("你的联系人") }
    for _, l in crew do
        if l.m.line or not L.Story.known(l) then
            continue -- the secure line is in the phone app only, and not known yet
        end
        local p = l.phase
        local selectable = ((p == "home" or p == "waiting") and not on_mission()) or p == "called" or p == "spawning"
            or p == "coming" or p == "with_you"
        table.insert(out, UI.action(l.m.name, function()
            select_member(l)
        end, {
            id = l.m.id,
            badge = status_text(l),
            disabled = not selectable,
            detail = { title = l.m.name, body = detail_body(l) },
        }))
    end
    return out
end

L.page = UI.page({
    title = APP_TITLE,
    on_open = function(_p: any)
        crew_list:set_rows(rows())
    end,
})
L.page.refresh = function(_self: any)
    crew_list:set_rows(rows())
end
crew_list = L.page:add_tab({ name = "联系人", rows = {} })

-- The Crew app on the phone ----------------------------------------------------------------
-- Tapping the tile puts Crew on the phone's own screen while the phone stays in
-- your hand. Crew draws into a render target of its own with the game's
-- renderer (script sprites, the game's fonts) and swaps it onto the handset in
-- place of the phone's screen; closing gives the phone its screen back. This is
-- the swap phone-kit uses (github.com/dazacode/phone-kit, worked out by
-- vise-trailer and Palmshift): the game takes it only after a home-screen tile
-- was tapped, not from the lock or home screen itself.
--
-- While Crew is on screen the phone's own controls are off, so the home screen
-- underneath doesn't move. Up/Down (D-pad, arrows) pick a member; A, Enter or
-- Shift opens their card and presses its button; B, Backspace or R goes back,
-- and from the list returns to the home screen. Putting the phone away closes
-- it. If the phone's screen can't be taken, the tile opens the full Crew page.

local RT_W, RT_H, RT_FORMAT = 690, 1206, 28 -- what phone-kit, Palmshift and vise-trailer use
local WARM_DRAWS = 3 -- draws into our target before it goes on the handset
local FIND_S = 1.5 -- the handset can take a moment to reach the hand after the tap
local SWAP_S = 3.0 -- how long the phone's own screen id may read invalid before giving up
local SETTLE_S = 0.5 -- the game draws a frame or two behind: keep ours alive this long after giving back
local BLOCK_AFTER_S = 0.3 -- keep the phone's controls off this long after closing

-- Controls the phone's screens and the player react to, off while Crew is up:
-- phone-kit's list (from Palmshift) plus the INPUT_CELLPHONE_* actions (joaat of
-- the names; CANCEL 0xDD833287 and INPUT_PHONE 0x4CF871D0 are known to match).
local BLOCK: { number } = {
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, 0x4403F97F, 0xB1DA5574, 0x05CA7C52,
    0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4, 0x65F9EC5B, 0x82A9B758, 0xDEB34313,
    0x43DBF61F, 0x37933367, 0xC7B5340A, 0x308588E6, 0x22A3B800, 0x156F7119,
    0xD596CFB0, 0x771D6E13, 0x7C0162C0, 0x4CF871D0,
    0xD2EE3B1E, 0x82196002, 0x3ABBE990, 0xD25EFDCD, 0xDC264018, 0xDD833287,
    0xD2C28BB4, 0xBE354011, 0xCB4E1798, 0x47CD0F3B,
}

-- Keyboard keys and pad buttons for each action. The phone's own hints use
-- Shift for Select and R for Exit, so those work here too.
local KEYS = {
    up = { keys = { "UP" }, pad = { "DPAD_UP" } },
    down = { keys = { "DOWN" }, pad = { "DPAD_DOWN" } },
    left = { keys = { "LEFT" }, pad = { "DPAD_LEFT" } },
    right = { keys = { "RIGHT" }, pad = { "DPAD_RIGHT" } },
    accept = { keys = { "ENTER", "LSHIFT", "RSHIFT" }, pad = { "A" } },
    back = { keys = { "BACKSPACE", "R" }, pad = { "B" } },
}
local REPEAT_DELAY, REPEAT_EVERY = 0.35, 0.07 -- a held Up/Down repeats, like a menu list
local INPUT_SETTLE_S = 0.4 -- after a page change, ignore Select this long (a fast double tap must not press pay)

local C = L.fill(L.C, {
    bg = { 12, 12, 16, 1 },
    text = { 249, 249, 249, 1 },
    muted = { 160, 158, 168, 1 },
    faint = { 255, 255, 255, 0.08 },
    line = { 255, 255, 255, 0.10 },
    select = { 255, 255, 255, 0.14 },
    accent = { 253, 138, 180, 1 }, -- the game's pink
    ink = { 20, 20, 26, 1 },
    green = { 96, 214, 120, 1 },
    amber = { 246, 190, 70, 1 },
    red = { 236, 86, 86, 1 },
    grey = { 130, 128, 136, 1 },
})

local app = L.fill(L.app, {
    open = false,
    view = "list" :: "list" | "card" | "options" | "outfits" | "weapons" | "wear" | "wearpick" | "thread",
    tab = "crew" :: "crew" | "abilities" | "secure", -- the list's tabs
    thread = nil :: string?, -- the secure thread open (a contact's id)
    tscroll = 0.0, -- the thread scrolled up from its newest message
    tbtn = 1, -- the offer's focused button: 1 take, 2 not now
    btn = 1, -- the card's focused button: 1 their main one, 2 their ability, 3 Options
    opt = 1, -- the row picked in Options
    osel = 1, -- the outfit picked in the outfit list
    oscroll = 0, -- outfit list: rows scrolled past the top
    wsel = 1, -- the weapon picked in the weapon list
    wscroll = 0, -- weapon list: rows scrolled past the top
    gsel = 1, -- the slot picked in the gear screen
    gsel2 = 1, gscroll = 0, -- the style picked in the picker and rows scrolled past
    gpick_slot = "", -- the kind the picker lists
    gpick_rows = {} :: { any }, -- rows of the picker
    wslots = nil :: { any }?, -- the kinds this companion's wardrobe has pieces for
    sel = 1,
    member = nil :: Live?,
    opened_at = 0.0,
    enter_at = 0.0, -- when the current view opened; Select is ignored briefly after a page change
    seen_view = "",
    block_until = 0.0,
    hold_back = false, -- keep the phone's controls off until Back is let go
    held = {} :: { [string]: number }, -- action -> time of its next repeat
})

-- Our render target and the swap. `phase`: "off", "attaching", "on", "giving_back".
local scr = L.fill(L.scr, {
    phase = "off",
    id = nil :: number?,
    phone = nil :: string?,
    original = nil :: number?,
    draws = 0,
    settle_at = 0.0,
    said_draw_error = false,
})

local function phone_out(): boolean
    local g = vise.gameui
    if type(g) ~= "table" or type(g.phone) ~= "table" or type(g.phone.is_open) ~= "function" then
        return false
    end
    local ok, v = pcall(g.phone.is_open)
    return ok and v == true
end
L.phone_out = phone_out

local function open_page()
    if not UI.is_open(L.page) then
        L.page:open()
    end
end

-- The phone in the player's hand (its model matches the ped's phone model).
local function hand_phone(): string?
    local me = player_ped()
    if me == nil then
        return nil
    end
    local okm, model = call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u64", me)
    if not okm or model == nil then
        return nil
    end
    for _, side in { "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND", "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND" } do
        local ok, e = call(side, "h->h", me)
        if ok and vise.native.handle_valid(e) then
            local oke, em = call("ENTITY::GET_ENTITY_MODEL", "h->u64", e)
            if oke and em == model then
                return e
            end
        end
    end
    return nil
end

local function screen_of(e: string): number?
    local ok, id = call("HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", e, 0)
    return if ok and type(id) == "number" then id else nil
end

local function set_screen(e: string, id: number)
    call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", e, 0, id)
end
L.set_screen = set_screen

local function free_target()
    if scr.id ~= nil then
        call("GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", scr.id)
    end
    scr.phase, scr.id, scr.phone, scr.original, scr.draws = "off", nil, nil, nil, 0
end
L.free_target = free_target

-- Starts giving the phone its own screen back (then frees ours after SETTLE_S).
local function give_back()
    if scr.phase == "off" or scr.phase == "giving_back" then
        return
    end
    if scr.phase == "on" and scr.phone ~= nil and scr.original ~= nil and vise.native.handle_valid(scr.phone) then
        set_screen(scr.phone, scr.original)
    end
    scr.phase, scr.settle_at = "giving_back", vise.time.clock() + SETTLE_S
end

local function selectable(l: Live): boolean
    local p = l.phase
    return ((p == "home" or p == "waiting") and not on_mission()) or p == "called" or p == "spawning" or p == "coming" or p == "with_you"
end

local function status_color(l: Live): { number }
    local p = l.phase
    if p == "with_you" then
        return C.green
    elseif p == "called" or p == "spawning" or p == "coming" or p == "leaving" or p == "waiting" then
        return C.amber
    elseif p == "hospital" then
        return C.red
    elseif on_mission() then
        return C.grey
    end
    return C.green
end

-- The one thing the card's button does now, or nil (with why) when nothing can be done.
local function card_action(l: Live): (string?, string?)
    local p = l.phase
    if l.m.line then
        return "Call", nil -- the secure line, even mid-mission
    end
    if p == "home" or p == "waiting" then
        if on_mission() then
            return nil, "任务期间无法联系。"
        end
        local fee = L.recruit_fee(l)
        local bank = if fee > 0 then L.bank_balance() else nil
        if bank ~= nil and bank < fee then
            return nil, string.format("带 %s 同行需要 %s，银行存款不足。", l.m.name, Cash.format(fee))
        end
        return "Call", nil
    elseif p == "called" or p == "spawning" then
        return "Cancel call", nil
    elseif p == "coming" or p == "with_you" then
        if riding_with_you(l) then
            return nil, "先停车并下车；" .. l.m.name .. " 会和你一起下车。"
        end
        return "Send home", nil
    elseif p == "hospital" then
        return nil, "正在恢复，很快回来。"
    elseif p == "leaving" then
        return nil, "正在回家。"
    end
    return nil, nil
end
L.card_action = card_action

-- Labels shown for the card's internal actions (the keys stay in English).
local function action_text(label: string): string
    if label == "Call" then
        return "呼叫"
    elseif label == "Cancel call" then
        return "取消呼叫"
    elseif label == "Send home" then
        return "送回家"
    end
    return label
end

-- Whether the card has Options: any time they can be called, or are with you
-- (in the car too: that's when you'd plan).
function L.card_options(l: Live): boolean
    return not l.m.line and selectable(l)
end

local bag_warned: { [Live]: number } = {} -- "they've got a bag" said, before sending them home

local function do_action(l: Live)
    local label = card_action(l)
    if l.m.line then
        L.play_sound("call")
        Secure.enter(l.m.id, true)
        return
    end
    if label == "Call" then
        L.call_over(l) -- in what they last wore (Options changes it); plays the call chime
    elseif label == "Cancel call" then
        L.play_sound("select")
        L.refund_fee(l)
        L.set_phase(l, "home")
    elseif label == "Send home" then
        L.play_sound("select")
        local now = vise.time.clock()
        if l.ped ~= nil and L.Give.has_bag(l.ped) and now > (bag_warned[l] or -100) + 15 then
            bag_warned[l] = now
            Notice.show(string.format("%s 还拿着一个包。先拿走它，或再按一次让 %s 连包一起回家。",
                l.m.name, l.m.name), 6)
            return
        end
        L.send_off(l, "sent home")
    else
        return
    end
    app.view = "list"
end

local function cap(c: number, face: string?): number
    return Draw.cap_size(c, face or "plain")
end
L.cap = cap

-- Portraits stay loaded while they're drawn. The game has a fixed number of
-- picture slots, fewer than the crew has faces: when one won't load, the outfit
-- previews are let go, then the face drawn longest ago, and it's tried again.
-- Same names as the kit gives them, so the ones already loaded are found again.
local faces: { [string]: { key: string, name: string, used: number } } = {}
local face_retry: { [string]: number } = {}
local face_logged: { [string]: boolean } = {}
local release_previews_now: () -> () = function() end
-- Lets go of the face drawn longest ago (not one drawn this moment). True if one went.
local function release_oldest_face(now: number): boolean
    local old, at = nil :: string?, now - 0.5
    for path, f in faces do
        if f.used < at then
            old, at = path, f.used
        end
    end
    if old == nil then
        return false
    end
    local f = faces[old]
    faces[old] = nil
    local g = (vise :: any).gameui
    if type(g) == "table" and type(g.picture_release) == "function" then
        pcall(g.picture_release, f.key)
    end
    return true
end

local function face_pic(path: string): { key: string, name: string }?
    local now = vise.time.clock()
    local f = faces[path]
    if f ~= nil then
        f.used = now
        return f
    end
    if now < (face_retry[path] or 0) then
        return nil
    end
    local g = (vise :: any).gameui
    if type(g) ~= "table" or type(g.picture_load) ~= "function" then
        return nil
    end
    local name = "ui_kit_" .. string.gsub(path, "[^%w]", "_")
    local ok, key, why = pcall(g.picture_load, path, name)
    if not (ok and type(key) == "string") then
        release_previews_now()
        if release_oldest_face(now) then
            ok, key, why = pcall(g.picture_load, path, name)
        end
    end
    if ok and type(key) == "string" then
        f = { key = key, name = name, used = now }
        faces[path] = f
        return f
    end
    face_retry[path] = now + 0.5
    if not face_logged[path] then
        face_logged[path] = true
        log("portrait " .. path .. " not loaded: " .. tostring(if ok then why else key) .. "; trying again")
    end
    return nil
end
L.face_pic = face_pic

local function avatar(l: Live, cx: number, cy: number, d: number)
    local face = if l.m.face ~= nil then face_pic(l.m.face) else nil
    if face ~= nil then
        Draw.shape("circle", cx - d / 2, cy - d / 2, d, d, C.line)
        Draw.image(face, cx - d / 2, cy - d / 2, d, d)
        return
    end
    Draw.shape("circle", cx - d / 2, cy - d / 2, d, d, C.accent)
    local s = cap(d * 0.42, "condensed")
    UI.text(string.upper(string.sub(l.m.name, 1, 1)), cx, cy - d * 0.21, {
        size = s, face = "condensed", color = C.ink, align = "center", capline = true,
    })
end

-- Secure messages -------------------------------------------------------------------------
-- The crew keep work off the phone's own Messages: Crew has an encrypted channel
-- of its own (the Secure tab). Niko has a row in the phone's Contacts; calling
-- him connects his secure line here. A thread is saved per contact.

-- The Crew app's page drawing. One table, not six locals: crew.luau sits at
-- Luau's limit of 200 locals in one scope.
-- What Options lists for them: the outfit while they can still change, the weapon pick,
-- the roles, and Call when they can be called.
type OptionRow = { kind: string, role: any }
local function option_rows(l: Live): { OptionRow }
    local out: { OptionRow } = {}
    if l.m.dog then
        local list = l.m.outfits
        if list ~= nil and #list > 1 and (l.phase == "home" or l.phase == "waiting") then
            table.insert(out, { kind = "outfit" })
        end
        table.insert(out, { kind = "feed" })
        if card_action(l) == "Call" then
            table.insert(out, { kind = "call" })
        end
        return out
    end
    local list = l.m.outfits
    if list ~= nil and #list > 1 and (l.phase == "home" or l.phase == "waiting") then
        table.insert(out, { kind = "outfit" })
    end
    table.insert(out, { kind = "weapon" })
    table.insert(out, { kind = "wear" })
    for _, role in L.Cover.ROLES do
        table.insert(out, { kind = "role", role = role })
    end
    if card_action(l) == "Call" then
        table.insert(out, { kind = "call" })
    end
    return out
end

local View: any = {}

function View.list(x: number, y: number, w: number, h: number, pad: number)
    local title_cap = h * 0.042
    UI.text(APP_TITLE, x + pad, y + h * 0.075, { size = cap(title_cap, "condensed"), face = "condensed",
        color = C.text, capline = true })
    local with_you, contacts = 0, 0
    for _, l in crew do
        if l.phase == "with_you" then
            with_you += 1
        end
        if not l.m.line and L.Story.known(l) then
            contacts += 1
        end
    end
    local sub = L.Who.name() .. "的手机  ·  " .. (if with_you > 0 then string.format("%d 人同行", with_you)
        else string.format("%d 位联系人", contacts))
    UI.text(sub, x + pad, y + h * 0.075 + title_cap + h * 0.022, { size = cap(h * 0.022), color = C.muted,
        capline = true })
    -- The tabs: everyone, or just those with an ability. Left/Right switch.
    local th = h * 0.05
    local ty = y + h * 0.17
    local tw = (w - pad * 2) / 3
    Draw.round_rect(x + pad, ty, w - pad * 2, th, th / 2, C.faint)
    for i, tab in { { "联系人", "crew" }, { "能力", "abilities" }, { "消息", "secure" } } do
        local name, id = tab[1], tab[2]
        local on = id == app.tab
        local tx = x + pad + (i - 1) * tw
        if on then
            Draw.round_rect(tx + 4, ty + 4, tw - 8, th - 8, (th - 8) / 2, C.text)
        end
        local tc = th * 0.3
        UI.text(name, tx + tw / 2, ty + (th - tc) / 2, { size = cap(tc, "bold"), face = "bold",
            color = if on then C.ink else C.muted, align = "center", capline = true })
        if id == "secure" and Secure.unread_total() > 0 then
            -- Unread secure messages.
            local dd = th * 0.16
            local lw = Draw.measure(name, cap(tc, "bold"), "bold")
            Draw.shape("circle", tx + tw / 2 + lw / 2 + dd * 0.6, ty + (th - tc) / 2 - dd * 0.4, dd, dd, C.accent)
        end
    end
    local top = ty + th + h * 0.02
    if app.tab == "secure" then
        Secure.draw_rows(x, top, w, y + h - pad, pad, h)
        return
    end
    local list = Ability.shown()
    local row_h = h * 0.115
    local d = row_h * 0.62
    local visible = math.max(1, math.floor((y + h - pad - top) / row_h))
    local first = math.clamp(app.sel - math.floor(visible/2), 1, math.max(1, #list-visible+1))
    for i = first, math.min(#list, first+visible-1) do
        local l = list[i]
        local ry = top + (i - first) * row_h
        if ry + row_h > y + h - pad then
            break
        end
        if i == app.sel then
            Draw.round_rect(x + pad * 0.5, ry + 2, w - pad, row_h - 4, row_h * 0.18, C.select)
        end
        avatar(l, x + pad + d / 2, ry + row_h / 2, d)
        local tx = x + pad + d + pad * 0.8
        local maxw = x + w - pad - tx
        local name_cap = row_h * 0.17
        UI.text(l.m.name, tx, ry + row_h * 0.27, { size = cap(name_cap, "bold"), face = "bold", color = C.text,
            capline = true, max_width = maxw })
        local dot = row_h * 0.11
        local sy = ry + row_h * 0.27 + name_cap + row_h * 0.14
        local stat_cap = row_h * 0.13
        local stat, stat_color, stat_live = status_text(l), status_color(l), selectable(l)
        if app.tab == "abilities" then
            -- The ability and where it stands, instead of where they are.
            local kind, line = Ability.state(l)
            local ab = Ability.list[l.m.id]
            stat_live = kind == "ready" or kind == "idle" or kind == "active"
            stat_color = if stat_live then C.green elseif kind == "cooldown" then C.amber else C.grey
            stat = ab.name .. "：" .. (if ab.passive and kind == "idle" then "未同行"
                elseif kind == "active" then "生效中" elseif stat_live then "就绪"
                else string.gsub(line, "。$", ""))
            if ab.passive and kind == "idle" then
                stat_live, stat_color = false, C.grey
            end
        end
        Draw.shape("circle", tx, sy + (stat_cap - dot) / 2, dot, dot, stat_color)
        UI.text(stat, tx + dot + pad * 0.35, sy, { size = cap(stat_cap),
            color = if stat_live then C.muted else C.grey, capline = true, max_width = maxw - dot - pad * 0.35 })
        if i < #list then
            Draw.rect(tx, ry + row_h - 1, x + w - pad - tx, 1, C.line)
        end
    end
end

-- The ability on its card: what it does, then Cost and Cooldown rows (a bold
-- label, the value beside it) and, until you're friends, the price it drops to.
-- Laid out with exact measurements first (Draw.text's measure mode) and set
-- smaller until it fits above the relationship.
function View.ability_info(l: Live, x: number, y: number, w: number, room: number, small: number)
    local desc, rows, note = Ability.info(l)
    local function lay(bs: number, draw: boolean): number
        local label_w = 0
        for _, r in rows do
            label_w = math.max(label_w, Draw.measure(r[1], cap(bs, "bold"), "bold"))
        end
        label_w += bs * 1.1
        local function put(text: string, tx: number, ty: number, o: any): number
            o.measure = not draw
            local _, th = Draw.text(text, tx, ty, o)
            return th
        end
        local ty = y + put(desc, x, y, { size = cap(bs), color = C.muted, wrap = w, capline = true,
            line_gap = bs * 0.5 }) + bs * 1.2
        for i, r in rows do
            put(r[1], x, ty, { size = cap(bs, "bold"), face = "bold", color = C.text, capline = true })
            local vh = put(r[2], x + label_w, ty, { size = cap(bs), color = C.muted, wrap = w - label_w,
                capline = true, line_gap = bs * 0.5 })
            ty += math.max(vh, bs) + (if i < #rows then bs * 0.75 else 0)
        end
        if note ~= "" then
            ty += bs * 0.75
            ty += put(note, x, ty, { size = cap(bs * 0.9), color = C.muted, wrap = w, capline = true,
                line_gap = bs * 0.45 })
        end
        return ty - y
    end
    local bs = small
    for _ = 1, 14 do
        if lay(bs, false) <= room then
            break
        end
        bs *= 0.93
    end
    lay(bs, true)
end

function View.card(l: Live, x: number, y: number, w: number, h: number, pad: number)
    local d = w * 0.30
    local cy = y + h * 0.17
    avatar(l, x + w / 2, cy, d)
    local name_cap = h * 0.036
    local ny = cy + d / 2 + h * 0.035
    UI.text(l.m.name, x + w / 2, ny, { size = cap(name_cap, "condensed"), face = "condensed", color = C.text,
        align = "center", capline = true, max_width = w - pad * 2 })
    local small = h * 0.021
    local ry = ny + name_cap + h * 0.022
    local on_ability = app.tab == "abilities" and Ability.list[l.m.id] ~= nil
    UI.text(if on_ability then Ability.list[l.m.id].name else l.m.role, x + w / 2, ry, { size = cap(small),
        color = C.muted, align = "center", capline = true,
        max_width = w - pad * 2 })
    -- status pill (not on the Abilities tab: where they are doesn't matter for a phone job)
    local by = ry + small + h * 0.04
    local st = status_text(l)
    local sy = ry + small + h * 0.03
    local s_size = cap(small)
    local tw = Draw.measure(st, s_size, "plain")
    local dot = small * 0.9
    local pw = tw + dot + pad * 1.3
    local ph = small * 2.3
    local px = x + (w - pw) / 2
    if not on_ability then
        Draw.round_rect(px, sy, pw, ph, ph / 2, C.faint)
        Draw.shape("circle", px + pad * 0.5, sy + (ph - dot) / 2, dot, dot, status_color(l))
        UI.text(st, px + pad * 0.5 + dot + pad * 0.3, sy + (ph - small) / 2, { size = s_size, color = C.text,
            capline = true })
        by = sy + ph + h * 0.04
    end
    -- the button (or why there's none)
    local label, why = card_action(l)
    local bh = h * 0.085
    local bx, bw = x + pad, w - pad * 2
    local bty = y + h - pad - bh
    local ab = Ability.list[l.m.id]
    local focus = Ability.focus(l)
    if ab ~= nil then
        -- Their ability's button at the bottom, with where it stands just above it.
        local kind, line = Ability.state(l)
        local ab_label, live = Ability.label(l), kind == "ready"
        local lsize, lgap = cap(small * 0.9), small * 0.45
        local ly
        if ab.passive then
            -- Always on: no button, just whether it's on now, where the button would be.
            ly = bty + (bh - small * 0.9) / 2
            UI.text(line, x + w / 2, ly, { size = lsize, color = if kind == "active" then C.green else C.muted,
                align = "center", capline = true, wrap = bw, line_gap = lgap })
        else
            Ability.button(ab_label, bx, bty, bw, bh, focus == 2, live)
            -- The line above it can run to two or three lines: measure its real wrapped height.
            local _, lh = Draw.text(line, x + w / 2, 0, { size = lsize, color = C.muted, align = "center",
                wrap = bw, line_gap = lgap, capline = true, measure = true })
            ly = bty - h * 0.018 - lh
            UI.text(line, x + w / 2, ly, { size = lsize, color = C.muted, align = "center", capline = true,
                wrap = bw, line_gap = lgap })
        end
        -- From the Abilities tab that's all the card offers: no Call or Send home.
        bty = if app.tab == "abilities" then ly else ly - h * 0.03 - bh
    end
    if ab ~= nil and app.tab == "abilities" then
        -- (nothing more)
    elseif label ~= nil then
        local fee = if label == "Call" then L.recruit_fee(l) else 0
        local shown = action_text(label)
        if fee > 0 then shown = "呼叫  " .. Cash.format(fee) end
        if L.card_options(l) then
            local gap = pad * 0.4
            local ow = (bw - gap) * 0.36
            Ability.button(shown, bx, bty, bw - gap - ow, bh, focus == 1, true)
            Ability.button("选项", bx + bw - ow, bty, ow, bh, focus == 3, true)
        else
            Ability.button(shown, bx, bty, bw, bh, focus == 1, true)
        end
    elseif L.card_options(l) then
        -- In the car, or a call you can't pay for: Options is still there, with why above it.
        Ability.button("选项", bx, bty, bw, bh, focus == 3, true)
        if why ~= nil then
            local lsize, lgap = cap(small * 0.9), small * 0.45
            local _, wh = Draw.text(why, x + w / 2, 0, { size = lsize, color = C.muted, align = "center",
                wrap = bw, line_gap = lgap, capline = true, measure = true })
            bty -= h * 0.018 + wh
            UI.text(why, x + w / 2, bty, { size = lsize, color = C.muted, align = "center", capline = true,
                wrap = bw, line_gap = lgap })
        end
    elseif why ~= nil then
        UI.text(why, x + w / 2, bty + bh * 0.2, { size = cap(small), color = C.muted, align = "center",
            wrap = bw, capline = true })
    end
    -- the relationship: "Relationship  Friend", over one pip per level (five),
    -- lit up to the level they're at
    local level, lv = L.bond_level(l.saved)
    local rel = cap(small * 0.9)
    local pip_h = math.max(3, h * 0.008)
    local pip_y = bty - h * 0.03 - pip_h
    local label_y = pip_y - h * 0.014 - small * 0.9
    UI.text("关系", x + pad, label_y, { size = rel, color = C.muted, capline = true })
    UI.text(lv.name, x + w - pad, label_y, { size = cap(small * 0.9, "bold"), face = "bold", color = C.text,
        align = "right", capline = true })
    local gap = pad * 0.35
    local pip_w = (w - pad * 2 - gap * (#BOND_LEVELS - 1)) / #BOND_LEVELS
    for i = 1, #BOND_LEVELS do
        Draw.round_rect(x + pad + (i - 1) * (pip_w + gap), pip_y, pip_w, pip_h, pip_h / 2,
            if i <= level then C.text else C.line)
    end
    -- The bio (or the ability's description), last: it gets the room between the
    -- top of the card and the relationship, and is set smaller if it would run into it.
    local bio=l.m.bio
    local away=L.away_from_hq(l) and l.phase=="home" and not on_mission() and not on_ability
    if away and l.m.id=="brian" then bio="上午 9 点到下午 6 点在码头。下班后回后院的家。" end
    local room = label_y - h * 0.03 - by - (if away then h * 0.04 + small else 0)
    if on_ability then
        View.ability_info(l, x + pad, by, w - pad * 2, room, small)
        return
    end
    local bs = small
    for _ = 1, 6 do
        local lines = math.ceil(Draw.measure(bio, cap(bs), "plain") / ((w - pad * 2) * 0.9))
        if lines * bs * 1.5 - bs * 0.5 <= room then break end
        bs *= 0.94
    end
    local _, bio_h = UI.text(bio, x + pad, by, { size = cap(bs), color = C.muted, wrap = w - pad * 2, capline = true,
        line_gap = bs * 0.5 })
    if away then
        -- Under the bio, however many lines it runs to.
        UI.text("按方向键下  /  设置导航点",x+w/2,by+bio_h+h*0.04,{size=cap(small),color=C.text,align="center",capline=true})
    end
end

-- Options: what they wear, and their job if it comes to a robbery. Kept for next time.
function View.options(l: Live, x: number, y: number, w: number, h: number, pad: number)
    local title_cap = h * 0.042
    UI.text("选项", x + pad, y + h * 0.075, { size = cap(title_cap, "condensed"), face = "condensed",
        color = C.text, capline = true })
    UI.text(l.m.name, x + pad, y + h * 0.075 + title_cap + h * 0.022, { size = cap(h * 0.022), color = C.muted,
        capline = true })
    local list = option_rows(l)
    app.opt = math.clamp(app.opt, 1, #list)
    local row_h = h * 0.07
    local name_cap, small = row_h * 0.25, h * 0.02
    local ry = y + h * 0.19
    local mine = L.Cover.role(l)
    local said_role = false
    for i, r in list do
        local on = i == app.opt
        if r.kind == "call" then
            local fee = L.recruit_fee(l)
            local bh = h * 0.085
            Ability.button(if fee > 0 then "呼叫  " .. Cash.format(fee) else "呼叫", x + pad, y + h - pad - bh,
                w - pad * 2, bh, on, true)
            continue
        end
        if r.kind == "role" and not said_role then
            said_role = true
            UI.text("抢劫分工", x + pad, ry + small, { size = cap(small), color = C.muted, capline = true })
            ry += small * 3
        end
        if on then
            Draw.round_rect(x + pad * 0.5, ry + 2, w - pad, row_h - 4, row_h * 0.25, C.select)
        end
        local ty = ry + (row_h - name_cap) / 2
        local o: any = { size = cap(name_cap, "bold"), face = "bold", color = if on then C.text else C.muted,
            capline = true, max_width = w * 0.42 }
        if r.kind == "outfit" then
            local worn = (l.m.outfits :: any)[L.outfit_index(l)]
            UI.text(if l.m.dog then "外观" else "服装", x + pad, ty, o)
            UI.text(if worn ~= nil then worn.name else "", x + w - pad, ty, { size = cap(name_cap), color = C.muted,
                align = "right", capline = true, max_width = w * 0.5 })
            ry += row_h + h * 0.02
        elseif r.kind == "feed" then
            UI.text("喂食", x + pad, ty, o)
            UI.text(string.format("饥饿度 %d%%", hunger_pct(l)), x + w - pad, ty, { size = cap(name_cap),
                color = C.muted, align = "right", capline = true, max_width = w * 0.5 })
            ry += row_h + h * 0.02
        elseif r.kind == "weapon" then
            UI.text("武器", x + pad, ty, o)
            UI.text(L.weapon_choice_text(l.saved.weapon), x + w - pad, ty, { size = cap(name_cap), color = C.muted,
                align = "right", capline = true, max_width = w * 0.5 })
            ry += row_h + h * 0.02
        elseif r.kind == "wear" then
            UI.text("款式配发", x + pad, ty, o)
            local n = 0
            local wear = l.saved.wear
            if wear ~= nil then
                for _ in pairs(wear) do
                    n += 1
                end
            end
            UI.text(if n > 0 then string.format("已配发 %d 项", n) else "未配发", x + w - pad, ty,
                { size = cap(name_cap), color = C.muted, align = "right", capline = true, max_width = w * 0.5 })
            ry += row_h + h * 0.02
        else
            UI.text(r.role.name, x + pad, ty, o)
            if r.role.id == mine.id then
                local dot = row_h * 0.18
                Draw.shape("circle", x + w - pad - dot, ry + (row_h - dot) / 2, dot, dot, C.accent)
            end
            ry += row_h
        end
    end
    -- What the role picked does (or the one they have, off the roles).
    local at = list[app.opt]
    if at ~= nil and at.kind == "weapon" then
        UI.text("给这名队友配发武器：按我的装备配发（主角身上带的枪）。", x + pad, ry + h * 0.03,
            { size = cap(small), color = C.muted, wrap = w - pad * 2, capline = true, line_gap = small * 0.5 })
        return
    end
    if at ~= nil and at.kind == "wear" then
        UI.text("给这名队友配发眼镜、帽子、面巾、防弹衣：按主角当前穿的那款，下次召唤或主角换装时同伴换上。", x + pad,
            ry + h * 0.03, { size = cap(small), color = C.muted, wrap = w - pad * 2, capline = true,
            line_gap = small * 0.5 })
        return
    end
    if at ~= nil and at.kind == "feed" then
        UI.text("拿着食物（Food & Drink）靠近洛可，选「喂食」：消耗手里的一份食物，饥饿度回满。一天不喂会饿到走不动。",
            x + pad, ry + h * 0.03, { size = cap(small), color = C.muted, wrap = w - pad * 2, capline = true,
            line_gap = small * 0.5 })
        return
    end
    if l.m.dog then
        return -- no robbery role line for Rocco
    end
    local role = if at ~= nil and at.kind == "role" then at.role else mine
    UI.text(role.about, x + pad, ry + h * 0.03, { size = cap(small), color = C.muted, wrap = w - pad * 2,
        capline = true, line_gap = small * 0.5 })
end

-- The status bar: the game's clock, as the phone's own screens show it.
function View.status_bar(w: number, bar: number, pad: number)
    local okh, hh = call("CLOCK::GET_CLOCK_HOURS", "->i32")
    local okm, mm = call("CLOCK::GET_CLOCK_MINUTES", "->i32")
    if okh and okm and type(hh) == "number" and type(mm) == "number" then
        local c = bar * 0.34
        UI.text(string.format("%d:%02d", hh, mm), pad, (bar - c) / 2, { size = cap(c, "bold"), face = "bold",
            color = C.text, capline = true })
    end
    local _ = w
end

-- Outfit pictures. VISE holds about 16 MB of pictures in all; the kit's font
-- atlas takes 8 of it and the portraits 2.6, so only the picked outfit's
-- picture is kept (675 KB); the rest are let go once unused.
local PREVIEW_KEEP_S = 0.5
type Preview = { key: string, name: string, used: number }
local previews: { [string]: Preview } = {}
-- A picture that didn't load is tried again a moment later (after making room),
-- not left grey until the app closes.
local preview_failed: { [string]: number } = {}
local preview_logged: { [string]: boolean } = {}

local function release_preview(path: string)
    local p = previews[path]
    if p == nil then
        return
    end
    previews[path] = nil
    local g = (vise :: any).gameui
    if type(g) == "table" and type(g.picture_release) == "function" then
        pcall(g.picture_release, p.key)
    end
end

local function release_previews()
    for path in previews do
        release_preview(path)
    end
    table.clear(face_retry)
    table.clear(preview_failed) -- tried again next time
    table.clear(preview_logged)
end
L.release_previews = release_previews

release_previews_now = function()
    for path in previews do
        release_preview(path)
    end
end

-- Loads (when it may) and returns the picture at `path`.
local function preview(path: string, may_load: boolean): Preview?
    local p = previews[path]
    if p == nil and may_load and vise.time.clock() >= (preview_failed[path] or 0) then
        local g = (vise :: any).gameui
        local name = "crew_" .. string.gsub(path, "[^%w]", "_")
        local ok, key, why = pcall(g.picture_load, path, name)
        if not (ok and type(key) == "string") and release_oldest_face(vise.time.clock()) then
            ok, key, why = pcall(g.picture_load, path, name) -- a face not on screen made room
        end
        if ok and type(key) == "string" then
            p = { key = key, name = name, used = 0 }
            previews[path] = p
        else
            preview_failed[path] = vise.time.clock() + 0.4
            if not preview_logged[path] then
                preview_logged[path] = true
                log("picture " .. path .. " not loaded: " .. tostring(if ok then why else key) .. "; trying again")
            end
        end
    end
    return p
end

-- Keeps the pictures around the picked outfit and lets the others go.
function View.tend_previews(list: { Outfit }, sel: number)
    local now = vise.time.clock()
    local loaded_one = false
    local n = #list
    -- Only the one on screen: with the font atlas and the portraits there's no
    -- room for its neighbours too.
    for _, d in { 0 } do
        local o = list[((sel - 1 + d) % n) + 1]
        if o ~= nil and o.pic ~= nil then
            local pic = o.pic :: string
            local had = previews[pic] ~= nil
            local p = preview(pic, not loaded_one)
            if p ~= nil then
                p.used = now
                if not had then
                    loaded_one = true
                end
            elseif d == 0 then
                -- The one on screen couldn't load: let every other preview go to
                -- make room, and don't fetch the neighbours until it's in.
                for path in previews do
                    if path ~= pic then
                        release_preview(path)
                    end
                end
                break
            end
        end
    end
    for path, p in previews do
        if now - p.used > PREVIEW_KEEP_S then
            release_preview(path)
        end
    end
end

function View.outfits(l: Live, x: number, y: number, w: number, h: number, pad: number)
    local list = l.m.outfits or {}
    local title_cap = h * 0.042
    UI.text(if l.m.dog then "外观" else "服装", x + pad, y + h * 0.075, { size = cap(title_cap, "condensed"),
        face = "condensed", color = C.text, capline = true })
    UI.text(string.format("第 %d / %d 件", app.osel, #list), x + w - pad, y + h * 0.075 + title_cap * 0.3,
        { size = cap(h * 0.022), color = C.muted, align = "right", capline = true })
    UI.text(l.m.name .. (if l.m.dog then " 的外观" else " 的穿着"), x + pad, y + h * 0.075 + title_cap + h * 0.022,
        { size = cap(h * 0.022), color = C.muted, capline = true })
    local chosen = list[app.osel]
    -- the picture of the outfit picked
    local ph = h * 0.42
    local pw = ph * 0.75
    local px, py = x + (w - pw) / 2, y + h * 0.17
    Draw.round_rect(px - 3, py - 3, pw + 6, ph + 6, 6, C.line)
    if #list > 0 then
        View.tend_previews(list, app.osel)
    end
    local pic = if chosen ~= nil and chosen.pic ~= nil then previews[chosen.pic :: string] else nil
    if pic ~= nil then
        Draw.image({ key = pic.key, name = pic.name }, px, py, pw, ph)
    else
        Draw.rect(px, py, pw, ph, C.select)
    end
    -- the list under it
    local bh = h * 0.075
    local bty = y + h - pad - bh
    local top = py + ph + h * 0.03
    local row_h = h * 0.06
    local rows = math.max(1, math.floor((bty - h * 0.02 - top) / row_h))
    if app.osel - app.oscroll > rows then
        app.oscroll = app.osel - rows
    elseif app.osel - app.oscroll < 1 then
        app.oscroll = app.osel - 1
    end
    local current = L.outfit_index(l)
    for r = 1, rows do
        local i = app.oscroll + r
        local o = list[i]
        if o == nil then
            break
        end
        local ry = top + (r - 1) * row_h
        if i == app.osel then
            Draw.round_rect(x + pad * 0.5, ry + 2, w - pad, row_h - 4, row_h * 0.25, C.select)
        end
        local name_cap = row_h * 0.27
        UI.text(o.name, x + pad, ry + (row_h - name_cap) / 2, { size = cap(name_cap, "bold"), face = "bold",
            color = if i == app.osel then C.text else C.muted, capline = true, max_width = w - pad * 3 })
        if i == current then
            local dot = row_h * 0.2
            Draw.shape("circle", x + w - pad - dot, ry + (row_h - dot) / 2, dot, dot, C.accent)
        end
    end
    -- where in the list you are
    if #list > rows then
        local track_h = row_h * rows
        local bar_h = math.max(track_h * rows / #list, h * 0.02)
        local by = top + (track_h - bar_h) * (app.oscroll / (#list - rows))
        Draw.round_rect(x + w - pad * 0.35, by, 3, bar_h, 1.5, C.line)
    end
    -- the button: wears it, back to Options
    Draw.round_rect(x + pad, bty, w - pad * 2, bh, bh / 2, C.text)
    local bcap = bh * 0.32
    UI.text(if l.m.dog then "换这套" else "穿这套", x + w / 2, bty + (bh - bcap) / 2, { size = cap(bcap, "bold"),
        face = "bold", color = C.ink, align = "center", capline = true })
end

-- The weapon picker's rows: built once (a per-frame L.weapon_menu() call would make 60 rows a frame).
local weapon_rows_cache: { any }? = nil
local function weapon_rows(): { any }
    if weapon_rows_cache == nil then
        weapon_rows_cache = L.weapon_menu()
    end
    return weapon_rows_cache
end

-- The weapon picker skips its header rows: the next/previous selectable row.
local function weapon_step(list: { any }, sel: number, dir: number): number
    local n = #list
    for _ = 1, n do
        sel = if sel + dir < 1 then n elseif sel + dir > n then 1 else sel + dir
        if list[sel].kind ~= "header" then
            return sel
        end
    end
    return sel
end

-- What a member carries: the random loadout or the player's own gear ("按我的装备配发"). Kept in
-- their saved data (l.saved.weapon) and given when they join you.
function View.weapons(l: Live, x: number, y: number, w: number, h: number, pad: number)
    local list = weapon_rows()
    local title_cap = h * 0.042
    UI.text("武器", x + pad, y + h * 0.075, { size = cap(title_cap, "condensed"), face = "condensed",
        color = C.text, capline = true })
    UI.text(l.m.name .. " 的武器", x + pad, y + h * 0.075 + title_cap + h * 0.022,
        { size = cap(h * 0.022), color = C.muted, capline = true })
    UI.text(L.weapon_choice_text(l.saved.weapon), x + w - pad, y + h * 0.075 + title_cap * 0.3,
        { size = cap(h * 0.022), color = C.muted, align = "right", capline = true, max_width = w * 0.5 })
    local bh = h * 0.075
    local bty = y + h - pad - bh
    local top = y + h * 0.17
    local row_h = h * 0.06
    local rows = math.max(1, math.floor((bty - h * 0.02 - top) / row_h))
    if app.wsel - app.wscroll > rows then
        app.wscroll = app.wsel - rows
    elseif app.wsel - app.wscroll < 1 then
        app.wscroll = app.wsel - 1
    end
    for r = 1, rows do
        local i = app.wscroll + r
        local e = list[i]
        if e == nil then
            break
        end
        local ry = top + (r - 1) * row_h
        if e.kind == "header" then
            UI.text(e.label, x + pad, ry + row_h * 0.3, { size = cap(row_h * 0.22), color = C.muted, capline = true })
        else
            if i == app.wsel then
                Draw.round_rect(x + pad * 0.5, ry + 2, w - pad, row_h - 4, row_h * 0.25, C.select)
            end
            local name_cap = row_h * 0.27
            UI.text(e.label, x + pad, ry + (row_h - name_cap) / 2, { size = cap(name_cap, "bold"), face = "bold",
                color = if i == app.wsel then C.text else C.muted, capline = true, max_width = w - pad * 3 })
            if e.value == l.saved.weapon then
                local dot = row_h * 0.2
                Draw.shape("circle", x + w - pad - dot, ry + (row_h - dot) / 2, dot, dot, C.accent)
            end
        end
    end
    -- what "按我的装备配发" gives them: the guns the player carried when it was picked
    local gear = L.gear_list(l)
    if #gear > 0 then
        local gy = top + row_h * math.min(rows, #list) + h * 0.025
        local gcap = h * 0.022
        local step = gcap * 1.5
        UI.text("配发的装备", x + pad, gy, { size = cap(gcap), color = C.muted, capline = true })
        gy += step
        local max_lines = math.max(1, math.floor((bty - h * 0.015 - gy) / step) + 1)
        for i = 1, math.min(#gear, max_lines) do
            local g = gear[i]
            if i == max_lines and #gear > max_lines then
                UI.text(string.format("…还有 %d 件", #gear - i + 1), x + pad, gy,
                    { size = cap(gcap), color = C.muted, capline = true })
            else
                UI.text(g.name .. "（" .. g.slot .. "）", x + pad, gy,
                    { size = cap(gcap, "bold"), face = "bold", color = C.text, capline = true, max_width = w - pad * 2 })
            end
            gy += step
        end
    end
    -- where in the list you are
    if #list > rows then
        local track_h = row_h * rows
        local bar_h = math.max(track_h * rows / #list, h * 0.02)
        local by = top + (track_h - bar_h) * (app.wscroll / (#list - rows))
        Draw.round_rect(x + w - pad * 0.35, by, 3, bar_h, 1.5, C.line)
    end
    -- the button: applies the pick (and arms them again if they are with you)
    Draw.round_rect(x + pad, bty, w - pad * 2, bh, bh / 2, C.text)
    local bcap = bh * 0.32
    UI.text("应用", x + w / 2, bty + (bh - bcap) / 2, { size = cap(bcap, "bold"), face = "bold",
        color = C.ink, align = "center", capline = true })
end

-- Rows of the style picker for one kind: the pieces the player owns for it, then "clear".
local function wear_pick_rows(l: Live, slot: string): { any }
    local rows: { any } = {}
    local side = if l.m.him == "him" then "jason" else "lucia"
    local assigned = l.saved.wear
    local cur = if assigned ~= nil then assigned[slot] else nil
    for _, e in L.owned_gear(true, side) do
        if e.slot == slot then
            local forms = e.forms or { e.item }
            local sel = 1
            if cur ~= nil then
                for i, it in forms do
                    if it == cur then
                        sel = i
                    end
                end
            end
            rows[#rows + 1] = { kind = "item", label = e.name, item = e.item, forms = forms, sel = sel }
        end
    end
    rows[#rows + 1] = { kind = "clear", label = "取消配发" }
    return rows
end

-- Gear a companion can be given: glasses, hat, face wrap and body armour. A row opens the styles the
-- player owns (bought in the shops); kept in saved.wear, put on when they appear or the player changes.
function View.wear(l: Live, x: number, y: number, w: number, h: number, pad: number)
    local title_cap = h * 0.042
    UI.text("款式配发", x + pad, y + h * 0.075, { size = cap(title_cap, "condensed"), face = "condensed",
        color = C.text, capline = true })
    UI.text(l.m.name, x + pad, y + h * 0.075 + title_cap + h * 0.022, { size = cap(h * 0.022), color = C.muted,
        capline = true })
    local bh = h * 0.075
    local bty = y + h - pad - bh
    local top = y + h * 0.17
    local bottom = bty - h * 0.055
    local row_h = h * 0.06
    local list = app.wslots or L.wear_slot_list()
    app.gsel = math.clamp(app.gsel, 1, #list)
    local rows = math.max(1, math.floor((bottom - top) / row_h))
    if app.gsel - app.gscroll > rows then
        app.gscroll = app.gsel - rows
    elseif app.gsel - app.gscroll < 1 then
        app.gscroll = app.gsel - 1
    end
    local wear = l.saved.wear
    for r = 1, rows do
        local i = app.gscroll + r
        local s = list[i]
        if s == nil then
            break
        end
        local ry = top + (r - 1) * row_h
        if i == app.gsel then
            Draw.round_rect(x + pad * 0.5, ry + 2, w - pad, row_h - 4, row_h * 0.25, C.select)
        end
        local name_cap = row_h * 0.27
        local item = if wear ~= nil then wear[s[1]] else nil
        local label = s[2]
        if s[1] == "glasses" or s[1] == "hat" or s[1] == "face" then
            label ..= if L.wear_mode(l, s[1]) == "follow" then " 跟随" else " 独立"
        end
        UI.text(label, x + pad, ry + (row_h - name_cap) / 2, { size = cap(name_cap, "bold"), face = "bold",
            color = if i == app.gsel then C.text else C.muted, capline = true })
        UI.text(if item ~= nil then L.wear_name(item) else "未配发", x + w - pad, ry + (row_h - name_cap) / 2,
            { size = cap(name_cap), color = C.muted, align = "right", capline = true, max_width = w * 0.55 })
        if r < rows and i < #list then
            Draw.round_rect(x + pad, ry + row_h - 1, w - pad * 2, 1, 0.5, C.line)
        end
    end
    if #list > rows then
        local track_h = row_h * rows
        local bar_h = math.max(track_h * rows / #list, h * 0.02)
        local by = top + (track_h - bar_h) * (app.gscroll / (#list - rows))
        Draw.round_rect(x + w - pad * 0.35, by, 3, bar_h, 1.5, C.line)
    end
    UI.text("确认选款式；左右切换独立/跟随，仅眼镜帽子面巾。", x + pad, bty - h * 0.045,
        { size = cap(h * 0.02), color = C.muted, wrap = w - pad * 2, capline = true })
    Draw.round_rect(x + pad, bty, w - pad * 2, bh, bh / 2, C.text)
    local bcap = bh * 0.32
    UI.text("选择款式", x + w / 2, bty + (bh - bcap) / 2,
        { size = cap(bcap, "bold"), face = "bold", color = C.ink, align = "center", capline = true })
end

-- Styles of one kind the player owns for this companion; the last row clears the given piece.
function View.wearpick(l: Live, x: number, y: number, w: number, h: number, pad: number)
    local title_cap = h * 0.042
    local slot_names = { glasses = "眼镜", hat = "帽子", face = "面巾", armor = "防弹衣",
        watch = "手表", necklace = "项链", headphones = "耳机", earring = "耳饰", bracelet = "手链" }
    local slot = app.gpick_slot
    UI.text("款式配发", x + pad, y + h * 0.075, { size = cap(title_cap, "condensed"), face = "condensed",
        color = C.text, capline = true })
    local side_name = if l.m.him == "him" then "杰森" else "露西亚"
    UI.text(l.m.name .. " " .. (slot_names[slot] or "") .. " " .. side_name .. "衣柜", x + pad,
        y + h * 0.075 + title_cap + h * 0.022,
        { size = cap(h * 0.022), color = C.muted, capline = true })
    local list = app.gpick_rows
    app.gsel2 = math.clamp(app.gsel2, 1, math.max(1, #list))
    local top = y + h * 0.17
    local row_h = h * 0.06
    local bottom = y + h - pad - h * 0.04
    local rows = math.max(1, math.floor((bottom - top) / row_h))
    if app.gsel2 - app.gscroll > rows then
        app.gscroll = app.gsel2 - rows
    elseif app.gsel2 - app.gscroll < 1 then
        app.gscroll = app.gsel2 - 1
    end
    local assigned = l.saved.wear
    local cur = if assigned ~= nil then assigned[slot] else nil
    for r = 1, rows do
        local i = app.gscroll + r
        local e = list[i]
        if e == nil then
            break
        end
        local ry = top + (r - 1) * row_h
        if i == app.gsel2 then
            Draw.round_rect(x + pad * 0.5, ry + 2, w - pad, row_h - 4, row_h * 0.25, C.select)
        end
        local name_cap = row_h * 0.27
        local forms = e.forms
        local sel = e.sel or 1
        local shown = e.label
        if e.kind == "item" and forms ~= nil and #forms > 1 then
            shown ..= " 风格" .. tostring(sel)
        end
        local chosen = if e.kind == "item" and forms ~= nil then forms[sel] else e.item
        local on = e.kind == "item" and cur ~= nil and chosen ~= nil and chosen == cur
        UI.text(shown, x + pad, ry + (row_h - name_cap) / 2, {
            size = cap(name_cap, "bold"), face = "bold",
            color = if i == app.gsel2 and e.kind ~= "clear" then C.text else C.muted,
            capline = true, max_width = w - pad * 3 })
        if on then
            local dot = row_h * 0.2
            Draw.shape("circle", x + w - pad - dot, ry + (row_h - dot) / 2, dot, dot, C.accent)
        end
    end
    if #list > rows then
        local track_h = row_h * rows
        local bar_h = math.max(track_h * rows / #list, h * 0.02)
        local by = top + (track_h - bar_h) * (app.gscroll / (#list - rows))
        Draw.round_rect(x + w - pad * 0.35, by, 3, bar_h, 1.5, C.line)
    end
    UI.text("按确认配发；按左右切换同款风格。", x + pad, bottom + h * 0.012,
        { size = cap(h * 0.02), color = C.muted, wrap = w - pad * 2, capline = true })
end

-- One frame of Crew, in the render target's own UI units (1080 high).
function View.app()
    local w, h = Draw.width(), Draw.height()
    local pad = w * 0.07
    local bar = h * 0.055
    Draw.rect(0, 0, w, h, C.bg)
    View.status_bar(w, bar, pad)
    if app.view == "thread" then
        Secure.draw_thread(0, bar, w, h - bar, pad)
    elseif app.view == "outfits" and app.member ~= nil then
        View.outfits(app.member, 0, bar, w, h - bar, pad)
    elseif app.view == "weapons" and app.member ~= nil then
        View.weapons(app.member, 0, bar, w, h - bar, pad)
    elseif app.view == "wear" and app.member ~= nil then
        View.wear(app.member, 0, bar, w, h - bar, pad)
    elseif app.view == "wearpick" and app.member ~= nil then
        View.wearpick(app.member, 0, bar, w, h - bar, pad)
    elseif app.view == "options" and app.member ~= nil then
        View.options(app.member, 0, bar, w, h - bar, pad)
    elseif app.view == "card" and app.member ~= nil then
        View.card(app.member, 0, bar, w, h - bar, pad)
    else
        View.list(0, bar, w, h - bar, pad)
    end
end

-- The game's screen size in pixels, to put back after drawing at the phone's size.
-- Draw.screen is ours and a ui_kit update can drop it, so ask the kit's game hook
-- next, and only then fall back to the current width at 1080 tall.
local function game_screen(): (number, number)
    local D: any = Draw
    if type(D.screen) == "function" then
        local ok, w, h = pcall(D.screen)
        if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
            return w, h
        end
    end
    local hooks: any = (UI :: any).hooks
    if type(hooks) == "table" and type(hooks.screen) == "function" then
        local ok, w, h = pcall(hooks.screen)
        if ok and type(w) == "number" and type(h) == "number" and w > 0 and h > 0 then
            return w, h
        end
    end
    return Draw.width(), Draw.height()
end

-- Draws into our target as part of the kit's frame (UI.tick runs it inside on_tick).
UI.hud(function(_dt: number)
    if not app.open or scr.id == nil or (scr.phase ~= "attaching" and scr.phase ~= "on") then
        return
    end
    local sw, sh = game_screen()
    Draw.set_screen(RT_W, RT_H)
    call("HUD::SET_TEXT_RENDER_ID", "i32->", scr.id)
    local ok, err = pcall(View.app)
    call("HUD::SET_TEXT_RENDER_ID", "i32->", 0) -- the game's default (GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID is 0 here)
    Draw.set_screen(sw, sh)
    if ok then
        scr.draws += 1
    elseif not scr.said_draw_error then
        scr.said_draw_error = true
        log("phone app draw failed: " .. tostring(err))
    end
end)

-- Notification card --------------------------------------------------------------------
-- Crew's own on-screen notification: a card that slides in at the bottom right with
-- their portrait, a label, their name and the message, holds, and fades out.
-- One at a time; others wait their turn. Units are the kit's (1080 tall).
Notice.style = {
    right = 48, bottom = 64, -- the card's distance from the screen's bottom right corner
    width = 440,
    scale = 1.0, -- everything on the card, text included
    max_lines = 3,
}
Notice.cards = {} :: { any } -- waiting their turn
Notice.current = nil :: any -- { title, body, face, label, shown, hold }

function Notice.card(title: string, body: string, face: string?, label: string?)
    table.insert(Notice.cards, { title = title, body = body, face = face, label = label or "团队", shown = 0,
        hold = math.clamp(4.5 + #body * 0.035, 4.5, 9) })
    while #Notice.cards > 4 do
        table.remove(Notice.cards, 1)
    end
    log("card: " .. title .. ": " .. body)
end

-- Drops the last UTF-8 character of `s`.
local function trim_last_char(s: string): string
    local i = #s
    while i > 0 do
        local b = string.byte(s, i) :: number
        if b < 0x80 or b >= 0xC0 then
            return string.sub(s, 1, i - 1)
        end
        i -= 1
    end
    return ""
end

-- The message cut to fit max_lines (whole words where possible, then characters; with an ellipsis).
function Notice.fit(text: string, size: number, width: number, gap: number, lines: number): string
    local line_h = Draw.line_height(size, "plain") + gap
    local function n(t: string): number
        local _, h = UI.text(t, 0, 0, { size = size, wrap = width, line_gap = gap, measure = true })
        return math.floor((h + gap) / line_h + 0.5)
    end
    if n(text) <= lines then
        return text
    end
    if string.find(text, " ", 1, true) ~= nil then
        local words = string.split(text, " ")
        while #words > 1 do
            table.remove(words)
            local t = table.concat(words, " ") .. "..."
            if n(t) <= lines then
                return t
            end
        end
    end
    local t = text
    while #t > 0 do
        t = trim_last_char(t)
        while string.sub(t, -1) == " " do
            t = string.sub(t, 1, -2)
        end
        if n(t .. "...") <= lines then
            return t .. "..."
        end
    end
    return text
end

-- Whether the card should stay out of the way right now (its time doesn't run).
function Notice.held(): boolean
    if app.open then
        return true
    end
    local okf, faded = call("CAMERA::IS_SCREEN_FADED_OUT", "->b")
    local okc, cut = call("ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b")
    return (okf and faded == true) or (okc and cut == true)
end

UI.hud(function(dt: number)
    local c = Notice.current
    if c == nil then
        if #Notice.cards == 0 or Notice.held() then
            return
        end
        c = table.remove(Notice.cards, 1)
        Notice.current = c
    end
    if Notice.held() then
        return
    end
    c.shown += dt
    local IN, OUT = 0.28, 0.32
    local t = c.shown
    if t >= IN + c.hold + OUT then
        Notice.current = nil
        return
    end
    local a, dx
    if t < IN then
        local k = 1 - (1 - t / IN) ^ 3 -- ease out
        a, dx = k, (1 - k) * 36 -- slides in from the right
    elseif t > IN + c.hold then
        local k = (t - IN - c.hold) / OUT
        a, dx = 1 - k, k * 24
    else
        a, dx = 1, 0
    end
    local st = Notice.style
    local u = st.scale
    local w = st.width * u
    local pad = 18 * u
    local d = 56 * u
    local x = Draw.width() - st.right * u - w + dx
    local label_cap, name_cap, body_cap = 11 * u, 19 * u, 16 * u
    local gap = 5 * u
    local tx = x + pad + d + pad * 0.8
    local tw = x + w - pad - tx
    local body_size = cap(body_cap)
    if c.fitted == nil then
        c.fitted = Notice.fit(c.body, body_size, tw, gap, st.max_lines)
    end
    local _, body_h = UI.text(c.fitted, 0, 0, { size = body_size, wrap = tw, line_gap = gap, measure = true })
    local body_top = pad + label_cap + 9 * u + name_cap + 10 * u
    local h = math.max(pad * 2 + d, body_top + body_h + pad * 0.9)
    local y = Draw.height() - st.bottom * u - h
    Draw.set_alpha(a)
    Draw.shadow(x, y, w, h, 18 * u, { 0, 0, 0, 0.45 })
    Draw.round_rect(x, y, w, h, 16 * u, { 16, 16, 21, 0.95 })
    -- Portrait.
    local pic = if c.face ~= nil then Draw.picture(c.face) else nil
    local px, py = x + pad, y + pad
    if pic ~= nil then
        Draw.shape("circle", px, py, d, d, C.line)
        Draw.image(pic, px, py, d, d)
    else
        Draw.shape("circle", px, py, d, d, C.faint)
        UI.text(string.sub(c.title, 1, 1), px + d / 2, py + d * 0.32, { size = cap(d * 0.36, "bold"), face = "bold",
            color = C.text, align = "center", capline = true })
    end
    -- Label (with a lock for secure messages), name, message.
    local ly = y + pad
    local lx = tx
    if c.label == "加密消息" then
        local ls = label_cap * 1.45
        Secure.lock(lx, ly - ls * 0.2, ls, C.accent)
        lx += ls * 1.05
    end
    UI.text(c.label, lx, ly, { size = cap(label_cap, "bold"), face = "bold", color = C.accent, capline = true,
        tracking = 1.2 * u })
    UI.text(c.title, tx, ly + label_cap + 9 * u, { size = cap(name_cap, "bold"), face = "bold", color = C.text,
        capline = true, max_width = tw })
    UI.text(c.fitted, tx, y + body_top, { size = body_size, wrap = tw, line_gap = gap, color = C.muted,
        capline = true })
    Draw.set_alpha(1)
end)

local function block_phone()
    for _, hsh in BLOCK do
        call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, hsh, false)
    end
end

local function action_down(name: string): boolean
    local a = KEYS[name]
    for _, k in a.keys do
        local ok, v = pcall(vise.input.is_down, k)
        if ok and v then
            return true
        end
    end
    for _, b in a.pad do
        local ok, v = pcall(vise.input.pad_is_down, b)
        if ok and v then
            return true
        end
    end
    return false
end

local function action_pressed(name: string): boolean
    local a = KEYS[name]
    local hit = false
    -- Read every key and button, so a press isn't left over for a later tick.
    for _, k in a.keys do
        local ok, v = pcall(vise.input.just_pressed, k)
        hit = hit or (ok and v == true)
    end
    for _, b in a.pad do
        local ok, v = pcall(vise.input.pad_just_pressed, b)
        hit = hit or (ok and v == true)
    end
    -- One step per press: no hold-repeat on Up/Down (holding overshot the list).
    return hit
end

-- A fast second tap on Select after a page change is dropped: it must not press
-- the button of the page that just opened (a call or an ability costs money).
local function accept_pressed(): boolean
    local hit = action_pressed("accept")
    return hit and vise.time.clock() - app.enter_at >= INPUT_SETTLE_S
end

local function close_app(why: string)
    if not app.open then
        return
    end
    app.open = false
    app.block_until = vise.time.clock() + BLOCK_AFTER_S
    give_back()
    release_previews()
    log("phone app closed (" .. why .. ")")
end

-- The phone's screen couldn't be taken: close and open the full page instead.
local function fall_back(why: string)
    log("phone screen unavailable (" .. why .. "); opening the Crew page")
    close_app(why)
    open_page()
end

local function open_app()
    if scr.phase == "giving_back" then
        free_target() -- reopened inside the settle time: start again cleanly
    end
    app.open, app.view, app.member = true, "list", nil
    app.sel = math.clamp(app.sel, 1, math.max(1, if app.tab == "secure" then #Secure.order else #Ability.shown()))
    app.opened_at = vise.time.clock()
    table.clear(app.held)
    -- The tap that opened it isn't a press in here.
    for _, name in { "up", "down", "accept", "back" } do
        action_pressed(name)
    end
    scr.phase, scr.draws, scr.said_draw_error = "attaching", 0, false
    log("phone app open")
end

-- Finds the phone, makes our target, and swaps it on once it has a few frames.
local function attach_tick()
    local since = vise.time.clock() - app.opened_at
    if scr.id == nil then
        local e = hand_phone()
        if e == nil then
            if since > FIND_S then
                fall_back("no phone in hand")
            end
            return
        end
        local ok, id = call("GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", RT_W, RT_H, RT_FORMAT, false)
        if not ok or type(id) ~= "number" or id <= 0 then
            fall_back("no render target: " .. tostring(id))
            return
        end
        scr.id, scr.phone = id, e
        return
    end
    if scr.draws < WARM_DRAWS then
        return
    end
    -- The phone's own screen id reads -1 for a moment after it appears.
    local orig = if scr.phone ~= nil then screen_of(scr.phone) else nil
    if orig ~= nil and orig > 0 and orig ~= scr.id then
        scr.original = orig
        set_screen(scr.phone :: string, scr.id)
        scr.phase = "on"
    elseif since > SWAP_S then
        fall_back("the phone has no screen to swap (" .. tostring(orig) .. ")")
    end
end

-- Every tick: the swap, input while open, and the controls just after closing.
local function tick_app(dt: number)
    local _ = dt
    if scr.phase == "giving_back" and vise.time.clock() >= scr.settle_at then
        free_target()
    end
    if not app.open then
        if vise.time.clock() < app.block_until then
            block_phone()
        end
        if app.hold_back then
            block_phone()
            if not action_down("back") then
                app.hold_back = false
            end
        end
        return
    end
    if not phone_out() then
        close_app("phone put away")
        return
    end
    if scr.phone ~= nil and not vise.native.handle_valid(scr.phone) then
        close_app("the phone changed")
        return
    end
    local now_clock = vise.time.clock()
    if app.seen_view ~= app.view then
        app.seen_view = app.view
        app.enter_at = now_clock
    end
    block_phone()
    if scr.phase == "attaching" then
        attach_tick()
    end
    if not app.open then
        return
    end
    if app.view == "list" then
        local before = app.sel
        local list: { any } = if app.tab == "secure" then Secure.order else Ability.shown()
        local left, right = action_pressed("left"), action_pressed("right")
        local tabs = { "crew", "abilities", "secure" }
        local ti = table.find(tabs, app.tab) or 1
        if (left and ti > 1) or (right and ti < #tabs) then
            app.tab = tabs[ti + (if left then -1 else 1)] :: any
            app.sel = 1
            L.play_sound("move")
            return
        elseif app.tab == "secure" and accept_pressed() then
            local id = list[app.sel]
            if id ~= nil then
                L.play_sound("select")
                Secure.enter(id, false)
            end
        elseif action_pressed("up") then
            app.sel = if app.sel <= 1 then #list else app.sel - 1
        elseif action_pressed("down") then
            app.sel = if app.sel >= #list then 1 else app.sel + 1
        elseif accept_pressed() then
            local l = list[app.sel]
            if l ~= nil then
                L.play_sound("select")
                -- From the Abilities tab their card opens on the ability.
                app.view, app.member, app.btn = "card", l, if app.tab == "abilities" then 2 else 1
            end
        elseif action_pressed("back") then
            L.play_sound("back")
            close_app("back")
            app.hold_back = true
        end
        if app.sel ~= before then
            L.play_sound("move")
        end
    elseif app.view == "thread" then
        local id = app.thread or "niko"
        local offer = Secure.pending(id)
        local ask = if offer == nil and L.Texts ~= nil then L.Texts.ask(id) else nil
        local step = Draw.height() * 0.06
        if action_pressed("back") then
            L.play_sound("back")
            app.view, app.tab = "list", "secure"
            app.sel = math.max(1, table.find(Secure.order, id) or 1)
        elseif Secure.connecting() then
            return
        elseif offer ~= nil and not Secure.typing(id) and (action_pressed("left") or action_pressed("right")) then
            app.tbtn = if app.tbtn == 1 then 2 else 1
            L.play_sound("move")
        elseif offer ~= nil and not Secure.typing(id) and accept_pressed() then
            Secure.reply(id, app.tbtn == 1)
        elseif ask ~= nil and accept_pressed() then
            L.Texts.pick(id, math.min(app.tbtn, #ask))
        elseif ask ~= nil and app.tscroll == 0 and app.tbtn > 1 and action_pressed("up") then
            app.tbtn = math.min(app.tbtn, #ask) - 1 -- through your replies first, then up the thread
            L.play_sound("move")
        elseif ask ~= nil and app.tscroll == 0 and app.tbtn < #ask and action_pressed("down") then
            app.tbtn += 1
            L.play_sound("move")
        elseif action_pressed("up") then
            app.tscroll = math.min(Secure.max_scroll, app.tscroll + step)
        elseif action_pressed("down") then
            app.tscroll = math.max(0, app.tscroll - step)
        end
    elseif app.view == "outfits" then
        local l = app.member
        local list = if l ~= nil then l.m.outfits else nil
        if l == nil or list == nil or #list == 0 or (l.phase ~= "home" and l.phase ~= "waiting") then
            app.view = if l ~= nil then "options" else "list"
            return
        end
        local before = app.osel
        if action_pressed("up") then
            app.osel = if app.osel <= 1 then #list else app.osel - 1
        elseif action_pressed("down") then
            app.osel = if app.osel >= #list then 1 else app.osel + 1
        elseif accept_pressed() then
            l.saved.outfit = list[app.osel].hash
            store(l.m, l.saved)
            L.play_sound("select")
            app.view = "options"
            return
        elseif action_pressed("back") then
            L.play_sound("back")
            app.view = "options"
            return
        end
        if app.osel ~= before then
            L.play_sound("move")
        end
    elseif app.view == "weapons" then
        local l = app.member
        local list = if l ~= nil then weapon_rows() else nil
        if l == nil or list == nil or #list == 0 or not L.card_options(l) then
            app.view = if l ~= nil then "options" else "list"
            return
        end
        local before = app.wsel
        if action_pressed("up") then
            app.wsel = weapon_step(list, app.wsel, -1)
        elseif action_pressed("down") then
            app.wsel = weapon_step(list, app.wsel, 1)
        elseif accept_pressed() then
            local e = list[app.wsel]
            if e ~= nil and e.kind ~= "header" then
                L.set_weapon(l, e.value)
                L.play_sound("select")
                app.view = "options"
                return
            end
        elseif action_pressed("back") then
            L.play_sound("back")
            app.view = "options"
            return
        end
        if app.wsel ~= before then
            L.play_sound("move")
        end
    elseif app.view == "wear" then
        local l = app.member
        if l == nil or not L.card_options(l) then
            app.view = if l ~= nil then "options" else "list"
            return
        end
        local list = app.wslots or L.wear_slot_list()
        app.gsel = math.clamp(app.gsel, 1, #list)
        if action_pressed("up") then
            app.gsel = if app.gsel <= 1 then #list else app.gsel - 1
            L.play_sound("move")
        elseif action_pressed("down") then
            app.gsel = if app.gsel >= #list then 1 else app.gsel + 1
            L.play_sound("move")
        elseif action_pressed("left") or action_pressed("right") then
            local slot = list[app.gsel][1]
            if slot == "glasses" or slot == "hat" or slot == "face" then
                L.set_wear_mode(l, slot, if L.wear_mode(l, slot) == "follow" then "solo" else "follow")
                L.play_sound("move")
            end
        elseif accept_pressed() then
            local slot = list[app.gsel][1]
            app.gpick_slot = slot
            app.gpick_rows = wear_pick_rows(l, slot)
            app.gsel2 = 1
            app.gscroll = 0
            L.play_sound("select")
            app.view = "wearpick"
        elseif action_pressed("back") then
            L.play_sound("back")
            app.view = "options"
            return
        end
    elseif app.view == "wearpick" then
        local l = app.member
        local list = app.gpick_rows
        if l == nil or not L.card_options(l) or #list == 0 then
            app.view = if l ~= nil then "wear" else "list"
            return
        end
        app.gsel2 = math.clamp(app.gsel2, 1, #list)
        local slot = app.gpick_slot
        if action_pressed("up") then
            app.gsel2 = if app.gsel2 <= 1 then #list else app.gsel2 - 1
            L.play_sound("move")
        elseif action_pressed("down") then
            app.gsel2 = if app.gsel2 >= #list then 1 else app.gsel2 + 1
            L.play_sound("move")
        elseif action_pressed("left") or action_pressed("right") then
            local e = list[app.gsel2]
            if e ~= nil and e.kind == "item" and e.forms ~= nil and #e.forms > 1 then
                local n = #e.forms
                local cur = e.sel or 1
                if action_pressed("left") then
                    e.sel = if cur <= 1 then n else cur - 1
                else
                    e.sel = if cur >= n then 1 else cur + 1
                end
                L.play_sound("move")
            end
        elseif accept_pressed() then
            local e = list[app.gsel2]
            if e ~= nil then
                if e.kind == "item" then
                    local forms = e.forms
                    local chosen = if forms ~= nil then forms[e.sel or 1] else e.item
                    L.set_wear_item(l, slot, chosen or e.item)
                    L.play_sound("select")
                elseif e.kind == "clear" then
                    L.clear_wear(l, slot)
                    L.play_sound("select")
                end
                app.view = "wear"
            end
        elseif action_pressed("back") then
            L.play_sound("back")
            app.view = "wear"
            return
        end
    elseif app.view == "options" then
        local l = app.member
        if l == nil or not L.card_options(l) then
            app.view = if l ~= nil then "card" else "list"
            return
        end
        local list = option_rows(l)
        app.opt = math.clamp(app.opt, 1, #list)
        if action_pressed("up") then
            app.opt = if app.opt <= 1 then #list else app.opt - 1
            L.play_sound("move")
        elseif action_pressed("down") then
            app.opt = if app.opt >= #list then 1 else app.opt + 1
            L.play_sound("move")
        elseif accept_pressed() then
            local r = list[app.opt]
            if r.kind == "call" then
                L.call_over(l) -- plays the call chime
                app.view, app.member = "list", nil
            elseif r.kind == "outfit" then
                L.play_sound("select")
                app.view = "outfits"
                app.osel = L.outfit_index(l)
                app.oscroll = math.max(0, app.osel - 2)
            elseif r.kind == "feed" then
                local ok, why = L.Give.feed(l)
                if ok then
                    L.play_sound("select")
                    L.Notice.show(l.m.name .. " 吃饱了。", 4)
                else
                    L.play_sound("back")
                    if why ~= nil then
                        L.Notice.show(why, 5)
                    end
                end
            elseif r.kind == "weapon" then
                L.play_sound("select")
                app.view = "weapons"
                local options = weapon_rows()
                app.wsel = 1
                for i, e in ipairs(options) do
                    if e.kind ~= "header" and e.value == l.saved.weapon then
                        app.wsel = i
                        break
                    end
                end
                app.wscroll = math.max(0, app.wsel - 1)
            elseif r.kind == "wear" then
                L.play_sound("select")
                app.view = "wear"
                app.wslots = L.wear_slots_for(l)
                app.gsel = 1
            else
                L.play_sound("select")
                L.Cover.set_role(l, r.role.id)
            end
        elseif action_pressed("back") then
            L.play_sound("back")
            app.view = "card"
        end
    else
        local l = app.member
        local up, down = action_pressed("up"), action_pressed("down")
        local left, right = action_pressed("left"), action_pressed("right")
        if accept_pressed() and l ~= nil then
            local focus = Ability.focus(l)
            if focus == 2 then
                Ability.press(l)
            elseif focus == 3 then
                L.play_sound("select")
                app.view, app.opt = "options", 1
            else
                do_action(l)
            end
        elseif action_pressed("back") or l == nil then
            if l ~= nil then
                L.play_sound("back")
            end
            app.view, app.member = "list", nil
        elseif (left or right) and app.tab ~= "abilities" then
            -- Left/Right move between Call (or Send home) and Options.
            local was = Ability.focus(l)
            if was ~= 2 then
                app.btn = if left then 1 else 3
                if Ability.focus(l) ~= was then
                    L.play_sound("move")
                end
            end
        elseif (up or down) and Ability.list[l.m.id] ~= nil and app.tab ~= "abilities" then
            -- Up/Down move between those and their ability.
            local was = Ability.focus(l)
            app.btn = if was == 2 then 1 else 2
            if Ability.focus(l) ~= was then
                L.play_sound("move")
            end
        elseif down and app.view=="card" and L.away_from_hq(l) and l.phase=="home" and not on_mission() then
            L.mark_resident(l)
        end
    end
end
L.tick_app = tick_app

local tile_tried = false
L.tile_id = nil
local tile_heal_at = 0.0
local tile_check_at = 0.0

local function add_tile(): boolean
    local id, err = GameUI.phone.app({
        id = APP_ID,
        label = APP_TITLE,
        icon_path = ICON_PATH,
        on_open = function(_id: number)
            if phone_out() then
                open_app()
            else
                open_page()
            end
        end,
    })
    if type(id) == "number" then
        local before = L.tile_id
        L.tile_id = id
        if type(before) == "number" and before ~= id then
            log(string.format("phone tile re-added: 0x%X (was 0x%X)", id, before))
        else
            log("phone tile added")
        end
        return true
    end
    log("phone tile not added: " .. tostring(err))
    return false
end

local function try_tile()
    if tile_tried or type(vise.gameui) ~= "table" or not vise.gameui.available() then
        return
    end
    tile_tried = true
    add_tile()
end

-- Wiring ------------------------------------------------------------------------------------
L.try_tile = try_tile

-- The home re-registers now and then and the tile can get lost then (poll answers
-- not_found, or the first page shows a free slot with no custom tile): add it again.
local function heal_tile(why: string)
    local now = vise.time.clock()
    if now < tile_heal_at then
        return
    end
    tile_heal_at = now + 2.0
    log("phone tile missing (" .. why .. "); adding it again")
    add_tile()
end

local tile_was_open = false

-- Own poll for the Crew tile's launch (a backup for game_ui's app list, which drops an
-- app when VISE answers not_found while the phone home re-registers), one log line
-- per phone open showing which home page is up and whether our tile is on it, and
-- putting the tile back when the home has lost it.
local function poll_tile()
    local g = vise.gameui
    local phone = if type(g) == "table" then (g :: any).phone else nil
    if type(phone) ~= "table" then
        return
    end
    if type(L.tile_id) == "number" and type(phone.app_poll) == "function" then
        local ok, opened, perr = pcall(phone.app_poll, L.tile_id)
        if ok and opened == L.tile_id then
            log("phone tile launched (own poll)")
            if phone_out() then
                open_app()
            else
                open_page()
            end
        elseif ok and perr == "not_found" then
            heal_tile("poll returned not_found")
        end
    end
    local open = phone_out()
    local now = vise.time.clock()
    if not open then
        tile_was_open = false
        return
    end
    local just_opened = not tile_was_open
    if not just_opened and now < tile_check_at then
        return
    end
    tile_was_open = true
    tile_check_at = now + 1.0
    local st: any = nil
    if type(phone.home_status) == "function" then
        local ok, s = pcall(phone.home_status)
        if ok and type(s) == "table" then
            st = s
        end
    end
    if just_opened and st ~= nil then
        log(string.format("phone home: page %s/%s free %s overflow %s", tostring(st.page_index),
            tostring(st.page_count), tostring(st.free_slots), tostring(st.overflow_mode)))
    end
    if type(phone.home_apps) == "function" then
        local ok, rows = pcall(phone.home_apps)
        if ok and type(rows) == "table" then
            local custom = {}
            local found = false
            for _, r in ipairs(rows) do
                if type(r) == "table" and r.custom then
                    found = true
                    if just_opened then
                        table.insert(custom, string.format("slot %s id 0x%X", tostring(r.slot), tonumber(r.id) or 0))
                    end
                end
            end
            if just_opened then
                log(string.format("phone home apps: %d rows, custom on this page: %s", #rows,
                    if #custom > 0 then table.concat(custom, ", ") else "none"))
            end
            local on_first = st == nil or (tonumber(st.page_index) or 0) == 0
            local free = if st ~= nil then (tonumber(st.free_slots) or 0) else 0
            if on_first and not found and free > 0 then
                heal_tile("home has a free slot but no custom tile")
            end
        end
    end
end
L.poll_tile = poll_tile

if not vise.native.available() then
    log("natives are not available here (offline host); nothing to do")
    return
end

return L
