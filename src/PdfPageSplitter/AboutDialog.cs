using System.Diagnostics;
using System.Reflection;

namespace PdfPageSplitter;

/// <summary>
/// 「このアプリについて」。版・配布元・ライセンス (このアプリと、中に含むライブラリ) を見せる。
/// exe 1 つで配るので、ライセンスの表記は exe の中に持つ (LICENSE と THIRD-PARTY-NOTICES.txt を埋め込む)。
/// </summary>
internal sealed class AboutDialog : Form
{
    public const string Home = "https://github.com/keigoly/pdf-page-splitter";

    private bool _offscreen;

    private AboutDialog()
    {
        Text = "このアプリについて";
        Font = Theme.Base;
        BackColor = Theme.Window;
        ForeColor = Theme.Text;
        AutoScaleDimensions = new SizeF(96F, 96F);
        AutoScaleMode = AutoScaleMode.Dpi;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterParent;
        MinimizeBox = false;
        MaximizeBox = false;
        ShowInTaskbar = false;
        ClientSize = new Size(620, 460);
        Padding = new Padding(16);
        if (AppIcon.Full is { } icon) Icon = icon;

        var picture = new PictureBox { Size = new Size(48, 48), Margin = new Padding(0, 0, 12, 0), SizeMode = PictureBoxSizeMode.Zoom, Image = AppIcon.Render(48) };
        var title = new Label { Text = "PDF ページ分割  " + VersionText, AutoSize = true, Font = Theme.Title, Margin = new Padding(0, 2, 0, 2) };
        var link = new LinkLabel { Text = Home, AutoSize = true, Margin = new Padding(0), LinkColor = Theme.Accent, ActiveLinkColor = Theme.AccentPressed, LinkBehavior = LinkBehavior.HoverUnderline };
        link.LinkClicked += (_, _) =>
        {
            try { Process.Start(new ProcessStartInfo { FileName = Home, UseShellExecute = true }); }
            catch { /* ブラウザーを開けなくても、URL は読める */ }
        };
        var names = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Margin = new Padding(0) };
        names.Controls.Add(title);
        names.Controls.Add(link);
        var head = new FlowLayoutPanel { FlowDirection = FlowDirection.LeftToRight, WrapContents = false, AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Margin = new Padding(0, 0, 0, 12) };
        head.Controls.Add(picture);
        head.Controls.Add(names);

        var text = new TextBox
        {
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Vertical,
            BorderStyle = BorderStyle.None,
            Dock = DockStyle.Fill,
            BackColor = Theme.Surface,
            ForeColor = Theme.Text,
            Font = new Font("Consolas", 9F),
            TabStop = false,
            Text = Notices(),
        };
        var card = new CardPanel { Dock = DockStyle.Fill, Margin = new Padding(0, 0, 0, 12), Padding = new Padding(10, 8, 2, 8) };
        card.Controls.Add(text);

        var close = new RoundedButton { Text = "閉じる", Primary = true, DialogResult = DialogResult.Cancel, Margin = new Padding(0), Anchor = AnchorStyles.Right };

        var root = new TableLayoutPanel { ColumnCount = 1, RowCount = 3, Dock = DockStyle.Fill };
        root.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100F));
        root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        root.Controls.Add(head, 0, 0);
        root.Controls.Add(card, 0, 1);
        root.Controls.Add(close, 0, 2);
        Controls.Add(root);

        AcceptButton = close;
        CancelButton = close;
        ActiveControl = close;
    }

    protected override bool ShowWithoutActivation => _offscreen;

    public static string VersionText => Assembly.GetExecutingAssembly().GetName().Version?.ToString(3) ?? "";

    /// <summary>このアプリのライセンスと、含んでいるライブラリの表記 (exe に埋め込んだもの)。</summary>
    public static string Notices()
    {
        static string Read(string name)
        {
            using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(name);
            if (stream == null) return "";
            using var reader = new StreamReader(stream);
            return reader.ReadToEnd().Replace("\r\n", "\n").Replace("\n", "\r\n").Trim();
        }
        return "PDF ページ分割 (PdfPageSplitter) " + VersionText + "\r\n\r\n" + Read("PdfPageSplitter.LICENSE.txt")
            + "\r\n\r\n==============================================================================\r\n\r\n"
            + Read("PdfPageSplitter.THIRD-PARTY-NOTICES.txt") + "\r\n";
    }

    public static void Open(IWin32Window owner)
    {
        using var dialog = new AboutDialog();
        dialog.ShowDialog(owner);
    }

    /// <summary>開発用 (--screenshot-about): 画面の外に・前面に出さずに開いたものを返す。</summary>
    public static Form CreateOffscreen() => new AboutDialog
    {
        _offscreen = true,
        StartPosition = FormStartPosition.Manual,
        Location = new Point(-30000, -30000),
    };
}
