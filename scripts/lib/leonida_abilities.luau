--!strict
-- Living Leonida: crew abilities.
--
-- What each member can do for you (Karim: lose a star, Andrea, Felipe, Raul's and Brian's cuts),
-- what it costs (more until you're friends), its cooldown, and the ability notification.

local L = require("leonida_core")

local Cash = require("cash")
local Draw = require("ui_kit_draw")
local UI = require("ui_kit")
local VehicleHelpers = require("vehicle_helpers")

local NO_ENTITY_HANDLE, Notice, call, crew = L.NO_ENTITY_HANDLE, L.Notice, L.call, L.crew
local log, now_s, on_mission, player_ped = L.log, L.now_s, L.on_mission, L.player_ped
local store, BOND_LEVELS, C, app = L.store, L.BOND_LEVELS, L.C, L.app
local bank_read = L.bank_read

type Live = L.Live

local function cash_reason(reason: string?): string
    if reason == nil or reason == "Not enough money" then
        return "银行余额不足"
    end
    return reason
end

-- Abilities ------------------------------------------------------------------------------
-- Some of the crew can do something for you over the phone, wherever they are.
-- Every ability can be used from the start; until you're close enough (`level`,
-- Friend) each use costs double (Ability.cost), and the card says what it will
-- cost once you are. Raul's always-on cut pays half until then. Using one starts
-- a cooldown that survives a restart. (saved.unlocked: paid for under the old
-- one-off unlock, which counts as friends.) desc: what it does, in a sentence or
-- two; prices: what a use costs at the friend price (amount, and what for when
-- there's more than one). Their card on the Abilities tab shows these in place
-- of their bio, with Cost and Cooldown rows (Ability.info). Each one also has
-- (added further down, where the natives they use are in scope):
--   need(l): where it stands off cooldown: "ready", "idle" (nothing to do yet)
--     or "blocked", the line over its button, what a use costs now (from
--     Ability.cost) and the button's label;
--   act(l, me, cost): does it, once paid; returns the notification's title and body.
-- passive: always on (no button); need() says "active" or "idle".
type AbilityDef = { name: string, desc: string, level: number, cooldown_s: number, passive: boolean?,
    prices: { { any } }?,
    need: ((l: any) -> (string, string, number, string))?, act: ((l: any, me: string, cost: number) -> (string, string))? }
local Ability = L.fill(L.Ability, {
    list = {
        -- Karim takes a star off by scrambling police dispatch; at one star he
        -- wipes you from their system (record, witnesses, recognition), so it stays off.
        karim = { name = "消掉一颗星", level = 3, cooldown_s = 60,
            prices = { { 1000, "消掉一颗星" }, { 2000, "清除最后一颗星" } },
            desc = "他能从任何地方接入警方调度，消掉一颗星。只剩一颗星时，他会把你从警方系统里彻底抹掉，"
                .. "让这颗星再也回不来。" },
        -- Andrea gets your description out of police records: once you've lost
        -- them, officers stop recognising your face and outfit.
        andrea = { name = "清除体貌记录", level = 3, cooldown_s = 300, prices = { { 3000 } },
            desc = "等你甩掉警察后，她会从警方记录里清除你的体貌描述，让警员认不出你的脸和服装。" },
        -- Felipe gets your vehicle off the police hot list: once you've lost
        -- them, officers stop recognising the car you're in (or last drove).
        felipe = { name = "换掉车牌", level = 3, cooldown_s = 300, prices = { { 2500 } },
            desc = "等你甩掉警察后，他会换掉车牌，把你的车从警方通缉名单上撤下，让警员认不出你的车。" },
        -- Raul moves whatever you take for more: while he's with you, money you
        -- earn comes with more on top (Ability.cut_rate, Ability.watch).
        raul = { name = "拉乌尔的分成", level = 3, cooldown_s = 0, passive = true,
            desc = "带他同行，他会把你抢来的东西卖得更值。无需按键。" },
        -- Brian takes a smaller cut of the same kind while he's with you.
        brian = { name = "布莱恩的回扣", level = 3, cooldown_s = 0, passive = true,
            desc = "带他同行，他会帮你把抢来的东西出手，价钱卖得更高一些。无需按键。" },
    } :: { [string]: AbilityDef },
    -- Raul's cut: your money (cash, bank and stash together) a second ago, each
    -- account's share, and what Crew itself added since (refunds aren't earnings).
    cut = { total = nil :: number?, last = {} :: { [string]: number }, ours = 0, wait = 0.0 },
})

-- Whether they're close enough for the friend price (or paid the old unlock).
function Ability.friends(l: Live): boolean
    local ab = Ability.list[l.m.id]
    return l.saved.unlocked == true or (ab ~= nil and L.bond_level(l.saved) >= ab.level)
end

-- What a use costs now: double until you're friends.
Ability.MARKUP = 2
function Ability.cost(l: Live, base: number): number
    return if Ability.friends(l) then base else base * Ability.MARKUP
end

-- What their card adds until you're friends: the price it drops to, and when.
function Ability.friend_note(l: Live, cost: number): string
    if Ability.friends(l) or cost <= 0 then
        return ""
    end
    local ab = Ability.list[l.m.id]
    return string.format("成为%s后只需 %s。", BOND_LEVELS[ab.level].name, Cash.format(cost // Ability.MARKUP))
end

-- Their card's description on the Abilities tab: what it does, rows of
-- { label, value } (Cost, or Pays for Raul, and Cooldown) at today's price, and
-- until you're friends a note on what it drops to ("" once you are).
function Ability.info(l: Live): (string, { { string } }, string)
    local ab = Ability.list[l.m.id]
    local level_name = BOND_LEVELS[ab.level].name
    local rows: { { string } } = {}
    local note = ""
    if ab.passive then
        local pct = math.floor(Ability.cut_rate(l) * 100 + 0.5)
        table.insert(rows, { "收益", string.format("赚到的钱额外 +%d%%", pct) })
        note = Ability.cut_later(l)
    else
        local parts = {}
        for _, p in ab.prices or {} do
            local amount = Cash.format(Ability.cost(l, p[1]))
            table.insert(parts, if p[2] then amount .. "（" .. p[2] .. "）" else amount)
        end
        table.insert(rows, { "费用", table.concat(parts, "，") })
        if not Ability.friends(l) then
            note = string.format("成为%s后费用减半。", level_name)
        end
    end
    local cd = ab.cooldown_s
    table.insert(rows, { "冷却", if cd <= 0 then "无"
        elseif cd % 60 == 0 then string.format("%d 分钟", cd // 60)
        else string.format("%d 秒", cd) })
    return ab.desc, rows, note
end

-- Passive earners' share of new money while they are with you: before Friend,
-- at Friend, as Family. Raul's is the big one; Brian takes less.
local CUT_RATES: { [string]: { number } } = {
    raul = { 0.10, 0.50, 0.75 },
    brian = { 0.05, 0.25, 0.40 },
}

-- Their cut at this bond level.
function Ability.cut_rate(l: Live): number
    local rates = CUT_RATES[l.m.id] or CUT_RATES.raul
    return if L.bond_level(l.saved) >= #BOND_LEVELS then rates[3]
        elseif Ability.friends(l) then rates[2] else rates[1]
end

-- What it goes up to next, and when ("" at the top).
function Ability.cut_later(l: Live): string
    local rates = CUT_RATES[l.m.id] or CUT_RATES.raul
    local rate = Ability.cut_rate(l)
    return if rate >= rates[3] then ""
        elseif rate >= rates[2] then string.format("成为家人后升至 %d%%。", math.floor(rates[3] * 100 + 0.5))
        else string.format("成为朋友后升至 %d%%。", math.floor(rates[2] * 100 + 0.5))
end

-- Your ped and your wanted stars (0 when they can't be read).
function Ability.stars(): (string?, number)
    local me = player_ped()
    if me == nil then
        return nil, 0
    end
    local ok, stars = call("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
    return me, if ok and type(stars) == "number" then stars else 0
end

-- Karim: one star off for $1,000. The last one ($2,000) goes the game's own way
-- plus a wipe of what the police have on you; setting the level to 0 instead
-- leaves red stars up and witnesses report you again.
Ability.list.karim.need = function(l: Live): (string, string, number, string)
    local _, stars = Ability.stars()
    if stars <= 0 then
        return "idle", "被警方通缉时可用。", 0, Ability.list.karim.name
    end
    local cost = Ability.cost(l, if stars <= 1 then 2000 else 1000)
    return "ready", string.format("%s 会%s，费用 %s。", l.m.name, if stars <= 1 then "把你从警方系统里彻底抹掉"
        else "干扰警方调度并消掉一颗星", Cash.format(cost)), cost,
        if stars <= 1 then "清除最后一颗星" else Ability.list.karim.name
end
Ability.list.karim.act = function(l: Live, me: string, cost: number): (string, string)
    local _, stars = Ability.stars()
    if stars >= 2 then
        call("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", me, stars - 1)
        return Ability.list.karim.name, string.format("%s 干扰了警方调度。已支付 %s。", l.m.name, Cash.format(cost))
    end
    call("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
    call("LAW::_CLEAR_CRIME_RECORD_FOR_PED", "h,b->", me, true)
    call("LAW::_ABSOLVE_PED_CRIMES", "h,i32,h->", me, 0, NO_ENTITY_HANDLE)
    call("LAW::_ABSOLVE_PED_FROM_WITNESSES", "h,i32,b->", me, 0, true)
    call("LAW::_ABSOLVE_PED_RECOGNITION", "h,i32,h->", me, 0, NO_ENTITY_HANDLE)
    return "清除最后一颗星", string.format("%s 把你从警方系统里彻底抹掉了。已支付 %s。", l.m.name, Cash.format(cost))
end

-- Whether the police know your face and your outfit: the game's recognition of
-- you (3 recognised, 1 not) by the local police (0), counting what's on record
-- from earlier sightings, not only what they see now.
function Ability.known(me: string): (boolean, boolean)
    local okf, face = call("LAW::_GET_RECOGNITION_STATE_FOR_PED_IDENTITY", "h,i32,h,b,b->u32", me, 0,
        NO_ENTITY_HANDLE, true, false)
    local oko, outfit = call("LAW::_GET_RECOGNITION_STATE_FOR_PED_APPEARANCE", "h,i32,h,b,b->u32", me, 0,
        NO_ENTITY_HANDLE, true, false)
    return okf and face == 3, oko and outfit == 3
end

-- Andrea: $3,000 clears the police record of your face and outfit (the game's
-- crimes-for-faction record is what recognition is checked against).
Ability.list.andrea.need = function(l: Live): (string, string, number, string)
    local name = Ability.list.andrea.name
    local me, stars = Ability.stars()
    if me == nil then
        return "blocked", "", 0, name
    elseif stars > 0 then
        return "blocked", "先甩掉警察。", 0, name
    end
    local face, outfit = Ability.known(me)
    if not face and not outfit then
        return "idle", "警方掌握你的体貌特征时可用。", 0, name
    end
    local what = if face and outfit then "脸部和服装" elseif face then "脸部" else "服装"
    local cost = Ability.cost(l, 3000)
    return "ready", string.format("警方已经掌握你的%s。%s 清除记录需要 %s。", what, l.m.name, Cash.format(cost)),
        cost, name
end
Ability.list.andrea.act = function(l: Live, me: string, cost: number): (string, string)
    call("LAW::_CLEAR_PED_CRIMES_FOR_FACTION", "h,i32,h->", me, 0, NO_ENTITY_HANDLE)
    call("LAW::_ABSOLVE_PED_RECOGNITION", "h,i32,h->", me, 0, NO_ENTITY_HANDLE)
    return Ability.list.andrea.name, string.format("%s 从警方记录里清掉了你的体貌描述。已支付 %s。", l.m.name,
        Cash.format(cost))
end

-- Felipe: the vehicle the police would know you by: the one you're in, or the
-- last one you drove.
function Ability.vehicle(me: string): string?
    local veh = VehicleHelpers.current_vehicle(me)
    if veh ~= nil then
        return veh
    end
    local ok, last = call("PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
    if ok and type(last) == "string" and last ~= NO_ENTITY_HANDLE and vise.native.handle_valid(last) then
        return last
    end
    return nil
end

-- The police's recognition of your vehicle (3 recognised, 1 not), read the way
-- face and outfit are (Ability.known). Changes are logged, to see it in play.
local car_seen = { state = -1 }
function Ability.car_state(me: string): number
    local ok, v = call("LAW::_GET_RECOGNITION_STATE_FOR_PED_VEHICLE", "h,i32,h,b,b->u32", me, 0,
        NO_ENTITY_HANDLE, true, false)
    local state = if ok and type(v) == "number" then v else -1
    if state ~= car_seen.state then
        log(string.format("felipe: police recognition of your vehicle %s -> %s", tostring(car_seen.state),
            tostring(state)))
        car_seen.state = state
    end
    return state
end

local PLATES_COST = 2500
Ability.list.felipe.need = function(l: Live): (string, string, number, string)
    local name = Ability.list.felipe.name
    local me, stars = Ability.stars()
    if me == nil then
        return "blocked", "", 0, name
    elseif stars > 0 then
        return "blocked", "先甩掉警察。", 0, name
    end
    if Ability.vehicle(me) == nil or Ability.car_state(me) ~= 3 then
        return "idle", "警方掌握你的车辆特征时可用。", 0, name
    end
    local cost = Ability.cost(l, PLATES_COST)
    return "ready", string.format("警方已经掌握你的车辆。%s 换车牌需要 %s。", l.m.name,
        Cash.format(cost)), cost, name
end

-- Which call clears only the vehicle isn't proven yet: the narrowest go first
-- (the car's wanted flag, then recognition absolved for that car alone), and the
-- general absolve (which also clears face and outfit) only if they don't. Each
-- step's result is logged, so the ones that do nothing can go later.
Ability.list.felipe.act = function(l: Live, me: string, cost: number): (string, string)
    local veh = Ability.vehicle(me)
    local steps: { { any } } = {
        { "wanted flag off", "VEHICLE::SET_VEHICLE_IS_WANTED", "h,b->", veh, false },
        { "absolve for the car", "LAW::_ABSOLVE_PED_RECOGNITION", "h,i32,h->", me, 0, veh },
        { "absolve all", "LAW::_ABSOLVE_PED_RECOGNITION", "h,i32,h->", me, 0, NO_ENTITY_HANDLE },
    }
    for _, st in steps do
        if st[4] ~= nil then
            local ok = call(st[2], st[3], table.unpack(st, 4))
            local now = Ability.car_state(me)
            log(string.format("felipe: %s: %s, vehicle recognition now %d", st[1], if ok then "ok" else "refused", now))
            if now ~= 3 then
                break
            end
        end
    end
    return Ability.list.felipe.name, string.format("%s 换掉了车牌。警方不会再认出你的车。已支付 %s。",
        l.m.name, Cash.format(cost))
end

-- Raul and Brian: on whenever they're with you.
local function cut_need(l: Live): (string, string, number, string)
    local ab = Ability.list[l.m.id]
    local pct = math.floor(Ability.cut_rate(l) * 100 + 0.5)
    local later = Ability.cut_later(l)
    if l.phase == "with_you" and not on_mission() then
        return "active", string.format("生效中：你赚到的钱额外 +%d%%。%s", pct, later), 0, ab.name
    end
    return "idle", "他与你们同行时生效。" .. later, 0, ab.name
end
Ability.list.raul.need = cut_need
Ability.list.brian.need = cut_need

-- Where their ability stands: "cooldown", "blocked" (can't be used right now),
-- "idle" (nothing for it to do yet), "active" (passive, on) or "ready", with the
-- line the card shows over its button.
function Ability.state(l: Live): (string, string)
    local ab = Ability.list[l.m.id]
    local left = (l.saved.ability_at or 0) - now_s()
    if left > 0 then
        local secs = math.ceil(left)
        return "cooldown", string.format("%d:%02d 后可再次使用。", secs // 60, secs % 60)
    end
    if l.phase == "hospital" then
        return "blocked", l.m.name .. " 正在恢复。"
    elseif on_mission() then
        return "blocked", "任务期间不可用。"
    end
    local kind, line, cost = (ab.need :: any)(l)
    if kind ~= "ready" then
        return kind, line
    end
    local bank = L.bank_balance()
    if bank ~= nil and bank < cost then
        return "blocked", "需要 " .. Cash.format(cost) .. "，银行余额不足。" .. Ability.friend_note(l, cost)
    end
    return "ready", line .. Ability.friend_note(l, cost)
end

-- The button's label, kept short (the price is in the line above it).
function Ability.label(l: Live): string
    local ab = Ability.list[l.m.id]
    local _, _, _, label = (ab.need :: any)(l)
    return label
end

-- What happened, as Crew's notification card (with their portrait when given).
function Ability.notify(title: string, body: string, face: string?)
    Notice.card(title, body, face, "团队")
end

-- The passive earners' cut (Raul, Brian), once a second and only while one of
-- them is with you (no native calls otherwise): your money is read across cash,
-- bank and stash, so moving it between them isn't earning; a rise of $100 or
-- more gets the best cut of those with you on top, paid into the account it
-- landed in.
function Ability.watch(dt: number)
    local cut = Ability.cut
    cut.wait -= dt
    if cut.wait > 0 then
        return
    end
    cut.wait = 1
    local earner: Live? = nil
    for _, l in crew do
        local ab = Ability.list[l.m.id]
        if ab ~= nil and ab.passive and l.phase == "with_you"
            and (earner == nil or Ability.cut_rate(l) > Ability.cut_rate(earner)) then
            earner = l
        end
    end
    if earner == nil or on_mission() or not Cash.available() then
        cut.total, cut.ours = nil, 0
        return
    end
    local now: { [string]: number } = {}
    local total = 0
    for _, acct in { "wallet", "bank", "stash" } do
        local b = Cash.balance(acct :: any)
        if b == nil then
            cut.total = nil
            return
        end
        now[acct] = b
        total += b
    end
    local gain = if cut.total ~= nil then total - cut.total - cut.ours else 0
    if gain >= 100 then
        local where, most = "wallet", -math.huge
        for acct, b in now do
            local d = b - (cut.last[acct] or b)
            if d > most then
                where, most = acct, d
            end
        end
        local bonus = math.floor(gain * Ability.cut_rate(earner) + 0.5)
        local r = Cash.add(where :: any, bonus, "crew: " .. earner.m.id .. "'s cut")
        bank_read.at = -1
        if r.ok then
            total += bonus
            now[where] += bonus
            L.play_sound("earn")
            Ability.notify(Ability.list[earner.m.id].name,
                string.format("%s 把赃款卖出了更高的价。+%s。", earner.m.name, Cash.format(bonus)), earner.m.face)
            log(string.format("%s's cut: %s on %s earned (%s)", earner.m.id, Cash.format(bonus), Cash.format(gain),
                where))
        end
    end
    cut.total, cut.last, cut.ours = total, now, 0
end

-- Pays for a use, does it, says so and starts the cooldown.
function Ability.use(l: Live): boolean
    local ab = Ability.list[l.m.id]
    local me = player_ped()
    local kind, _, cost = (ab.need :: any)(l)
    if me == nil or kind ~= "ready" then
        return false
    end
    local paid = Cash.spend("bank", cost, "crew ability: " .. l.m.id)
    bank_read.at = -1
    if not paid.ok then
        Notice.show(string.format("%s 需要 %s 才能这样做。%s。", l.m.name, Cash.format(cost), cash_reason(paid.reason)), 4)
        return false
    end
    local title, body = (ab.act :: any)(l, me, cost)
    Ability.notify(title, body, l.m.face)
    l.saved.ability_at = now_s() + ab.cooldown_s
    store(l.m, l.saved)
    log(string.format("%s used %s for %s", l.m.id, title, Cash.format(cost)))
    return true
end

-- The card's focused button: their ability's (2) only when they have one, and
-- always when their main button has nothing to do.
function Ability.focus(l: Live): number
    local ab = Ability.list[l.m.id]
    -- From the Abilities tab the card shows only the ability.
    if app.tab == "abilities" and ab ~= nil then
        return 2
    end
    -- An always-on ability has no button of its own to move to.
    local has = { L.card_action(l) ~= nil, ab ~= nil and not ab.passive, L.card_options(l) }
    if has[app.btn] then
        return app.btn
    end
    return if has[1] then 1 elseif has[3] then 3 elseif has[2] then 2 else 1
end

function Ability.press(l: Live)
    local kind = Ability.state(l)
    if kind == "ready" then
        if Ability.use(l) then
            L.play_sound("spend")
        end
    end
end

-- Who the list shows: everyone unlocked so far, or on the Abilities tab those with one.
function Ability.shown(): { Live }
    local only_abilities = app.tab == "abilities"
    local out: { Live } = {}
    for _, l in crew do
        if L.Story.known(l) and (not only_abilities or Ability.list[l.m.id] ~= nil) then
            table.insert(out, l)
        end
    end
    return out
end

-- A card button: filled when focused, quieter when not, greyed when it can't be pressed.
function Ability.button(label: string, x: number, y: number, w: number, h: number, focus: boolean, live: boolean)
    local fill = if focus then (if live then C.text else C.grey) else C.faint
    Draw.round_rect(x, y, w, h, h / 2, fill)
    local bcap = h * 0.3
    while bcap > h * 0.16 and Draw.measure(label, Draw.cap_size(bcap, "bold"), "bold") > w - h * 0.5 do
        bcap *= 0.95 -- a long label in a narrow button is set smaller
    end
    UI.text(label, x + w / 2, y + (h - bcap) / 2, { size = Draw.cap_size(bcap, "bold"), face = "bold",
        color = if focus then C.ink elseif live then C.text else C.grey, align = "center", capline = true,
        max_width = w - h * 0.4 })
end

return L
