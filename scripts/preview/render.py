#!/usr/bin/env python3
"""Paints the frame dumps written by scripts/preview/scenes.lua (geometry, colours and texts come from the addon's own code).
The parchment is the addon's real texture; fonts are open look-alikes of the game fonts and item icons are stand-in tiles
(the game's own art is not redistributable), so only those two differ from the game.

Usage: python3 scripts/preview/render.py metrics <fontdir> <out.lua>
       python3 scripts/preview/render.py paint <fontdir> <addon dir> <dump.json> <out.png> [scale]"""
import colorsys
import hashlib
import json
import math
import os
import re
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

FACES = {"friz": "Marcellus-Regular.ttf", "morpheus": "Metamorphous-Regular.ttf", "narrow": "ArchivoNarrow.ttf"}
_fonts = {}


def font(fontdir, face, px):
    key = (face, px)
    if key not in _fonts:
        _fonts[key] = ImageFont.truetype(os.path.join(fontdir, FACES.get(face, FACES["friz"])), px)
    return _fonts[key]


def write_metrics(fontdir, out):
    chars = [chr(c) for c in range(32, 127)] + list("ąćęłńóśźżĄĆĘŁŃÓŚŹŻ★…")
    lines = ["return {"]
    for face in FACES:
        f = font(fontdir, face, 200)
        ws = {c: f.getlength(c) / 200 for c in chars}
        avg = sum(ws[chr(c)] for c in range(97, 123)) / 26
        body = ",".join('[%s]=%.4f' % (json.dumps(c, ensure_ascii=False), w) for c, w in ws.items())
        lines.append(" %s = { avg=%.4f, %s }," % (face, avg, body))
    lines.append("}")
    open(out, "w", encoding="utf-8").write("\n".join(lines))


def rgba(c, alpha=1.0):
    c = list(c) + [1] * (4 - len(c))
    return (int(round(c[0] * 255)), int(round(c[1] * 255)), int(round(c[2] * 255)), int(round(max(0, min(1, c[3] * alpha)) * 255)))


class Painter:
    def __init__(self, fontdir, addon, scale):
        self.fontdir, self.addon, self.S = fontdir, addon, scale
        self.missing = set()
        self.tex_cache = {}

    # -- helpers ---------------------------------------------------------
    def layer(self, w, h):
        return Image.new("RGBA", (max(1, int(math.ceil(w))), max(1, int(math.ceil(h)))), (0, 0, 0, 0))

    def put(self, canvas, img, x, y, clip):
        x, y = int(round(x)), int(round(y))
        if clip:
            cx0, cy0 = int(round(clip[0] * self.S)), int(round(clip[1] * self.S))
            cx1, cy1 = int(round((clip[0] + clip[2]) * self.S)), int(round((clip[1] + clip[3]) * self.S))
            l, t = max(x, cx0), max(y, cy0)
            r, b = min(x + img.width, cx1), min(y + img.height, cy1)
            if r <= l or b <= t:
                return
            img = img.crop((l - x, t - y, r - x, b - y))
            x, y = l, t
        canvas.alpha_composite(img, (x, y)) if x >= 0 and y >= 0 else canvas.paste(img, (x, y), img)

    def icon(self, path, w, h):
        """Stand-in item icon: a bevelled tile whose colour depends on the texture name."""
        hsh = int(hashlib.md5(path.lower().encode()).hexdigest(), 16)
        hue = (hsh % 360) / 360.0
        sat, val = 0.45 + (hsh >> 9) % 30 / 100.0, 0.55 + (hsh >> 15) % 25 / 100.0
        im = self.layer(w, h)
        px = im.load()
        for yy in range(im.height):
            for xx in range(im.width):
                u, v = xx / max(1, im.width - 1), yy / max(1, im.height - 1)
                d = math.hypot(u - 0.38, v - 0.32)
                k = max(0.25, 1.05 - d * 0.95)
                r, g, b = colorsys.hsv_to_rgb(hue, sat, min(1, val * k))
                px[xx, yy] = (int(r * 255), int(g * 255), int(b * 255), 255)
        d = ImageDraw.Draw(im)
        bw = max(1, int(self.S * 1))
        d.rectangle([0, 0, im.width - 1, im.height - 1], outline=(20, 14, 8, 255), width=bw)
        d.rectangle([bw, bw, im.width - 1 - bw, im.height - 1 - bw], outline=(255, 240, 200, 60), width=bw)
        return im

    def symbol(self, kind, w, h, color):
        S = 4
        im = self.layer(w * S, h * S)
        d = ImageDraw.Draw(im)
        W, H = im.size
        if kind == "dot":
            d.ellipse([W * 0.08, H * 0.08, W * 0.92, H * 0.92], fill=color, outline=(40, 25, 10, 200), width=max(1, W // 14))
        elif kind == "star":
            pts = []
            for i in range(10):
                a = -math.pi / 2 + i * math.pi / 5
                r = (0.5 if i % 2 == 0 else 0.21) * W
                pts.append((W / 2 + r * math.cos(a), H / 2 + r * math.sin(a)))
            d.polygon(pts, fill=(255, 210, 60, 255), outline=(120, 80, 10, 255))
        elif kind == "tick":
            d.line([(W * 0.18, H * 0.52), (W * 0.42, H * 0.78), (W * 0.84, H * 0.2)], fill=(255, 214, 70, 255), width=max(2, W // 6), joint="curve")
        elif kind == "down":
            d.polygon([(W * 0.22, H * 0.36), (W * 0.78, H * 0.36), (W * 0.5, H * 0.7)], fill=(255, 214, 90, 255))
        elif kind == "search":
            d.ellipse([W * 0.12, H * 0.12, W * 0.66, H * 0.66], outline=color, width=max(2, W // 8))
            d.line([(W * 0.6, H * 0.6), (W * 0.9, H * 0.9)], fill=color, width=max(2, W // 7))
        elif kind == "circle":
            d.ellipse([0, 0, W - 1, H - 1], fill=color)
        return im.resize((max(1, int(w)), max(1, int(h))), Image.LANCZOS)

    def texture(self, op, w, h, alpha):
        path = op["path"].replace("/", "\\")
        low = path.lower()
        v = op.get("vertex", [1, 1, 1, 1])
        co = op.get("coord", [0, 1, 0, 1])
        if "parchment" in low:
            key = "parchment"
            if key not in self.tex_cache:
                self.tex_cache[key] = Image.open(os.path.join(self.addon, "Textures", "Parchment.tga")).convert("RGBA")
            im = self.tex_cache[key]
            if co[0] > co[1]:
                im = im.transpose(Image.FLIP_LEFT_RIGHT)
            im = im.resize((int(round(w)), int(round(h))), Image.BICUBIC)
        elif "trainergossipicon" in low:
            im = self.symbol("dot", w, h, (60, 120, 190, 255))
        elif "vendorgossipicon" in low:
            im = self.symbol("dot", w, h, (176, 128, 30, 255))
        elif "availablequesticon" in low:
            im = self.symbol("dot", w, h, (200, 180, 30, 255))
        elif "inv_misc_bone_humanskull" in low:
            im = self.symbol("dot", w, h, (170, 50, 45, 255))
        elif "inv_misc_note_01" in low and w <= 16 * self.S:
            im = self.symbol("dot", w, h, (205, 120, 30, 255))
        elif "inv_misc_map_01" in low and w <= 16 * self.S:
            im = self.symbol("dot", w, h, (70, 140, 70, 255))
        elif "inv_misc_questionmark" in low and w <= 16 * self.S:
            im = self.symbol("dot", w, h, (110, 110, 110, 255))
        elif "reputationstar" in low:
            im = self.symbol("star", w, h, None)
        elif "checkbox-check" in low:
            im = self.symbol("tick", w, h, None)
        elif "arrow-down" in low or "scrolldownbutton" in low:
            im = self.symbol("down", w, h, None)
        elif "searchbox-icon" in low:
            im = self.symbol("search", w, h, rgba(v[:3] + [1]))
            v = [1, 1, 1, v[3] if len(v) > 3 else 1]
        elif "tempportraitalphamask" in low:
            im = self.symbol("circle", w, h, rgba(v[:3] + [1]))
            v = [1, 1, 1, v[3] if len(v) > 3 else 1]
        elif "\\icons\\" in low or low.isdigit():
            im = self.icon(low, w, h)
        else:
            self.missing.add(path)
            return None
        if v != [1, 1, 1, 1] or alpha < 1:
            r, g, b, a = im.split()
            r = r.point(lambda p: int(p * v[0]))
            g = g.point(lambda p: int(p * v[1]))
            b = b.point(lambda p: int(p * v[2]))
            a = a.point(lambda p: int(p * (v[3] if len(v) > 3 else 1) * alpha))
            im = Image.merge("RGBA", (r, g, b, a))
        return im

    # -- text ------------------------------------------------------------
    def runs(self, text, base):
        out, cur, col = [], "", base
        i = 0
        text = text.replace("|n", "\n")
        while i < len(text):
            if text.startswith("|c", i) and re.match(r"[0-9a-fA-F]{8}", text[i + 2:i + 10] or ""):
                if cur:
                    out.append((cur, col))
                    cur = ""
                hx = text[i + 4:i + 10]
                col = (int(hx[0:2], 16), int(hx[2:4], 16), int(hx[4:6], 16), base[3])
                i += 10
            elif text.startswith("|r", i):
                if cur:
                    out.append((cur, col))
                    cur = ""
                col = base
                i += 2
            elif text.startswith("|T", i) and "|t" in text[i:]:
                i = text.index("|t", i) + 2
            else:
                cur += text[i]
                i += 1
        if cur:
            out.append((cur, col))
        return out

    def text(self, canvas, op, clip):
        S = self.S
        f = font(self.fontdir, op.get("face") or "friz", max(6, int(round(op["size"] * S))))
        base = rgba(op.get("color") or [1, 1, 1, 1], op["alpha"])
        w, h = op["w"] * S, op["h"] * S
        pad = op.get("padX", 0) * S
        # words with colours
        words, line = [], []
        lines = [line]
        for chunk, col in self.runs(op["text"], base):
            for part in re.split(r"(\n| )", chunk):
                if part == "\n":
                    line = []
                    lines.append(line)
                elif part != "":
                    line.append((part, col))
        wrapped = []
        for ln in lines:
            if not op.get("wrap") or w <= 0:
                wrapped.append(ln)
                continue
            cur, cw = [], 0.0
            for part, col in ln:
                pw = f.getlength(part)
                if cw + pw > w + 0.5 and cur and part != " ":
                    while cur and cur[-1][0] == " ":
                        cur.pop()
                    wrapped.append(cur)
                    cur, cw = [], 0.0
                if part == " " and not cur:
                    continue
                cur.append((part, col))
                cw += pw
            wrapped.append(cur)
        ml = int(op.get("maxLines") or 0)
        if ml > 0 and len(wrapped) > ml:
            wrapped = wrapped[:ml]
            wrapped[-1] = wrapped[-1] + [("...", base)]
        # one unwrapped line wider than its box: cut with "..." like the game does
        if (not op.get("wrap") or ml == 1) and w > 0:
            for li, ln in enumerate(wrapped):
                if sum(f.getlength(p) for p, _ in ln) > w + 1:
                    out, cw = [], f.getlength("...")
                    for part, col in ln:
                        if cw + f.getlength(part) > w:
                            for ch in part:
                                if cw + f.getlength(ch) > w:
                                    break
                                out.append((ch, col))
                                cw += f.getlength(ch)
                            break
                        out.append((part, col))
                        cw += f.getlength(part)
                    wrapped[li] = out + [("...", base)]
        lh = int(round(op["size"] * 1.22)) * S
        total = lh * len(wrapped)
        jv = op.get("jv") or "MIDDLE"
        y0 = 0 if jv == "TOP" else (h - total if jv == "BOTTOM" else (h - total) / 2)
        m = 6 * S
        lay = self.layer(max(w, 1) + 2 * m + 400 * S, max(h, total) + 2 * m)
        d = ImageDraw.Draw(lay)
        asc, desc = f.getmetrics()
        for i, ln in enumerate(wrapped):
            lw = sum(f.getlength(p) for p, _ in ln)
            jh = op.get("jh") or "CENTER"
            x = pad if jh == "LEFT" else (w - lw if jh == "RIGHT" else (w - lw) / 2)
            y = y0 + i * lh + (lh - (asc + desc)) / 2
            for part, col in ln:
                if op.get("shadow"):
                    d.text((m + x + S, m + y + S), part, font=f, fill=(0, 0, 0, int(col[3] * 0.85)))
                d.text((m + x, m + y), part, font=f, fill=col)
                x += f.getlength(part)
        self.put(canvas, lay, op["x"] * S - m, op["y"] * S - m, clip)

    # -- frames ----------------------------------------------------------
    def backdrop(self, canvas, op, clip):
        S = self.S
        w, h = op["w"] * S, op["h"] * S
        lay = self.layer(w, h)
        d = ImageDraw.Draw(lay)
        inset, edge = op.get("inset", 0) * S, op.get("edge", 0) * S
        dialog = "dialogbox" in op.get("edgeFile", "").lower()
        rad = (9 if dialog else 5) * S
        if op.get("hasBg"):
            d.rounded_rectangle([inset, inset, w - 1 - inset, h - 1 - inset], radius=max(0, rad - inset), fill=rgba(op["bg"], op["alpha"]))
        if edge > 0:
            b = op["border"]
            if dialog:
                shades = [(0.25, 1.6), (0.85, 1.6), (1.25, 1.4), (0.8, 1.4), (0.3, 1.2)]
            else:
                shades = [(0.3, 0.8), (1.0, 1.2), (0.55, 0.8)]
            off = 0.0
            for mul, wd in shades:
                col = rgba([min(1, b[0] * mul), min(1, b[1] * mul), min(1, b[2] * mul), b[3] if len(b) > 3 else 1], op["alpha"])
                wpx = max(1, int(round(wd * S)))
                if w - 1 - 2 * off < 2 or h - 1 - 2 * off < 2:
                    break
                d.rounded_rectangle([off, off, w - 1 - off, h - 1 - off], radius=max(1, min(rad - off, (min(w, h) - 2 * off) / 2 - 1)), outline=col, width=wpx)
                off += wpx
        self.put(canvas, lay, op["x"] * S, op["y"] * S, clip)

    def widget(self, canvas, op, clip):
        S = self.S
        w, h = op["w"] * S, op["h"] * S
        kind = op["widget"]
        if kind == "scrollbar":
            lay = self.layer(18 * S, h)
            d = ImageDraw.Draw(lay)
            d.rounded_rectangle([5 * S, 0, 13 * S, h - 1], radius=3 * S, fill=(8, 5, 3, 170), outline=(92, 66, 30, 255), width=S)
            d.rounded_rectangle([6 * S, 2 * S, 12 * S, 60 * S], radius=3 * S, fill=(150, 112, 52, 255), outline=(60, 40, 16, 255), width=S)
            self.put(canvas, lay, (op["x"] + op["w"] + 4) * S, op["y"] * S, None)
            return
        lay = self.layer(w, h)
        d = ImageDraw.Draw(lay)
        if kind == "check":
            m = 3 * S
            d.rounded_rectangle([m, m, w - m, h - m], radius=2 * S, fill=(26, 17, 10, 235), outline=(150, 112, 52, 255), width=max(1, S))
            if op.get("checked"):
                t = self.symbol("tick", w - 2 * m, h - 2 * m, None)
                lay.alpha_composite(t, (int(m), int(m)))
        elif kind == "close":
            m = 3 * S
            d.rounded_rectangle([m, m, w - m, h - m], radius=3 * S, fill=(120, 22, 14, 255), outline=(190, 140, 60, 255), width=max(1, S))
            c = 7.5 * S
            d.line([(c, c), (w - c, h - c)], fill=(255, 214, 90, 255), width=int(2 * S))
            d.line([(w - c, c), (c, h - c)], fill=(255, 214, 90, 255), width=int(2 * S))
        elif kind == "input":
            d.rounded_rectangle([-4 * S, 0, w - 1, h - 1], radius=3 * S, fill=(10, 10, 14, 200), outline=(120, 120, 120, 255), width=S)
        elif kind == "redbutton":
            d.rounded_rectangle([0, 0, w - 1, h - 1], radius=3 * S, fill=(110, 16, 10, 255), outline=(60, 20, 10, 255), width=S)
        self.put(canvas, lay, op["x"] * S, op["y"] * S, clip)

    def paint(self, dump, bg=None):
        S = self.S
        canvas = Image.new("RGBA", (int(math.ceil(dump["w"] * S)), int(math.ceil(dump["h"] * S))), bg or (0, 0, 0, 0))
        for op in dump["ops"]:
            clip = op.get("clip")
            w, h = op["w"] * S, op["h"] * S
            t = op["t"]
            if t == "rect":
                if w >= 0.5 and h >= 0.5:
                    self.put(canvas, Image.new("RGBA", (max(1, int(round(w))), max(1, int(round(h)))), rgba(op["color"], op["alpha"])), op["x"] * S, op["y"] * S, clip)
            elif t == "tex":
                if w >= 1 and h >= 1:
                    im = self.texture(op, w, h, op["alpha"])
                    if im:
                        self.put(canvas, im, op["x"] * S, op["y"] * S, clip)
            elif t == "bar":
                fw = int(round(w * op["frac"]))
                if fw >= 1 and h >= 1:
                    c = op["color"]
                    im = self.layer(fw, h)
                    px = im.load()
                    for yy in range(im.height):
                        v = yy / max(1, im.height - 1)
                        k = 1.18 - 0.5 * abs(v - 0.35)
                        col = rgba([min(1, c[0] * k), min(1, c[1] * k), min(1, c[2] * k), c[3] if len(c) > 3 else 1], op["alpha"])
                        for xx in range(im.width):
                            px[xx, yy] = col
                    self.put(canvas, im, op["x"] * S, op["y"] * S, clip)
            elif t == "backdrop":
                self.backdrop(canvas, op, clip)
            elif t == "text":
                self.text(canvas, op, clip)
            elif t == "widget":
                self.widget(canvas, op, clip)
        return canvas


def main():
    if sys.argv[1] == "metrics":
        write_metrics(sys.argv[2], sys.argv[3])
        return
    fontdir, addon, src, out = sys.argv[2:6]
    scale = int(sys.argv[6]) if len(sys.argv) > 6 else 2
    p = Painter(fontdir, addon, scale)
    img = p.paint(json.load(open(src, encoding="utf-8")))
    img.save(out)
    if p.missing:
        print("textures without a stand-in:", sorted(p.missing))


if __name__ == "__main__":
    main()
