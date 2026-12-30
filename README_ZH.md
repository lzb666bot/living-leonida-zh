# Living Leonida 0.10.0 简体中文汉化 + 团队 Mod 改动（增量文件）

本仓库**只包含相对 Living Leonida 0.10.0 原版的改动与新增文件**，不包含原版完整脚本与素材。原版 `Living Leonida 0.10.0` 的版权归原作者所有；使用前请先从原作者发布渠道获取并安装原版 0.10.0。

## 安装

1. 先安装原版 **Living Leonida 0.10.0**（覆盖到 VODKA 的 `scripts\` 目录）。
2. 把本仓库的 `scripts\` 目录整体覆盖到 VODKA 根目录的 `scripts\`（例如 `...\vodka\scripts\`），保持目录结构：
   - `scripts\crew.luau`
   - `scripts\lib\*.luau`、`scripts\lib\ui_kit_cjk*.png`
   - `scripts\crew_assets\rocco_*`
3. **`scripts\lib\ui_kit_cjk60.png`（约 1.03 MB）因上传工具单次体积限制，放在本仓库 Releases 附件中**（标签 `v0.10.0-zh`），下载同名文件放到 `scripts\lib\` 即可。
4. `tools\` 为可选的图集生成/字符清单工具，不影响游戏运行。

## 内容

### 汉化
- Crew App、能力、关系、安全线、聊天/短信等界面与固定文案汉化；13 位角色名/职业/简介；地点名（如「快感歌舞俱乐部」）。
- 中文武器名：`scripts/lib/leonida_weapon_names.luau`。
- 中文字形支持：`scripts/lib/ui_kit_cjk.luau` + `ui_kit_cjk30.png` / `ui_kit_cjk30b.png` / `ui_kit_cjk60.png` / `ui_kit_cjk60b.png` 图集；`ui_kit_draw.luau` / `ui_kit_parts.luau` / `ui_kit_cards.luau` 为在 VISE 1.2.2 自带 `ui_kit` 基础上增加 CJK 绘制/混排支持后的版本（需 VISE 1.2.2 环境）。
- 字集由 Noto Sans SC（SIL OFL 1.1）生成，`tools/make_ui_kit_cjk.py` 可重新生成。

### 相对 0.10.0 的玩法/功能改动
- 联系人按剧情进度解锁、剧情窗口内假死/返场（`leonida_story.luau` / `leonida_roster.luau` 等）。
- 短信/聊天内容重写与补充（`leonida_chats.luau`）。
- 洛可（Rocco）宠物：常驻/跟随/护主菜单及相关素材（`crew.luau`、`leonida_drive.luau`、`crew_assets\rocco_*`）。
- 银行扣款通过 `VISE::_BANK_DEBIT` 触发游戏提示（`cash.luau`）。
- `leonida_app.luau`：切页后 0.4 秒忽略确认键；上下键按一下一格（无长按连发）。
- 其余逐行差异见 [`changes.patch`](changes.patch)（相对原版 0.10.0 的 unified diff，覆盖 `crew.luau` 与 19 个改动的 `lib` 文件）。

### 新增文件（原版 0.10.0 没有）
- `scripts/lib/leonida_drive.luau`、`scripts/lib/leonida_weapon_names.luau`
- `scripts/lib/ui_kit_cjk.luau`、`ui_kit_cjk30.png`、`ui_kit_cjk30b.png`、`ui_kit_cjk60.png`（Releases 附件）、`ui_kit_cjk60b.png`
- `scripts/crew_assets/rocco_face*`、`rocco_face2*`、`outfits/rocco_*.jpg`

## 工具

- `tools/make_ui_kit_cjk.py`：扫描翻译文本用字，生成 `scripts/lib/ui_kit_cjk*.png` 与 `ui_kit_cjk.luau`。字体默认读取 `C:\Windows\Fonts\NotoSansSC-VF.ttf`，可用环境变量 `CJK_FONT` 指定；需要 Python + Pillow。
- `tools/cjk_item_chars.txt`：额外需要包含进图集的字符清单。

## 署名与许可

- 洛可（Rocco，狗）的保镖/战斗逻辑移植自 **worldsmith by worldsmithh**（<https://git.gtahub.st/WorldSmith/WorldSmithTrainerVI>，GPL-3.0-or-later，含其 NOTICE.md 的 GPL-3.0 第 7(b) 条署名附加条款）。
- 游戏内署名：T 面板底部显示 `worldsmith by worldsmithh`（`scripts/lib/leonida_drive.luau`）。
- 移植范围、修改声明与原始 NOTICE 文本见 [`NOTICE.md`](NOTICE.md)；GPL-3.0 许可证全文见 [`LICENSE-GPL-3.0.txt`](LICENSE-GPL-3.0.txt)。
- 修改日期：2026-12-29 ~ 2026-12-30 移植/改写为 Luau 并接入 Living Leonida 脚本。
- **Homestead**（作者 svnvs，<https://git.gtahub.st/seven/homestead>）：洛可的狗模型（`crm_dog_malinoisbelgian_m_00`，哈希 `0x9358E3A84ADD3C63`）与毛色哈希参考自 Homestead 的 `coats.tsv`。按 Homestead 的 LICENSE.md，本仓库**不包含 Homestead 的任何文件**；原先与 Homestead `pets/` 字节相同的 6 张头像（`rocco_01.jpg`~`rocco_06.jpg`）已从仓库移除（`crew_assets/outfits/` 下其余 Rocco 图片为作者自备）。如需这些外观图，请自行从 Homestead 获取或替换。
- **PetMenu**（`donsmods-gta6/petmenu`，`PetMenu.cpp`）：洛可的跟随/乘车（ride along/follow/stay）逻辑参考并移植自该项目。
- **GTA Wiki**：Rocco 的头像图片（`scripts/crew_assets/rocco_face*.png/jpg`）来自 [GTA Wiki — Rocco (dog)](https://gta.wiki/w/Rocco_(dog))（本站内容按 CC BY-NC-SA 3.0 共享；游戏画面版权归 Rockstar Games 所有），仅作非商业的角色头像展示，如版权方要求将移除。

## 说明

- 需要 **VISE 1.2.2**（VODKA 0.9.x）环境。
- 本仓库不包含原版 Living Leonida 0.10.0 的完整脚本/素材，也未附带原版许可（原版发布包内无 LICENSE 文件）；如原作者有进一步要求请联系处理。
- 仅做过脚本语法/模块校验（`luau-compile` 与 `validate-luau-scripts.py`），游戏内实际效果请在实机中确认。
