using System.Drawing.Drawing2D;
using System.Reflection;

namespace PdfPageSplitter;

/// <summary>
/// 配色。Windows の「アプリのモード」(ライト / ダーク) に合わせる (Program が Application.SetColorMode で決める)。
/// 色は Windows 11 の標準の画面に寄せてある。色を使う側は、ここの名前だけを使う (画面に色の値を直接書かない)。
/// </summary>
internal static class Theme
{
#pragma warning disable WFO5001 // WinForms のダークモードは .NET 9 では評価版の API
    public static bool Dark => Application.IsDarkModeEnabled;
#pragma warning restore WFO5001

    private static Color Pick(int light, int dark) => Color.FromArgb(unchecked((int)0xFF000000) | (Dark ? dark : light));

    /// <summary>画面の地。</summary>
    public static Color Window => Pick(0xF3F3F3, 0x202020);
    /// <summary>一覧などの面 (地より一段明るい)。</summary>
    public static Color Surface => Pick(0xFFFFFF, 0x2A2A2A);
    /// <summary>下の帯 (状態と実行ボタン)。</summary>
    public static Color Footer => Pick(0xE9E9E9, 0x1A1A1A);
    /// <summary>面の縁・区切り線。</summary>
    public static Color Border => Pick(0xD6D6D6, 0x3A3A3A);

    public static Color Text => Pick(0x1B1B1B, 0xFFFFFF);
    public static Color TextSecondary => Pick(0x5F5F5F, 0xC5C5C5);
    public static Color TextDisabled => Pick(0xA0A0A0, 0x6F6F6F);

    /// <summary>主役の色 (実行ボタン・進み具合・ドロップ中の枠)。</summary>
    public static Color Accent => Pick(0x005FB8, 0x60CDFF);
    public static Color AccentHover => Pick(0x1A6FC0, 0x5ABEEB);
    public static Color AccentPressed => Pick(0x337FC7, 0x54B0D8);
    /// <summary>主役の色の上に載せる文字。</summary>
    public static Color OnAccent => Pick(0xFFFFFF, 0x000000);

    /// <summary>ふつうのボタンの地・縁。</summary>
    public static Color ButtonFill => Pick(0xFBFBFB, 0x2D2D2D);
    public static Color ButtonFillHover => Pick(0xF0F0F0, 0x363636);
    public static Color ButtonFillPressed => Pick(0xE8E8E8, 0x272727);
    public static Color ButtonFillDisabled => Pick(0xF0F0F0, 0x262626);
    public static Color ButtonBorder => Pick(0xCFCFCF, 0x454545);

    /// <summary>入力欄の地。</summary>
    public static Color Field => Pick(0xFFFFFF, 0x2D2D2D);
    public static Color FieldDisabled => Pick(0xF3F3F3, 0x242424);

    public static Color Success => Pick(0x0F7B0F, 0x6CCB5F);
    public static Color Error => Pick(0xC42B1C, 0xFF99A4);

    public static Font Base { get; } = new("Yu Gothic UI", 9F);
    public static Font Bold { get; } = new("Yu Gothic UI", 9F, FontStyle.Bold);
    public static Font Title { get; } = new("Yu Gothic UI", 12F, FontStyle.Bold);

    /// <summary>角の丸い四角。</summary>
    public static GraphicsPath RoundedRect(RectangleF r, float radius)
    {
        var path = new GraphicsPath();
        float d = radius * 2;
        if (d <= 0 || d > r.Width || d > r.Height)
        {
            path.AddRectangle(r);
            return path;
        }
        path.AddArc(r.X, r.Y, d, d, 180, 90);
        path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }
}

/// <summary>アプリのアイコン (exe に埋め込んだ app.ico)。</summary>
internal static class AppIcon
{
    /// <summary>
    /// 一覧の行に置く、紙 1 枚の絵 (アイコンと同じ配色)。width x height の透明な画像の中央に描く。
    /// アイコンそのもの (紙 2 枚) を行に並べると細かすぎて見づらいので、行では 1 枚にする。
    /// </summary>
    public static Bitmap RenderPageGlyph(int width, int height, float scale)
    {
        var bitmap = new Bitmap(width, height);
        using var g = Graphics.FromImage(bitmap);
        int pw = (int)Math.Round(12 * scale), ph = (int)Math.Round(16 * scale);
        int fold = Math.Max(3, (int)Math.Round(4 * scale));
        int x = (width - pw) / 2, y = (height - ph) / 2;
        var outline = new[]
        {
            new Point(x, y), new Point(x + pw - fold, y), new Point(x + pw, y + fold),
            new Point(x + pw, y + ph), new Point(x, y + ph),
        };
        var edge = Color.FromArgb(0x73, 0x7D, 0x8C);
        using var paper = new SolidBrush(Color.White);
        using var red = new SolidBrush(Color.FromArgb(0xE5, 0x48, 0x4D));
        using var back = new SolidBrush(Color.FromArgb(0xDB, 0xE0, 0xE8));
        using var pen = new Pen(edge, Math.Max(1F, (float)Math.Round(scale)));
        g.FillPolygon(paper, outline);
        int bandTop = y + fold + Math.Max(1, (int)Math.Round(scale));
        g.FillRectangle(red, x + 1, bandTop, pw - 1, Math.Max(2, (int)Math.Round(3.5F * scale)));
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.FillPolygon(back, new[] { new Point(x + pw - fold, y), new Point(x + pw, y + fold), new Point(x + pw - fold, y + fold) });
        g.DrawLines(pen, new[] { new Point(x + pw - fold, y), new Point(x + pw - fold, y + fold), new Point(x + pw, y + fold) });
        g.DrawPolygon(pen, outline);
        return bitmap;
    }

    private static readonly Lazy<Icon?> Loaded = new(() =>
    {
        try
        {
            using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("PdfPageSplitter.app.ico");
            return stream == null ? null : new Icon(stream);
        }
        catch
        {
            return null;
        }
    });

    /// <summary>ウィンドウ用。読めなければ null (既定のアイコンのまま)。</summary>
    public static Icon? Full => Loaded.Value;

    /// <summary>px 四方の画像。ちょうどの大きさが無ければ、いちばん大きい版から縮める。</summary>
    public static Bitmap? Render(int px)
    {
        var full = Full;
        if (full == null || px <= 0) return null;
        using var exact = new Icon(full, px, px);
        var bitmap = exact.ToBitmap();
        if (bitmap.Width == px) return bitmap;
        bitmap.Dispose();

        using var large = new Icon(full, 256, 256);
        using var source = large.ToBitmap();
        var scaled = new Bitmap(px, px);
        using var g = Graphics.FromImage(scaled);
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        g.PixelOffsetMode = PixelOffsetMode.HighQuality;
        g.DrawImage(source, new Rectangle(0, 0, px, px));
        return scaled;
    }
}
