# Paints DMorph's own UI art (14 Dec 2026, user: "carry the theme onto all our pages", "little artworks for
# each expansion", "the runes around the character should change depending on race and be animated and glow
# like they are stood on magic, high quality, pixel perfect"). Nothing comes from Blizzard's art: every shape
# is worked out here. Everything is drawn 4x and scaled down (clean edges), at most 512 px (1.12's limit).
#   exp_icons  512x128: 8x2 cells of 64x64 - All, then Classic ... Midnight (P.EXPANSIONS order)
#   rune_<n>   256x256, n = race 1-10: the outer band of runes, white on black (tinted and added in game)
#   sigil_<n>  256x256: the inner star of that race, turns the other way
#   rune_glow  128x128: the soft light under the feet
# Writes PNGs (to look at) and raw BGRA files; tools\build_ui_art.ps1 -Blp turns them into media\art\*.blp.
param([Parameter(Mandatory = $true)][string]$Out, [string]$Wowport = "$env:USERPROFILE\tools\wowport\bin77\casc.exe", [switch]$Blp)
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Out | Out-Null
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;

public static class UiArt {
    const int SS = 4; // supersampling

    static float Clamp(float v, float a, float b) { return v < a ? a : v > b ? b : v; }

    // Bitmap (premultiplied-free ARGB) -> BGRA bytes, box-filtered down by SS.
    static byte[] Down(Bitmap big, int w, int h) {
        var d = big.LockBits(new Rectangle(0, 0, big.Width, big.Height), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] src = new byte[d.Stride * big.Height]; Marshal.Copy(d.Scan0, src, 0, src.Length); big.UnlockBits(d);
        byte[] o = new byte[w * h * 4];
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            float r = 0, g = 0, b = 0, a = 0;
            for (int j = 0; j < SS; j++) for (int i = 0; i < SS; i++) {
                int p = (y * SS + j) * d.Stride + (x * SS + i) * 4;
                float al = src[p + 3] / 255f;
                b += src[p] * al; g += src[p + 1] * al; r += src[p + 2] * al; a += al;
            }
            int q = (y * w + x) * 4;
            if (a > 0) { o[q] = (byte)(b / a); o[q + 1] = (byte)(g / a); o[q + 2] = (byte)(r / a); }
            o[q + 3] = (byte)Clamp(a / (SS * SS) * 255f + 0.5f, 0, 255);
        }
        return o;
    }

    static void Save(string dir, string name, int w, int h, byte[] bgra) {
        File.WriteAllBytes(Path.Combine(dir, name + ".raw"), bgra);
        using (var bmp = new Bitmap(w, h, PixelFormat.Format32bppArgb)) {
            var d = bmp.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            Marshal.Copy(bgra, 0, d.Scan0, bgra.Length); bmp.UnlockBits(d);
            bmp.Save(Path.Combine(dir, name + ".png"), ImageFormat.Png);
        }
    }

    // Gaussian-ish blur of an alpha mask (three box passes), radius in pixels.
    static float[] Blur(float[] src, int w, int h, int r) {
        float[] a = (float[])src.Clone(), b = new float[w * h];
        for (int pass = 0; pass < 3; pass++) {
            for (int y = 0; y < h; y++) { float s = 0; int n = 0; for (int x = -r; x < w; x++) { if (x + r < w) { s += a[y * w + x + r]; n++; } if (x - r - 1 >= 0) { s -= a[y * w + x - r - 1]; n--; } if (x >= 0) b[y * w + x] = s / n; } }
            for (int x = 0; x < w; x++) { float s = 0; int n = 0; for (int y = -r; y < h; y++) { if (y + r < h) { s += b[(y + r) * w + x]; n++; } if (y - r - 1 >= 0) { s -= b[(y - r - 1) * w + x]; n--; } if (y >= 0) a[y * w + x] = s / n; } }
        }
        return a;
    }

    static Color C(int r, int g, int b) { return Color.FromArgb(255, r, g, b); }
    static Color Mul(Color c, float k) { return Color.FromArgb(c.A, (int)Clamp(c.R * k, 0, 255), (int)Clamp(c.G * k, 0, 255), (int)Clamp(c.B * k, 0, 255)); }

    static GraphicsPath RoundRect(RectangleF r, float rad) {
        var p = new GraphicsPath(); float d = rad * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90); p.CloseFigure();
        return p;
    }

    static PointF P(float x, float y) { return new PointF(x, y); }

    static PointF[] Star(float cx, float cy, float ro, float ri, int n, float rot) {
        var pts = new PointF[n * 2];
        for (int i = 0; i < n * 2; i++) { double a = rot + Math.PI * i / n - Math.PI / 2; float r = i % 2 == 0 ? ro : ri; pts[i] = P(cx + (float)Math.Cos(a) * r, cy + (float)Math.Sin(a) * r); }
        return pts;
    }

    // A glyph filled with a vertical metal gradient, a dark outline and a light top edge.
    static void Metal(Graphics g, GraphicsPath path, Color top, Color bottom, float u) {
        var bounds = path.GetBounds();
        using (var shadow = (GraphicsPath)path.Clone()) {
            var m = new Matrix(); m.Translate(0, 1.2f * u); shadow.Transform(m);
            using (var sb = new SolidBrush(Color.FromArgb(170, 0, 0, 0))) g.FillPath(sb, shadow);
        }
        using (var br = new LinearGradientBrush(new RectangleF(bounds.X, bounds.Y - 1, bounds.Width + 1, bounds.Height + 2), top, bottom, 90f)) g.FillPath(br, path);
        using (var pen = new Pen(Color.FromArgb(200, 20, 12, 8), 0.9f * u)) { pen.LineJoin = LineJoin.Round; g.DrawPath(pen, path); }
    }

    // ---- Expansion emblems -------------------------------------------------------------------------
    // Each: a rounded gem plate in the expansion's colours, a gold rim, and its own symbol.
    static readonly Color[][] ExpColors = {
        new[] { C(92, 58, 140), C(28, 16, 48) },   // All: DMorph purple
        new[] { C(150, 112, 52), C(52, 34, 14) },  // Classic: old gold
        new[] { C(70, 150, 52), C(14, 40, 10) },   // TBC: fel green
        new[] { C(92, 156, 210), C(14, 34, 64) },  // WotLK: frost
        new[] { C(214, 92, 28), C(56, 14, 6) },    // Cata: fire
        new[] { C(40, 160, 128), C(8, 44, 36) },   // MoP: jade
        new[] { C(150, 84, 44), C(44, 22, 12) },   // WoD: iron
        new[] { C(90, 196, 40), C(16, 40, 8) },    // Legion: fel
        new[] { C(60, 92, 170), C(70, 18, 22) },   // BfA: blue over red
        new[] { C(120, 150, 170), C(20, 26, 40) }, // SL: pale silver
        new[] { C(196, 150, 60), C(64, 34, 12) },  // DF: bronze
        new[] { C(150, 92, 220), C(32, 14, 60) },  // TWW: crystal violet
        new[] { C(92, 100, 220), C(14, 12, 48) },  // Midnight: night blue
    };

    public static void Expansions(string dir) {
        const int cell = 64, W = 512, H = 128;
        using (var big = new Bitmap(W * SS, H * SS, PixelFormat.Format32bppArgb))
        using (var g = Graphics.FromImage(big)) {
            g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);
            for (int i = 0; i < ExpColors.Length; i++) {
                float u = SS, x0 = (i % 8) * cell * SS, y0 = (i / 8) * cell * SS;
                var st = g.Save();
                g.TranslateTransform(x0, y0);
                Emblem(g, i, cell * SS, u);
                g.Restore(st);
            }
            Save(dir, "exp_icons", W, H, Down(big, W, H));
        }
    }

    static void Emblem(Graphics g, int i, float S, float u) {
        var plate = new RectangleF(2 * u, 2 * u, S - 4 * u, S - 4 * u);
        // Plate: diagonal gradient, soft light top-left, dark vignette.
        using (var path = RoundRect(plate, 9 * u)) {
            using (var br = new LinearGradientBrush(plate, ExpColors[i][0], ExpColors[i][1], 60f)) g.FillPath(br, path);
            using (var glow = new GraphicsPath()) {
                glow.AddEllipse(plate.X - S * 0.2f, plate.Y - S * 0.25f, S * 0.9f, S * 0.75f);
                using (var pb = new PathGradientBrush(glow)) { pb.CenterColor = Color.FromArgb(70, 255, 255, 255); pb.SurroundColors = new[] { Color.FromArgb(0, 255, 255, 255) }; g.SetClip(path); g.FillPath(pb, glow); g.ResetClip(); }
            }
            // Gold rim: dark outer, bright inner line.
            using (var pen = new Pen(C(40, 26, 10), 3.2f * u)) g.DrawPath(pen, path);
            using (var pen = new Pen(new LinearGradientBrush(plate, C(255, 224, 140), C(150, 96, 36), 90f), 1.6f * u)) g.DrawPath(pen, path);
        }
        float cx = S / 2, cy = S / 2 - 1 * u, r = S * 0.30f;
        Color hi = C(255, 236, 170), lo = C(168, 110, 40); // gold for symbols unless the symbol is its own colour
        using (var p = new GraphicsPath()) {
            switch (i) {
                case 0: // All: winged star
                    p.AddPolygon(Star(cx, cy, r * 1.05f, r * 0.42f, 4, 0));
                    p.AddPolygon(new[] { P(cx - r * 0.5f, cy), P(cx - r * 1.45f, cy - r * 0.55f), P(cx - r * 1.2f, cy + r * 0.05f), P(cx - r * 1.4f, cy + r * 0.35f) });
                    p.AddPolygon(new[] { P(cx + r * 0.5f, cy), P(cx + r * 1.45f, cy - r * 0.55f), P(cx + r * 1.2f, cy + r * 0.05f), P(cx + r * 1.4f, cy + r * 0.35f) });
                    Metal(g, p, hi, lo, u); break;
                case 1: // Classic: shield with a cross
                    p.AddPolygon(new[] { P(cx - r, cy - r), P(cx + r, cy - r), P(cx + r * 0.95f, cy + r * 0.25f), P(cx, cy + r * 1.15f), P(cx - r * 0.95f, cy + r * 0.25f) });
                    Metal(g, p, hi, lo, u);
                    using (var c = new GraphicsPath()) { c.AddRectangle(new RectangleF(cx - r * 0.14f, cy - r * 0.75f, r * 0.28f, r * 1.45f)); c.AddRectangle(new RectangleF(cx - r * 0.6f, cy - r * 0.32f, r * 1.2f, r * 0.26f)); Metal(g, c, C(150, 30, 26), C(70, 10, 10), u); }
                    break;
                case 2: // TBC: fel flame
                    p.AddBezier(P(cx, cy + r * 1.05f), P(cx - r * 1.2f, cy + r * 0.8f), P(cx - r * 0.7f, cy - r * 0.3f), P(cx - r * 0.1f, cy - r * 1.2f));
                    p.AddBezier(P(cx - r * 0.1f, cy - r * 1.2f), P(cx + r * 0.1f, cy - r * 0.5f), P(cx + r * 0.6f, cy - r * 0.7f), P(cx + r * 0.55f, cy - r * 1.0f));
                    p.AddBezier(P(cx + r * 0.55f, cy - r * 1.0f), P(cx + r * 1.3f, cy - r * 0.1f), P(cx + r * 1.0f, cy + r * 0.9f), P(cx, cy + r * 1.05f));
                    Metal(g, p, C(214, 255, 120), C(40, 150, 20), u);
                    using (var c = new GraphicsPath()) { c.AddEllipse(cx - r * 0.32f, cy + r * 0.05f, r * 0.64f, r * 0.8f); Metal(g, c, C(250, 255, 210), C(150, 230, 80), u); }
                    break;
                case 3: // WotLK: frozen crown
                    p.AddPolygon(new[] { P(cx - r * 1.05f, cy + r * 0.75f), P(cx - r * 1.05f, cy - r * 0.2f), P(cx - r * 0.6f, cy + r * 0.15f), P(cx - r * 0.35f, cy - r * 0.95f), P(cx, cy - r * 0.05f), P(cx + r * 0.35f, cy - r * 0.95f), P(cx + r * 0.6f, cy + r * 0.15f), P(cx + r * 1.05f, cy - r * 0.2f), P(cx + r * 1.05f, cy + r * 0.75f) });
                    Metal(g, p, C(230, 248, 255), C(90, 150, 200), u); break;
                case 4: // Cata: burning orb with a crack
                    p.AddEllipse(cx - r, cy - r, r * 2, r * 2);
                    Metal(g, p, C(255, 190, 80), C(150, 30, 6), u);
                    using (var pen = new Pen(C(255, 248, 200), 1.6f * u)) { pen.LineJoin = LineJoin.Round; g.DrawLines(pen, new[] { P(cx - r * 0.2f, cy - r * 0.95f), P(cx + r * 0.15f, cy - r * 0.35f), P(cx - r * 0.25f, cy + r * 0.05f), P(cx + r * 0.2f, cy + r * 0.45f), P(cx - r * 0.05f, cy + r * 0.95f) }); }
                    break;
                case 5: // MoP: two-part jade circle
                    p.AddEllipse(cx - r, cy - r, r * 2, r * 2);
                    Metal(g, p, C(200, 255, 220), C(30, 140, 100), u);
                    using (var c = new GraphicsPath()) { c.AddArc(cx - r, cy - r, r * 2, r * 2, 90, 180); c.AddArc(cx - r / 2, cy - r, r, r, 270, 180); c.AddArc(cx - r / 2, cy, r, r, 270, -180); c.CloseFigure(); Metal(g, c, C(20, 90, 70), C(6, 40, 30), u); }
                    break;
                case 6: // WoD: iron ring with spikes
                    p.AddPolygon(Star(cx, cy, r * 1.1f, r * 0.82f, 8, 0)); p.AddEllipse(cx - r * 0.45f, cy - r * 0.45f, r * 0.9f, r * 0.9f);
                    p.FillMode = FillMode.Alternate; Metal(g, p, C(230, 180, 120), C(110, 60, 30), u); break;
                case 7: // Legion: fel eye
                    p.AddBezier(P(cx - r * 1.2f, cy), P(cx - r * 0.5f, cy - r * 1.0f), P(cx + r * 0.5f, cy - r * 1.0f), P(cx + r * 1.2f, cy));
                    p.AddBezier(P(cx + r * 1.2f, cy), P(cx + r * 0.5f, cy + r * 1.0f), P(cx - r * 0.5f, cy + r * 1.0f), P(cx - r * 1.2f, cy));
                    Metal(g, p, C(220, 255, 150), C(60, 160, 20), u);
                    using (var c = new GraphicsPath()) { c.AddEllipse(cx - r * 0.16f, cy - r * 0.55f, r * 0.32f, r * 1.1f); Metal(g, c, C(10, 30, 6), C(0, 0, 0), u); }
                    break;
                case 8: // BfA: split shield, blue and red halves
                    var sh = new[] { P(cx - r, cy - r), P(cx + r, cy - r), P(cx + r * 0.95f, cy + r * 0.25f), P(cx, cy + r * 1.15f), P(cx - r * 0.95f, cy + r * 0.25f) };
                    p.AddPolygon(sh); Metal(g, p, hi, lo, u);
                    using (var a = new GraphicsPath()) { a.AddPolygon(new[] { P(cx - r * 0.78f, cy - r * 0.8f), P(cx - r * 0.05f, cy - r * 0.8f), P(cx - r * 0.05f, cy + r * 0.85f), P(cx - r * 0.75f, cy + r * 0.18f) }); Metal(g, a, C(110, 150, 240), C(20, 40, 120), u); }
                    using (var b = new GraphicsPath()) { b.AddPolygon(new[] { P(cx + r * 0.78f, cy - r * 0.8f), P(cx + r * 0.05f, cy - r * 0.8f), P(cx + r * 0.05f, cy + r * 0.85f), P(cx + r * 0.75f, cy + r * 0.18f) }); Metal(g, b, C(240, 90, 80), C(120, 16, 16), u); }
                    break;
                case 9: // SL: arched gate
                    p.AddArc(cx - r * 0.85f, cy - r * 1.05f, r * 1.7f, r * 1.7f, 180, 180);
                    p.AddLine(cx + r * 0.85f, cy - r * 0.2f, cx + r * 0.85f, cy + r * 1.05f); p.AddLine(cx + r * 0.85f, cy + r * 1.05f, cx + r * 0.5f, cy + r * 1.05f);
                    p.AddLine(cx + r * 0.5f, cy + r * 1.05f, cx + r * 0.5f, cy - r * 0.2f);
                    p.AddArc(cx - r * 0.5f, cy - r * 0.7f, r * 1.0f, r * 1.0f, 0, -180);
                    p.AddLine(cx - r * 0.5f, cy - r * 0.2f, cx - r * 0.5f, cy + r * 1.05f); p.AddLine(cx - r * 0.5f, cy + r * 1.05f, cx - r * 0.85f, cy + r * 1.05f); p.CloseFigure();
                    Metal(g, p, C(235, 245, 255), C(110, 140, 170), u);
                    using (var c = new GraphicsPath()) { c.AddEllipse(cx - r * 0.22f, cy - r * 0.05f, r * 0.44f, r * 0.44f); Metal(g, c, C(160, 240, 255), C(40, 140, 190), u); }
                    break;
                case 10: // DF: three-feather wing
                    for (int k = 0; k < 3; k++) {
                        float o = k * r * 0.42f;
                        p.StartFigure();
                        p.AddBezier(P(cx - r * 0.9f, cy + r * 0.8f - o * 0.2f), P(cx - r * 0.3f, cy - r * 0.2f - o), P(cx + r * 0.6f, cy - r * 0.9f - o * 0.3f), P(cx + r * 1.1f, cy - r * 0.95f + o * 0.9f));
                        p.AddBezier(P(cx + r * 1.1f, cy - r * 0.95f + o * 0.9f), P(cx + r * 0.4f, cy - r * 0.3f + o * 0.6f), P(cx - r * 0.2f, cy + r * 0.2f + o * 0.2f), P(cx - r * 0.9f, cy + r * 0.8f - o * 0.2f));
                        p.CloseFigure();
                    }
                    Metal(g, p, C(255, 225, 140), C(170, 100, 30), u); break;
                case 11: // TWW: crystal
                    p.AddPolygon(new[] { P(cx, cy - r * 1.15f), P(cx + r * 0.7f, cy - r * 0.25f), P(cx, cy + r * 1.15f), P(cx - r * 0.7f, cy - r * 0.25f) });
                    Metal(g, p, C(240, 215, 255), C(110, 50, 190), u);
                    using (var pen = new Pen(Color.FromArgb(200, 255, 240, 255), 1.0f * u)) { g.DrawLine(pen, cx, cy - r * 1.05f, cx, cy + r * 1.05f); g.DrawLine(pen, cx - r * 0.62f, cy - r * 0.25f, cx + r * 0.62f, cy - r * 0.25f); }
                    break;
                case 12: // Midnight: crescent moon and a star
                    p.AddEllipse(cx - r, cy - r, r * 2, r * 2); p.AddEllipse(cx - r * 0.45f, cy - r * 1.15f, r * 1.9f, r * 1.9f);
                    p.FillMode = FillMode.Alternate;
                    using (var clip = new Region(new RectangleF(cx - r - 2 * u, cy - r - 2 * u, r * 2 + 4 * u, r * 2 + 4 * u))) { }
                    using (var moon = new GraphicsPath()) { moon.AddEllipse(cx - r, cy - r, r * 2, r * 2); var reg = new Region(moon); using (var cut = new GraphicsPath()) { cut.AddEllipse(cx - r * 0.45f, cy - r * 1.15f, r * 1.9f, r * 1.9f); reg.Exclude(cut); }
                        g.SetClip(reg, CombineMode.Replace); Metal(g, moon, C(220, 225, 255), C(90, 100, 220), u); g.ResetClip(); }
                    using (var s = new GraphicsPath()) { s.AddPolygon(Star(cx + r * 0.55f, cy - r * 0.25f, r * 0.32f, r * 0.12f, 4, 0)); Metal(g, s, C(255, 255, 255), C(170, 180, 255), u); }
                    break;
            }
        }
    }

    // ---- Rune circles ------------------------------------------------------------------------------
    // Per race: its own rune alphabet (seeded, angular or curved), its own inner star (points per race).
    // White on transparent, alpha = brightness; the game tints and adds them (ADD blend).
    static readonly int[] StarPoints = { 0, 8, 5, 6, 7, 5, 4, 9, 6, 7, 8 };
    static readonly bool[] Curved = { false, false, false, false, true, false, true, false, false, false, true };
    static readonly int[] RuneCount = { 0, 24, 18, 20, 26, 22, 16, 28, 18, 20, 26 };

    static void Rune(GraphicsPath p, Random rnd, bool curved, float w, float h) {
        // Strokes between points of a 3x4 grid; 2-4 strokes, at least one long one.
        int strokes = 2 + rnd.Next(3);
        for (int s = 0; s < strokes; s++) {
            int ax = rnd.Next(3), ay = rnd.Next(4), bx = rnd.Next(3), by = rnd.Next(4);
            if (ax == bx && ay == by) { by = (by + 2) % 4; }
            var a = P(ax * w / 2 - w / 2, ay * h / 3 - h / 2); var b = P(bx * w / 2 - w / 2, by * h / 3 - h / 2);
            p.StartFigure();
            if (curved) { var m = P((a.X + b.X) / 2 + (rnd.Next(2) == 0 ? -w * 0.45f : w * 0.45f), (a.Y + b.Y) / 2); p.AddBezier(a, m, m, b); }
            else p.AddLine(a, b);
        }
        p.StartFigure(); p.AddLine(0, -h / 2, 0, h / 2); // the stem every rune shares
    }

    public static void Runes(string dir) {
        const int N = 256;
        for (int race = 1; race <= 10; race++) {
            var rnd = new Random(1000 + race * 37);
            // Outer band: two circles and the runes between them.
            using (var big = new Bitmap(N * SS, N * SS, PixelFormat.Format32bppArgb))
            using (var g = Graphics.FromImage(big)) {
                g.SmoothingMode = SmoothingMode.AntiAlias; g.Clear(Color.FromArgb(0, 0, 0, 0));
                float u = SS, c = N * SS / 2f, R1 = 124 * u, R2 = 98 * u;
                using (var pen = new Pen(Color.White, 2.2f * u)) { g.DrawEllipse(pen, c - R1, c - R1, R1 * 2, R1 * 2); g.DrawEllipse(pen, c - R2, c - R2, R2 * 2, R2 * 2); }
                using (var pen = new Pen(Color.FromArgb(150, 255, 255, 255), 1.0f * u)) { float R3 = 119 * u; g.DrawEllipse(pen, c - R3, c - R3, R3 * 2, R3 * 2); }
                int n = RuneCount[race];
                for (int k = 0; k < n; k++) {
                    float ang = 360f * k / n;
                    var st = g.Save();
                    g.TranslateTransform(c, c); g.RotateTransform(ang); g.TranslateTransform(0, -(R1 + R2) / 2);
                    using (var rp = new GraphicsPath()) {
                        Rune(rp, rnd, Curved[race], 10 * u, 17 * u);
                        using (var pen = new Pen(Color.White, 2.3f * u)) { pen.StartCap = LineCap.Round; pen.EndCap = LineCap.Round; pen.LineJoin = LineJoin.Round; g.DrawPath(pen, rp); }
                    }
                    g.Restore(st);
                    // A dot between runes.
                    double a2 = (ang + 180f / n) * Math.PI / 180 - Math.PI / 2; float rr = (R1 + R2) / 2;
                    using (var b = new SolidBrush(Color.White)) g.FillEllipse(b, c + (float)Math.Cos(a2) * rr - 1.6f * u, c + (float)Math.Sin(a2) * rr - 1.6f * u, 3.2f * u, 3.2f * u);
                }
                Save(dir, "rune_" + race, N, N, Glowed(Down(big, N, N), N, 3, 0.55f));
            }
            // Inner sigil: a star polygon, a circle through its points, an inner circle and small marks.
            using (var big = new Bitmap(N * SS, N * SS, PixelFormat.Format32bppArgb))
            using (var g = Graphics.FromImage(big)) {
                g.SmoothingMode = SmoothingMode.AntiAlias; g.Clear(Color.FromArgb(0, 0, 0, 0));
                float u = SS, c = N * SS / 2f, R = 90 * u; int k = StarPoints[race];
                var pts = new PointF[k];
                for (int i = 0; i < k; i++) { double a = 2 * Math.PI * i / k - Math.PI / 2; pts[i] = P(c + (float)Math.Cos(a) * R, c + (float)Math.Sin(a) * R); }
                int step = k >= 7 ? 3 : 2; if (k == 6) step = 2; if (k == 4) step = 1;
                using (var pen = new Pen(Color.White, 2.0f * u)) {
                    pen.LineJoin = LineJoin.Round;
                    for (int i = 0; i < k; i++) g.DrawLine(pen, pts[i], pts[(i + step) % k]);
                    if (k == 6) for (int i = 0; i < k; i++) g.DrawLine(pen, pts[i], pts[(i + 1) % k]);
                    g.DrawEllipse(pen, c - R, c - R, R * 2, R * 2);
                }
                using (var pen = new Pen(Color.FromArgb(170, 255, 255, 255), 1.3f * u)) { float r2 = R * 0.42f; g.DrawEllipse(pen, c - r2, c - r2, r2 * 2, r2 * 2); float r3 = R * 0.30f; g.DrawEllipse(pen, c - r3, c - r3, r3 * 2, r3 * 2); }
                using (var b = new SolidBrush(Color.White)) foreach (var q in pts) g.FillEllipse(b, q.X - 3.2f * u, q.Y - 3.2f * u, 6.4f * u, 6.4f * u);
                Save(dir, "sigil_" + race, N, N, Glowed(Down(big, N, N), N, 3, 0.5f));
            }
        }
        // The light under the feet: a soft disc, brighter in the middle.
        {
            const int G = 128; byte[] o = new byte[G * G * 4];
            for (int y = 0; y < G; y++) for (int x = 0; x < G; x++) {
                float dx = (x + 0.5f - G / 2f) / (G / 2f), dy = (y + 0.5f - G / 2f) / (G / 2f), d = (float)Math.Sqrt(dx * dx + dy * dy);
                float v = d >= 1 ? 0 : (float)Math.Pow(1 - d, 1.8) * 0.85f + (float)Math.Exp(-d * d * 18) * 0.15f;
                int q = (y * G + x) * 4; byte b = (byte)Clamp(v * 255, 0, 255); o[q] = b; o[q + 1] = b; o[q + 2] = b; o[q + 3] = b;
            }
            Save(dir, "rune_glow", G, G, o);
        }
    }

    // Adds a soft halo around white line art: brightness = line + blurred line * k. Alpha = brightness (ADD blend).
    static byte[] Glowed(byte[] bgra, int n, int radius, float k) {
        float[] a = new float[n * n];
        for (int i = 0; i < n * n; i++) a[i] = bgra[i * 4 + 3] / 255f;
        float[] halo = Blur(a, n, n, radius);
        byte[] o = new byte[n * n * 4];
        for (int i = 0; i < n * n; i++) {
            float v = Clamp(a[i] + halo[i] * k * 1.6f, 0, 1);
            byte b = (byte)(v * 255 + 0.5f); o[i * 4] = b; o[i * 4 + 1] = b; o[i * 4 + 2] = b; o[i * 4 + 3] = b;
        }
        return o;
    }
}
'@
[UiArt]::Expansions($Out)
[UiArt]::Runes($Out)
"painted to $Out"
if ($Blp) {
  $art = Join-Path $PSScriptRoot "..\media\art"
  $list = @(@("exp_icons", 512, 128), @("rune_glow", 128, 128))
  for ($r = 1; $r -le 10; $r++) { $list += , @("rune_$r", 256, 256); $list += , @("sigil_$r", 256, 256) }
  foreach ($e in $list) {
    & $Wowport rawblp (Join-Path $Out ($e[0] + ".raw")) $e[1] $e[2] (Join-Path $art ($e[0] + ".blp"))
    if ($LASTEXITCODE -ne 0) { throw "rawblp failed for $($e[0])" }
  }
  "BLPs written to $art"
}
