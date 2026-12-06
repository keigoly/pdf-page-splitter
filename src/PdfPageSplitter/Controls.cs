using System.ComponentModel;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;

namespace PdfPageSplitter;

/// <summary>
/// 角の丸いボタン。Primary = 主役の色で塗る (画面に 1 つだけ)。
/// 標準の Button を継がない: ダークモードでは WinForms が Button を OS の描画に切り替え、自前の描画が呼ばれなくなる
/// (2026-12-06 に実測)。Control から作り、IButtonControl で Enter・Esc・DialogResult の扱いを標準のボタンに合わせる。
/// </summary>
internal sealed class RoundedButton : Control, IButtonControl
{
    private bool _hover, _pressed;

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]   // デザイナーは使わない (WFO1000)
    public bool Primary { get; init; }

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]
    public DialogResult DialogResult { get; set; }

    public RoundedButton()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
                 | ControlStyles.ResizeRedraw | ControlStyles.Selectable | ControlStyles.StandardClick, true);
        SetStyle(ControlStyles.StandardDoubleClick, false);
        AutoSize = true;
        TabStop = true;
        Font = Theme.Base;
        Margin = new Padding(0, 0, 8, 0);
        AccessibleRole = AccessibleRole.PushButton;
    }

    public void NotifyDefault(bool value) { }

    public void PerformClick()
    {
        if (Enabled && Visible) OnClick(EventArgs.Empty);
    }

    protected override void OnClick(EventArgs e)
    {
        if (DialogResult != DialogResult.None && FindForm() is { } form)
            form.DialogResult = DialogResult;
        base.OnClick(e);
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Space)   // Enter は Form が IButtonControl として扱う
        {
            PerformClick();
            e.Handled = true;
        }
        base.OnKeyDown(e);
    }

    private float Dpi => DeviceDpi / 96F;

    public override Size GetPreferredSize(Size proposedSize)
    {
        var text = TextRenderer.MeasureText(Text, Font, Size.Empty, TextFormatFlags.SingleLine | TextFormatFlags.NoPadding);
        int width = Math.Max(text.Width + (int)(32 * Dpi), (int)((Primary ? 120 : 88) * Dpi));
        return new Size(width, (int)(32 * Dpi));
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; _pressed = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { if (e.Button == MouseButtons.Left) { _pressed = true; Focus(); } Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { _pressed = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { _hover = false; _pressed = false; Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
    protected override void OnTextChanged(EventArgs e) { base.OnTextChanged(e); Parent?.PerformLayout(); Invalidate(); }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.Clear(Parent?.BackColor ?? Theme.Window);
        g.SmoothingMode = SmoothingMode.AntiAlias;

        Color fill, border, text;
        if (!Enabled)
        {
            fill = Theme.ButtonFillDisabled;
            border = Theme.ButtonFillDisabled;
            text = Theme.TextDisabled;
        }
        else if (Primary)
        {
            fill = _pressed ? Theme.AccentPressed : _hover ? Theme.AccentHover : Theme.Accent;
            border = fill;
            text = Theme.OnAccent;
        }
        else
        {
            fill = _pressed ? Theme.ButtonFillPressed : _hover ? Theme.ButtonFillHover : Theme.ButtonFill;
            border = Theme.ButtonBorder;
            text = Theme.Text;
        }

        var rect = new RectangleF(0.5F, 0.5F, Width - 1, Height - 1);
        using (var path = Theme.RoundedRect(rect, 4 * Dpi))
        {
            using var brush = new SolidBrush(fill);
            g.FillPath(brush, path);
            using var pen = new Pen(border);
            g.DrawPath(pen, path);
        }
        if (Focused && ShowFocusCues)
        {
            var ring = RectangleF.Inflate(rect, -2.5F * Dpi, -2.5F * Dpi);
            using var path = Theme.RoundedRect(ring, 2.5F * Dpi);
            using var pen = new Pen(Primary ? Theme.OnAccent : Theme.Text) { DashStyle = DashStyle.Dot };
            g.DrawPath(pen, path);
        }

        TextRenderer.DrawText(g, Text, Font, ClientRectangle, text,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine);
    }
}

/// <summary>細い進み具合の線。動いていない間は区切り線に見える。</summary>
internal sealed class ThinProgress : Control
{
    private int _value, _maximum = 1;

    public ThinProgress()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
                 | ControlStyles.ResizeRedraw, true);
        TabStop = false;
    }

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]   // デザイナーは使わない (WFO1000)
    public int Maximum { get => _maximum; set { _maximum = Math.Max(1, value); Invalidate(); } }
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]   // デザイナーは使わない (WFO1000)
    public int Value { get => _value; set { _value = Math.Clamp(value, 0, _maximum); Invalidate(); } }

    protected override void OnPaint(PaintEventArgs e)
    {
        // 動いていない間は 1px の区切り線だけ。動いている間は全体の高さで進み具合を塗る
        e.Graphics.Clear(Parent?.BackColor ?? Theme.Footer);
        using var line = new SolidBrush(Theme.Border);
        e.Graphics.FillRectangle(line, 0, 0, Width, 1);
        if (_value <= 0) return;
        using var brush = new SolidBrush(Theme.Accent);
        e.Graphics.FillRectangle(brush, 0, 0, (int)((long)Width * _value / _maximum), Height);
    }
}

/// <summary>
/// 縁を自分で描く入力欄。標準の TextBox の縁は色を変えられず、ダークでは白く強く出るため、
/// 縁なしの TextBox をこの面の中に置く。Active = false で「使えない」見た目にする
/// (面ごと Enabled = false にすると中の TextBox が OS の色で描かれるので、ReadOnly で代える)。
/// </summary>
internal sealed class FieldBox : Panel
{
    private bool _active = true;

    public TextBox Inner { get; } = new() { BorderStyle = BorderStyle.None, Dock = DockStyle.Fill, Font = Theme.Base };

    public FieldBox()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
                 | ControlStyles.ResizeRedraw, true);
        Height = 32;
        int vertical = Math.Max(2, (32 - Inner.PreferredHeight) / 2);
        Padding = new Padding(9, vertical, 9, vertical);
        Cursor = Cursors.IBeam;
        Controls.Add(Inner);
        Inner.GotFocus += (_, _) => Invalidate();
        Inner.LostFocus += (_, _) => Invalidate();
        Click += (_, _) => { if (_active) Inner.Focus(); };
        Apply();
    }

    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]   // デザイナーは使わない (WFO1000)
    public bool Active
    {
        get => _active;
        set { if (_active != value) { _active = value; Apply(); } }
    }

    private void Apply()
    {
        Inner.ReadOnly = !_active;
        Inner.TabStop = _active;
        Inner.BackColor = BackColor = _active ? Theme.Field : Theme.FieldDisabled;
        Inner.ForeColor = _active ? Theme.Text : Theme.TextDisabled;
        Cursor = Inner.Cursor = _active ? Cursors.IBeam : Cursors.Default;
        Invalidate();
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        float scale = DeviceDpi / 96F;
        g.Clear(Parent?.BackColor ?? Theme.Window);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        bool focused = _active && Inner.Focused;
        using var path = Theme.RoundedRect(new RectangleF(0.5F, 0.5F, Width - 1, Height - 1), 4 * scale);
        using var fill = new SolidBrush(BackColor);
        g.FillPath(fill, path);
        using var pen = new Pen(focused ? Theme.Accent : _active ? Theme.ButtonBorder : Theme.Border);
        g.DrawPath(pen, path);
    }
}

/// <summary>縁のある面。中に一覧かドロップの案内を入れる。</summary>
internal sealed class CardPanel : Panel
{
    public CardPanel()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
                 | ControlStyles.ResizeRedraw, true);
        Padding = new Padding(1);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        e.Graphics.Clear(Theme.Surface);
        using var pen = new Pen(Theme.Border);
        e.Graphics.DrawRectangle(pen, 0, 0, Width - 1, Height - 1);
    }
}

/// <summary>PDF がまだ無いときの案内。ここへドロップするか、クリックして選ぶ。</summary>
internal sealed class DropZone : Control
{
    private bool _hover, _dragOver;
    private Bitmap? _icon;
    private int _iconSize;

    public DropZone()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer
                 | ControlStyles.ResizeRedraw | ControlStyles.Selectable, true);
        Cursor = Cursors.Hand;
        TabStop = true;
        AccessibleRole = AccessibleRole.PushButton;
        AccessibleName = "PDF を選ぶ";
    }

    /// <summary>PDF を持ったカーソルが上にある間、枠を主役の色にする。</summary>
    [DesignerSerializationVisibility(DesignerSerializationVisibility.Hidden)]   // デザイナーは使わない (WFO1000)
    public bool Highlighted
    {
        get => _dragOver;
        set { if (_dragOver != value) { _dragOver = value; Invalidate(); } }
    }

    protected override void OnMouseEnter(EventArgs e) { _hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { _hover = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
    protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode is Keys.Enter or Keys.Space)
        {
            OnClick(EventArgs.Empty);
            e.Handled = true;
        }
        base.OnKeyDown(e);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        float scale = DeviceDpi / 96F;
        g.Clear(Theme.Surface);
        g.SmoothingMode = SmoothingMode.AntiAlias;

        bool active = _dragOver || _hover || (Focused && ShowFocusCues);
        var frame = RectangleF.Inflate(new RectangleF(0, 0, Width - 1, Height - 1), -14 * scale, -14 * scale);
        using (var path = Theme.RoundedRect(frame, 8 * scale))
        {
            if (_dragOver)
            {
                using var tint = new SolidBrush(Color.FromArgb(28, Theme.Accent));
                g.FillPath(tint, path);
            }
            using var pen = new Pen(active ? Theme.Accent : Theme.Border, (_dragOver ? 2F : 1.4F) * scale)
            {
                DashStyle = DashStyle.Custom,
                DashPattern = new[] { 5F, 4F },
            };
            g.DrawPath(pen, path);
        }

        int iconSize = (int)(56 * scale);
        if (_icon == null || _iconSize != iconSize)
        {
            _icon?.Dispose();
            _icon = AppIcon.Render(iconSize);
            _iconSize = iconSize;
        }

        const string title = "ここに PDF をドラッグ＆ドロップ";
        const string sub = "または、ここをクリックして選ぶ（複数選べます）";
        var flags = TextFormatFlags.HorizontalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPadding;
        int titleHeight = TextRenderer.MeasureText(title, Theme.Title).Height;
        int subHeight = TextRenderer.MeasureText(sub, Theme.Base).Height;
        int gapIcon = (int)(14 * scale), gapText = (int)(6 * scale);
        int total = (_icon != null ? iconSize + gapIcon : 0) + titleHeight + gapText + subHeight;
        int y = Math.Max((int)(20 * scale), (Height - total) / 2);

        if (_icon != null)
        {
            g.DrawImageUnscaled(_icon, (Width - iconSize) / 2, y);
            y += iconSize + gapIcon;
        }
        TextRenderer.DrawText(g, title, Theme.Title, new Rectangle(0, y, Width, titleHeight), Theme.Text, flags);
        y += titleHeight + gapText;
        TextRenderer.DrawText(g, sub, Theme.Base, new Rectangle(0, y, Width, subHeight), Theme.TextSecondary, flags);
    }

    protected override void Dispose(bool disposing)
    {
        if (disposing) _icon?.Dispose();
        base.Dispose(disposing);
    }
}

/// <summary>ちらつかない一覧。ライトのときはエクスプローラーと同じ見た目 (選んだ行・乗せた行) にする。</summary>
internal sealed class FileListView : ListView
{
    public FileListView()
    {
        DoubleBuffered = true;
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        if (!Theme.Dark)   // ダークのときは WinForms が暗い見た目を当てるので触らない
            SetWindowTheme(Handle, "Explorer", null);
    }

    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)]
    private static extern int SetWindowTheme(IntPtr hwnd, string? appName, string? idList);
}
