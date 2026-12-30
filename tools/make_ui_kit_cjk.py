"""Builds the crew pilot CJK atlases from Noto Sans SC (variable, Medium instance).

Two atlases, one per size class, each at most 2048 px on a side because
vise.gameui.picture_load rejects larger pictures (invalid_arg at 4096x2048):
  scripts/lib/ui_kit_cjk30.png  2048 x 1024  size 30
  scripts/lib/ui_kit_cjk60.png  2048 x 2048  size 60
and scripts/lib/ui_kit_cjk.luau describing them (file/name/width/height per font).

Run:  python -X utf8 tools/make_ui_kit_cjk.py
"""
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFont

sys.stdout.reconfigure(encoding="utf-8")

LIB = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "scripts", "lib")
FONT = os.environ.get("CJK_FONT", r"C:\Windows\Fonts\NotoSansSC-VF.ttf")
OUT_LUA = os.path.join(LIB, "ui_kit_cjk.luau")

# Every script that carries translated text the crew UI can show.
FILES = [
    "ui_kit_draw.luau", "ui_kit_parts.luau",
    "leonida_app.luau", "leonida_abilities.luau", "leonida_bonds.luau",
    "leonida_roster.luau", "leonida_cover.luau", "leonida_secure.luau",
    "leonida_chats.luau", "leonida_story.luau", "leonida_jobs.luau", "leonida_texts.luau",
    "leonida_give.luau", "leonida_places.luau", "leonida_weapon_names.luau",
    "leonida_drive.luau",
    "../crew.luau",
    "crew_shop_data.luau",
]

# (size, atlas w, atlas h, cell height, cap_top, cap, output png, texture name)
SIZES = [
    (30, 2048, 1024, 41, 10, 21, "ui_kit_cjk30.png", "vise_ui_kit_cjk30"),
    (52, 2048, 2048, 63, 14, 37, "ui_kit_cjk60.png", "vise_ui_kit_cjk60"),
]

PAD = 1      # clear pixel border kept around each glyph's ink
GAP_X = 1    # pixels between two cells
GAP_Y = 1    # pixels between two rows


def latin_codepoints() -> set:
    txt = open(os.path.join(LIB, "ui_kit_font.luau"), encoding="utf-8").read()
    out = set()
    for m in re.finditer(r"glyphs = \{(.*?)\}", txt, re.S):
        nums = [int(x) for x in re.findall(r"-?\d+", m.group(1))]
        out.update(nums[0::7])
    return out


def needed_codepoints() -> list:
    latin = latin_codepoints()
    need = set()
    for fn in FILES:
        path = os.path.join(LIB, fn)
        if not os.path.exists(path):
            continue
        for ch in open(path, encoding="utf-8").read():
            cp = ord(ch)
            if cp >= 128 and cp not in latin:
                need.add(cp)
    extra = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cjk_item_chars.txt")
    if os.path.exists(extra):
        for ch in open(extra, encoding="utf-8").read():
            cp = ord(ch)
            if cp >= 128 and cp not in latin:
                need.add(cp)
    return sorted(need)


def fmt_glyphs(values):
    return "\n".join(
        "            " + ", ".join(str(v) for v in values[i:i + 7]) + ","
        for i in range(0, len(values), 7)
    )


DECODE = '''local function decode_utf8(text: string): { number }
    local out = {}
    local i, n = 1, #text
    while i <= n do
        local b = string.byte(text, i)
        local need, code, minv = 0, b, 0
        if b < 0x80 or b < 0xC0 or b >= 0xF8 then
            need = 0
        elseif b < 0xE0 then
            need, code, minv = 1, b - 0xC0, 0x80
        elseif b < 0xF0 then
            need, code, minv = 2, b - 0xE0, 0x800
        else
            need, code, minv = 3, b - 0xF0, 0x10000
        end
        local ok = need > 0 and i + need <= n
        if ok then
            for k = 1, need do
                local c = string.byte(text, i + k)
                if c < 0x80 or c >= 0xC0 then
                    ok = false
                    break
                end
                code = code * 64 + (c - 0x80)
            end
        end
        if ok and code >= minv and code <= 0x10FFFF and not (code >= 0xD800 and code <= 0xDFFF) then
            table.insert(out, code)
        else
            table.insert(out, b)
        end
        i += 1 + need
    end
    return out
end
'''


def sheet_names(png_name, tex_name, idx):
    """Base names for page 0; page 1 gets a 'b' suffix, page 2 'c', ..."""
    if idx == 0:
        return png_name, tex_name
    suffix = chr(ord("a") + idx)
    stem, ext = os.path.splitext(png_name)
    return f"{stem}{suffix}{ext}", f"{tex_name}{suffix}"


def main():
    need = needed_codepoints()
    print(f"codepoints: {len(need)}")

    fonts_meta = []
    for size, atlas_w, atlas_h, cell_h, cap_top, cap, png_name, tex_name in SIZES:
        font = ImageFont.truetype(FONT, size)
        font.set_variation_by_name("Medium")
        baseline = cap_top + cap
        sheets = []

        def new_sheet():
            idx = len(sheets)
            png, tex = sheet_names(png_name, tex_name, idx)
            alpha = Image.new("L", (atlas_w, atlas_h), 0)
            s = {
                "png": png, "tex": tex, "alpha": alpha, "draw": ImageDraw.Draw(alpha),
                "glyphs": [], "pen_x": 0, "row_y": 0,
            }
            sheets.append(s)
            return s

        sheet = new_sheet()
        for cp in need:
            ch = chr(cp)
            adv = round(font.getlength(ch))
            if adv <= 0:
                raise SystemExit(f"zero advance U+{cp:04X}")
            # Raster bounds relative to the pen origin on the baseline.
            probe = Image.new("L", (size * 4, size * 4), 0)
            pdraw = ImageDraw.Draw(probe)
            ox, oy = size * 2, size * 2
            pdraw.text((ox, oy), ch, font=font, fill=255, anchor="ls")
            pb = probe.getbbox()
            if pb is None:
                raise SystemExit(f"empty glyph U+{cp:04X}")
            bx0, by0, bx1, by1 = pb[0] - ox, pb[1] - oy, pb[2] - ox, pb[3] - oy
            if baseline + by0 < 0 or baseline + by1 > cell_h:
                raise SystemExit(f"vertical overflow U+{cp:04X} size {size}: "
                                 f"{(baseline + by0, baseline + by1)} cell {cell_h}")
            draw_x = PAD - bx0
            cell_w = draw_x + bx1 + PAD
            if sheet["pen_x"] + cell_w > atlas_w:
                sheet["pen_x"] = 0
                sheet["row_y"] += cell_h + GAP_Y
            if sheet["row_y"] + cell_h > atlas_h:
                sheet = new_sheet()
            sheet["draw"].text((sheet["pen_x"] + draw_x, sheet["row_y"] + baseline),
                               ch, font=font, fill=255, anchor="ls")
            sheet["glyphs"].extend([cp, sheet["pen_x"], sheet["row_y"], cell_w, cell_h, -draw_x, adv])
            sheet["pen_x"] += cell_w + GAP_X

        for s in sheets:
            glyphs = s["glyphs"]
            used_h = max((glyphs[i + 2] + glyphs[i + 4] for i in range(0, len(glyphs), 7)), default=0)
            # Self-check: every glyph has ink and it stays inside its own cell.
            for i in range(0, len(glyphs), 7):
                cp, gx, gy, gw, gh = glyphs[i], glyphs[i + 1], glyphs[i + 2], glyphs[i + 3], glyphs[i + 4]
                box = s["alpha"].crop((gx, gy, gx + gw, gy + gh)).getbbox()
                if box is None or box[0] < 1 or box[1] < 0 or box[2] > gw - 1 or box[3] > gh:
                    raise SystemExit(f"glyph U+{cp:04X} size {size} ink outside cell: {box} in {(gw, gh)}")
            rgba = Image.merge("RGBA", (
                Image.new("L", (atlas_w, atlas_h), 255),
                Image.new("L", (atlas_w, atlas_h), 255),
                Image.new("L", (atlas_w, atlas_h), 255),
                s["alpha"],
            ))
            out_png = os.path.join(LIB, s["png"])
            rgba.save(out_png, optimize=True)
            print(f"size {size}: {s['png']} {atlas_w}x{atlas_h} used_h {used_h} "
                  f"glyphs {len(glyphs) // 7} {os.path.getsize(out_png)} bytes")
            fonts_meta.append({
                "size": size, "atlas_w": atlas_w, "atlas_h": atlas_h, "cell_h": cell_h,
                "cap_top": cap_top, "cap": cap, "png": s["png"], "tex": s["tex"], "glyphs": glyphs,
            })

    old_png = os.path.join(LIB, "ui_kit_cjk.png")
    if os.path.exists(old_png):
        os.remove(old_png)
        print("removed old single-atlas ui_kit_cjk.png")

    parts = []
    parts.append("--!strict\n")
    parts.append("-- Generated by tools/make_ui_kit_cjk.py: do not edit by hand.\n")
    parts.append("-- CJK atlases: white glyphs of Noto Sans SC (variable, Medium instance;\n")
    parts.append("-- SIL Open Font License 1.1). One or more atlas pages per size (each <= 2048 px\n")
    parts.append("-- a side, which is what vise.gameui.picture_load accepts), covering every\n")
    parts.append("-- non-ASCII character the crew pilot translation uses that the Latin atlas\n")
    parts.append("-- (ui_kit_font.luau) lacks. Fonts of the same size are pages of that size.\n")
    parts.append("-- glyphs: code, x, y, w, h, xoff, advance (pixels at the font's size).\n")
    parts.append(DECODE)
    parts.append("return {\n")
    parts.append("    fonts = {\n")
    for m in fonts_meta:
        size = m["size"]
        parts.append(
            '        { size = %d, line = %d, ascent = %d, descent = %d, pad = 2, cap_top = %d, cap = %d,\n'
            '          file = "lib/%s", name = "%s", width = %d, height = %d, glyphs = {\n'
            % (size, 37 if size == 30 else 62, 29 if size == 30 else 49,
               8 if size == 30 else 13, m["cap_top"], m["cap"], m["png"], m["tex"],
               m["atlas_w"], m["atlas_h"])
        )
        parts.append(fmt_glyphs(m["glyphs"]) + "\n")
        parts.append("        } },\n")
    parts.append("    },\n")
    parts.append("    decode_utf8 = decode_utf8,\n")
    parts.append("}\n")
    lua = "".join(parts)
    open(OUT_LUA, "w", encoding="utf-8", newline="\n").write(lua)
    print("saved", OUT_LUA, len(lua.encode("utf-8")), "bytes")


if __name__ == "__main__":
    main()
