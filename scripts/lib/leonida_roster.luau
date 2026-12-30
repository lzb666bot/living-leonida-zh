--!strict
-- Living Leonida: who's in the crew.
--
-- Each member's model, name, bio, face picture and outfits. The first outfit is
-- what they wear anyway. To add someone: give them an outfit list and an entry in
-- CREW (and a place to live in leonida_places).

local L = require("leonida_core")

type Member = L.Member
type Outfit = L.Outfit

-- Raul's outfits. The game lists 45 for cs_raul (its model outfit table: the map
-- at 0x1478A9640 keyed by joaat of the model name, found from
-- MISC::_REQUEST_OUTFIT_FROM_MODEL; outfit_probe.luau.disabled reads it). It keeps
-- only hashes; these are the distinct, clean ones, named from screenshots (the rest
-- repeat them with or without glasses, or are mission states: dirty, bloodied).
-- Pictures were cropped from in-game screenshots.
local RAUL_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "亚麻衬衫", pic = "crew_assets/outfits/raul_01.jpg" },
    { hash = 0x37FAF206, name = "皮夹克，围巾", pic = "crew_assets/outfits/raul_02.jpg" },
    { hash = 0xD01C8E41, name = "皮夹克", pic = "crew_assets/outfits/raul_09.jpg" },
    { hash = 0x6A448F6A, name = "梅子色衬衫", pic = "crew_assets/outfits/raul_04.jpg" },
    { hash = 0x8BD55F99, name = "炭灰色衬衫", pic = "crew_assets/outfits/raul_15.jpg" },
    { hash = 0x1496FEE4, name = "棕色针织衬衫", pic = "crew_assets/outfits/raul_17.jpg" },
    { hash = 0xA89A206C, name = "薄荷绿衬衫", pic = "crew_assets/outfits/raul_16.jpg" },
    { hash = 0x5C366E8A, name = "橄榄绿衬衫", pic = "crew_assets/outfits/raul_23.jpg" },
    { hash = 0xB17B08A9, name = "牛仔衬衫", pic = "crew_assets/outfits/raul_42.jpg" },
    { hash = 0xE74C097B, name = "棕榈印花，棒球帽", pic = "crew_assets/outfits/raul_12.jpg" },
    { hash = 0xD0E42614, name = "黑色T恤", pic = "crew_assets/outfits/raul_06.jpg" },
    { hash = 0x68B6B759, name = "白色T恤", pic = "crew_assets/outfits/raul_07.jpg" },
    { hash = 0x94CFE480, name = "奶油色西装", pic = "crew_assets/outfits/raul_05.jpg" },
    { hash = 0x8C7CCD5A, name = "奶油色西装，黑色衬衫", pic = "crew_assets/outfits/raul_27.jpg" },
    { hash = 0x8D1537B7, name = "灰色西装外套", pic = "crew_assets/outfits/raul_25.jpg" },
    { hash = 0x1FD3E559, name = "Polo衫，围裙", pic = "crew_assets/outfits/raul_20.jpg" },
    { hash = 0x27D7439E, name = "反光背心", pic = "crew_assets/outfits/raul_22.jpg" },
    { hash = 0x0E1841E2, name = "反光背心，蒙面", pic = "crew_assets/outfits/raul_21.jpg" },
    { hash = 0x2DF996D5, name = "防弹衣", pic = "crew_assets/outfits/raul_10.jpg" },
    { hash = 0xA388764E, name = "防弹衣，骷髅面具", pic = "crew_assets/outfits/raul_37.jpg" },
    { hash = 0x33C4226A, name = "奶油色西装，骷髅面具", pic = "crew_assets/outfits/raul_11.jpg" },
}

-- Brian's outfits. The game lists 20 for cs_brian_heder; these are the distinct
-- ones, named from in-game screenshots (the rest repeat them with other glasses).
-- The first is what he wears anyway.
local BRIAN_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "鱼纹印花衬衫", pic = "crew_assets/outfits/brian_01.jpg" },
    { hash = 0xD1465E14, name = "棕榈印花衬衫", pic = "crew_assets/outfits/brian_03.jpg" },
    { hash = 0x69CFE2C7, name = "海军蓝棕榈衬衫", pic = "crew_assets/outfits/brian_10.jpg" },
    { hash = 0x51E9128A, name = "红色树叶衬衫", pic = "crew_assets/outfits/brian_12.jpg" },
    { hash = 0x37172290, name = "浅蓝色衬衫", pic = "crew_assets/outfits/brian_15.jpg" },
    { hash = 0x6A91A1AC, name = "海军蓝衬衫", pic = "crew_assets/outfits/brian_14.jpg" },
    { hash = 0x8DF66F6A, name = "卡其色衬衫", pic = "crew_assets/outfits/brian_04.jpg" },
    { hash = 0x5507DE71, name = "白色背心", pic = "crew_assets/outfits/brian_17.jpg" },
    { hash = 0x63EBB769, name = "面巾，背心", pic = "crew_assets/outfits/brian_06.jpg" },
    { hash = 0x7257E0F5, name = "棒球帽，背心", pic = "crew_assets/outfits/brian_11.jpg" },
    { hash = 0x67D73E66, name = "泳裤", pic = "crew_assets/outfits/brian_13.jpg" },
}

-- Andrea's outfits. The game lists 35 for cs_andrea; these are the distinct,
-- clean ones, named from in-game screenshots (the rest repeat them with other
-- hair or glasses, or are mission states). The first is what she wears anyway.
local ANDREA_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "绿色飞行员夹克", pic = "crew_assets/outfits/andrea_01.jpg" },
    { hash = 0xF02A0836, name = "皮夹克", pic = "crew_assets/outfits/andrea_02.jpg" },
    { hash = 0xCED00127, name = "格子外穿衬衫", pic = "crew_assets/outfits/andrea_08.jpg" },
    { hash = 0xBCC6904F, name = "短款上衣，法兰绒衬衫", pic = "crew_assets/outfits/andrea_32.jpg" },
    { hash = 0x6A448F6A, name = "白色短款T恤", pic = "crew_assets/outfits/andrea_04.jpg" },
    { hash = 0xF82D26C9, name = "条纹背心", pic = "crew_assets/outfits/andrea_13.jpg" },
    { hash = 0xDF1F7557, name = "黑色毛衣，短裤", pic = "crew_assets/outfits/andrea_14.jpg" },
    { hash = 0x8D1537B7, name = "蛇纹挂脖上衣", pic = "crew_assets/outfits/andrea_21.jpg" },
    { hash = 0x9FA68323, name = "帽衫，棒球帽", pic = "crew_assets/outfits/andrea_20.jpg" },
    { hash = 0x8BD55F99, name = "米色西装外套", pic = "crew_assets/outfits/andrea_11.jpg" },
    { hash = 0x03538305, name = "黑色西装外套", pic = "crew_assets/outfits/andrea_12.jpg" },
    { hash = 0x85FE46DD, name = "奶油色西装", pic = "crew_assets/outfits/andrea_05.jpg" },
    { hash = 0xD01C8E41, name = "红色连体衣", pic = "crew_assets/outfits/andrea_07.jpg" },
    { hash = 0xC341AC36, name = "白色Polo衫", pic = "crew_assets/outfits/andrea_19.jpg" },
    { hash = 0x1FD3E559, name = "Polo衫，围裙", pic = "crew_assets/outfits/andrea_17.jpg" },
    { hash = 0x0E1841E2, name = "反光背心", pic = "crew_assets/outfits/andrea_18.jpg" },
    { hash = 0x5BCA7276, name = "防弹衣", pic = "crew_assets/outfits/andrea_29.jpg" },
    { hash = 0x2DF996D5, name = "防弹衣，骷髅面具", pic = "crew_assets/outfits/andrea_28.jpg" },
    { hash = 0x33C4226A, name = "奶油色西装，骷髅面具", pic = "crew_assets/outfits/andrea_25.jpg" },
    { hash = 0x4C2C865F, name = "红色连体衣，滑雪面罩", pic = "crew_assets/outfits/andrea_22.jpg" },
    { hash = 0x5A6622D2, name = "红色连体衣，防弹衣", pic = "crew_assets/outfits/andrea_23.jpg" },
}

-- Dre'Quan's own outfits, in the game's order. Left out: 0x95CEA1D2 (the denim
-- jacket with a bleeding head wound), 0x6C5FBCE7 (same as the red tee) and
-- 0x0F0352E2 (same as the green shirt with the white cap).
local DREQUAN_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "灰色运动衫，黑色棒球帽", pic = "crew_assets/outfits/drequan_01.jpg" },
    { hash = 0xF8D83757, name = "迷彩外穿衬衫，紫色棒球帽", pic = "crew_assets/outfits/drequan_02.jpg" },
    { hash = 0xCFF26689, name = "绿色学院夹克", pic = "crew_assets/outfits/drequan_03.jpg" },
    { hash = 0x7F94152F, name = "海牛队球衣", pic = "crew_assets/outfits/drequan_04.jpg" },
    { hash = 0xEE9B140B, name = "佩斯利花纹衬衫，渔夫帽", pic = "crew_assets/outfits/drequan_05.jpg" },
    { hash = 0x10854D33, name = "灰色运动衫，红色棒球帽", pic = "crew_assets/outfits/drequan_06.jpg" },
    { hash = 0xDA0C176F, name = "红色T恤", pic = "crew_assets/outfits/drequan_07.jpg" },
    { hash = 0x94CD6254, name = "迷彩帽衫", pic = "crew_assets/outfits/drequan_08.jpg" },
    { hash = 0x25FB04B1, name = "黑色衬衫", pic = "crew_assets/outfits/drequan_09.jpg" },
    { hash = 0x405F3979, name = "奶油色印花衬衫", pic = "crew_assets/outfits/drequan_10.jpg" },
    { hash = 0x5CB4198E, name = "黄色马甲", pic = "crew_assets/outfits/drequan_11.jpg" },
    { hash = 0xD6DB8DE3, name = "黄色马甲，旧款", pic = "crew_assets/outfits/drequan_12.jpg" },
    { hash = 0x41C33861, name = "绿色衬衫，白色棒球帽", pic = "crew_assets/outfits/drequan_13.jpg" },
    { hash = 0x9153D785, name = "救生衣", pic = "crew_assets/outfits/drequan_14.jpg" },
    { hash = 0x5DC032C0, name = "白色背心", pic = "crew_assets/outfits/drequan_15.jpg" },
    { hash = 0xEAA74B86, name = "牛仔夹克", pic = "crew_assets/outfits/drequan_16.jpg" },
    { hash = 0x0360FCA5, name = "米色毛衣，白色棒球帽", pic = "crew_assets/outfits/drequan_18.jpg" },
    { hash = 0xF8285EDB, name = "Sessanta Nove T恤，针织帽", pic = "crew_assets/outfits/drequan_20.jpg" },
    { hash = 0xCC7D6915, name = "红色T恤，渔夫帽", pic = "crew_assets/outfits/drequan_22.jpg" },
    { hash = 0x37172290, name = "格纹衬衫，针织帽", pic = "crew_assets/outfits/drequan_23.jpg" },
    { hash = 0xB387068B, name = "Strapz T恤", pic = "crew_assets/outfits/drequan_24.jpg" },
    { hash = 0x8C7CCD5A, name = "阋神星T恤", pic = "crew_assets/outfits/drequan_25.jpg" },
    { hash = 0xA13761EC, name = "灰色帽衫", pic = "crew_assets/outfits/drequan_26.jpg" },
    { hash = 0x42DDCBA6, name = "橄榄绿衬衫", pic = "crew_assets/outfits/drequan_27.jpg" },
    { hash = 0x87660501, name = "Sessanta Nove T恤", pic = "crew_assets/outfits/drequan_28.jpg" },
    { hash = 0x98114FA0, name = "帽衫，滑雪面罩", pic = "crew_assets/outfits/drequan_29.jpg" },
    { hash = 0x836FC70B, name = "印花衬衫，渔夫帽", pic = "crew_assets/outfits/drequan_30.jpg" },
    { hash = 0xFF08A216, name = "格子衬衫，红色棒球帽", pic = "crew_assets/outfits/drequan_31.jpg" },
    { hash = 0x85BAAAF3, name = "学院夹克，印花T恤", pic = "crew_assets/outfits/drequan_32.jpg" },
    { hash = 0xBD717782, name = "Scacha衬衫", pic = "crew_assets/outfits/drequan_33.jpg" },
    { hash = 0x71EC1147, name = "橄榄球服", pic = "crew_assets/outfits/drequan_34.jpg" },
    { hash = 0x7917BA1E, name = "格纹衬衫，渔夫帽", pic = "crew_assets/outfits/drequan_35.jpg" },
    { hash = 0x8BD55F99, name = "薄荷绿衬衫，迷彩裤", pic = "crew_assets/outfits/drequan_36.jpg" },
}

-- Karim's own outfits, in the game's order (previews shot in his room upstairs,
-- brightened). Left out: 0x94CFE480 (its shot caught the wrong room).
local KARIM_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "Guffy帽衫，白色墨镜", pic = "crew_assets/outfits/karim_01.jpg" },
    { hash = 0xD0E42614, name = "拉链帽衫，项链", pic = "crew_assets/outfits/karim_02.jpg" },
    { hash = 0x7257E0F5, name = "黑色马甲，印花T恤", pic = "crew_assets/outfits/karim_03.jpg" },
    { hash = 0xCED00127, name = "拉链帽衫，白色运动裤", pic = "crew_assets/outfits/karim_04.jpg" },
    { hash = 0x68B6B759, name = "拉链帽衫，棕褐色长裤", pic = "crew_assets/outfits/karim_05.jpg" },
    { hash = 0x6A448F6A, name = "拉链帽衫，蓝色印花T恤", pic = "crew_assets/outfits/karim_06.jpg" },
    { hash = 0x73003EB3, name = "戴兜帽，图案T恤", pic = "crew_assets/outfits/karim_07.jpg" },
    { hash = 0xF82D26C9, name = "Guffy帽衫，牛仔裤", pic = "crew_assets/outfits/karim_08.jpg" },
    { hash = 0xA89A206C, name = "戴兜帽，白色运动裤", pic = "crew_assets/outfits/karim_09.jpg" },
    { hash = 0x0C44BE3B, name = "灰色拉链帽衫", pic = "crew_assets/outfits/karim_10.jpg" },
    { hash = 0x1FD3E559, name = "灰色帽衫，戴兜帽", pic = "crew_assets/outfits/karim_11.jpg" },
    { hash = 0x85FE46DD, name = "运动夹克，格子短裤", pic = "crew_assets/outfits/karim_12.jpg" },
    { hash = 0xD01C8E41, name = "拉链帽衫，棒球帽", pic = "crew_assets/outfits/karim_13.jpg" },
    { hash = 0xE69E4BE6, name = "Guffy帽衫，白色运动裤", pic = "crew_assets/outfits/karim_14.jpg" },
    { hash = 0x16770DA5, name = "拉链帽衫，牛仔裤", pic = "crew_assets/outfits/karim_15.jpg" },
    { hash = 0xFDB84DD5, name = "戴兜帽，棒球帽", pic = "crew_assets/outfits/karim_17.jpg" },
    { hash = 0xEAC527EF, name = "戴兜帽，旧款", pic = "crew_assets/outfits/karim_18.jpg" },
    { hash = 0xDF1F7557, name = "Guffy帽衫，墨镜", pic = "crew_assets/outfits/karim_19.jpg" },
}

-- Felipe's own outfits, in the game's order. Left out: 0x85FE46DD (same as the
-- tactical vest).
local FELIPE_OUTFITS: { Outfit } = {
    { hash = 0xF20B421B, name = "白色背心，金项链", pic = "crew_assets/outfits/felipe_01.jpg" },
    { hash = 0xD0E42614, name = "脏背心，护目镜", pic = "crew_assets/outfits/felipe_02.jpg" },
    { hash = 0x7257E0F5, name = "黑色背心，连体工装", pic = "crew_assets/outfits/felipe_03.jpg" },
    { hash = 0x6A448F6A, name = "白色长袖上衣", pic = "crew_assets/outfits/felipe_04.jpg" },
    { hash = 0x94CFE480, name = "战术背心", pic = "crew_assets/outfits/felipe_05.jpg" },
    { hash = 0x8D3C3CE5, name = "灰色背心，针织帽", pic = "crew_assets/outfits/felipe_07.jpg" },
    { hash = 0xE69E4BE6, name = "红色T恤，旧款", pic = "crew_assets/outfits/felipe_08.jpg" },
    { hash = 0x31979DC0, name = "白色背心", pic = "crew_assets/outfits/felipe_09.jpg" },
    { hash = 0x04252B43, name = "牛仔连体工装，针织帽", pic = "crew_assets/outfits/felipe_10.jpg" },
    { hash = 0x24881A84, name = "脏背心，工作手套", pic = "crew_assets/outfits/felipe_11.jpg" },
}

-- Nicole's own outfits, in the game's order. Left out: 0xDC7E739B (same as the
-- black tank with jeans), 0xF958AD94 and 0xE74C097B (bloodied, from a mission).
local NICOLE_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "黑色背心，牛仔裤", pic = "crew_assets/outfits/nicole_01.jpg" },
    { hash = 0x3F4D392B, name = "黑色吊带背心，白色长裤", pic = "crew_assets/outfits/nicole_02.jpg" },
    { hash = 0x6A448F6A, name = "黑色背心，绿色长裤", pic = "crew_assets/outfits/nicole_04.jpg" },
    { hash = 0x94CFE480, name = "酒红色西装外套", pic = "crew_assets/outfits/nicole_05.jpg" },
    { hash = 0xCED00127, name = "粉色毛衣", pic = "crew_assets/outfits/nicole_06.jpg" },
    { hash = 0x8D3C3CE5, name = "蓝色图案吊带背心", pic = "crew_assets/outfits/nicole_07.jpg" },
    { hash = 0x85FE46DD, name = "酒红色西装外套，脖套", pic = "crew_assets/outfits/nicole_08.jpg" },
    { hash = 0x33C4226A, name = "酒红色西装外套，骷髅面具", pic = "crew_assets/outfits/nicole_09.jpg" },
    { hash = 0x2DF996D5, name = "防弹衣", pic = "crew_assets/outfits/nicole_10.jpg" },
    { hash = 0x5BCA7276, name = "防弹衣，骷髅面具", pic = "crew_assets/outfits/nicole_11.jpg" },
    { hash = 0xE69E4BE6, name = "条纹衬衫，眼镜", pic = "crew_assets/outfits/nicole_13.jpg" },
    { hash = 0xD4CBA841, name = "条纹衬衫", pic = "crew_assets/outfits/nicole_15.jpg" },
}

-- Pilot Pete's own outfits, in the game's order. Left out: 0xD926AE95 (same as
-- the striped tee).
local PETE_OUTFITS: { Outfit } = {
    { hash = 0x7257E0F5, name = "野战夹克，条纹T恤", pic = "crew_assets/outfits/pete_01.jpg" },
    { hash = 0xE6DF9CBB, name = "野战夹克，飞行耳机", pic = "crew_assets/outfits/pete_02.jpg" },
    { hash = 0x31979DC0, name = "野战夹克，红色T恤", pic = "crew_assets/outfits/pete_04.jpg" },
}

-- Vicki's own outfits, in the game's order. Left out: 0x85D0DBB0 and 0x738AB724
-- (topless dancer outfits).
local VICKI_OUTFITS: { Outfit } = {
    { hash = 0xC9754ACF, name = "短款上衣，黑色短裤", pic = "crew_assets/outfits/vicki_01.jpg" },
    { hash = 0x31979DC0, name = "短款上衣，粉色迷彩短裤", pic = "crew_assets/outfits/vicki_02.jpg" },
    { hash = 0x79468438, name = "黑色背心，牛仔短裤", pic = "crew_assets/outfits/vicki_03.jpg" },
    { hash = 0x8E1D8774, name = "快感俱乐部背心，破洞牛仔裤", pic = "crew_assets/outfits/vicki_04.jpg" },
    { hash = 0xFFDF7376, name = "挂脖上衣，法兰绒衬衫", pic = "crew_assets/outfits/vicki_05.jpg" },
    { hash = 0xB714260D, name = "短款上衣，墨镜", pic = "crew_assets/outfits/vicki_06.jpg" },
    { hash = 0xB30DD3B8, name = "快感舞台背心", pic = "crew_assets/outfits/vicki_07.jpg" },
    { hash = 0x7D0F2F8B, name = "条纹连衣裙", pic = "crew_assets/outfits/vicki_08.jpg" },
    { hash = 0x3AA513A1, name = "格子短款上衣，面巾", pic = "crew_assets/outfits/vicki_09.jpg" },
    { hash = 0xEE0086AE, name = "黑色背心，长发", pic = "crew_assets/outfits/vicki_10.jpg" },
    { hash = 0xC4B276E5, name = "粉色背心，面巾", pic = "crew_assets/outfits/vicki_11.jpg" },
    { hash = 0x565770A3, name = "黑色比基尼", pic = "crew_assets/outfits/vicki_12.jpg" },
    { hash = 0x97FD0004, name = "渔网舞台装", pic = "crew_assets/outfits/vicki_13.jpg" },
}

-- Cal's own outfits, in the game's order. Left out: 0x3B742860, 0xEE05907A,
-- 0xDBCA9A97, 0x868F0281, 0xB10281DE and 0x1A23119C (same as another, at most
-- the shoes differ), 0x4D781BC0 (its shot caught the wrong place) and
-- 0xEED9C6E8 (grimy and bruised, from a mission).
local CAL_OUTFITS: { Outfit } = {
    { hash = 0x6CFA5CA3, name = "粉色T恤，渔夫帽", pic = "crew_assets/outfits/cal_01.jpg" },
    { hash = 0x20E55B83, name = "赤膊，牛仔短裤", pic = "crew_assets/outfits/cal_02.jpg" },
    { hash = 0x6DE7CD0B, name = "电子游戏T恤，印花棒球帽", pic = "crew_assets/outfits/cal_03.jpg" },
    { hash = 0x3DB09683, name = "棕榈衬衫，绿色T恤", pic = "crew_assets/outfits/cal_04.jpg" },
    { hash = 0xD0527DE5, name = "内裤，眼镜", pic = "crew_assets/outfits/cal_05.jpg" },
    { hash = 0xDD8F9185, name = "树叶衬衫，渔夫帽", pic = "crew_assets/outfits/cal_06.jpg" },
    { hash = 0x0F584DD6, name = "花卉衬衫，有色眼镜", pic = "crew_assets/outfits/cal_07.jpg" },
    { hash = 0xF1A71274, name = "花卉衬衫，正戴棒球帽", pic = "crew_assets/outfits/cal_08.jpg" },
    { hash = 0x32E2FF7E, name = "几何图案衬衫，棒球帽", pic = "crew_assets/outfits/cal_09.jpg" },
    { hash = 0x9FF80BDA, name = "赤膊，印花棒球帽", pic = "crew_assets/outfits/cal_10.jpg" },
    { hash = 0x01E836B3, name = "敞开花卉衬衫，渔夫帽", pic = "crew_assets/outfits/cal_11.jpg" },
    { hash = 0xEF7591CE, name = "赤膊，渔夫帽", pic = "crew_assets/outfits/cal_12.jpg" },
    { hash = 0x7F94152F, name = "树叶衬衫，粉色T恤", pic = "crew_assets/outfits/cal_13.jpg" },
    { hash = 0x5DBB021C, name = "赤膊，运动裤", pic = "crew_assets/outfits/cal_14.jpg" },
    { hash = 0x51E9128A, name = "绿色T恤，印花棒球帽", pic = "crew_assets/outfits/cal_17.jpg" },
    { hash = 0x67D73E66, name = "泳裤，渔夫帽", pic = "crew_assets/outfits/cal_18.jpg" },
    { hash = 0x5B36373C, name = "树叶衬衫", pic = "crew_assets/outfits/cal_19.jpg" },
    { hash = 0x6A91A1AC, name = "布莱恩的船T恤，印花棒球帽", pic = "crew_assets/outfits/cal_20.jpg" },
    { hash = 0x7EE5910B, name = "棕榈衬衫", pic = "crew_assets/outfits/cal_21.jpg" },
    { hash = 0x3BCB0AD3, name = "棕榈衬衫，红色针织帽", pic = "crew_assets/outfits/cal_22.jpg" },
    { hash = 0xB8CE0993, name = "敞开花卉衬衫，墨镜", pic = "crew_assets/outfits/cal_23.jpg" },
    { hash = 0x37172290, name = "泳裤，棒球帽", pic = "crew_assets/outfits/cal_24.jpg" },
    { hash = 0x8C7CCD5A, name = "电子游戏T恤，眼镜", pic = "crew_assets/outfits/cal_25.jpg" },
    { hash = 0x5507DE71, name = "粉色T恤，黑色短裤", pic = "crew_assets/outfits/cal_26.jpg" },
    { hash = 0x633E7ADE, name = "几何图案衬衫", pic = "crew_assets/outfits/cal_27.jpg" },
    { hash = 0x6FA4A434, name = "布莱恩的船T恤，棒球帽", pic = "crew_assets/outfits/cal_28.jpg" },
    { hash = 0xD284EF92, name = "野战夹克", pic = "crew_assets/outfits/cal_30.jpg" },
    { hash = 0xFF08E113, name = "敞开花卉衬衫，棒球帽", pic = "crew_assets/outfits/cal_31.jpg" },
    { hash = 0x5DC5A2CD, name = "Interland T恤", pic = "crew_assets/outfits/cal_33.jpg" },
    { hash = 0x5D364DA9, name = "棕榈衬衫，背心", pic = "crew_assets/outfits/cal_35.jpg" },
    { hash = 0xA316596C, name = "背心", pic = "crew_assets/outfits/cal_36.jpg" },
    { hash = 0xB0A07480, name = "内裤", pic = "crew_assets/outfits/cal_37.jpg" },
    { hash = 0x12582396, name = "花卉衬衫，棒球帽", pic = "crew_assets/outfits/cal_38.jpg" },
    { hash = 0xEEC80DED, name = "野战夹克，渔夫帽", pic = "crew_assets/outfits/cal_40.jpg" },
    { hash = 0x61751318, name = "粉色T恤，棒球帽", pic = "crew_assets/outfits/cal_41.jpg" },
    { hash = 0x35BDFA7E, name = "粉色T恤，棒球帽，眼镜", pic = "crew_assets/outfits/cal_42.jpg" },
    { hash = 0xA02F62D0, name = "花卉衬衫，飞行员墨镜", pic = "crew_assets/outfits/cal_43.jpg" },
}

-- Lori's outfits: 10 of the 13 the game lists for cs_lori_heder. Left out: two
-- mud-covered mission copies (0x3E42EC1C, 0x1E0F2720) and a repeat of the first
-- (0x3F4D392B).
local LORI_OUTFITS: { Outfit } = {
    { hash = 0x31979DC0, name = "紫色背心，粉色短裤", pic = "crew_assets/outfits/lori_01.jpg" },
    { hash = 0x20E55B83, name = "花卉开衫，绿色短裤", pic = "crew_assets/outfits/lori_02.jpg" },
    { hash = 0x3B742860, name = "粉色开衫，牛仔短裤", pic = "crew_assets/outfits/lori_03.jpg" },
    { hash = 0x63EBB769, name = "印花T恤，工装裤", pic = "crew_assets/outfits/lori_04.jpg" },
    { hash = 0x4C9B88C9, name = "印花T恤，背带，棒球帽", pic = "crew_assets/outfits/lori_05.jpg" },
    { hash = 0x01E836B3, name = "扎染背心，方形墨镜", pic = "crew_assets/outfits/lori_07.jpg" },
    { hash = 0xEF7591CE, name = "扎染背心，深色墨镜", pic = "crew_assets/outfits/lori_08.jpg" },
    { hash = 0x69CFE2C7, name = "花卉露肩上衣", pic = "crew_assets/outfits/lori_10.jpg" },
    { hash = 0x51E9128A, name = "花卉泳衣", pic = "crew_assets/outfits/lori_11.jpg" },
    { hash = 0x1751A103, name = "红色露肩上衣", pic = "crew_assets/outfits/lori_13.jpg" },
}

-- Mandy's outfits: all 9 the game lists for cs_mandy.
local MANDY_OUTFITS: { Outfit } = {
    { hash = 0xEFE7506B, name = "白色系结背心，牛仔短裤", pic = "crew_assets/outfits/mandy_01.jpg" },
    { hash = 0x022CF4F6, name = "豹纹比基尼", pic = "crew_assets/outfits/mandy_02.jpg" },
    { hash = 0x1C412922, name = "白色背心，铁锈红短裤", pic = "crew_assets/outfits/mandy_03.jpg" },
    { hash = 0x1560278D, name = "珊瑚色T恤，骑行短裤", pic = "crew_assets/outfits/mandy_04.jpg" },
    { hash = 0xAB2B81A2, name = "红色挂脖上衣，墨镜", pic = "crew_assets/outfits/mandy_05.jpg" },
    { hash = 0x363FAAA8, name = "蓝色帽衫，骑行短裤", pic = "crew_assets/outfits/mandy_06.jpg" },
    { hash = 0xED9ECA8E, name = "灰色背心，牛仔短裤", pic = "crew_assets/outfits/mandy_07.jpg" },
    { hash = 0xFC115DA0, name = "粉色上衣，飞行员墨镜", pic = "crew_assets/outfits/mandy_08.jpg" },
    { hash = 0xA63DB1FA, name = "橙色系带上衣，白色短裤", pic = "crew_assets/outfits/mandy_09.jpg" },
}

-- Niko's outfits: all 3 the game lists for cs_hitman, his cameo look first.
local NIKO_OUTFITS: { Outfit } = {
    { hash = 0xD02B4B9B, name = "绒面夹克，高领衫", pic = "crew_assets/outfits/niko_02.jpg" },
    { hash = 0x31979DC0, name = "运动夹克，飞行员墨镜", pic = "crew_assets/outfits/niko_01.jpg" },
    { hash = 0x028C434D, name = "花卉衬衫，飞行员墨镜", pic = "crew_assets/outfits/niko_03.jpg" },
}

-- Rocco, the Coast Guard K9 from the story: male Belgian Malinois (crm_dog_malinoisbelgian_m_00,
-- model hash 0x9358E3A84ADD3C63). His looks are the game's own Belgian Malinois coats
-- (same hashes as Homestead's coats.tsv). m_coa_dog_m_00 turned out to be a person.
local ROCCO_OUTFITS: { Outfit } = {
    -- Story look: stars-and-stripes bandana, camo tactical vest and goggles.
    { hash = 0x13500CCD, name = "星条旗战术背心", pic = "crew_assets/outfits/rocco_13.jpg" },
    { hash = 0xD56D8A3A, name = "裸身浅黄毛", pic = "crew_assets/outfits/rocco_16.jpg" },
    { hash = 0x31979DC0, name = "紫貂", pic = "crew_assets/outfits/rocco_01.jpg" },
    { hash = 0x3F4D392B, name = "浅黄", pic = "crew_assets/outfits/rocco_02.jpg" },
    { hash = 0xDC7E739B, name = "黑面罩", pic = "crew_assets/outfits/rocco_03.jpg" },
    { hash = 0x049AAC8C, name = "青色胸背带", pic = "crew_assets/outfits/rocco_04.jpg" },
    { hash = 0x2F3635AC, name = "蓝色项圈", pic = "crew_assets/outfits/rocco_05.jpg" },
    { hash = 0x3B525B32, name = "紫色项圈", pic = "crew_assets/outfits/rocco_06.jpg" },
    { hash = 0xE0ED660B, name = "黑色警用胸背带", pic = "crew_assets/outfits/rocco_07.jpg" },
    { hash = 0x2EBD2103, name = "警徽胸背带 1", pic = "crew_assets/outfits/rocco_08.jpg" },
    { hash = 0xAB33FB96, name = "警徽胸背带 2", pic = "crew_assets/outfits/rocco_09.jpg" },
    { hash = 0xFBF2FC5F, name = "黑色治安官背心", pic = "crew_assets/outfits/rocco_10.jpg" },
    { hash = 0xD30D8DFE, name = "星徽治安官背心", pic = "crew_assets/outfits/rocco_11.jpg" },
    { hash = 0x69840958, name = "军绿治安官背心", pic = "crew_assets/outfits/rocco_12.jpg" },
    { hash = 0x70739754, name = "星条旗项圈", pic = "crew_assets/outfits/rocco_14.jpg" },
    { hash = 0x439CC61A, name = "星条旗VCCG胸背带", pic = "crew_assets/outfits/rocco_15.jpg" },
    { hash = 0x4CE91941, name = "黑色警用背心", pic = "crew_assets/outfits/rocco_17.jpg" },
    { hash = 0xEF294FD6, name = "深灰警用背心", pic = "crew_assets/outfits/rocco_18.jpg" },
    { hash = 0x91D682C6, name = "米色警用背心", pic = "crew_assets/outfits/rocco_19.jpg" },
}

local CREW: { Member } = L.fill(L.CREW, {
    {
        id = "raul",
        after = 0x10BB0C98, -- First Impressions
        dead_after = 0x905FCFFC, -- Sunset
        back_after = 0xD56CD134, -- Starting From Zero
        name = "拉乌尔",
        model = "cs_raul", -- joaat df66ba2a, the game's own Raul
        him = "him",
        role = "老派职业罪犯",
        bio = "什么场面都见过，任务无论成败都经历过。临危不乱，从不慌张，总是枪不离身。",
        face = "crew_assets/raul_face.png",
        outfits = RAUL_OUTFITS,
    },
    {
        id = "brian",
        after = 0x8584206E, -- Gone Fishing
        name = "布莱恩",
        model = "cs_brian_heder", -- the game's own Brian Heder
        him = "him",
        role = "雷奥奈达礁岛群老江湖",
        bio = "你还没出生时，他就在雷奥奈达礁岛群一带跑货了。人情债用帮忙还，收账却一分不少。",
        face = "crew_assets/brian_face.png",
        outfits = BRIAN_OUTFITS,
    },
    { id="andrea",
      after = 0x85AD5E13, -- Credit Check
      name="安德莉娅", model="cs_andrea", him="her", role="通讯与伪装",
      bio="让所有人保持在同一频道。去楼上规划桌附近找她。",
      face="crew_assets/andrea_face.png", outfits=ANDREA_OUTFITS },
    { id="karim",
      after = 0xC3253109, -- Crosstown Traffic
      dead_after = 0xD734A81D, -- VCIA Takedown
      back_after = 0xD56CD134, -- Starting From Zero
      name="卡里姆", model="cs_karim", him="him", role="技术专家",
      bio="通常都在楼上，盯着团队的装备。",
      face="crew_assets/karim_face.png", outfits=KARIM_OUTFITS },
    { id="pete",
      after = 0x8E675A9F, -- Company Property
      name="老飞手皮特", model="cs_pilot_pete", him="him", role="飞行员",
      bio="布莱恩的老朋友。顺着导航点去找他。",
      face="crew_assets/pete_face.png", outfits=PETE_OUTFITS },
    { id="vicki",
      after = 0x33EE17F7, -- Girls' Trip
      name="维吉", model="cs_vicki", him="her", role="盖尔霍恩港联络人",
      bio="对盖尔霍恩港了如指掌。去快感歌舞俱乐部找她。",
      face="crew_assets/vicki_face.png", outfits=VICKI_OUTFITS },
    { id="felipe",
      after = 0x85AD5E13, -- Credit Check
      bad_driver = true, -- dead only if Bad Driver! shows up
      back_after = 0xD56CD134, -- Starting From Zero
      name="菲利佩", model="cs_felipe", him="him", role="司机",
      bio="团队的专职司机。在一楼找他。",
      face="crew_assets/felipe_face.png", outfits=FELIPE_OUTFITS },
    { id="nicole",
      after = 0xFA81A355, -- Security Expert
      bad_driver = true, -- dead only if Bad Driver! shows up (Cartel Heist not perfect)
      back_after = 0xD56CD134, -- Starting From Zero
      name="妮可", model="cs_nicole", him="her", role="保险箱专家",
      bio="压力之下依然稳得住。去楼上找她。",
      face="crew_assets/nicole_face.png", outfits=NICOLE_OUTFITS },
    { id="drequan",
      after = 0xED45730F, -- Welcome to Vice City
      name="德雷奎恩", model="cs_drequan", him="him", role="唱片制作人",
      bio="经营一家唱片公司。用导航点去找他。",
      face="crew_assets/drequan_face.png", outfits=DREQUAN_OUTFITS },
    { id="cal",
      after = 0x8584206E, -- Gone Fishing
      name="卡尔", model="cs_cal", him="him", role="望风",
      bio="杰森的哥们。宁愿带着啤酒和警用扫描器窝在家里，但消息总是他先听到。去锈锚酒吧找他。",
      face="crew_assets/cal_face.png", outfits=CAL_OUTFITS },
    { id="lori",
      after = 0x8D1D5CB9, -- Hey Arnold!
      name="洛莉", model="cs_lori_heder", him="her", role="布莱恩的妻子",
      bio="布莱恩出海时由她打理家里。通常在后院。",
      face="crew_assets/lori_face.png", outfits=LORI_OUTFITS },
    { id="mandy",
      after = 0x3A0F4AB6, -- Pipework
      name="曼迪", model="cs_mandy", him="her", role="布莱恩的租客",
      bio="租住布莱恩在基伦托的一处房子。房租总是拖欠，屋里也总有东西是坏的。",
      face="crew_assets/mandy_face.png", outfits=MANDY_OUTFITS },
    -- The Coast Guard K9 from the story: male Belgian Malinois, no fee, no gear.
    { id="rocco",
      name="洛可", model="crm_dog_malinoisbelgian_m_00", him="him", role="海岸警卫队缉毒犬",
      bio="海岸警卫队的头号缉毒犬，比利时马犬。原先被尼克带走，兜兜转转又回到了杰森身边。认人，也认吃的；饿了会停下来等你喂。",
      face="crew_assets/rocco_face2.png", outfits=ROCCO_OUTFITS, dog=true },
    -- Niko Bellic's GTA VI cameo, credited as "The Hitman" (cs_hitman; cs_the_hitman
    -- is someone else). Calling him from his card opens the secure line (jobs).
    { id="niko",
      after = 0x1EC7958D, -- Delivery Day (251 is a Story node, never in flow_active_node; 222 is the reachable anchor)
      name="尼克", model="cs_hitman", him="him", role="杀手",
      bio="为了表亲给他描绘的美国梦来到美国。如今谁出钱就替谁干活，而且从不失手。",
      face="crew_assets/niko_face.png", outfits=NIKO_OUTFITS,
      line=true }, -- only on the secure line for now: no place of his own yet
})

-- Natives (signatures as used by VISE's libs, or from ragetools/vi-natives) -----

return L
