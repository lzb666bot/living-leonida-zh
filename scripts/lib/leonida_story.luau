--!strict
-- Living Leonida: story beats.
--
-- Lore that fills in around the game's own story: secure-line messages that
-- arrive once you reach a chapter. Each beat is sent once (saved), never during
-- a mission or while the Crew app is open, and lands as a typed thread on the
-- Secure tab with the usual notification.
--
-- The chapter: VISE lists every story mission with its chapter
-- (vise.story.list_missions) and which story nodes are active now; your chapter
-- is the highest one among the active nodes it knows, and `pos` is the highest
-- story-order mission index (contacts unlock behind it: Story.known). Read as
-- soon as the Crew app is on the phone (or two minutes in, if it never gets a
-- tile), when the app opens, and then every ten minutes. Each reading is logged
-- ("story: chapter ...").
--
-- Messages use the kit's font, which has no accented i: write Spanish without it.
--
-- To add a beat: an entry in Story.beats (id, the chapter it waits for, who
-- sends it and their messages). The sender's thread joins the Secure tab when
-- their first beat arrives; Story.replies is what they say if you call them.

local L = require("leonida_core")

local log, on_mission, app = L.log, L.on_mission, L.app

-- Bad Driver! (a contact mission): it only shows up when the Cartel Heist went
-- loud (not perfect), so seeing it active tells us Nicole died and Felipe bailed.
local BAD_DRIVER_NODE = 0x92B06BCD
local BAD_DRIVER_AT = 216 -- its story-order index in the mission list
local POS_DROP_RESET = 50 -- a reading this far below the kept position is another save

local Story: any = {
    check_at = nil :: number?, -- the next reading: the first once the Crew app is on the phone
    loaded_at = vise.time.clock(),
    EVERY_S = 600, -- then every ten minutes (and whenever the Crew app opens)
    chapter = nil :: number?, -- the last reading
    chapters = nil :: { [number]: number }?, -- node hash -> chapter, from the mission list
    pos = nil :: number?, -- highest story-order index among the active mission nodes
    index = nil :: { [number]: number }?, -- node hash -> story-order index, from the mission list
    was_open = false, -- the Crew app was open last tick
    bad_driver = false, -- Bad Driver! has been seen active (Cartel Heist not perfect)
    FAST_S = 30, -- how often to look while Bad Driver! could still show up
    said_unavailable = false,
    -- A beat waiting for a quiet moment (chapter reached during a mission).
    due = nil :: any,
}
L.Story = Story
do
    local ok, v = pcall(vise.storage.get, "story.bad_driver")
    if ok and v == true then
        Story.bad_driver = true
    end
    local okp, vp = pcall(vise.storage.get, "story.pos")
    if okp and type(vp) == "number" then
        Story.pos = vp
    end
end

-- Story beats, in story order. Each message: { text, seconds after the one
-- before }. Keep gaps at 9 or more: one notification shows every 8 seconds.
Story.beats = {
    {
        id = "raul_back", chapter = 5, from = "raul",
        -- Raul (the crew's leader: calm, loyal, secretive) died at the end of
        -- chapter 4, as far as anyone knows. He didn't: to fool Valentina, who set
        -- him up, he and Andrea put a drugged-up double in his place, who didn't
        -- know how it would end. He's laid low since; now he's bringing the crew
        -- back. His texts are short and plain.
        msgs = {
            { "喂。是我。别打这个号码。", 0 },
            { "嗯。我还活着。", 9 },
            { "Valentina 想要我的命。我就让她以为得手了。", 9 },
            { "Andrea 找了个长得够像我的家伙。瘾君子。满城欠债。", 9 },
            { "我们让他一直嗨着，教他说该说的话。那可怜虫到死都不知道。", 9 },
            { "之后就一直躲着。", 9 },
            { "正把兄弟们重新聚起来。一个字都别往外说。", 9 },
        },
    },
    {
        -- Nicole took a bullet in the Cartel Heist chase and bled out on the
        -- hijacked bus; on the loud (non-perfect) run Bad Driver! shows up, so
        -- she comes back with the crew in chapter 5 instead.
        id = "nicole_back", chapter = 5, bad_driver = true, from = "nicole",
        msgs = {
            { "是我。别回拨这个号码。", 0 },
            { "卡特尔那票，逃出来的时候我挨了一枪。", 9 },
            { "在公交车上血一直止不住，他们以为我死在车上了。", 9 },
            { "我命大，醒过来的时候人还活着。", 9 },
            { "我还得躲一阵子。有事发这里。", 9 },
        },
    },
    {
        -- Karim's back was broken in the truck at VCIA Takedown and he was
        -- thrown out; here he survived and lay low.
        id = "karim_back", chapter = 5, from = "karim",
        msgs = {
            { "喂。还活着。", 0 },
            { "机场那趟，他们在后厢动了手，把我扔下了车。", 9 },
            { "背是折了，可没断到要命。", 9 },
            { "醒过来的时候躺在路边，他们早走远了。", 9 },
            { "伤养得差不多了。拉乌尔找上我了。", 9 },
            { "等他把人重新聚齐，我就过去。先别声张。", 9 },
        },
    },
    {
        -- Felipe bailed on the Cartel Heist (only then does Bad Driver! show up);
        -- dealt with there, he got away and let everyone think he was dead.
        id = "felipe_back", chapter = 5, bad_driver = true, from = "felipe",
        msgs = {
            { "是我。", 0 },
            { "听说你们都以为我已经死了。", 9 },
            { "我命硬，还没死成。", 9 },
            { "以后有出车的事，再叫我。", 9 },
        },
    },
}

-- What a beat's sender says if you call them on the secure line afterwards.
Story.replies = {
    raul = {
        "现在不行。",
        "回头再说。",
        "我会打给你。",
        "夹着尾巴做人。",
        "忙着呢。回头聊。",
    },
    karim = { "现在不方便。", "回头联系你。", "先别找我，风头还没过。", "等我消息。" },
    nicole = { "先别联系我。", "我还得躲一阵。", "有事发消息。", "回头再说。" },
    felipe = { "正忙。", "晚点再说。", "先这样。", "有事留言。" },
}

local function done(id: string): boolean
    local ok, v = pcall(vise.storage.get, "story." .. id)
    return ok and v == true
end

-- Their thread on the Secure tab, once their first beat has come.
function Story.add_contact(id: string)
    local Secure = L.Secure
    if table.find(Secure.order, id) == nil then
        table.insert(Secure.order, id)
    end
end

-- Senders whose beats came before this load keep their thread on the tab.
function Story.list_contacts()
    for _, b in Story.beats do
        if done(b.id) then
            Story.add_contact(b.from)
        end
    end
end
Story.list_contacts()

-- Your chapter now: the highest chapter among the active story nodes the
-- mission list knows (nil if the story can't be read).
function Story.read_chapter(): number?
    if type(vise.story) ~= "table" then
        if not Story.said_unavailable then
            Story.said_unavailable = true
            log("story: this VISE has no story API")
        end
        return nil
    end
    if Story.chapters == nil then
        local ok, list = pcall(vise.story.list_missions)
        if not ok or type(list) ~= "table" then
            return nil
        end
        local map: { [number]: number } = {}
        local index: { [number]: number } = {}
        for i, m in list :: any do
            if type(m) == "table" and type(m.node) == "number" then
                index[m.node] = i -- list order is story order
                if type(m.chapter) == "number" then
                    map[m.node] = m.chapter
                end
            end
        end
        Story.chapters, Story.index = map, index
    end
    pcall(vise.story.flow_refresh)
    local okc, count = pcall(vise.story.flow_active_count)
    if not okc or type(count) ~= "number" then
        if not Story.said_unavailable then
            Story.said_unavailable = true
            log("story: the story flow can't be read (" .. tostring(count) .. ")")
        end
        return nil
    end
    local best, best_i, known = nil :: number?, nil :: number?, 0
    local map = Story.chapters :: { [number]: number }
    local index = Story.index :: { [number]: number }
    for i = 0, count - 1 do
        local okn, node = pcall(vise.story.flow_active_node, i)
        if okn and type(node) == "number" then
            if node == BAD_DRIVER_NODE and not Story.bad_driver then
                Story.bad_driver = true
                pcall(vise.storage.set, "story.bad_driver", true)
                log("story: Bad Driver! is active: the Cartel Heist was not perfect")
            end
            local ch = map[node]
            if ch ~= nil then
                known += 1
                if best == nil or ch > best then
                    best = ch
                end
            end
            local mi = index[node]
            if mi ~= nil and (best_i == nil or mi > best_i) then
                best_i = mi
            end
        end
    end
    if best_i ~= nil then
        -- Active mission nodes vanish as optional tasks get done, so keep the
        -- farthest reading: contacts should not lock again. A big drop is
        -- another (earlier) save being loaded.
        if Story.pos == nil or best_i > Story.pos or Story.pos - best_i >= POS_DROP_RESET then
            Story.pos = best_i
            pcall(vise.storage.set, "story.pos", Story.pos)
        end
    end
    if best_i ~= nil and best_i < BAD_DRIVER_AT and Story.bad_driver then
        Story.bad_driver = false -- an earlier save: that sighting belonged to another story
        pcall(vise.storage.set, "story.bad_driver", false)
    end
    log(string.format("story: chapter %s, mission %s (%d of %d active story nodes in the mission list)%s",
        tostring(best), tostring(Story.pos), known, count,
        if Story.bad_driver then ", Bad Driver! seen" else ""))
    return best
end

-- Whether the crew can see this member yet: their unlock task is behind the
-- current story position (the task has to be done, not just started). Before
-- the first reading, or for an unknown task, nobody is hidden.
function Story.known(l: any): boolean
    local m = if type(l) == "table" and l.m ~= nil then l.m else l
    if type(m) ~= "table" or (m.after == nil and m.dead_after == nil and m.bad_driver ~= true) then
        return true
    end
    if Story.pos == nil or Story.index == nil then
        return true
    end
    local pos = Story.pos
    if m.after ~= nil then
        local i = Story.index[m.after]
        if i ~= nil and pos <= i then
            return false
        end
    end
    if m.dead_after ~= nil then
        local d = Story.index[m.dead_after]
        if d ~= nil and pos > d then
            local b = if m.back_after ~= nil then Story.index[m.back_after] else nil
            if b == nil or pos <= b then
                return false
            end
        end
    end
    if m.bad_driver == true and Story.bad_driver then
        local b = if m.back_after ~= nil then Story.index[m.back_after] else nil
        if b == nil or pos <= b then
            return false
        end
    end
    return true
end

-- A beat with `after` also waits for that mission (its story-order index) to be
-- done, the way Story.known reads it.
function Story.beat_ready(b: any): boolean
    if b.bad_driver and not Story.bad_driver then
        return false
    end
    if b.after == nil or Story.pos == nil or Story.index == nil then
        return true
    end
    local i = Story.index[b.after]
    return i == nil or Story.pos > i
end

-- Sends a beat: the sender's thread joins the tab and the messages arrive typed.
function Story.send(b: any)
    local Secure = L.Secure
    pcall(vise.storage.set, "story." .. b.id, true)
    Story.add_contact(b.from)
    local t = Secure.thread(b.from)
    t.intro = true
    Secure.save(b.from)
    for _, m in b.msgs do
        Secure.say(b.from, m[1], nil, m[2])
    end
    log(string.format("story: %s sent by %s (chapter %s)", b.id, b.from, tostring(Story.chapter)))
end

-- Whether any beat is still to come.
function Story.pending(): boolean
    for _, b in Story.beats do
        if not done(b.id) then
            return true
        end
    end
    return false
end

function Story.tick(dt: number)
    local _ = dt
    local now = vise.time.clock()
    if Story.check_at == nil then
        if L.tile_id == nil and now < Story.loaded_at + 120 then
            return -- not until the Crew app is on the phone
        end
        Story.check_at = now
    end
    -- Also read as the Crew app opens, so contacts unlock right away.
    local opened = app.open and not Story.was_open
    Story.was_open = app.open
    if now >= Story.check_at or opened then
        Story.check_at = now + Story.EVERY_S
        local ch = Story.read_chapter()
        if ch ~= nil then
            Story.chapter = ch
            if Story.due == nil then
                for _, b in Story.beats do
                    if ch >= b.chapter and not done(b.id) and Story.beat_ready(b) then
                        Story.due = b
                        break
                    end
                end
            end
        end
        -- While Bad Driver! could still turn up, look more often: the mission
        -- can be over between two ten-minute readings.
        if not Story.bad_driver and Story.pos ~= nil and Story.pos >= BAD_DRIVER_AT and Story.pos <= 249 then
            Story.check_at = now + Story.FAST_S
        end
    end
    -- A quiet moment: no mission, the app closed, nothing else on its way.
    if Story.due ~= nil and not on_mission() and not app.open and #L.Secure.queue == 0 then
        local b = Story.due
        Story.due = nil
        Story.send(b)
        Story.check_at = math.min(Story.check_at, now + 60) -- the next beat, if one's due too
    end
end

return Story
