--!strict
-- Living Leonida: the crew's text conversations. Write yours between the two
-- marks below, save, and the game picks them up right away.
--
--   === chat_name            starts a chat; every chat needs its own name
--   from: cal                who it's from: andrea brian cal drequan felipe karim
--                            lori mandy nicole niko pete raul rocco vicki
--
--   A plain line             a text from them, one text per line
--   > Something you say      a reply you can pick (up to 3 in a row)
--       What they say back   indented under a reply: only if you picked it
--       > And so on          replies can go inside replies, as deep as you like
--   Back at the left         said whichever reply you picked
--
-- Optional lines under "from:"
--   bond: friend             only from this level: acquaintance, associate, friend,
--                            close friend, family
--   when: heist              only after this happened with them there:
--                              heist   you held someone up and got away with money
--                              hurt    they went down with you (they text once they're out)
--                              dance   they danced with you
--                              drink   you gave them a drink
--                            two or more is fine: "when: dance, drink" is either one
--   for: lucia               only comes when you're playing Lucia. Without it a chat is
--                            for Jason; "for: either" is whoever has the phone
--   hangout: yes             can come again, but only once they've sent all their other
--                            hangout chats. Without it a chat only ever comes once
--   hours: 18-23             only between these hours in the game
--   after: other_chat        only once that chat is finished
--   needs: some_word         only if a chat has set that word with [remember some_word]
--   unless: some_word        only if none has
--
-- Between texts, on a line of their own
--   [bond +3]                you get closer (or [bond -3])
--   [remember some_word]     for needs: and unless: in other chats
--   [wait 10 min]            a pause before the next text, in real time (s, min or hours)
--   [pickup]                 they wait for you nearby, marked on your map. Put it after
--                            the text that says so ("I'll send you the location").
--                            If it can't be done then, they ask you to call instead
--
-- # starts a note to yourself. A chat only comes when that person isn't with you, and
-- is never sent twice unless it's a hangout. Ones with "when:" come a few minutes after you part ways; the
-- rest come on their own, one at a time, 25 to 45 minutes apart. To try one now, put its name on the "test:"
-- line and save: it starts a few seconds later. Empty the line again when you're done.

return [==[

test:

# Out of nowhere ------------------------------------------------------------------

=== cal_helicopter
from: cal

昨晚那架直升机你听见了吗？
> 什么直升机？
    就在我家上空。飞了四十分钟。
    我把编号记下来了。
    > 睡吧 卡尔。
        他们就是想让你这样。
    > 编号是多少？
        短信里不说。
> 听见了。
    [bond +3]
    谢了。所有人都说我疯了。
    > 你就是疯了。
        但我还是对的。
    > 所有人是谁？
        布莱恩。
行了。有空的话去锈锚酒吧喝一杯。

=== cal_beers
from: cal
hangout: yes

嘿哥们，忙啥呢，来锈锚酒吧喝几杯不？？
> 行啊兄弟，我一会儿到
   好嘞哥们，我就在这

> 现在不行，有点事忙
   好吧。
   注意安全听到没？不想又在新闻上看到你们

=== cal_hangout_01
from: cal
hangout: yes

嘿兄弟，想不想喝个烂醉然后往罪恶城的楼下扔啤酒瓶？
> 哈哈听起来不错
   太好了，你到了叫我过去就行。
   或者来锈锚酒吧接我。
> 半个罪恶城都已经恨死我了，这个就算了吧
   真的哈哈。
   那想放松的时候叫我，我都在。


=== cal_hangout_02
from: cal
hangout: yes

喂，忙吗？
> 不忙，咋了
   没事哥们，闲得发慌
   要不要去喝一杯？
   > 行，我去接你
      好，我把位置发你
      [pickup]
   > 在这碰头
      好，你准备好了打给我
   > 你请客？
      上次就是我请的
      不过行吧，叫我过去就行
> 有点忙
   没事，回头聊

=== cal_hangout_03
from: cal
hangout: yes

今天想不想出海？
> 当然
   好，我带点啤酒
   不过你来开车
   > 行，我来接你
      好，我在这
      [pickup]
   > 在水边碰头
      行，到了打给我
> 谁的船？
   到了再说
   > 哈哈，我来接你
      就知道你会来
      位置发你
      [pickup]
   > 我找条船，在那碰头
      好，弄到了打给我
   > 今天不行啊哥们
      好吧

=== cal_late_night
from: cal
hangout: yes
hours: 23-4

还没睡？
> 是啊，睡不着
   我也是
   听了一整晚警用扫描器，你们俩还挺出名
   > 他们说什么了？
      没啥好话哈哈
      今晚还是别出门了
   > 想不想出去兜风？
      行啊
      > 我来接你
         等一下，位置发你
         [pickup]
      > 你过来
         好，准备好了打给我
> 现在醒了
   靠，我的错
   回去睡吧

=== cal_food
from: cal
hangout: yes

吃了吗？
> 没，快饿死了
   我也是
   来接我，我请
   > 你请？
      别搞得很奇怪似的
   > 十分钟到
      快点啊哥们
> 刚吃完
   靠，行吧
   那晚饭就喝啤酒了

=== cal_hangout_04
from: cal
hangout: yes

兄弟我差不多三天没出门了
> 这可不行啊哥们
   我知道
   把我弄出去
   > 穿好衣服，我来接你
      我穿着呢
      我边走边发位置给你
      [pickup]
   > 那你过来吧
      行，打给我就行
   > 改天吧
      行，没事，反正我哪也不去哈哈
> 过得挺滋润啊
   哈哈差不多
   想来敲门就行

=== cal_strip_club
from: cal
hangout: yes

我要是说脱衣舞俱乐部你会说啥
> 我会说谁请客
   平摊？
   > 成交
      走起
      > 我来接你
         好极了，看你的地图
         [pickup]
      > 在那碰头
         到了门口打给我
   > 上次你还欠我呢
      行吧当我没说
> 我会说 露西娅 会杀了我
   哈哈她真会
   那去锈锚酒吧喝啤酒

# Cal, more ------------------------------------------------------------------------

=== cal_lucia_plans
from: cal
hangout: yes

你和 露西娅 晚点有安排吗？
> 没，怎么了
   想一起玩不
   > 我们来接你
      爽，位置发你
      [pickup]
   > 今天就我一个
      也行啊，出来了打给我
   > 也许晚点
      好嘞
> 有安排了
   行，玩得开心
   替我问候她

=== cal_scanner
from: cal

我好像刚在扫描器里听到你了
> 他们说什么了？
   有个家伙开车跟傻子一样
   > 可能是别人
      他们可说了两遍
   > 对，就是我
      哈哈我就知道
      顺便说一句，他们跟丢你了
> 不是我
   我就是这么跟扫描器说的

=== cal_lucia_like
from: cal

lucia 喜欢我吗？
> 喜欢啊哥们
   真的假的？
   > 她觉得你挺搞笑
      哈哈不错
      等等，哪种搞笑
   > 真的
      [bond +3]
      好好好，稳了稳了
> 还行吧
   是好的那种还行还是坏的那种
   > 好的那种
      行，那我认了
   > 去问她
      才不
> 为什么这么问？
   她上次看我的眼神怪怪的
   > 她就长那样
      我可不会告诉她你这么说了
   > 你们又在聊外星人？
      ……
      也许吧

=== cal_bottles
from: cal
hangout: yes

我找到一大堆空瓶子。你懂这意味着什么吧
> 打靶练习
   太对了
   > 来接你
      瓶子都拿好了。我在这
      [pickup]
   > 找个安静的地方碰头
      找到地方打给我
> 你终于收拾屋子了？
   哈哈没有。我们要拿它们练枪
   > 行，我去，你在哪
      就在这，快点
      [pickup]
   > 回头再说
      反正它们也跑不了

=== cal_fishing
from: cal
hangout: yes

今天鱼口好。我有预感
> 你每次都这么说
   总有一天我会说对的
   > 好，我来接你
      好耶。位置发你
      [pickup]
   > 行，水边碰头
      好，到了打给我
> 走起
   > 要我来接你吗？
      麻烦你了，我在这
      [pickup]
   > 上了船打给你
      别丢下我先开始
> 太热了
   哥们，我们可是住在雷奥奈达州

=== cal_webcam
from: cal

你给摄像头贴胶带了吧？
> 没有啊？
   哥们
   > 谁想看我啊
      哇，你是真的不懂
   > 行，我贴
      谢谢
> 我没有摄像头
   他们就是想让你这么想
   > 出去走走 卡尔
      我昨天出去过了
   > ……
      手机也检查一下

=== cal_brian_mad
from: cal

brian 生我气了吗？
> 他干嘛生气？
   我答应帮他修收音机的
   > 修了吗？
      我看了一眼
   > 他没事
      那就好
> 布莱恩 一直在生气
   好吧，但比平时更气？
   > 没有
      好，谢了
   > 可能有一点
      靠。那我今天躲着点
lori 说他没事，但她说的时候在笑

=== cal_anywhere
from: cal
hangout: yes

带我出去玩
> 去哪？
   不知道。哪都行，只要不是这
   > 我这就来
      太够意思了。我在这
      [pickup]
   > 你过来
      行，但你得打给我，不然我会睡着
> 去弄辆车
   为啥，我不是有你在吗
   > 哈哈行，你在哪
      这就发你
      [pickup]
   > 打辆车
      用什么钱

=== cal_lucia_going
from: cal
after: cal_lucia_like

所以你俩怎么样了
> 挺好的哥们
   那就好。你们俩简直是我认识的唯一正常的情侣
   > 我们可是抢劫犯 卡尔
      是啊，但你们是一起抢的
   > 谢了哥们
      [bond +2]
      不客气
> 有点复杂
   想聊聊吗？
   > 不太想
      哦谢天谢地。我不擅长这个
   > 也许喝杯啤酒聊聊
      这个我行。随时打给我

=== cal_vice_night
from: cal
hangout: yes
hours: 21-3

在这坐不下去了。去罪恶城？
> 走
   > 我来接你
      穿上我的好衬衫了。在这
      [pickup]
   > 我已经在这了
      哥们。叫我过去
> 太晚了
   这可是罪恶城，没有晚这一说
   > 行吧，你在哪
      已经在外面了哈哈
      [pickup]
   > 你请客？
      不请，但还是叫我过去
   > 去睡觉
      好的老爸

=== cal_beach
from: cal
hangout: yes
hours: 10-18

去海滩？
> 你讨厌海滩
   我讨厌沙子。海滩还行
   > 穿上短裤
      穿着呢。来找我
      [pickup]
   > 在那碰头
      好。找个阴凉地方然后打给我
> 露西娅 也来
   不错
   > 我们来接你
      好，我就在这不走了
      [pickup]
   > 打给你
      好，我去找防晒霜
> 不去
   其实我也不去

=== cal_jetski
from: cal
hangout: yes
hours: 9-19

你有没有想过干脆偷一辆水上摩托
> 天天想
   今天？
   > 必须的，你在哪
      这。我带条毛巾
      [pickup]
   > 我弄一辆，等我电话
      好，等着
> 卡尔
   我就问问
   > 行吧，走
      就知道。位置马上到
      [pickup]
   > 不
      啧

=== cal_out_of_beer
from: cal
hangout: yes

啤酒没了
> 我们？
   好吧，是我。我啤酒没了
   > 那去买点
      你最好了。我在这
      [pickup]
   > 出来喝一杯
      盛情难却。到了打给我
> 这可是紧急情况
   谢谢你这么重视
   > 我来了
      我就站在这装可怜
      [pickup]
   > 喝点水
      它里面也有东西的

=== cal_sangria
from: cal

lori 给了我一点她做的桑格利亚。我脸都麻了
> 你喝了多少？
   不知道，她一直给我续杯
   > 喝点水
      可里面有水果啊
   > 要我去接你吗？
      好啊。我应该在这
      [pickup]
> 菜鸟
   我就转开了一秒，杯子又满了
   brian 就坐在那笑

=== cal_road_trip
from: cal
hangout: yes

想不想来个公路旅行？一路往北开
> 开多远？
   开到电台都变奇怪为止
   > 行，我来接你
      我在装零食。我在这
      [pickup]
   > 我已经在上面了
      不等我？？叫我过去
> 就我们俩？
   她愿意的话带上 lucia
   > 她来
      好。出发了打给我
   > 就我们俩
      好，她肯定受不了我的音乐。位置发你
      [pickup]
> 今天不行
   没事，北边又不会跑

=== cal_hurt
from: cal
when: hurt

顺便说一句，医院伙食真难吃
> 你还好吗？
   还行，就一点淤青
   > 那事怪我
      [bond +3]
      是有一点。不过没事了
   > 你刚才表现很棒
      真的吗？
      告诉 lucia 我很勇敢
> 你摔了？
   两次

=== cal_heist
from: cal
when: heist

我靠我们居然真干成了
> 删了这条
   对哦
   我靠我们去逛了趟商店
   > 好多了
      手还在抖哈哈
   > 卡尔
      行行行我删
> 你干得漂亮
   [bond +3]
   哥们我当时怕死了
   > 看不出来
      那就好，别告诉 lucia
   > 我也是
      不可能

=== cal_dance
from: cal
when: dance

求你告诉我没人拍下来
> 拍下来什么？
   我跳舞
   > 你跳得绝了
      [bond +2]
      我确实跳得不错对吧
   > 什么跳舞？
      行吧，没礼貌
> 露西娅 看到了
   她说什么了
   > 没说什么，她就笑了
      行吧，也正常
   > 她想让你教她
      一听就是骗我的

# Cal to Lucia

=== cal_to_lucia
from: cal
for: lucia

嘿，我是 cal。jason 的朋友
> 我知道你是谁 卡尔
   哦好
   > 有事吗？
      没事，就确认一下没存错号码
   > 你怎么有这个号码的？
      jason。我问他要的。很正常的途径
> 哪个 卡尔？
   还有另一个？
   > 放松，开玩笑的
      哈哈好吧。你有时候挺吓人的
   > 是啊，他比较酷
      也是
[bond +2]

=== cal_lucia_beer
from: cal
for: lucia
hangout: yes

jason 不接电话。想喝杯啤酒吗？
> 好啊为什么不
   哦。没想到你会答应
   > 我来接你
      好，我就在这。很自然地站着
      [pickup]
   > 你过来
      好，到了打给我
> 所以我是备胎？
   不是！我是说
   好吧是的
   > 哈哈你在哪
      就在这。第一杯我请
      [pickup]
   > 晚安 卡尔
      是啊，我自找的
> 他睡了
   那家伙总有事

# Brian ---------------------------------------------------------------------------

=== brian_drive
from: brian
hangout: yes

你在附近吗？想不想出去兜个风
> 行啊，去哪？
   哪也不去。重点就在这
   > 我来接你
      好。位置发你
      [pickup]
   > 你过来
      行，准备好了打给我
> 今天不去 布莱恩
   好吧。路又不会跑

=== brian_fishing
from: brian
hangout: yes

嘿 杰森，我们好久没去钓鱼了
> 是啊
   那就走呗
   > 我来接你
      位置发你
      [pickup]
   > 就在这碰头
      行，准备好了打给我
> 你从来没钓到过
   你也没有
   > 行，我来接你
      输的请啤酒。我在这
      [pickup]
   > 行，水边碰头
      找到好地方打给我
   > 下周吧
      你上周也这么说

=== brian_shooting
from: brian
hangout: yes

我得离开这。想不想去打打枪？
> 随时奉陪
   好兄弟
   > 我顺路去接你
      我已经出门了。位置发你
      [pickup]
   > 在那边碰头
      找到安静地方打给我
> 洛莉 生你气了？
   无可奉告
   > 好，我来
      谢谢。我躲在这
      [pickup]
   > 那你过来
      打给我我就到
   > 那你自己想办法吧
      行吧，我就知道

=== brian_sunset
from: brian
hangout: yes
hours: 16-19

今晚夕阳会很漂亮。想不想坐船出海？
> 走起
   好
   > 我来接你
      行，看你地图
      [pickup]
   > 我先弄条船
      聪明。到水边打给我
> 谁开船？
   你。我要喝酒
   > 哈哈行，你在哪？
      就在这
      [pickup]
   > 水边碰头
      这个我行。打给我就行
   > 不去
      那是你的损失，小子

=== brian_beers
from: brian
hangout: yes

去锈锚酒吧喝啤酒？
> 你请客？
   我给你地方住，你还想让我请啤酒
   > 是的
      行吧
      > 你在哪？
         不远。这就发你
         [pickup]
      > 在那碰头
         到酒吧了打给我
   > 行，我请
      那我肯定来
      > 我来接你
         更好。位置发你
         [pickup]
      > 到时见
         到了给我打个电话
> 现在不行
   好吧。下次

=== brian_sangria
from: brian
hangout: yes

洛莉 又做桑格利亚了
> 喝了多少？
   太多了
   > 我过来看看
      你来吧
   > 别待那了，我来接你
      不用多说。我出门发位置
      [pickup]
   > 你过来吧
      乐意之至。打给我就行
> 祝你好运
   多谢

=== brian_airboat
from: brian
hangout: yes

你坐过风扇艇去大草泽吗？
> 坐过几次
   那地方我当年了如指掌
   > 想去转转吗？
      行啊
      > 我来接你
         好，你在这能找到我
         [pickup]
      > 在那碰头
         拿到船打给我
   > 我信
      说来话长。还是别发短信说了
> 鳄鱼太多了
   在那你该担心的可不是它们

=== brian_early
from: brian
hangout: yes
hours: 5-8

醒了？
> 迷迷糊糊
   一天里最好的时候。水上一个人都没有
   > 那我们去坐船
      这才像话
      > 去哪接你？
         发你
         [pickup]
      > 码头碰头
         到了打给我
   > 我回去睡了
      随你
> 没醒
   真有意思

=== brian_cal
from: brian
hangout: yes

卡尔 跟我聊了一个小时直升机了
> 抱歉哥们
   把我弄出去
   > 我来接你
      开快点。位置发你
      [pickup]
   > 你过来
      打给我我就出门
> 他说的也许对
   别你也这样

=== brian_city
from: brian
hangout: yes
hours: 19-2

好久没去罪恶城了。想去吗？
> 行啊走起
   好
   > 我来开
      好，我讨厌堵车。我在这
      [pickup]
   > 我已经在上面了
      那叫我过去
> 你讨厌那上面
   我讨厌堵车
   > 那你到底去不去
      去
      > 那我来接你
         我给你标地图上
         [pickup]
      > 在上面碰头
         好。到了打给我
   > 那还是待下面吧
      更好。想喝啤酒就打给我

# Brian, with Lori and Lucia ------------------------------------------------------

=== brian_lori_invite
from: brian
hangout: yes
hours: 13-20

洛莉 问你和 露西娅 来不来
> 我们晚点过去
   我跟她说。她会装作不激动
> 今天就我一个
   你们俩没事吧？
   > 没事，她就是忙
      好。门开着。或者打给我我过去
   > 我们吵了一架
      给她买点东西。别问买什么
> 更想把你弄出来
   这话别让 洛莉 听见
   > 我来接你
      我在路那头。看你地图
      [pickup]
   > 你过来
      打给我我就出门

=== brian_lucia_how
from: brian

露西娅 怎么样？
> 她挺好的
   那就好。那姑娘已经吃了够多苦了
   [bond +2]
   > 她也挺喜欢你的
      她眼光不错
      除了看上你
   > 是啊
      现在她有你了。别搞砸了
> 比我强
   那也不难
> 干嘛问这个？
   男人就不能问一句
   好吧，是 洛莉 想知道

=== brian_lucia_boat
from: brian
hangout: yes

晚点坐船出海。露西娅 来吗，还是就我们俩？
> 就我们俩
   我没意见。啤酒能多喝点
   > 我来接你
      这就发位置
      [pickup]
   > 水边碰头
      弄到船打给我
> 她也来
   那我可得规矩点
   > 我们来接你
      好。我就在这等
      [pickup]
   > 从水上打给你
      好。别丢下我
> 今天不去
   好。替我问候她

=== brian_lori_mad
from: brian

我把我们纪念日忘了
> 哦哥们
   是啊
   > 买花？
      是昨天。花补救不了
   > 你死定了
      我知道。我睡船上了
> 哪个老婆？
   有意思。跟我住的那个
见到她别提这事

=== brian_advice
from: brian
after: brian_lucia_how

我结过三次婚。想听点建议吗？
> 说吧
   先道歉。原因以后再说
   > 这招对你管用吗？
      我不是说了三次吗
   > 我记住了
      [bond +2]
      好。露西娅 会感谢我的
> 听你的？不听
   有道理

=== brian_boatyard
from: brian
hangout: yes
hours: 8-14

盯了一早上同一台坏引擎。我得歇会儿
> 想喝杯啤酒吗？
   正需要
   > 我来接你
      谢天谢地。我在这
      [pickup]
   > 你来找我
      打给我就行。工具就放这
> 要搭把手吗？
   你？不用。我要啤酒
   > 好，我来
      我边走边发位置。在这
      [pickup]
   > 那你过来
      打给我。这玩意我不管了
> 你总能搞定的
   我也是这么跟客户说的

=== brian_keys_drive
from: brian
hangout: yes

你上次开着车窗在雷奥奈达礁岛群兜风是什么时候
> 太久了
   那就补上
   > 我来接你
      我在路边。找那个老家伙
      [pickup]
   > 你过来，我来开
      好。打给我我就出发
> 昨天
   你也没叫我
   > 那准备出发
      早准备好了。位置发你
      [pickup]
   > 我的错
      下次去之前叫我

=== brian_lori_shot
from: brian
hangout: yes

洛莉 说她枪法比我好
> 说不定真是
   你这人应该站我这边
   > 那我们去练练
      好。到这来接我，别在屋门口
      [pickup]
   > 带她一起来
      不行。打给我，我一个人来
   > 这事我不掺和
      聪明
> 那就试试
   不能让她在旁边看着
   > 我来接你
      好。别按喇叭。到这来接我
      [pickup]
   > 在那边碰头
      选好地方打给我

=== brian_old_days
from: brian

今天翻到一本我以前的航海日志。船、日期、全都在
> 你一定很怀念吧
   怀念钱，倒是真的。不怀念提心吊胆
   > 你现在还这样？
      是啊。老习惯了
   > 后来怎么变了？
      我老了。他们雷达也变好了
> 你该把它烧了
   洛莉 也这么说
   > 听她的
      我一直听。迟早的事
   > 能先让我看看吗？
      哈。不行
[bond +2]

=== brian_news
from: brian

看到新闻了。是你和 露西娅 吗？
> 不是我们
   当然不是
   > 我们上镜好看吗？
      露西娅 好看
   > 他们说什么了？
      没说什么。他们不知道你们的名字。保持这样
> 严重吗？
   下面的人一个字都不会说
   先低调一阵子
洛莉 把电视关了。她担心你们俩

=== brian_hiding
from: brian
hangout: yes
hours: 12-22

洛莉 的朋友来了。我在车库躲了一个小时了
> 几个朋友？
   四个。一个比一个吵
   > 我把你弄出去
      我从后门走。在这碰头
      [pickup]
   > 出来跟我待着
      好。打给我，我就说是有活
   > 挺住
      我记住了
> 出去打个招呼
   打过了。所以我才在车库
   > 要搭车吗？
      麻烦你。我在这
      [pickup]
   > 想喝杯啤酒吗？
      从酒吧打给我，我就到

=== brian_lucia_shoot
from: brian
hangout: yes

露西娅 什么时候想和我们一起去打枪吗？听说她很厉害
> 比我强
   这我倒想见识见识
   > 我们来接你
      好。我就在这等你们俩
      [pickup]
   > 我们打给你
      打吧。我今天都有空
> 今天就我一个
   你也行
   > 我来接你
      行。看你地图
      [pickup]
   > 你出来吧
      准备好了打给我
> 她忙
   那改天。替我问候她

=== brian_rent
from: brian

你知道今天是什么日子吗
> 什么日子？
   收租日
> 不是我生日
   不是。收租日
> 我又不交租
   我知道。我就是喜欢提醒你
   > 你想干嘛 布莱恩
      暂时还没想好
   > 我很感激
      [bond +2]
      我知道你感激
露西娅 住得还习惯吗？
> 挺习惯的
   好。那稍微收拾一下
> 她想要个泳池
   这可是雷奥奈达礁岛群。到处都是水

=== brian_cant_sleep
from: brian
hangout: yes
hours: 21-2

洛莉 九点就睡了。我眼睛瞪得溜圆
> 那出来呗
   我这把年纪？
   行吧
   > 我来接你
      开过来的时候轻点。我在这
      [pickup]
   > 在罪恶城碰头
      想好地方打给我
> 看看电视
   正看着呢。全是垃圾
   > 行，穿上鞋
      早穿好了。位置发你
      [pickup]
   > 晚安 布莱恩
      嗯，晚安

=== brian_beach
from: brian
hangout: yes
hours: 9-16

天太好了不想干活。去海滩？
> 走起
   > 我来接你
      我跟 洛莉 说我在上班。我在这
      [pickup]
   > 我已经在这了
      你当然在。叫我过去
> 洛莉 放你出门吗？
   你想让她来她也会来
   > 好啊，来呗
      那你也叫她。她不会等我的
   > 就我们俩
      好。到海滩了打给我
> 我在上班
   什么时候开始的

=== brian_hurt
from: brian
when: hurt

医生说我一把年纪了不适合干这个
> 你还好吗？
   没事。就是酸痛
   > 怪我
      [bond +3]
      别这么说。我心里有数
   > 好好养着
      洛莉 正盯着呢
> 医生说得对
   我知道他说得对。别告诉 洛莉 我这么说
顺便说一句她这周都不跟你说话

=== brian_heist
from: brian
when: heist

好久没干过这种事了
> 感觉怎么样？
   太爽了。麻烦就在这
> 你干得漂亮
   [bond +3]
   我手脚慢了。不过谢了
洛莉 要是问起，我们就说去钓鱼了
> 有收获吗？
   有。一条大的
> 钓鱼。懂了
   好兄弟

=== brian_drink
from: brian
when: drink

我头疼
> 你说好只喝一瓶的
   我说的是再来一瓶。不一样的
> 值了
   [bond +2]
   确实
洛莉 觉得这事笑死人了

# Brian to Lucia

=== brian_lucia_call
from: brian
for: lucia

嘿 露西娅，我是 布莱恩。你知道 杰森 在哪吗？
> 他就在附近
   好。叫他接电话
> 不知道
   嗯，确实像他会干的事
你在这边还习惯吗？
> 慢慢习惯了
   [bond +2]
   待久了就习惯了。洛莉 说随时欢迎来
> 好热
   这算啥。等到了八月再说

=== brian_lucia_out
from: brian
for: lucia
hangout: yes

洛莉 说我该多叫上你。想不想去喝一杯？
> 杰森 来吗？
   看你。反正他从来不付钱
   > 我来接你
      好。位置发你
      [pickup]
   > 在那碰头
      到了打给我
> 好啊
   太好了。她肯定很高兴我问了
   > 你在哪？
      就在这，慢慢来
      [pickup]
   > 你过来
      好。打给我就行
> 今天不去
   好吧。我去跟她说我尽力了

# Rocco (the dog): he only barks; your replies are what you make of it.

=== rocco_woof_hello
from: rocco
for: either

汪！
> 想出去玩了？
    汪！汪汪！
    [bond +3]
> 想我了？
    汪！
    [bond +2]
> 饿了？
    汪汪……

=== rocco_woof_ball
from: rocco
for: either

汪汪！汪！
> 球又滚到沙发底下了？
    汪！汪汪汪！
    > 我回去帮你拿。
        汪汪！汪汪！
        [bond +5]
    > 自己想办法。
        汪……
> 看见海鸥了？
    汪！汪！
> 又在啃拖鞋？
    汪……

=== rocco_woof_door
from: rocco
for: either

汪汪汪汪汪！！！
> 门口有人？
    汪！汪汪！
> 快递来了？
    汪汪汪！
    [bond +2]
> 你又把快递员追到马路上了？
    汪……

=== rocco_woof_hungry
from: rocco
for: either

汪……汪……
> 饿了？
    汪！！
    [bond +3]
> 困了？
    汪……
> 想让我陪你待会儿？
    汪汪！
    [bond +2]

=== rocco_woof_cat
from: rocco
for: either

汪？汪汪！
> 闻到猫了？
    汪！！汪汪汪！！
    [bond +3]
> 有只鸟落在窗户上了？
    汪！汪！
> 你看见什么了？
    汪汪！

=== rocco_woof_night
from: rocco
for: either

汪……汪……汪……
> 睡不着？
    汪……
    > 要不要过来跟我一起？
        汪汪！汪汪！
        [bond +5]
    > 数羊吧。
        汪？
> 在叹气？
    汪……

=== rocco_woof_walk
from: rocco
for: either

汪！汪！汪！
> 想出去遛弯？
    汪汪！汪汪汪！
    [bond +3]
> 想玩拔河？
    汪！
> 就是单纯想叫两声？
    汪汪！

=== rocco_woof_pickup
from: rocco
for: either
hangout: yes

汪！汪！汪！
汪！！
> 是不是想出去遛弯？我去接你
    汪！汪汪！
    [bond +2]
    [pickup]
> 现在走不开，等会儿再说
    汪……
> 你是饿了吧？
    汪汪！
    [bond +2]

# Andrea ---------------------------------------------------------------------------

=== andrea_mask
from: andrea
for: either

你那张脸最近太熟了。下次出门我帮你拾掇一下。
> 你动手，我放心。
    [bond +2]
    那就说定了。
> 别把我弄得太奇怪。
    放心。奇怪的是别人，不是你。
> 我现在这张脸不好吗？
    好是好。就是太容易被认出来。

=== andrea_heist
from: andrea
when: heist
for: either

刚才的过程我全程听着。不错。
> 多亏你盯着通讯。
    [bond +2]
    我只是听着。动手的是你。
> 你都听到什么了？
    很多。包括你的呼吸。

=== andrea_hangout
from: andrea
for: either
hangout: yes

出来走走？整天对着无线电，耳朵都麻了。
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    到了打给我。
> 今天不出了。
    行，那我去调我的电台。

# Karim ----------------------------------------------------------------------------

=== karim_gear
from: karim
for: either

摄像头我都调好了。你只要别再对着它挥手就行。
> 我什么时候挥手了？
    每一次。我都看见了。
> 那叫打招呼。
    你也这么跟银行打招呼？
> 下次我注意。
    [bond +2]
    谢谢。我的监控画面还想留着。

=== karim_heist
from: karim
when: heist
for: either

警报比我算的慢了两秒。运气帮了你。
> 多亏你算得准。
    我只算了两秒。剩下的靠你。
> 要是算错了呢？
    那我现在就不会在这儿发消息了。

=== karim_hangout
from: karim
for: either
hangout: yes

有空吗？陪我去趟电子零件店，我一个人拎不动。
> 行，我来接你。
    好，位置发你。
    [pickup]
> 去你那碰头。
    好，到了打给我。
> 今天不行。
    那我下回叫别人。

# Pete -----------------------------------------------------------------------------

=== pete_sky
from: pete
for: either

风不错。天上比地上清净，没人盯着你。
> 带我上去转转。
    行啊。别往下看，也别吐我飞机上。
> 谁盯着你？
    联邦的。还有别的。反正都有。
> 你腰还行吗？
    [bond +2]
    飞起来就不疼了。

=== pete_heist
from: pete
when: heist
for: either

你们那点动静，天上都看得见。下回低调点。
> 知道了。
    [bond +2]
    知道就好。被抓了我可不去捞人。
> 你在天上能看见？
    看得见的东西多了。别问。

=== pete_hangout
from: pete
for: either
hangout: yes

出去转转？我加满油了。
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    老地方。到了打给我。
> 今天天气不行。
    你又不是纸糊的。

# Vicki ----------------------------------------------------------------------------

=== vicki_club
from: vicki
for: either

今晚俱乐部挺热闹。过来看看？
> 行，我来接你。
    好，我在门口等你。
    [pickup]
> 我一会儿到。
    到了打给我，我出来接你。
> 今晚不去了。
    行吧，别老闷在家里。

=== vicki_heist
from: vicki
when: heist
for: either

干得漂亮，盖尔霍恩港都在传。
> 传成什么样了？
    说什么的都有。总之你没吃亏。
> 改天请你喝一杯。
    [bond +2]
    这话我记下了。

# Felipe ---------------------------------------------------------------------------

=== felipe_car
from: felipe
for: either

车我调过了，油门比上次听话。
> 谢了。
    [bond +2]
    别加错油就行。
> 你又在车库？
    我还能在哪。
> 能跑多快？
    够脱身就行。

=== felipe_heist
from: felipe
when: heist
for: either

刚才那条路我提前看过的。我说能跑就能跑。
> 你开得稳。
    [bond +2]
    我是靠这个吃饭的。
> 下次别开那么快。
    开慢了才容易出事。

=== felipe_drive
from: felipe
for: either
hangout: yes

新路线我标好了，想不想去跑一圈？
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    就在老地方。到了打给我。
> 今天不跑。
    车可不会自己热。

# Nicole ---------------------------------------------------------------------------

=== nicole_lock
from: nicole
for: either

总算能睡个整觉了。不用一睁眼就想今天会不会被人干掉。
> 都过去了。
    嗯。我知道。只是还不太习惯。
> 你还好吗？
    [bond +2]
    好多了。真的。
> 晚上想吃点什么？
    别问我。我第一次有得选。

=== nicole_heist
from: nicole
when: heist
for: either

听说你又去干了一票。不是我说，你真是一点都不怕死。
> 我没事。
    每次都这么说。
> 怕，但还是干了。
    [bond +2]
    行吧。你心里有数就行。
> 别担心我。
    谁担心你了。我只是不想再换一个搭档。

=== nicole_hangout
from: nicole
for: either
hangout: yes

有空吗？陪我出去走走。我想离那些破事远远的。
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    到了打给我。
> 今天不去。
    行。我自己去。

# Dre'Quan -------------------------------------------------------------------------

=== drequan_music
from: drequan
for: either

新歌混完了，来听一耳朵？
> 发来听听。
    [bond +2]
    不许外传。
> 我不懂唱片。
    不用懂。好听就行。
> 你写的？
    曲子是我做的。词是别人的。

=== drequan_heist
from: drequan
when: heist
for: either

听说你们刚才那出挺精彩。我差点灵感大发。
> 你差点就来了。
    我去了怎么办？我还要发片。
> 写了首什么歌？
    还没写。名字想好了：《案发现场》。

=== drequan_studio
from: drequan
for: either
hangout: yes

录音室空着，来坐坐？顺便让你听听新东西。
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    到了打给我。
> 改天吧。
    行，我让歌手先录着。

# Lori -----------------------------------------------------------------------------

=== lori_brian
from: lori
for: either

你看到布莱恩了吗？他又不接电话。
> 我帮你找他。
    谢谢。找到就说晚饭凉了。
> 他大概在船上。
    他每次都这么说。这次我把船钥匙收了。
> 需要我来接你吗？
    [bond +2]
    不用。我有车。

=== lori_house
from: lori
for: either
hangout: yes

家里炖了东西，过来吃点？
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    到了打给我。
> 不去了，下次吧。
    行。别在外面瞎吃。

# Mandy ----------------------------------------------------------------------------

=== mandy_rent
from: mandy
for: either

那个……房租的事能不能再宽限几天？屋里又有东西坏了。
> 我路过帮你看看。
    [bond +2]
    真的？你人真好。
> 我不管收租。
    哦。那算了。
> 你什么时候能交上？
    下周？大概。

=== mandy_broke
from: mandy
for: either

屋里的空调又坏了。夏天要热死人了。
> 找布莱恩修啊。
    他不信。他说我这就没坏过。
> 我给你带台风扇。
    [bond +2]
    你真是大救星。
> 你确定不是你自己弄坏的？
    我就轻轻拍了一下。

=== mandy_hangout
from: mandy
for: either
hangout: yes

要出去走走吗？出去喝杯东西也行。
> 行，我来接你。
    好，位置发你。
    [pickup]
> 你说个地方，我过去。
    到了打给我。
> 今天不行。
    好吧，我先收拾一下屋子。

# Raul -----------------------------------------------------------------------------

=== raul_crew
from: raul
for: either

明天的事多想一步退路。只有一条路的人，通常最先倒下。
> 知道了。
    好。
> 你就是这么谨慎才活到今天吧。
    [bond +2]
    谨慎让我活到今天。
> 有你在我放心。
    别放心。保险一点。

=== raul_heist
from: raul
when: heist
for: either

安全撤出来，比拿到钱更重要。今天你做到了。
> 谢谢。
    [bond +2]
    应该的。
> 你以前也这么干？
    以前比这惊险得多。以后慢慢讲。

]==]
