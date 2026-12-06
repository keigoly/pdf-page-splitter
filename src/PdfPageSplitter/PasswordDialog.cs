namespace PdfPageSplitter;

/// <summary>パスワード付きの PDF を開くときの入力欄。</summary>
internal sealed class PasswordDialog : Form
{
    private readonly FieldBox _field = new() { Width = 380, Margin = new Padding(0, 12, 0, 16) };

    private PasswordDialog(string fileName, bool wrongPassword)
    {
        _field.Inner.UseSystemPasswordChar = true;
        Text = "パスワードの入力";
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
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        Padding = new Padding(16);

        var message = new Label
        {
            AutoSize = true,
            MaximumSize = new Size(380, 0),
            Margin = new Padding(0),
            ForeColor = wrongPassword ? Theme.Error : Theme.Text,
            Text = wrongPassword ? "パスワードが違います。もう一度入力してください。" : "この PDF を開くにはパスワードが必要です。",
        };
        var file = new Label
        {
            AutoSize = true,
            MaximumSize = new Size(380, 0),
            Margin = new Padding(0, 6, 0, 0),
            ForeColor = Theme.TextSecondary,
            Text = fileName,
        };
        var ok = new RoundedButton { Text = "OK", Primary = true, DialogResult = DialogResult.OK, Margin = new Padding(8, 0, 0, 0) };
        var skip = new RoundedButton { Text = "この PDF を飛ばす", DialogResult = DialogResult.Cancel, Margin = new Padding(0) };
        var buttons = new FlowLayoutPanel
        {
            FlowDirection = FlowDirection.RightToLeft,
            WrapContents = false,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
            Margin = new Padding(0),
        };
        buttons.Controls.Add(ok);
        buttons.Controls.Add(skip);

        var root = new TableLayoutPanel
        {
            ColumnCount = 1,
            RowCount = 4,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
        };
        root.Controls.Add(message, 0, 0);
        root.Controls.Add(file, 0, 1);
        root.Controls.Add(_field, 0, 2);
        root.Controls.Add(buttons, 0, 3);
        Controls.Add(root);

        AcceptButton = ok;
        CancelButton = skip;
        ActiveControl = _field.Inner;
    }

    private bool _offscreen;

    protected override bool ShowWithoutActivation => _offscreen;

    /// <summary>開発用 (--screenshot-password): 画面の外に・前面に出さずに開いた入力欄を返す。</summary>
    public static Form CreateOffscreen(string fileName, bool wrongPassword) => new PasswordDialog(fileName, wrongPassword)
    {
        _offscreen = true,
        StartPosition = FormStartPosition.Manual,
        Location = new Point(-30000, -30000),
    };

    /// <summary>入力されたパスワード。飛ばすときは null。</summary>
    public static string? Ask(IWin32Window owner, string fileName, bool wrongPassword)
    {
        using var dialog = new PasswordDialog(fileName, wrongPassword);
        return dialog.ShowDialog(owner) == DialogResult.OK ? dialog._field.Inner.Text : null;
    }
}
