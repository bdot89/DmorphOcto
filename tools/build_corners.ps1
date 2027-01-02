# The window's corner ornament and top-left emblem (1 Jan 2027, the user's art: docs\src\corner.png 308 x 308 = the top-left corner,
# docs\src\emblem.png 406 x 427). Both become 256 x 256 textures, about twice their size on screen:
#   media\art\corner.blp  the whole picture (UI.lua turns it for the other corners); each bar ends in 10 even columns (the mean of its plain
#                         stretch), which UI.lua stretches into the sides of the frame, so corner and side meet without a seam
#   media\art\emblem.blp  240 x 252 in the middle (UI.lua P.EMBLEM)
# See-through pixels take their neighbours' colour, so no white line shows round the edges.
#   powershell -ExecutionPolicy Bypass -File tools\build_corners.ps1 [-Check <dir>]   (-Check writes corner.png and emblem.png)
param([string]$Check = "", [string]$Wowport = "$env:USERPROFILE\tools\wowport\bin77\casc.exe")
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.IO; using System.Runtime.InteropServices;
public static class Corners {
    const int S = 256;
    public static void Run(string file, int w, int h, double fade, string raw, string check) {
        var p = new byte[S * S * 4];
        using (var src = new Bitmap(file)) using (var o = new Bitmap(S, S, PixelFormat.Format32bppPArgb)) {
            using (var g = Graphics.FromImage(o)) { g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.DrawImage(src, new Rectangle((S - w) / 2, (S - h) / 2, w, h), 0, 0, src.Width, src.Height, GraphicsUnit.Pixel); }
            var d = o.LockBits(new Rectangle(0, 0, S, S), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < S; y++) Marshal.Copy(d.Scan0 + y * d.Stride, p, y * S * 4, S * 4);
            o.UnlockBits(d);
        }
        var known = new bool[S * S];
        for (int i = 0; i < S * S; i++) { known[i] = p[i * 4 + 3] >= 24; if (p[i * 4 + 3] < 4) p[i * 4 + 3] = 0; }
        for (int pass = 0; pass < 24; pass++) { var next = (bool[])known.Clone();
            for (int y = 0; y < S; y++) for (int x = 0; x < S; x++) { int i = y * S + x; if (known[i]) continue; int n = 0, b = 0, gr = 0, r = 0;
                for (int yy = Math.Max(0, y - 1); yy <= Math.Min(S - 1, y + 1); yy++) for (int xx = Math.Max(0, x - 1); xx <= Math.Min(S - 1, x + 1); xx++) { int k = yy * S + xx; if (!known[k]) continue; n++; b += p[k * 4]; gr += p[k * 4 + 1]; r += p[k * 4 + 2]; }
                if (n > 0) { p[i * 4] = (byte)(b / n); p[i * 4 + 1] = (byte)(gr / n); p[i * 4 + 2] = (byte)(r / n); next[i] = true; } }
            known = next; }
        for (int i = 0; i < S * S; i++) if (!known[i]) p[i * 4] = p[i * 4 + 1] = p[i * 4 + 2] = 0;
        if (fade > 0) { var q = (byte[])p.Clone(); for (int side = 0; side < 2; side++) for (int v = 0; v < 32; v++) {
            // the bar's row v: its mean from 212 to 248 along the bar, then the last columns go over to it
            double al = 0; var c = new double[3]; int n = 0; for (int u = 212; u < 249; u++) { int i = (side == 0 ? v * S + u : u * S + v) * 4; double wt = q[i + 3]; al += wt; n++; for (int k = 0; k < 3; k++) c[k] += q[i + k] * wt; }
            for (int u = S - 10 - (int)fade; u < S; u++) { int i = (side == 0 ? v * S + u : u * S + v) * 4; double t = Math.Min(1, (u - (S - 10 - fade)) / fade); t = t * t * (3 - 2 * t);
                for (int k = 0; k < 3; k++) if (al > 0) p[i + k] = (byte)Math.Round(q[i + k] * (1 - t) + c[k] / al * t); p[i + 3] = (byte)Math.Round(q[i + 3] * (1 - t) + al / n * t); } }
        }

        File.WriteAllBytes(raw, p);
        if (check != "") using (var o = new Bitmap(S, S, PixelFormat.Format32bppArgb)) { var d = o.LockBits(new Rectangle(0, 0, S, S), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < S; y++) Marshal.Copy(p, y * S * 4, d.Scan0 + y * d.Stride, S * 4); o.UnlockBits(d); o.Save(check); }
    }
}
'@
foreach ($e in @(@("corner", 256, 256, 30), @("emblem", 240, 252, 0))) {
  $raw = Join-Path $env:TEMP "dmorph_$($e[0]).raw"; $png = ""; if ($Check -ne "") { $png = Join-Path $Check "$($e[0]).png" }
  [Corners]::Run((Join-Path $root "docs\src\$($e[0]).png"), $e[1], $e[2], $e[3], $raw, $png)
  & $Wowport rawblp $raw 256 256 (Join-Path $root "media\art\$($e[0]).blp") | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "rawblp failed for $($e[0])" }
  Remove-Item $raw
}
"corner.blp, emblem.blp written"
