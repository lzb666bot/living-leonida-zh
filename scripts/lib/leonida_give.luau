--!strict
-- Living Leonida: handing a follower what's in your hand (a beer, a coffee...) or a loot bag.
--
-- Handing things over lives on the T panel (leonida_drive): drink, bag give and take back.
-- Hold a drink near someone who's with you and a GIVE prompt shows on them. The
-- handover is the game's own, the one Lucia gets: you hold it out, they take it,
-- and they drink it in their own time. The companion pairing is paused while it
-- changes hands (leonida_reply) and put back after.
--
-- Carrying a loot bag, the prompt gives them that instead, mid-robbery too: the same
-- handover, up to two bags each. Standing still by someone who has one while you
-- have none, it takes one back.
--
-- Shapes read from the game's handlers (1.0.2.1):
--   _HANDOVER_ITEM_TO_PED  you, them, 1 (give what's in your hand)
--   _HAS_SOCIAL_INTERACTION_OPTION  you, them, 1 -> what you hold can be given
--     and their hands are free; 3 in either: a carried bag (carry type 1), and they
--     carry fewer than two
--   GET_ITEM_INTERACTION_ITEM_ID  ped, b -> the item in use (0 = none)

local L = require("leonida_core")
local Prompt = require("prompt_helpers")
local UI = require("ui_kit")
local VehicleHelpers = require("vehicle_helpers")

local call, crew, distance, exists = L.call, L.crew, L.distance, L.exists
local is_dead, log, player_ped, pos_of = L.is_dead, L.log, L.player_ped, L.pos_of

type Live = L.Live

local GIVE, BAG = 1, 3
local BAG_CARRY = 1 -- how the game says a loot bag is carried (a stack of cash in hand is 0)
local LOOT_TASK = 0x16B
local CASH_ITEM = 0x7C407083 -- currency_cash

-- Food & Drink items Rocco can be fed from your hand. Hashes from ViceNET's
-- gamedata/runtime/items/food_and_drink.tsv (438 items; e.g. 0x42FBAF03 Croissant,
-- 0x66BBE465 Glazed Donut) plus the original catalogue/story food hashes.
local FOOD: { [number]: boolean } = {
    [0x001C44E7] = true, [0x0110FAC4] = true, [0x016F1802] = true, [0x017D512A] = true,
    [0x019ACBB9] = true, [0x01FE50F5] = true, [0x0337F9EA] = true, [0x03EDEA23] = true,
    [0x0547EBB7] = true, [0x05D43B8B] = true, [0x05D934AD] = true, [0x064B74FA] = true,
    [0x083521E6] = true, [0x084E4017] = true, [0x08C43C79] = true, [0x092F4A6C] = true,
    [0x0B0A7803] = true, [0x0B943D53] = true, [0x0C6E5DB4] = true, [0x0CD0CEDD] = true,
    [0x0DB663CA] = true, [0x0DEA8480] = true, [0x0E84BD6B] = true, [0x0E9E2038] = true,
    [0x0ED3CE50] = true, [0x0FBFDE55] = true, [0x0FF86874] = true, [0x107A1230] = true,
    [0x10C90225] = true, [0x115CF094] = true, [0x115FBD3A] = true, [0x11F8BFBF] = true,
    [0x1232AB7D] = true, [0x1282E3DB] = true, [0x12974411] = true, [0x13E4A4A1] = true,
    [0x140FB29A] = true, [0x140FDF46] = true, [0x14EB6F31] = true, [0x14F100E4] = true,
    [0x152A5231] = true, [0x15DA2829] = true, [0x166EC762] = true, [0x16ECE883] = true,
    [0x16EDF035] = true, [0x17169BF3] = true, [0x17ACB3C9] = true, [0x17DFA60F] = true,
    [0x186F2C52] = true, [0x18D42EA8] = true, [0x18F783FC] = true, [0x191AA046] = true,
    [0x19915FA3] = true, [0x1A5650DC] = true, [0x1AF48C70] = true, [0x1B00D542] = true,
    [0x1B09EF4B] = true, [0x1B91FBFB] = true, [0x1BA98B42] = true, [0x1BAC8C01] = true,
    [0x1BFBEE46] = true, [0x1DB7DCA8] = true, [0x1DF57EE6] = true, [0x1E481A7A] = true,
    [0x1E9FA0BA] = true, [0x1F0B266B] = true, [0x1F206A98] = true, [0x220E03B2] = true,
    [0x23BEFBD1] = true, [0x24E8FFC5] = true, [0x24EF3D35] = true, [0x258B0101] = true,
    [0x25D8B70B] = true, [0x2649913B] = true, [0x269DA594] = true, [0x26B27BC7] = true,
    [0x27438502] = true, [0x27D2F782] = true, [0x2836B918] = true, [0x292B28DD] = true,
    [0x2A8F6B6F] = true, [0x2A9057EE] = true, [0x2A91A3B2] = true, [0x2AFED10F] = true,
    [0x2BEDA44A] = true, [0x2C19F463] = true, [0x2CD2D99F] = true, [0x2DED3B53] = true,
    [0x2DFCB1B9] = true, [0x2E232A99] = true, [0x2E68FCC6] = true, [0x2ED6EE90] = true,
    [0x306514F9] = true, [0x306775F6] = true, [0x30C97AC1] = true, [0x31937DF3] = true,
    [0x32A80A8C] = true, [0x336373B9] = true, [0x342A3550] = true, [0x342C6FB4] = true,
    [0x34AE4211] = true, [0x34C3CBFA] = true, [0x367DE062] = true, [0x36DDD474] = true,
    [0x36E0394F] = true, [0x36E74621] = true, [0x37CB8A11] = true, [0x37E10BF1] = true,
    [0x38D67A2E] = true, [0x3A34221E] = true, [0x3A795D9D] = true, [0x3D3ADA7D] = true,
    [0x3E18C39A] = true, [0x3E8B4804] = true, [0x3EFBB9FC] = true, [0x3F9C09B6] = true,
    [0x3FF4FB72] = true, [0x40532CB8] = true, [0x40E3C482] = true, [0x417EC42C] = true,
    [0x41E8B397] = true, [0x422829A1] = true, [0x42FBAF03] = true, [0x4357264A] = true,
    [0x43DB61F5] = true, [0x4406FED0] = true, [0x44314837] = true, [0x4451671C] = true,
    [0x4470E54F] = true, [0x45EADEEE] = true, [0x464A9E5E] = true, [0x49833B94] = true,
    [0x4990FB84] = true, [0x49A19CB4] = true, [0x49BDAFAA] = true, [0x4A55DD2E] = true,
    [0x4AB92FEC] = true, [0x4B1BFEE2] = true, [0x4B9A56CA] = true, [0x4C3A3065] = true,
    [0x4C52060A] = true, [0x4CDDC18F] = true, [0x4DE05583] = true, [0x4E00D208] = true,
    [0x4F7F8C5B] = true, [0x507F402D] = true, [0x508594EC] = true, [0x50DA89D7] = true,
    [0x522E6737] = true, [0x5291DF9F] = true, [0x52E1F510] = true, [0x52E466E7] = true,
    [0x5335525D] = true, [0x5377EBC6] = true, [0x5432B06B] = true, [0x54511C20] = true,
    [0x546CF15C] = true, [0x547DC52A] = true, [0x548EBF93] = true, [0x54A26FAD] = true,
    [0x559C7B9F] = true, [0x55BACA9F] = true, [0x560BCF31] = true, [0x566012A9] = true,
    [0x5671B699] = true, [0x56A43A69] = true, [0x58C85228] = true, [0x58DD77E8] = true,
    [0x590FF684] = true, [0x5A07F3A5] = true, [0x5A0A8A9B] = true, [0x5AA9DDE1] = true,
    [0x5B24B1B1] = true, [0x5B8B48C4] = true, [0x5CB22C9C] = true, [0x5CFD3336] = true,
    [0x5D349346] = true, [0x5E920DC3] = true, [0x5EC06554] = true, [0x5FCB92CD] = true,
    [0x6212154E] = true, [0x631CC8B4] = true, [0x63D38F18] = true, [0x6400F08F] = true,
    [0x644970A6] = true, [0x647B882C] = true, [0x65136655] = true, [0x653EE8F7] = true,
    [0x65428BA3] = true, [0x65F8D66F] = true, [0x66BBE465] = true, [0x6761F7F5] = true,
    [0x67633201] = true, [0x6897989F] = true, [0x68B51293] = true, [0x69215D58] = true,
    [0x69BC5388] = true, [0x6A96BD85] = true, [0x6B36D3C5] = true, [0x6B4582D8] = true,
    [0x6BD13AB5] = true, [0x6C83D70D] = true, [0x6CE9804C] = true, [0x6D7F58CB] = true,
    [0x6D98A2A2] = true, [0x6DCAEA85] = true, [0x6E1ABAAE] = true, [0x6F30B383] = true,
    [0x703BDA1B] = true, [0x71000841] = true, [0x71368DCF] = true, [0x716FEA13] = true,
    [0x71E14C35] = true, [0x725F9AC8] = true, [0x74D97430] = true, [0x74E110A7] = true,
    [0x75207F7A] = true, [0x75801783] = true, [0x76EEB4A2] = true, [0x7728F791] = true,
    [0x776EC55F] = true, [0x77969DA8] = true, [0x78511F25] = true, [0x7936C965] = true,
    [0x79F84220] = true, [0x7B59C3A3] = true, [0x7D78B996] = true, [0x7FA287CA] = true,
    [0x8019DF14] = true, [0x801C928C] = true, [0x80D4B024] = true, [0x80FCF4FA] = true,
    [0x810F012B] = true, [0x823BCD3C] = true, [0x826BE95A] = true, [0x82C50F74] = true,
    [0x82FD0B7D] = true, [0x830AD3DE] = true, [0x830B1D68] = true, [0x835296DD] = true,
    [0x840E18D4] = true, [0x84C1307F] = true, [0x84E16624] = true, [0x84E37E58] = true,
    [0x85921911] = true, [0x85B861F2] = true, [0x866B1ADE] = true, [0x868BC293] = true,
    [0x871ABCB8] = true, [0x877CE24C] = true, [0x883DF666] = true, [0x891444F2] = true,
    [0x8941FADB] = true, [0x8A9873EA] = true, [0x8B8121A8] = true, [0x8B9002AC] = true,
    [0x8C80E5FC] = true, [0x8C89F165] = true, [0x8CD6ECFA] = true, [0x8D5A713A] = true,
    [0x8E2245EF] = true, [0x903BEE40] = true, [0x903C0738] = true, [0x9088C936] = true,
    [0x917931E1] = true, [0x918F1678] = true, [0x91FF8CA8] = true, [0x92603F35] = true,
    [0x92D8F570] = true, [0x9323DAC4] = true, [0x93E4D941] = true, [0x93F6104D] = true,
    [0x9562D01E] = true, [0x96FB4B5B] = true, [0x976D3D8E] = true, [0x97A17189] = true,
    [0x980A7E5E] = true, [0x98981D83] = true, [0x9898EB23] = true, [0x994BD97C] = true,
    [0x99534D1F] = true, [0x9A004546] = true, [0x9A73D0F5] = true, [0x9A754A3D] = true,
    [0x9ACF60DC] = true, [0x9AD1C50D] = true, [0x9B086567] = true, [0x9D3B8A1D] = true,
    [0x9EA4C770] = true, [0x9F5B62D9] = true, [0x9F8148BA] = true, [0xA0551F2C] = true,
    [0xA0A290F7] = true, [0xA0F63CEA] = true, [0xA20B0C97] = true, [0xA2DD9CF2] = true,
    [0xA2DED0A5] = true, [0xA358F334] = true, [0xA3E67035] = true, [0xA48FAACF] = true,
    [0xA5692751] = true, [0xA6056683] = true, [0xA6222DC2] = true, [0xA6BDC9FF] = true,
    [0xA73AAF14] = true, [0xA8B4C17A] = true, [0xA94423B1] = true, [0xA97B9828] = true,
    [0xAA203560] = true, [0xAA685F49] = true, [0xAA9A3D95] = true, [0xAB867DF1] = true,
    [0xAE2A825C] = true, [0xAEF4A2D2] = true, [0xAF99A4B8] = true, [0xB04826AD] = true,
    [0xB1162090] = true, [0xB34B51F9] = true, [0xB438459D] = true, [0xB4EE1FBB] = true,
    [0xB549DE5D] = true, [0xB6332257] = true, [0xB63B38F6] = true, [0xB6422E07] = true,
    [0xB6D72077] = true, [0xB71C4296] = true, [0xB71DFB36] = true, [0xB722805D] = true,
    [0xB8399391] = true, [0xB85AD916] = true, [0xB91C1A16] = true, [0xB95F78D2] = true,
    [0xBC449001] = true, [0xBCC97AB7] = true, [0xBD58BDCD] = true, [0xBD6D5385] = true,
    [0xBD76596E] = true, [0xBDCF6458] = true, [0xBE016FFA] = true, [0xBE8F2345] = true,
    [0xBF11C481] = true, [0xBF4FD752] = true, [0xBF5AF20F] = true, [0xBF90DB24] = true,
    [0xC0333875] = true, [0xC06CA316] = true, [0xC0A2E2AB] = true, [0xC16EC68A] = true,
    [0xC2AF49A0] = true, [0xC3B52E66] = true, [0xC46DA14F] = true, [0xC56E5B95] = true,
    [0xC592A013] = true, [0xC64BF4EE] = true, [0xC6D70677] = true, [0xC793DFAE] = true,
    [0xC8C5B969] = true, [0xC93A2EE0] = true, [0xC9DABB95] = true, [0xCC307E0F] = true,
    [0xCCB4EFEE] = true, [0xCD2C02F4] = true, [0xCE64984F] = true, [0xCEABBA1B] = true,
    [0xCF150003] = true, [0xCFA0513A] = true, [0xCFC9952A] = true, [0xD123A7B0] = true,
    [0xD14F014F] = true, [0xD1AF50E3] = true, [0xD36B5C2B] = true, [0xD3983B19] = true,
    [0xD399E63C] = true, [0xD39A2562] = true, [0xD51DD931] = true, [0xD52E7E79] = true,
    [0xD5386869] = true, [0xD56562A8] = true, [0xD5D022E7] = true, [0xD6C1E1F1] = true,
    [0xD8F22377] = true, [0xDBD9DB1F] = true, [0xDCA20F76] = true, [0xDD0AC33A] = true,
    [0xDD932259] = true, [0xDE112231] = true, [0xDF49AD05] = true, [0xDF981C54] = true,
    [0xDFD0351D] = true, [0xE05B994B] = true, [0xE1AD7349] = true, [0xE2066C90] = true,
    [0xE23C6012] = true, [0xE390D3F5] = true, [0xE3993CA6] = true, [0xE4679774] = true,
    [0xE66A67E8] = true, [0xE67473E4] = true, [0xE7429709] = true, [0xE77E6A8C] = true,
    [0xE7DB948F] = true, [0xE92E30F3] = true, [0xE9D8676C] = true, [0xEA3D1BF4] = true,
    [0xEA94B33A] = true, [0xEB2F2D22] = true, [0xEC34DD35] = true, [0xEC650CCF] = true,
    [0xED869C68] = true, [0xED92E987] = true, [0xED97D4EA] = true, [0xEE1EEA37] = true,
    [0xEF59988D] = true, [0xEF98FD0E] = true, [0xF0218820] = true, [0xF0B0863F] = true,
    [0xF1141769] = true, [0xF1E20B0F] = true, [0xF1F30F1F] = true, [0xF27B3598] = true,
    [0xF309C73B] = true, [0xF3B3957B] = true, [0xF3E54EC0] = true, [0xF3FA6F5C] = true,
    [0xF40AE860] = true, [0xF488EA4B] = true, [0xF4EBD0A0] = true, [0xF4FB87A5] = true,
    [0xF5D15DCB] = true, [0xF6267653] = true, [0xF6F998E4] = true, [0xF7680B7A] = true,
    [0xF76D968C] = true, [0xF7A4B231] = true, [0xF7FFC993] = true, [0xF8E1D2AC] = true,
    [0xF9F68569] = true, [0xFB46C2FD] = true, [0xFC4A19D5] = true, [0xFE4D1730] = true,
    [0xFF2E2530] = true,
}

-- Feeding Rocco by hand: a world prompt on him (like the game's own interaction prompt)
-- when you hold a food item, stand within FEED_REACH_M and face him.
local FEED_REACH_M = 2.5
local FEED_FACING_DOT = 0.45 -- within ~63 degrees of straight ahead

type Kind = "drink" | "bag" | "back" -- back: they hand one to you

local Give = {
    REACH_M = 1.95, -- how close they must be
    STEP_S = 0.15, -- how often it looks
    TAKE_S = 6.0, -- how long a handover gets
    BAG_S = 8.0, -- ...and a bag
    prompt = nil :: number?,
    owner = nil :: Live?, -- who the prompt is on
    feed_prompt = nil :: number?, -- the "喂食" prompt on Rocco
    feed_owner = nil :: Live?,
    feed_until = 0.0, -- no feed prompt until this time (after a feed)
    owner_ped = nil :: string?,
    kind = nil :: Kind?, -- what the prompt does
    look_at = 0.0, -- the next look
    wait_until = 0.0, -- no prompt before this
    yours = {} :: { [string]: number }, -- ped -> bags you gave them and haven't had back
    -- Bag -> whether your money may be in it. False only for one that turned up on you
    -- outside a robbery and that nothing went into since.
    money = {} :: { [string]: boolean },
    bag = nil :: string?, -- the last one on you
    seen_none = false, -- you've been without one since the mod loaded
    loaded = {} :: { [string]: boolean }, -- ped -> one of the bags you gave them may have your money
    giving = nil :: { l: Live, ped: string, item: number, until_s: number, kind: Kind, bag: string? }?,
}
L.Give = Give

-- The item someone is using (0 = nothing in their hands).
local function item_of(ped: string): number
    local ok, item = call("TASK::GET_ITEM_INTERACTION_ITEM_ID", "h,b->u32", ped, true)
    return if ok and type(item) == "number" then item else 0
end

local function drop_prompt()
    local id = Give.prompt
    if id ~= nil and not Prompt.remove(id) and Prompt.exists(id) then
        return -- still there: tried again on the next look
    end
    Give.prompt, Give.owner, Give.owner_ped, Give.kind = nil, nil, nil, nil
end

local function drop_feed_prompt()
    local id = Give.feed_prompt
    if id ~= nil and not Prompt.remove(id) and Prompt.exists(id) then
        return -- still there: tried again on the next look
    end
    Give.feed_prompt, Give.feed_owner = nil, nil
end

local function fighting(ped: string): boolean
    local ok, yes = call("PED::IS_PED_IN_COMBAT", "h,h->b", ped, L.NO_ENTITY_HANDLE)
    return ok and yes == true
end

local function can_take(from: string, to: string, how: number): boolean
    local ok, yes = call("TASK::_HAS_SOCIAL_INTERACTION_OPTION", "h,h,i32->b", from, to, how)
    return ok and yes == true
end

-- Whether what they carry first is a loot bag.
function Give.has_bag(ped: string): boolean
    local ok, bag = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    if not ok or type(bag) ~= "string" or not vise.native.handle_valid(bag) or not exists(bag) then
        return false
    end
    local okt, kind = call("ENTITY::_GET_CARRIABLE_ENTITY_CARRY_TYPE", "h->i32", bag)
    return okt and kind == BAG_CARRY
end

local function bags_of(ped: string): number
    local ok, n = call("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->i32", ped)
    return if ok and type(n) == "number" then n else 0
end

local function bag_of(ped: string): string?
    if not Give.has_bag(ped) then
        return nil
    end
    local ok, bag = call("PED::_GET_FIRST_ENTITY_PED_IS_CARRYING", "h->h", ped)
    return if ok and type(bag) == "string" then bag else nil
end

-- You put money in the bag you have.
function Give.you_took()
    if Give.bag ~= nil then
        Give.money[Give.bag] = true
    end
end

-- Keeps track of which of your bags are still empty.
local function know_bag(me: string)
    local okt, looting = call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", me, LOOT_TASK)
    looting = okt and looting == true
    if looting then
        Give.you_took()
    end
    if bags_of(me) == 0 then
        Give.seen_none = Give.seen_none or not looting
        return
    end
    local bag = bag_of(me)
    if bag == nil then
        return
    end
    if Give.money[bag] == nil then
        Give.money[bag] = not Give.seen_none or L.Cover.Loot.place ~= nil
    end
    Give.bag = bag
    if looting then
        Give.you_took()
    end
end

-- What the game says is in a bag, for the log only: not known to be right yet.
local function contents(bag: string?): string
    if bag == nil then
        return "?"
    end
    local ok, id = call("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_OBJECT", "h->i32", bag)
    if not ok or type(id) ~= "number" or id == -1 or id == 0 then
        return "no list"
    end
    local okv, valid = call("INVENTORY::_INVENTORY_GET_INVENTORY_IS_VALID", "i32->b", id)
    if not okv or valid ~= true then
        return "bad list"
    end
    local okn, n = call("INVENTORY::_INVENTORY_GET_ITEM_QUANTITY_WITH_ITEMID", "i32,u32,b->u64", id, CASH_ITEM, false)
    return if okn then "cash " .. tostring(n) else "unread"
end
Give.contents = contents

-- What could change hands now: the drink you hold, else a bag you carry (give, one
-- at a time — a ped can carry several), else a bag a nearby follower carries (take
-- back, both shown on the T panel).
local function on_offer(me: string): Kind?
    if item_of(me) ~= 0 then
        return if L.Cover.target == nil then "drink" else nil
    end
    local okt, looting = call("TASK::GET_IS_TASK_ACTIVE", "h,i32->b", me, LOOT_TASK)
    if okt and looting == true then
        return nil
    end
    if bags_of(me) > 0 then
        return if Give.has_bag(me) then "bag" else nil
    end
    local oks, speed = call("ENTITY::GET_ENTITY_SPEED", "h->f32", me)
    if not (oks and type(speed) == "number" and speed < 0.3) then
        return nil
    end
    return "back"
end

-- The nearest follower something could change hands with, and what.
local function taker(me: string): (Live?, Kind?)
    if is_dead(me) or L.on_mission() or L.screen_busy() or L.app.open or L.phone_out()
        or UI.is_open(L.page) or VehicleHelpers.current_vehicle(me) ~= nil then
        return nil, nil
    end
    local kind = on_offer(me)
    local here = pos_of(me)
    if kind == nil or here == nil then
        return nil, nil
    end
    local now = vise.time.clock()
    local function able(ped: string): boolean
        if kind == "drink" then
            return can_take(me, ped, GIVE)
        elseif kind == "bag" then
            return true -- a ped can carry several bags; the handover says yes or no
        end
        return Give.has_bag(ped)
    end
    local best, best_d = nil :: Live?, Give.REACH_M
    for _, l in crew do
        local ped = l.ped
        if l.phase == "with_you" and l.partner_follow == true and not l.m.dog and (l.looting_until or 0) <= now and ped ~= nil and exists(ped) and not is_dead(ped) then
            local p = pos_of(ped)
            -- Whoever has the prompt keeps it unless someone is clearly closer.
            local d = if p ~= nil then distance(here, p) - (if Give.owner == l then 0.2 else 0) else math.huge
            if d < best_d and VehicleHelpers.current_vehicle(ped) == nil and not fighting(ped) and able(ped) then
                best, best_d = l, d
            end
        end
    end
    return best, kind
end
-- Also used by leonida_drive so its prompt doesn't collide with this one.
Give.taker = taker

-- An empty bottle keeps the drink's item id in hand; the game counts the sips in
-- TASK::_GET_ITEM_INTERACTION_ITEM_COUNT (used) and GET_ITEM_INTERACTION_PROMPT_PROGRESS
-- (total). Used >= total with total > 0 means nothing is left (ViceNET's handeditems.h
-- compares the same two). A non-drink has no such count, so it is never "empty".
local function dog_held_empty(me: string): (boolean, any, any)
    local okt, total = call("TASK::GET_ITEM_INTERACTION_PROMPT_PROGRESS", "h,b->i32", me, true)
    local oku, used = call("TASK::_GET_ITEM_INTERACTION_ITEM_COUNT", "h,b->i32", me, true)
    if okt and oku and type(total) == "number" and type(used) == "number" and total > 0 then
        return used >= total, used, total
    end
    return false, used, total
end

-- Rocco's feed button (Crew App): the player holds a food item and is close to him.
-- Hands the food over with the game's own handover and fills his hunger.
function Give.feed(l: Live): (boolean, string?)
    local me = player_ped()
    local ped = l.ped
    if me == nil then
        return false, "现在不在游戏里。"
    end
    if ped == nil or not exists(ped) or is_dead(ped) then
        return false, l.m.name .. " 现在不在你身边。"
    end
    local here, there = pos_of(me), pos_of(ped)
    if here == nil or there == nil or distance(here, there) > 3.5 then
        return false, "靠近 " .. l.m.name .. " 再喂他。"
    end
    local h = if type(l.hunger) == "number" then l.hunger else L.hunger_value(l)
    if h >= 100 or vise.time.clock() < (Give.feed_until or 0) then
        return false, l.m.name .. " 现在不饿。"
    end
    local item = item_of(me)
    if item == 0 or FOOD[item] ~= true then
        log(string.format("feed: no food in hand for %s (item 0x%08X)", l.m.id, item))
        return false, "手里没有食物。拿着食物（如汉堡、三明治、零食）靠近再喂。"
    end
    local empty, used, total = dog_held_empty(me)
    if empty then
        log(string.format("feed: %s is empty (item 0x%08X used=%s total=%s)", l.m.id, item,
            tostring(used), tostring(total)))
        return false, "这个已经喝完了，换一个吧。"
    end
    -- No handover task: the social handover makes a dog step out of place (model shift)
    -- and doesn't take the food anyway, so just fill his hunger.
    L.hunger_set(l, 100)
    l.hunger = 100
    L.add_bond(l, 1, "fed")
    Give.feed_until = vise.time.clock() + 30
    log(string.format("feed: %s fed item 0x%08X; hunger 100", l.m.id, item))
    return true, nil
end

-- A bag changing hands: whoever gives it, and whoever gets it.
local function hand_bag(l: Live, me: string, now: number, kind: Kind)
    local ped = l.ped :: string
    local from, to = if kind == "bag" then me else ped, if kind == "bag" then ped else me
    L.Reply.hold(l, me, now, Give.BAG_S)
    l.covering = nil
    l.looting_until, l.engaged_until = now + Give.BAG_S, now + Give.BAG_S -- nobody to cover meanwhile
    local had = bags_of(from)
    local bag = bag_of(from)
    if kind == "bag" then
        log(string.format("give: that bag %s (game: %s)", if bag ~= nil and Give.money[bag] == false then "is empty"
            else "may have your money in it", contents(bag)))
    end
    local ok, err = call("TASK::_HANDOVER_ITEM_TO_PED", "h,h,i32->", from, to, BAG)
    log(string.format("give: %s %s%s", if kind == "bag" then "bag to" else "bag from", l.m.id,
        if ok then "" else " refused: " .. tostring(err)))
    Give.giving = { l = l, ped = ped, item = had, until_s = now + (if ok then Give.BAG_S else 0), kind = kind, bag = bag }
end
-- Also used by leonida_drive's T panel ("交出包" / "取回包").
Give.hand_over = hand_bag

local function give(l: Live, me: string, now: number)
    local ped = l.ped :: string
    local item = item_of(me)
    L.Reply.hold(l, me, now, Give.TAKE_S)
    local ok, err = call("TASK::_HANDOVER_ITEM_TO_PED", "h,h,i32->", me, ped, GIVE)
    if not ok then
        log(string.format("give: %s couldn't be given it: %s", l.m.id, tostring(err)))
        L.Reply.release(l)
        return
    end
    log(string.format("give: you hold out item 0x%08X to %s", item, l.m.id))
    Give.giving = { l = l, ped = ped, item = item, until_s = now + Give.TAKE_S, kind = "drink" }
end

-- Also used by leonida_drive's T panel ("递给 <X>").
Give.give_drink = give

-- Waits for it to change hands, then lets the pairing come back.
local function watch(g: { l: Live, ped: string, item: number, until_s: number, kind: Kind, bag: string? }, me: string, now: number)
    if g.kind ~= "drink" then
        local here = exists(g.ped)
        local done = here and bags_of(if g.kind == "bag" then me else g.ped) < g.item
        if not done and here and now < g.until_s then
            return
        end
        log(string.format("give: bag %s (you carry %d, %s %d)", if done then "changed hands" else "stayed put",
            bags_of(me), g.l.m.id, if here then bags_of(g.ped) else 0))
        if done then
            local n = (Give.yours[g.ped] or 0) + (if g.kind == "bag" then 1 else -1)
            Give.yours[g.ped] = if n > 0 then n else nil
            local bag = g.bag
            if g.kind == "bag" then
                if bag == nil or Give.money[bag] ~= false then
                    Give.loaded[g.ped] = true
                    L.Notice.show(string.format("如果包里有现金，离开前先从 %s 那里拿回来。染料包可能会毁了它。", g.l.m.name), 6)
                end
                Give.bag = nil
            elseif bag ~= nil and (Give.money[bag] == nil or (g.l.take or 0) > 0 or Give.loaded[g.ped]) then
                Give.money[bag] = true
            end
            if n <= 0 then
                Give.loaded[g.ped] = nil
            end
        end
        if done and g.kind == "back" and bags_of(g.ped) == 0 then
            g.l.take = nil -- you have what they collected
        end
        g.l.looting_until, g.l.engaged_until = now + 1, now + 1 -- a moment to finish the move
        Give.giving, Give.wait_until = nil, now + 1.5
        L.Reply.release(g.l)
        return
    end
    local took = exists(g.ped) and item_of(g.ped) == g.item and item_of(me) ~= g.item
    if not took and now < g.until_s and exists(g.ped) then
        return
    end
    log(string.format("give: %s %s", g.l.m.id, if took then "took it" else "didn't take it"))
    if took then
        L.Texts.happened(g.l.m.id, "drink")
    end
    Give.giving, Give.wait_until = nil, now + 1
    L.Reply.release(g.l)
end

-- Rocco, if he could be fed from your hand right now: holding a food or drink item,
-- not an empty bottle, on foot, close to him and facing him, and he is hungry.
local function dog_feed_candidate(me: string, now: number): Live?
    if is_dead(me) or L.on_mission() or L.screen_busy() or L.app.open or L.phone_out()
        or UI.is_open(L.page) or VehicleHelpers.current_vehicle(me) ~= nil then
        return nil
    end
    local item = item_of(me)
    if item == 0 or FOOD[item] ~= true then
        return nil
    end
    local empty, used, total = dog_held_empty(me)
    if empty then
        if now - (Give.feed_dbg or 0) > 3.0 then
            Give.feed_dbg = now
            log(string.format("feed: held item 0x%08X is empty (used=%s total=%s)", item,
                tostring(used), tostring(total)))
        end
        return nil
    end
    local here = pos_of(me)
    if here == nil then
        return nil
    end
    -- Where 1 m in front of you is, in world coordinates.
    local okf, fx, fy = call("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", me, 0.0, 1.0, 0.0)
    if not okf or type(fx) ~= "number" or type(fy) ~= "number" then
        return nil
    end
    local fdx, fdy = fx - here.x, fy - here.y
    local flen = math.sqrt(fdx * fdx + fdy * fdy)
    if flen < 0.01 then
        return nil
    end
    local best: Live? = nil
    local best_d = FEED_REACH_M
    for _, l in crew do
        if not l.m.dog then continue end
        local ped = l.ped
        if (l.phase == "with_you" or l.phase == "coming") and ped ~= nil and exists(ped)
            and not is_dead(ped) and (l.looting_until or 0) <= now and not fighting(ped)
            and VehicleHelpers.current_vehicle(ped) == nil then
            local h = if type(l.hunger) == "number" then l.hunger else L.hunger_value(l)
            if h < 100 and now >= (Give.feed_until or 0) then
                local p = pos_of(ped)
                if p ~= nil then
                    local dx, dy = p.x - here.x, p.y - here.y
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d <= best_d and math.abs(p.z - here.z) < 1.2
                        and (fdx * dx + fdy * dy) >= FEED_FACING_DOT * flen * math.max(d, 0.01) then
                        best, best_d = l, d
                    end
                end
            end
        end
    end
    return best
end

function Give.tick()
    local me = player_ped()
    if me == nil then
        return
    end
    local now = vise.time.clock()
    -- Poll Rocco's feed prompt every frame (not only on the 0.15 s look): a press
    -- between looks was being missed, so it took several presses to feed.
    if Give.feed_prompt ~= nil and Prompt.pressed(Give.feed_prompt) then
        local who = Give.feed_owner
        drop_feed_prompt()
        if who ~= nil then
            local ok, why = Give.feed(who)
            if ok then
                L.Notice.show(who.m.name .. " 吃饱了。", 4)
            elseif why ~= nil then
                L.Notice.show(why, 5)
            end
        end
        Give.look_at = now + 0.4
        return
    end
    if now < Give.look_at then
        return
    end
    Give.look_at = now + Give.STEP_S
    know_bag(me)
    local g = Give.giving
    if g ~= nil then
        watch(g, me, now)
    end
    -- Rocco's feed prompt (world prompt on him): show it only while you hold an item,
    -- are close and facing him; pressing it feeds him. Kept while he stays the
    -- candidate: recreating it on a momentary Prompt.exists blip lost presses.
    local cand = dog_feed_candidate(me, now)
    if Give.feed_prompt ~= nil and (cand == nil or cand ~= Give.feed_owner) then
        drop_feed_prompt()
    end
    if Give.feed_prompt == nil and cand ~= nil and cand.ped ~= nil then
        local id, why = Prompt.on(cand.ped :: string, "喂食", 0, 0, 0)
        if id ~= nil then
            Give.feed_prompt, Give.feed_owner = id, cand
            log(string.format("feed: prompt on %s%s", cand.m.id, if why ~= nil then " (" .. why .. ")" else ""))
        elseif now >= (Give.feed_wait or 0) then
            Give.feed_wait = now + 3.0
            log("feed: prompt unavailable: " .. tostring(why))
        end
    end
end

return Give
