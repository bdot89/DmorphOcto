# The user's HD "World of MorphCraft" logo (29 Dec 2026, docs\src\logo-hd.png, 972 x 448, the top 8 rows are a black line) over the old
# one in the banner: scaled to 680 x 308 = twice the 340 x 154 it covers on screen, its left 56 px fading into the banner's sky (the old
# logo starts right after them). Two textures, none over 512: media\art\logo_hd_a.blp (512 x 512) and logo_hd_b.blp (256 x 512).
#   powershell -ExecutionPolicy Bypass -File tools\build_logo.ps1 [-Check <dir>]   (-Check writes logo.png to look at)
param([string]$Check = "", [string]$Wowport = "$env:USERPROFILE\tools\wowport\bin77\casc.exe")
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging; using System.IO; using System.Runtime.InteropServices;
public static class LogoHd {
    const int W = 680, H = 308, TOP = 8, FADE = 56;
    public static void Run(string file, string a, string b, string check) {
        byte[] p = new byte[W * H * 4];
        using (var src = new Bitmap(file)) using (var o = new Bitmap(W, H, PixelFormat.Format32bppArgb)) {
            using (var g = Graphics.FromImage(o)) using (var ia = new ImageAttributes()) {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                ia.SetWrapMode(WrapMode.TileFlipXY);
                g.DrawImage(src, new Rectangle(0, 0, W, H), 0, TOP, src.Width, src.Height - TOP, GraphicsUnit.Pixel, ia);
            }
            var d = o.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < H; y++) Marshal.Copy(d.Scan0 + y * d.Stride, p, y * W * 4, W * 4);
            o.UnlockBits(d);
        }
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
            double t = Math.Min(1, x / (double)FADE);
            p[(y * W + x) * 4 + 3] = (byte)Math.Round(255 * t * t * (3 - 2 * t));
        }
        File.WriteAllBytes(a, Tile(p, 0, 512)); File.WriteAllBytes(b, Tile(p, 512, 256));
        if (check != "") using (var o = new Bitmap(W, H, PixelFormat.Format32bppArgb)) {
            var d = o.LockBits(new Rectangle(0, 0, W, H), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb);
            for (int y = 0; y < H; y++) Marshal.Copy(p, y * W * 4, d.Scan0 + y * d.Stride, W * 4);
            o.UnlockBits(d); o.Save(check);
        }
    }
    // past the picture its last column / row goes on, so no dark line shows at the edges
    static byte[] Tile(byte[] p, int x0, int w) {
        var t = new byte[w * 512 * 4];
        for (int y = 0; y < 512; y++) for (int x = 0; x < w; x++)
            Buffer.BlockCopy(p, (Math.Min(y, H - 1) * W + Math.Min(x0 + x, W - 1)) * 4, t, (y * w + x) * 4, 4);
        return t;
    }
}
'@
$a = Join-Path $env:TEMP "dmorph_logo_a.raw"; $b = Join-Path $env:TEMP "dmorph_logo_b.raw"
$png = ""; if ($Check -ne "") { $png = Join-Path $Check "logo.png" }
[LogoHd]::Run((Join-Path $root "docs\src\logo-hd.png"), $a, $b, $png)
foreach ($e in @(@($a, 512, "logo_hd_a"), @($b, 256, "logo_hd_b"))) {
  & $Wowport rawblp $e[0] $e[1] 512 (Join-Path $root ("media\art\" + $e[2] + ".blp")) | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "rawblp failed for $($e[2])" }
  Remove-Item $e[0]
}
"logo_hd_a.blp, logo_hd_b.blp written"
