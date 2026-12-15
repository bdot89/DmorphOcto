# The window skin (14 Dec 2026, user's mockup docs\src\skin-mock.png: "I want to put this UI on the whole addon",
# "look at how we did it in pfui and octo ops"). Like pfUI's MakeXmasArt.ps1: cuts the user's picture into pieces at 1:1
# (the mockup's window is 973 px wide, the game's 1002, so nothing is scaled), wipes the painted words, packs them
# into one 256 x 256 atlas (media\art\skin.blp) and writes SkinData.lua (each piece's place in the atlas) for UI.lua.
#   powershell -ExecutionPolicy Bypass -File tools\build_skin.ps1 [-Check <dir>]   (-Check writes skin.png to look at)
# Measured on the picture (brightness profiles): window x 24-999, y 112-919; borders 13 px left/right, 16 px bottom;
# title bar y 112-163 (kept rows 112-131 + 146-163 = 38, the game's bar); ribbon x 266-762 y 124-151; tabs y 173-206
# (open "My look" x 52-140, "Sets" x 145-232); plain button "Old helper" x 45-163 y 878-900; emblem centre 49,141.
param([string]$Check = "", [string]$Wowport = "$env:USERPROFILE\tools\wowport\bin77\casc.exe")
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public class Pic {
    public int W, H; public byte[] P; // BGRA
    public static Pic Load(string f) {
        using (var b = new Bitmap(f)) {
            var x = new Pic(); x.W = b.Width; x.H = b.Height; x.P = new byte[x.W * x.H * 4];
            var d = b.LockBits(new Rectangle(0, 0, x.W, x.H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < x.H; y++) Marshal.Copy(d.Scan0 + y * d.Stride, x.P, y * x.W * 4, x.W * 4);
            b.UnlockBits(d); return x;
        }
    }
    public static Pic Blank(int w, int h) { var x = new Pic(); x.W = w; x.H = h; x.P = new byte[w * h * 4]; return x; }
    public uint Get(int x, int y) { x = Math.Max(0, Math.Min(W - 1, x)); y = Math.Max(0, Math.Min(H - 1, y)); return BitConverter.ToUInt32(P, (y * W + x) * 4); }
    public void Set(int x, int y, uint c) { BitConverter.GetBytes(c).CopyTo(P, (y * W + x) * 4); }
    public void Save(string f) {
        using (var b = new Bitmap(W, H, PixelFormat.Format32bppArgb)) {
            var d = b.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < H; y++) Marshal.Copy(P, y * W * 4, d.Scan0 + y * d.Stride, W * 4);
            b.UnlockBits(d); b.Save(f, ImageFormat.Png);
        }
    }
}

public static class Skin {
    static Pic src;
    static List<KeyValuePair<string, Pic>> pieces = new List<KeyValuePair<string, Pic>>();
    static List<string> notes = new List<string>();

    // A piece from source columns xs and rows ys (lists, so rows can be dropped and columns repeated).
    static Pic Take(int[] xs, int[] ys) {
        var p = Pic.Blank(xs.Length, ys.Length);
        for (int j = 0; j < ys.Length; j++) for (int i = 0; i < xs.Length; i++) p.Set(i, j, src.Get(xs[i], ys[j]));
        return p;
    }
    static int[] Span(int a, int b) { var r = new int[b - a + 1]; for (int i = 0; i < r.Length; i++) r[i] = a + i; return r; }
    static int[] Cat(params int[][] parts) { var r = new List<int>(); foreach (var p in parts) r.AddRange(p); return r.ToArray(); }
    static int[] Rep(int v, int n) { var r = new int[n]; for (int i = 0; i < n; i++) r[i] = v; return r; }
    // The window's dark background round a rounded button or tab (outside its bright border) made see-through,
    // so the piece sits on any panel colour: from each edge inward, pixels darker than the border are cleared.
    static int Lum(uint c) { return (int)(((c >> 16) & 255) + ((c >> 8) & 255) + (c & 255)) / 3; }
    static Pic KeyOut(Pic p) {
        const int T = 34;
        var clear = new bool[p.W, p.H];
        for (int y = 0; y < p.H; y++) {
            for (int x = 0; x < p.W && Lum(p.Get(x, y)) < T; x++) clear[x, y] = true;
            for (int x = p.W - 1; x >= 0 && Lum(p.Get(x, y)) < T; x--) clear[x, y] = true;
        }
        for (int x = 0; x < p.W; x++) {
            for (int y = 0; y < p.H && Lum(p.Get(x, y)) < T; y++) clear[x, y] = true;
            for (int y = p.H - 1; y >= 0 && Lum(p.Get(x, y)) < T; y--) clear[x, y] = true;
        }
        for (int y = 0; y < p.H; y++) for (int x = 0; x < p.W; x++) if (clear[x, y]) p.Set(x, y, 0);
        return p;
    }

    // Inside the border only the gold filigree stays: darker pixels (background, the mockup's footer line) cleared.
    static Pic Clear(Pic p, int x0, int x1, int y0, int y1) {
        for (int y = Math.Max(0, y0); y <= Math.Min(p.H - 1, y1); y++) for (int x = Math.Max(0, x0); x <= Math.Min(p.W - 1, x1); x++)
            if (Lum(p.Get(x, y)) < 70) p.Set(x, y, 0);
        return p;
    }

    static void Add(string name, Pic p, string note) { pieces.Add(new KeyValuePair<string, Pic>(name, p)); notes.Add(note); }

    // Each row of rect (x0..x1, y0..y1) in the source takes its colour from column refX: wipes painted words off
    // things that only change from top to bottom (the title bar, a ribbon, a button).
    static void Wipe(int x0, int x1, int y0, int y1, int refX) {
        for (int y = y0; y <= y1; y++) { uint c = src.Get(refX, y); for (int x = x0; x <= x1; x++) src.Set(x, y, c); }
    }

    // A box cut for 9 slices: corners c x c from the box's own corners, the edges and middle from column midX
    // (top and bottom) and the box's own left/right border columns (sides), 4 px wide so the stretch never bleeds.
    static Pic Nine(int x0, int y0, int x1, int y1, int c, int midX, int[] rows) {
        int hs = rows.Length;
        var xs = Cat(Span(x0, x0 + c - 1), Rep(midX, 4), Span(x1 - c + 1, x1));
        return Take(xs, rows);
    }

    public static void Run(string srcFile, string outRaw, string outLua, string check) {
        src = Pic.Load(srcFile);
        var titleRows = Cat(Span(112, 131), Span(146, 163)); // 38

        var close = Take(Span(962, 986), Span(132, 157));
        // Words off: the title, the window buttons (_ [] X), the footer's own words are never cut.
        Wipe(80, 265, 125, 160, 800);
        Wipe(780, 986, 129, 160, 800);
        Wipe(780, 930, 121, 128, 800);
        // The purple "x" gem in the top-right corner off (user: "should just be one x"): the top border, the bar
        // and the right border carried on through where it was.
        for (int y = 112; y <= 133; y++) for (int x = 975; x <= 999; x++) {
            if (y <= 120) src.Set(x, y, src.Get(930, y));
            else if (x <= 986) src.Set(x, y, src.Get(800, y));
            else src.Set(x, y, src.Get(x, 500));
        }

        // Title bar: left end without the emblem (the emblem comes as its own piece), stretch column, right end.
        var left = Take(Span(24, 76), titleRows);
        var edgeL = Take(Span(24, 36), new[] { 500 });
        for (int j = 0; j < left.H; j++) for (int i = 0; i < left.W; i++) {
            int sy = titleRows[j];
            if (i >= 13 || sy <= 120) left.Set(i, j, src.Get(800, sy));
            else left.Set(i, j, edgeL.Get(i, 0));
        }
        Add("titleL", left, "title bar left end");
        Add("titleM", Take(Rep(800, 4), titleRows), "title bar middle (stretch)");
        Add("titleR", Take(Span(900, 999), titleRows), "title bar right end with the corner swirl and gem");

        // The ribbon behind the notice: two ends, the middle stretched (no words in any of them).
        var ribRows = Span(124, 151);
        Add("ribbonL", Take(Span(266, 306), ribRows), "ribbon left end");
        Add("ribbonM", Take(Rep(305, 4), ribRows), "ribbon middle (stretch)");
        Add("ribbonR", Take(Span(722, 762), ribRows), "ribbon right end");

        // Borders (stretched along their length) and the corner filigree.
        Add("edgeL", Take(Span(24, 36), Rep(500, 4)), "left border");
        Add("edgeR", Take(Span(987, 999), Rep(500, 4)), "right border");
        Add("edgeB", Take(Rep(500, 4), Span(906, 919)), "bottom border (14)");
        Add("filTL", Clear(Take(Span(24, 38), Span(172, 200)), 13, 99, 0, 99), "left filigree under the emblem");
        Add("filTR", Clear(Take(Span(985, 999), Span(164, 200)), 0, 1, 0, 99), "right filigree under the title bar");
        Add("filBL", Clear(Take(Span(24, 43), Span(840, 919)), 13, 99, 0, 63), "bottom-left corner, gem");
        Add("filBLb", Clear(Take(Span(44, 95), Span(902, 919)), 0, 99, 0, 1), "bottom-left corner, bottom swirl");
        Add("filBR", Clear(Take(Span(975, 999), Span(840, 919)), 0, 11, 0, 63), "bottom-right corner, gem");
        Add("filBRb", Clear(Take(Span(930, 974), Span(902, 919)), 0, 99, 0, 1), "bottom-right corner, bottom swirl");

        // The emblem: a star-shaped cut-out (4 long points, 4 short, the round gem) with a soft 1 px edge.
        var em = Take(Span(16, 82), Span(108, 174));
        double cx = 49 - 16 + 0.5, cy = 141 - 108 + 0.5;
        for (int j = 0; j < em.H; j++) for (int i = 0; i < em.W; i++) {
            double dx = i + 0.5 - cx, dy = j + 0.5 - cy, d = Math.Sqrt(dx * dx + dy * dy), a = Math.Atan2(dy, dx);
            double r = 23.5 + 8.5 * Math.Pow(Math.Abs(Math.Cos(2 * a)), 10) + 4.5 * Math.Pow(Math.Abs(Math.Sin(2 * a)), 14);
            double al = Math.Max(0, Math.Min(1, r - d + 0.5));
            uint c = em.Get(i, j); em.Set(i, j, (c & 0x00FFFFFF) | ((uint)(al * ((c >> 24) & 255)) << 24));
        }
        Add("emblem", em, "title emblem (centre 33,33)");

        // The red close button (the other painted window buttons were wiped).

        Add("close", KeyOut(close), "close button (cut before the wipe)");

        // Buttons and tabs, 9-sliced: c px corners, a 4 px stretch in the middle.
        Add("button", KeyOut(Nine(45, 0, 163, 0, 6, 54, Span(878, 900))), "plain button, c 6, 23 high");
        Add("tabOn", KeyOut(Nine(52, 0, 140, 0, 10, 66, Span(173, 206))), "open tab, c 10, 34 high");
        // The big purple button (Reset Model / Reset Everything): two ornamented ends, the middle stretched; 39 high.
        Add("bigL", KeyOut(Take(Span(50, 68), Span(822, 860))), "big purple button, left end");
        Add("bigM", Take(Rep(80, 4), Span(822, 860)), "big purple button, middle (stretch)");
        Add("bigR", KeyOut(Take(Span(205, 222), Span(822, 860))), "big purple button, right end");
        Add("tabOff", KeyOut(Nine(145, 0, 232, 0, 10, 162, Span(174, 206))), "tab, c 10, 33 high");

        // Pack: shelves, 2 px apron (edge pixels repeated) round each piece.
        const int AW = 256, AH = 256, PAD = 2;
        var atlas = Pic.Blank(AW, AH);
        var lua = new StringBuilder();
        lua.AppendLine("-- Generated by tools\\build_skin.ps1 from docs\\src\\skin-mock.png: where each skin piece is in media\\art\\skin.blp.");
        lua.AppendLine("-- { x, y, w, h } in atlas pixels (256 x 256). Do not edit; run the script again.");
        lua.AppendLine("DmorphOctoSkin = { size = 256,");
        int px = 0, py = 0, shelf = 0;
        var order = new List<int>(); for (int i = 0; i < pieces.Count; i++) order.Add(i);
        order.Sort((a, b) => pieces[b].Value.H.CompareTo(pieces[a].Value.H));
        var place = new int[pieces.Count, 2];
        foreach (int k in order) {
            var p = pieces[k].Value; int w = p.W + PAD * 2, h = p.H + PAD * 2;
            if (px + w > AW) { px = 0; py += shelf; shelf = 0; }
            if (py + h > AH) throw new Exception("atlas full at " + pieces[k].Key);
            for (int j = -PAD; j < p.H + PAD; j++) for (int i = -PAD; i < p.W + PAD; i++)
                atlas.Set(px + PAD + i, py + PAD + j, p.Get(i, j));
            place[k, 0] = px + PAD; place[k, 1] = py + PAD;
            px += w; shelf = Math.Max(shelf, h);
        }
        for (int k = 0; k < pieces.Count; k++) {
            var p = pieces[k].Value;
            lua.AppendLine(string.Format("\t{0} = {{ {1}, {2}, {3}, {4} }}, -- {5}", pieces[k].Key, place[k, 0], place[k, 1], p.W, p.H, notes[k]));
        }
        lua.AppendLine("}");
        File.WriteAllBytes(outRaw, atlas.P);
        File.WriteAllText(outLua, lua.ToString().Replace("\r\n", "\n"));
        if (check != "") { atlas.Save(Path.Combine(check, "skin.png")); src.Save(Path.Combine(check, "skin-wiped.png")); }
    }
}

// The expansion tiles (from the Sets mockup, docs\src\skin-mock-sets.png) and the stone platform the character stands
// on (from the My look mockup), both at 1:1.
public static class MockArt {
    static int Lum(uint c) { return (int)(((c >> 16) & 255) + ((c >> 8) & 255) + (c & 255)) / 3; }

    // 13 tiles 72 x 57: picture x 427 + 79 k (k 0-6), y 269 / 333. Atlas 512 x 256: cells 73 x 58, 7 a row;
    // row 2 (y 116): the gold "picked" ring cut from the All tile (its inside see-through). The All tile itself gets
    // the plain grey ring of the Cla tile, so it looks like the others until picked.
    public static void Tiles(string file, string outRaw) {
        var s = Pic.Load(file);
        var atlas = Pic.Blank(512, 256);
        int[] xs = { 427, 506, 585, 664, 743, 822, 901 }; int[] ys = { 269, 333 };
        const int TW = 72, TH = 57, RING = 5;
        for (int i = 0; i < 13; i++) {
            int sx = xs[i % 7], sy = ys[i / 7], dx = (i % 7) * 73, dy = (i / 7) * 58;
            for (int y = 0; y < TH; y++) for (int x = 0; x < TW; x++) {
                bool ring = x < RING || y < RING || x >= TW - RING || y >= TH - RING;
                uint c = (i == 0 && ring) ? s.Get(xs[1] + x, ys[0] + y) : s.Get(sx + x, sy + y);
                atlas.Set(dx + x, dy + y, c | 0xFF000000u);
            }
        }
        for (int y = 0; y < TH; y++) for (int x = 0; x < TW; x++) {
            bool ring = x < RING || y < RING || x >= TW - RING || y >= TH - RING;
            atlas.Set(x, 116 + y, ring ? (s.Get(xs[0] + x, ys[0] + y) | 0xFF000000u) : 0);
        }
        File.WriteAllBytes(outRaw, atlas.P);
    }

    // The character stood on the dais and hid its middle (x 160-290, y 556-612). The dais is the same in front and
    // behind its ring centre (row 603), so each hidden pixel takes the one mirrored in front of it; where the mirror
    // is a foot too (both feet straddle the centre row) the gap is filled smoothly from round it.
    static Pic Unhide(Pic s) {
        var o = Pic.Blank(s.W, s.H); Array.Copy(s.P, o.P, s.P.Length);
        var gap = new List<int[]>();
        double ub = 66 / 108.0;
        for (int y = 556; y <= 612; y++) for (int x = 160; x <= 290; x++) {
            double u = (x - 225) / 108.0, v = (y - 603) / 25.0, r = Math.Sqrt(u * u + v * v);
            if (r < ub + 0.04) { gap.Add(new[] { x, y }); continue; }
            int yb = (int)Math.Round(603 + 25 * Math.Sign(v) * Math.Sqrt(r * r - ub * ub));
            uint a = s.Get(158, yb), b = s.Get(292, yb); double t = (x - 160) / 130.0;
            Func<int, uint> mix = sh => (uint)Math.Round(((a >> sh) & 255) * (1 - t) + ((b >> sh) & 255) * t);
            o.Set(x, y, 0xFF000000u | (mix(16) << 16) | (mix(8) << 8) | mix(0));
        }
        foreach (var p in gap) o.Set(p[0], p[1], o.Get(p[0], 556));
        for (int it = 0; it < 400; it++) foreach (var p in gap) {
            int r = 0, g = 0, b = 0;
            foreach (var d in new[] { new[] { 1, 0 }, new[] { -1, 0 }, new[] { 0, 1 }, new[] { 0, -1 } }) {
                uint c = o.Get(p[0] + d[0], p[1] + d[1]); r += (int)((c >> 16) & 255); g += (int)((c >> 8) & 255); b += (int)(c & 255);
            }
            o.Set(p[0], p[1], 0xFF000000u | ((uint)(r / 4) << 16) | ((uint)(g / 4) << 8) | (uint)(b / 4));
        }
        return o;
    }

    // The platform: picture x 66-383 (the stage's 318 px, centred on the ring), y 556-645, ring centre 225,600, radii
    // 108 x 30. The character hid its middle (x 160-290, y 556-612): rebuilt from the front of the dais at the same
    // distance from the centre (the dais is rings round the centre). Outside the dais' outline see-through.
    // Two 512 x 128 textures: stone (drawn normally) and the purple glow alone (added, it pulses in game).
    public static void Platform(string file, string outStone, string outGlow) {
        var s = Pic.Load(file);
        const int X0 = 66, Y0 = 556, PW = 318, PH = 86;
        var stone = Pic.Blank(512, 128); var glow = Pic.Blank(512, 128);
        var fixedPic = Unhide(s);
        for (int y = 0; y < PH; y++) for (int x = 0; x < PW; x++) {
            int px = X0 + x, py = Y0 + y;
            double u = (px - 225) / 108.0, v = (py - 600) / 30.0;
            uint c = fixedPic.Get(px, py);
            double du = (px - 225) / 190.0, dv = (py - 612) / 42.0, d = Math.Sqrt(du * du + dv * dv);
            double a = Math.Max(0, Math.Min(1, (1.0 - d) / 0.12));
            stone.Set(x, y, (c & 0x00FFFFFFu) | ((uint)(a * 255) << 24));
            int r8 = (int)((c >> 16) & 255), g8 = (int)((c >> 8) & 255), b8 = (int)(c & 255);
            double purple = Math.Max(0, Math.Min(1, ((b8 - g8) - 35) / 60.0)) * Math.Max(0, Math.Min(1, (r8 - g8) / 30.0));
            byte k = (byte)(purple * a * 255);
            glow.Set(x, y, (uint)((k << 24) | (Math.Min(255, r8 + 40) << 16) | (Math.Min(255, g8 + 20) << 8) | Math.Min(255, b8 + 40)));
        }
        File.WriteAllBytes(outStone, stone.P);
        File.WriteAllBytes(outGlow, glow.P);
    }
}

// The banner over the pages (user, 14 Dec 2026: the mockup's "MY LOOK" heading, its swirl and the winged
// "World of MorphCraft" logo with the "DMorph - Created by" plaque). The mockup's banner inside its border is
// x 415-986, y 214-365; rows 219-359 are kept (only sky goes) and scaled 1.098 both ways to the game's 628 x 155
// (inside the banner's 1 px line). Three versions, each as a 512 + 128 wide pair of 256 high textures:
//   banner_home  as drawn (My look)      banner_page  heading and subtitle wiped (the game writes each tab's own)
//   banner_sets  the logo wiped too (the expansion tiles sit there)
// plus banner_swirl: the swirl after the heading, cut on its own (gold kept, the dark sky see-through).
public static class BannerArt {
    const int SX = 415, SY = 219, SW = 572, SH = 141, GW = 628, GH = 155;

    // Each row of the box takes a blend from its left to its right neighbour column (the sky changes slowly).
    static void Fill(Pic p, int x0, int x1, int y0, int y1, bool rightIsBorder) {
        for (int y = y0; y <= y1; y++) {
            uint a = p.Get(x0 - 1, y), b = rightIsBorder ? a : p.Get(x1 + 1, y);
            for (int x = x0; x <= x1; x++) {
                double t = rightIsBorder ? 0 : (x - x0 + 1.0) / (x1 - x0 + 2.0);
                uint c = 0xFF000000u;
                for (int sh = 0; sh <= 16; sh += 8) c |= (uint)Math.Round(((a >> sh) & 255) * (1 - t) + ((b >> sh) & 255) * t) << sh;
                p.Set(x, y, c);
            }
        }
        // soften the seam rows a little: a few passes of averaging inside the box
        for (int it = 0; it < 30; it++) for (int y = y0; y <= y1; y++) for (int x = x0; x <= x1; x++) {
            uint u = p.Get(x, y - 1), d = p.Get(x, y + 1), l = p.Get(x - 1, y), r = p.Get(x + 1, y);
            uint c = 0xFF000000u;
            for (int sh = 0; sh <= 16; sh += 8) c |= (uint)((((u >> sh) & 255) + ((d >> sh) & 255) + ((l >> sh) & 255) + ((r >> sh) & 255)) / 4) << sh;
            p.Set(x, y, c);
        }
    }

    // Blur the filled box (and a feather round it) and blend it in: no edge where the fill meets the sky.
    static void Soften(Pic p, int x0, int x1, int y0, int y1, int f, int xMax) {
        int ax = x0 - f, bx = Math.Min(x1 + f, xMax), ay = y0 - f, by = y1 + f, w = bx - ax + 1, h = by - ay + 1;
        var ch = new double[3][];
        for (int k = 0; k < 3; k++) {
            var a = new double[w * h]; var t = new double[w * h];
            for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) a[y * w + x] = (p.Get(ax + x, ay + y) >> (k * 8)) & 255;
            const int R = 9;
            for (int pass = 0; pass < 3; pass++) {
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { double s = 0; int n = 0; for (int d = -R; d <= R; d++) { int xx = x + d; if (xx >= 0 && xx < w) { s += a[y * w + xx]; n++; } } t[y * w + x] = s / n; }
                for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { double s = 0; int n = 0; for (int d = -R; d <= R; d++) { int yy = y + d; if (yy >= 0 && yy < h) { s += t[yy * w + x]; n++; } } a[y * w + x] = s / n; }
            }
            ch[k] = a;
        }
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            int px = ax + x, py = ay + y;
            double dx = Math.Max(0, Math.Max(x0 - px, px - x1)), dy = Math.Max(0, Math.Max(y0 - py, py - y1));
            double wgt = Math.Max(0, 1 - Math.Sqrt(dx * dx + dy * dy) / f);
            uint o = p.Get(px, py), c = 0xFF000000u;
            for (int k = 0; k < 3; k++) c |= (uint)Math.Round(((o >> (k * 8)) & 255) * (1 - wgt) + ch[k][y * w + x] * wgt) << (k * 8);
            p.Set(px, py, c);
        }
    }

    static Bitmap ToBmp(Pic p) {
        var b = new Bitmap(p.W, p.H, PixelFormat.Format32bppArgb);
        var d = b.LockBits(new Rectangle(0, 0, p.W, p.H), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
        for (int y = 0; y < p.H; y++) Marshal.Copy(p.P, y * p.W * 4, d.Scan0 + y * d.Stride, p.W * 4);
        b.UnlockBits(d); return b;
    }
    static Pic FromBmp(Bitmap b) {
        var x = Pic.Blank(b.Width, b.Height);
        var d = b.LockBits(new Rectangle(0, 0, b.Width, b.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        for (int y = 0; y < b.Height; y++) Marshal.Copy(d.Scan0 + y * d.Stride, x.P, y * b.Width * 4, b.Width * 4);
        b.UnlockBits(d); return x;
    }

    // Cut the banner, scale it, write the 512 and 128 wide halves (256 high, the picture in the top 155 rows).
    static void Write(Pic src, string outBase) {
        var cut = Pic.Blank(SW, SH);
        for (int y = 0; y < SH; y++) for (int x = 0; x < SW; x++) cut.Set(x, y, src.Get(SX + x, SY + y) | 0xFF000000u);
        Pic big;
        using (var b = ToBmp(cut)) using (var o = new Bitmap(GW, GH, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(o)) {
                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
                using (var ia = new ImageAttributes()) {
                    ia.SetWrapMode(System.Drawing.Drawing2D.WrapMode.TileFlipXY);
                    g.DrawImage(b, new Rectangle(0, 0, GW, GH), 0, 0, SW, SH, GraphicsUnit.Pixel, ia);
                }
            }
            big = FromBmp(o);
        }
        var a = Pic.Blank(512, 256); var c = Pic.Blank(128, 256);
        for (int y = 0; y < 256; y++) for (int x = 0; x < 640; x++) {
            uint px = big.Get(Math.Min(x, GW - 1), Math.Min(y, GH - 1)) | 0xFF000000u;
            if (x < 512) a.Set(x, y, px); else c.Set(x - 512, y, px);
        }
        File.WriteAllBytes(outBase + "_a.raw", a.P);
        File.WriteAllBytes(outBase + "_b.raw", c.P);
    }

    public static void Run(string file, string outDir) {
        var src = Pic.Load(file);
        Write(src, Path.Combine(outDir, "banner_home"));
        Fill(src, 420, 694, 240, 340, false);
        Soften(src, 420, 694, 240, 340, 14, 986);
        Write(src, Path.Combine(outDir, "banner_page"));
        Fill(src, 696, 985, 219, 362, true);
        Soften(src, 696, 985, 219, 362, 14, 985);
        Write(src, Path.Combine(outDir, "banner_sets"));
        // the swirl: x 585-660, y 253-285; gold (red well above blue) kept, sky cleared
        var orig = Pic.Load(file);
        var sw = Pic.Blank(128, 32);
        for (int y = 0; y < 32; y++) for (int x = 0; x < 76; x++) {
            uint px = orig.Get(585 + x, 253 + y);
            int r = (int)((px >> 16) & 255), b = (int)(px & 255);
            double al = Math.Max(0, Math.Min(1, (r - b - 18) / 45.0));
            sw.Set(x, y, (px & 0x00FFFFFFu) | ((uint)(al * 255) << 24));
        }
        File.WriteAllBytes(Path.Combine(outDir, "banner_swirl.raw"), sw.P);
    }
}
'@
$raw = Join-Path $env:TEMP "dmorph_skin.raw"
[Skin]::Run((Join-Path $root "docs\src\skin-mock.png"), $raw, (Join-Path $root "SkinData.lua"), $Check)
& $Wowport rawblp $raw 256 256 (Join-Path $root "media\art\skin.blp") | Out-Null
if ($LASTEXITCODE -ne 0) { throw "rawblp failed" }
Remove-Item $raw
"skin.blp + SkinData.lua written"
# The Sets mockup's expansion tiles and the My look mockup's stone platform, 1:1.
$t = Join-Path $env:TEMP "dmorph_tiles.raw"; $ps = Join-Path $env:TEMP "dmorph_plat.raw"; $pg = Join-Path $env:TEMP "dmorph_platglow.raw"
[MockArt]::Tiles((Join-Path $root "docs\src\skin-mock-sets.png"), $t)
[MockArt]::Platform((Join-Path $root "docs\src\skin-mock.png"), $ps, $pg)
foreach ($e in @(@($t, 512, 256, "exp_tiles"), @($ps, 512, 128, "platform"), @($pg, 512, 128, "platform_glow"))) {
  & $Wowport rawblp $e[0] $e[1] $e[2] (Join-Path $root ("media\art\" + $e[3] + ".blp")) | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "rawblp failed for $($e[3])" }
  if ($Check -ne "") { Copy-Item $e[0] (Join-Path $Check ($e[3] + ".raw")) }
  Remove-Item $e[0]
}
"exp_tiles.blp, platform.blp, platform_glow.blp written"
# The mockup's banner: as drawn (My look), without heading (other tabs), without heading and logo (Sets), the swirl.
$bd = Join-Path $env:TEMP "dmorph_banner"; New-Item -ItemType Directory -Force $bd | Out-Null
[BannerArt]::Run((Join-Path $root "docs\src\skin-mock.png"), $bd)
$list = @(, @("banner_swirl", 128, 32))
foreach ($v in "banner_home", "banner_page", "banner_sets") { $list += , @("$($v)_a", 512, 256); $list += , @("$($v)_b", 128, 256) }
foreach ($e in $list) {
  $f = Join-Path $bd ($e[0] + ".raw")
  & $Wowport rawblp $f $e[1] $e[2] (Join-Path $root ("media\art\" + $e[0] + ".blp")) | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "rawblp failed for $($e[0])" }
  if ($Check -ne "") { Copy-Item $f (Join-Path $Check ($e[0] + ".raw")) }
}
Remove-Item -Recurse $bd
"banner textures written"
