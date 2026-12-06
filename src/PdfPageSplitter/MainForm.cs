using System.Diagnostics;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using PdfPageSplitter.Core;

namespace PdfPageSplitter;

/// <summary>
/// 画面。PDF を並べて「分割する」を押すと、1 ページずつ別のファイルにする。
/// 分割そのものは Core の SplitJob.Run (ログ付き) に任せ、ここは並べる・進み具合を見せる・結果を見せるだけ。
/// 配色は Theme、部品 (角の丸いボタン・ドロップの案内・進み具合の線) は Controls.cs。
///
///   ┌ 一覧 (空のときはドロップの案内) ┐
///   │                                  │
///   └──────────────────┘
///   [PDF を追加…] [選んだ行を外す] [すべて外す]
///   保存先  (•) 元の PDF と同じ場所  ( ) 場所を指定 [........] [参照…]
///   [✓] 終わったら保存先のフォルダーを開く
///   ━━ 進み具合の線 ━━━━━━━━━━━━━━━━━━━
///   状態の文                    保存先を開く  [中止] [分割する]
/// </summary>
internal sealed class MainForm : Form
{
    private enum JobState { Waiting, Done, Failed }

    private sealed class Job
    {
        public required string FilePath { get; init; }
        public required ListViewItem Item { get; init; }
        public JobState State { get; set; } = JobState.Waiting;
        public string? OutputDirectory { get; set; }
    }

    private const int ColName = 0, ColPages = 1, ColStatus = 2;
    private const string StatusWaiting = "待機中";

    private readonly FileListView _list = new()
    {
        View = View.Details,
        FullRowSelect = true,
        HideSelection = false,
        ShowItemToolTips = true,
        HeaderStyle = ColumnHeaderStyle.Nonclickable,
        BorderStyle = BorderStyle.None,
        Dock = DockStyle.Fill,
        Visible = false,
    };
    private readonly DropZone _dropZone = new() { Dock = DockStyle.Fill };
    private readonly RoundedButton _btnAdd = new() { Text = "PDF を追加…" };
    private readonly RoundedButton _btnRemove = new() { Text = "選んだ行を外す" };
    private readonly RoundedButton _btnClear = new() { Text = "すべて外す" };
    private readonly RadioButton _rbSame = new() { Text = "元の PDF と同じ場所（「PDF の名前_pages」フォルダーを作ります）", AutoSize = true, Checked = true };
    private readonly RadioButton _rbCustom = new() { Text = "場所を指定:", AutoSize = true, Anchor = AnchorStyles.Left };
    private readonly FieldBox _outField = new() { Anchor = AnchorStyles.Left | AnchorStyles.Right, Margin = new Padding(3, 0, 0, 0), Active = false };
    private TextBox _txtOut => _outField.Inner;
    private readonly RoundedButton _btnBrowse = new() { Text = "参照…", Margin = new Padding(8, 0, 0, 0) };
    private readonly CheckBox _chkOpen = new() { Text = "終わったら保存先のフォルダーを開く", AutoSize = true, Checked = true, Margin = new Padding(3, 8, 3, 0) };
    private readonly LinkLabel _aboutLink = new() { Text = "このアプリについて", AutoSize = true, Anchor = AnchorStyles.Right | AnchorStyles.Bottom, Margin = new Padding(8, 8, 0, 0) };
    private readonly ThinProgress _progress = new() { Dock = DockStyle.Top, Height = 3 };
    private readonly Label _status = new() { Dock = DockStyle.Fill, AutoEllipsis = true, TextAlign = ContentAlignment.MiddleLeft };
    private readonly LinkLabel _openLink = new() { Text = "保存先を開く", AutoSize = true, Anchor = AnchorStyles.Right, Visible = false, Margin = new Padding(8, 0, 12, 0) };
    private readonly RoundedButton _btnCancel = new() { Text = "中止", Visible = false };
    private readonly RoundedButton _btnSplit = new() { Text = "分割する", Primary = true, Margin = new Padding(0) };

    private readonly List<Job> _jobs = new();
    private readonly bool _autoRun;
    private CancellationTokenSource? _cts;
    private bool _running;
    private bool _closeWhenFinished;
    private bool _offscreen;
    private string? _lastOutput;

    public MainForm(IEnumerable<string> initialFiles, bool autoRun, string? outputRoot)
    {
        _autoRun = autoRun;

        SuspendLayout();
        Text = "PDF ページ分割";
        Font = Theme.Base;
        BackColor = Theme.Window;
        ForeColor = Theme.Text;
        AutoScaleDimensions = new SizeF(96F, 96F);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(760, 540);
        MinimumSize = new Size(640, 460);
        StartPosition = FormStartPosition.CenterScreen;
        AllowDrop = true;
        if (AppIcon.Full is { } icon) Icon = icon;

        // ---- 一覧 (空のときはドロップの案内) ----
        _list.BackColor = Theme.Surface;
        _list.ForeColor = Theme.Text;
        _list.Columns.Add("PDF", 400);
        _list.Columns.Add("ページ数", 80, HorizontalAlignment.Right);
        _list.Columns.Add("状態", 230);
        // 行の左の絵 (紙 1 枚)。絵の高さが行の高さを決めるので、少し余白を持たせて読みやすくする
        float dpi = DeviceDpi / 96F;
        var images = new ImageList { ImageSize = new Size((int)(20 * dpi), (int)(26 * dpi)), ColorDepth = ColorDepth.Depth32Bit };
        images.Images.Add(AppIcon.RenderPageGlyph(images.ImageSize.Width, images.ImageSize.Height, dpi));
        _list.SmallImageList = images;

        var card = new CardPanel { Dock = DockStyle.Fill, Margin = new Padding(0, 0, 0, 10) };
        card.Controls.Add(_list);
        card.Controls.Add(_dropZone);

        var listButtons = NewFlow();
        listButtons.Controls.AddRange(new Control[] { _btnAdd, _btnRemove, _btnClear });

        // ---- 保存先 ----
        var output = new TableLayoutPanel
        {
            ColumnCount = 3,
            RowCount = 3,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
            Margin = new Padding(0, 14, 0, 0),
        };
        output.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        output.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        output.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        var outputTitle = new Label { Text = "保存先", AutoSize = true, Font = Theme.Bold, Margin = new Padding(0, 0, 0, 4) };
        output.Controls.Add(outputTitle, 0, 0);
        output.SetColumnSpan(outputTitle, 3);
        output.Controls.Add(_rbSame, 0, 1);
        output.SetColumnSpan(_rbSame, 3);
        output.Controls.Add(_rbCustom, 0, 2);
        output.Controls.Add(_outField, 1, 2);
        output.Controls.Add(_btnBrowse, 2, 2);

        var content = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 4,
            Padding = new Padding(16, 16, 16, 14),
        };
        content.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        content.RowStyles.Add(new RowStyle(SizeType.Percent, 100F));     // 一覧
        content.RowStyles.Add(new RowStyle(SizeType.AutoSize));          // 追加・外す
        content.RowStyles.Add(new RowStyle(SizeType.AutoSize));          // 保存先
        content.RowStyles.Add(new RowStyle(SizeType.AutoSize));          // 終わったら開く
        content.Controls.Add(card, 0, 0);
        content.Controls.Add(listButtons, 0, 1);
        content.Controls.Add(output, 0, 2);
        _aboutLink.LinkColor = Theme.TextSecondary;
        _aboutLink.ActiveLinkColor = Theme.Accent;
        _aboutLink.LinkBehavior = LinkBehavior.HoverUnderline;
        var lastRow = new TableLayoutPanel
        {
            ColumnCount = 2,
            RowCount = 1,
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
            Margin = new Padding(0),
        };
        lastRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        lastRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        lastRow.Controls.Add(_chkOpen, 0, 0);
        lastRow.Controls.Add(_aboutLink, 1, 0);
        content.Controls.Add(lastRow, 0, 3);

        // ---- 下の帯 (進み具合の線・状態・実行) ----
        _status.ForeColor = Theme.TextSecondary;
        _openLink.LinkColor = Theme.Accent;
        _openLink.ActiveLinkColor = Theme.AccentPressed;
        _openLink.LinkBehavior = LinkBehavior.HoverUnderline;
        var actions = NewFlow();
        actions.Anchor = AnchorStyles.Right;
        actions.Controls.AddRange(new Control[] { _btnCancel, _btnSplit });
        var footerRow = new TableLayoutPanel
        {
            ColumnCount = 3,
            RowCount = 1,
            Dock = DockStyle.Fill,
            Padding = new Padding(16, 0, 16, 0),
        };
        footerRow.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100F));
        footerRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        footerRow.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        footerRow.RowStyles.Add(new RowStyle(SizeType.Percent, 100F));
        footerRow.Controls.Add(_status, 0, 0);
        footerRow.Controls.Add(_openLink, 1, 0);
        footerRow.Controls.Add(actions, 2, 0);
        var footer = new Panel { Dock = DockStyle.Bottom, Height = 58, BackColor = Theme.Footer };
        footer.Controls.Add(footerRow);
        footer.Controls.Add(_progress);

        Controls.Add(content);
        Controls.Add(footer);
        AcceptButton = _btnSplit;
        ResumeLayout(false);
        PerformLayout();

        _dropZone.Click += (_, _) => { if (!_running) ChooseFiles(); };
        _btnAdd.Click += (_, _) => ChooseFiles();
        _btnRemove.Click += (_, _) => RemoveSelected();
        _btnClear.Click += (_, _) => ClearAll();
        _btnBrowse.Click += (_, _) => ChooseFolder();
        _aboutLink.LinkClicked += (_, _) => AboutDialog.Open(this);
        _btnSplit.Click += async (_, _) => await RunSplitAsync();
        _btnCancel.Click += (_, _) => _cts?.Cancel();
        _openLink.LinkClicked += (_, _) => { if (_lastOutput != null) OpenFolder(_lastOutput); };
        _rbCustom.CheckedChanged += (_, _) => UpdateButtons();
        _list.SelectedIndexChanged += (_, _) => UpdateButtons();
        _list.Resize += (_, _) => FitColumns();
        _list.KeyDown += (_, e) => { if (e.KeyCode == Keys.Delete && !_running) RemoveSelected(); };
        _list.DoubleClick += (_, _) =>
        {
            if (_list.SelectedItems.Count == 1 && _list.SelectedItems[0].Tag is Job { State: JobState.Done, OutputDirectory: { } dir })
                OpenFolder(dir);
        };
        DragEnter += (_, e) =>
        {
            bool accept = !_running && e.Data != null && e.Data.GetDataPresent(DataFormats.FileDrop);
            e.Effect = accept ? DragDropEffects.Copy : DragDropEffects.None;
            _dropZone.Highlighted = accept;
        };
        DragLeave += (_, _) => _dropZone.Highlighted = false;
        DragDrop += (_, e) =>
        {
            _dropZone.Highlighted = false;
            if (!_running && e.Data?.GetData(DataFormats.FileDrop) is string[] paths)
                AddPaths(paths);
        };
        FormClosing += OnFormClosing;
        Shown += async (_, _) =>
        {
            FitColumns();
            if (_autoRun && _jobs.Count > 0)
                await RunSplitAsync();
        };

        if (!string.IsNullOrWhiteSpace(outputRoot))
        {
            _rbCustom.Checked = true;
            _txtOut.Text = outputRoot;
        }
        AddPaths(initialFiles);
        UpdateButtons();
    }

    protected override bool ShowWithoutActivation => _offscreen;

    private static FlowLayoutPanel NewFlow() => new()
    {
        FlowDirection = FlowDirection.LeftToRight,
        WrapContents = false,
        AutoSize = true,
        AutoSizeMode = AutoSizeMode.GrowAndShrink,
        Margin = new Padding(0),
    };

    /// <summary>「ページ数」「状態」の幅は固定し、残りを PDF の名前に使う。</summary>
    private void FitColumns()
    {
        if (_list.Columns.Count < 3 || _list.ClientSize.Width <= 0) return;
        float scale = DeviceDpi / 96F;
        int pages = (int)(84 * scale), status = (int)(250 * scale);
        int name = Math.Max((int)(160 * scale), _list.ClientSize.Width - pages - status);   // 3 列でちょうど幅いっぱい
        _list.Columns[ColName].Width = name;
        _list.Columns[ColPages].Width = pages;
        _list.Columns[ColStatus].Width = status;
    }

    private void ChooseFiles()
    {
        using var dialog = new OpenFileDialog
        {
            Title = "分割する PDF を選ぶ",
            Filter = "PDF ファイル (*.pdf)|*.pdf",
            Multiselect = true,
        };
        if (dialog.ShowDialog(this) == DialogResult.OK)
            AddPaths(dialog.FileNames);
    }

    private void ChooseFolder()
    {
        using var dialog = new FolderBrowserDialog
        {
            Description = "分割した PDF の保存先",
            UseDescriptionForTitle = true,
            SelectedPath = Directory.Exists(_txtOut.Text) ? _txtOut.Text : "",
        };
        if (dialog.ShowDialog(this) == DialogResult.OK)
            _txtOut.Text = dialog.SelectedPath;
    }

    /// <summary>PDF を一覧に足す。フォルダーを渡されたら、その直下の PDF を足す。同じ PDF は 2 回足さない。</summary>
    private void AddPaths(IEnumerable<string> paths)
    {
        int notPdf = 0, added = 0;
        _list.BeginUpdate();
        foreach (var raw in paths)
        {
            IEnumerable<string> candidates;
            if (Directory.Exists(raw))
            {
                try { candidates = Directory.GetFiles(raw, "*.pdf").OrderBy(p => p, StringComparer.OrdinalIgnoreCase).ToArray(); }
                catch { candidates = Array.Empty<string>(); }
            }
            else
            {
                candidates = new[] { raw };
            }

            foreach (var candidate in candidates)
            {
                if (!candidate.EndsWith(".pdf", StringComparison.OrdinalIgnoreCase)) { notPdf++; continue; }
                string full;
                try { full = Path.GetFullPath(candidate); }
                catch { notPdf++; continue; }
                if (_jobs.Any(j => string.Equals(j.FilePath, full, StringComparison.OrdinalIgnoreCase))) continue;

                var item = new ListViewItem(new[] { Path.GetFileName(full), "…", StatusWaiting })
                {
                    ToolTipText = full,
                    ImageIndex = 0,
                    UseItemStyleForSubItems = false,
                };
                item.SubItems[ColPages].ForeColor = Theme.TextSecondary;
                item.SubItems[ColStatus].ForeColor = Theme.TextSecondary;
                var job = new Job { FilePath = full, Item = item };
                item.Tag = job;
                _jobs.Add(job);
                _list.Items.Add(item);
                added++;
                CountPagesAsync(job);
            }
        }
        _list.EndUpdate();
        if (notPdf > 0)
            SetStatus($"PDF ではない {notPdf} 件は追加しませんでした。");
        else if (added > 0)
            SetStatus($"{_jobs.Count} 件の PDF を分割できます。");
        UpdateButtons();
    }

    private async void CountPagesAsync(Job job)
    {
        string text;
        string? problem = null;
        try
        {
            int pages = await Task.Run(() => PdfSplitter.GetPageCount(job.FilePath));
            text = pages.ToString();
        }
        catch (PdfPasswordRequiredException) { text = "要パスワード"; }
        catch (Exception ex) { text = "不明"; problem = ex.Message; }

        if (IsDisposed || job.Item.ListView == null) return;
        if (job.State != JobState.Waiting || job.Item.SubItems[ColStatus].Text != StatusWaiting) return;   // もう分割が始まっている
        job.Item.SubItems[ColPages].Text = text;
        if (problem != null)
        {
            // 開けない PDF は、分割を押す前に分かるようにしておく
            SetJobStatus(job, problem, Theme.Error);
            job.Item.ToolTipText = job.FilePath + "\n" + problem;
        }
    }

    private void RemoveSelected()
    {
        foreach (ListViewItem item in _list.SelectedItems.Cast<ListViewItem>().ToList())
        {
            if (item.Tag is Job job) _jobs.Remove(job);
            _list.Items.Remove(item);
        }
        if (_jobs.Count == 0) ClearAll();
        UpdateButtons();
    }

    private void ClearAll()
    {
        _jobs.Clear();
        _list.Items.Clear();
        _lastOutput = null;
        SetStatus("");
        UpdateButtons();
    }

    private static void SetJobStatus(Job job, string text, Color color)
    {
        job.Item.SubItems[ColStatus].Text = text;
        job.Item.SubItems[ColStatus].ForeColor = color;
    }

    private async Task RunSplitAsync()
    {
        if (_running) return;
        var targets = _jobs.Where(j => j.State != JobState.Done).ToList();
        if (targets.Count == 0) return;

        string? outputRoot = null;
        if (_rbCustom.Checked)
        {
            outputRoot = _txtOut.Text.Trim();
            if (outputRoot.Length == 0)
            {
                MessageBox.Show(this, "保存先のフォルダーを指定してください。", Text, MessageBoxButtons.OK, MessageBoxIcon.Information);
                return;
            }
        }

        _running = true;
        _cts = new CancellationTokenSource();
        var token = _cts.Token;
        UpdateButtons();

        var requestId = SplitJob.NewRequestId();
        int done = 0, failed = 0, pagesTotal = 0;
        bool canceled = false;

        for (int index = 0; index < targets.Count && !canceled; index++)
        {
            var job = targets[index];
            var name = Path.GetFileName(job.FilePath);
            string? password = null;
            SetJobStatus(job, "分割中…", Theme.Accent);
            job.Item.EnsureVisible();
            _progress.Value = 0;

            while (true)
            {
                try
                {
                    int position = index + 1;
                    var progress = new Progress<SplitProgress>(p =>
                    {
                        if (!_running) return;   // 終わった後に届いた分は捨てる
                        _progress.Maximum = p.Total;
                        _progress.Value = Math.Min(p.Done, p.Total);
                        SetStatus($"({position}/{targets.Count}) {name}: {p.Done} / {p.Total} ページ");
                    });
                    var options = new SplitOptions { OutputRoot = outputRoot, Password = password };
                    var result = await Task.Run(() => SplitJob.Run(requestId, job.FilePath, options, progress, token));

                    job.State = JobState.Done;
                    job.OutputDirectory = result.OutputDirectory;
                    job.Item.SubItems[ColPages].Text = result.PageCount.ToString();
                    SetJobStatus(job, "完了 → " + Path.GetFileName(result.OutputDirectory), Theme.Success);
                    job.Item.ToolTipText = job.FilePath + "\n保存先: " + result.OutputDirectory + "\n（ダブルクリックで開きます）";
                    done++;
                    pagesTotal += result.PageCount;
                    break;
                }
                catch (PdfPasswordRequiredException ex)
                {
                    var entered = PasswordDialog.Ask(this, name, ex.WrongPassword);
                    if (entered == null)
                    {
                        MarkFailed(job, "飛ばしました（パスワード未入力）");
                        failed++;
                        break;
                    }
                    password = entered;
                }
                catch (OperationCanceledException)
                {
                    SetJobStatus(job, "中止しました", Theme.TextSecondary);
                    canceled = true;
                    break;
                }
                catch (Exception ex)
                {
                    MarkFailed(job, "失敗: " + ex.Message);
                    failed++;
                    break;
                }
            }
        }

        _running = false;
        _cts.Dispose();
        _cts = null;
        _progress.Value = 0;

        var summary = canceled
            ? $"中止しました。完了 {done} 件。"
            : $"{done} 件を分割しました（合計 {pagesTotal} ページ）。";
        if (failed > 0) summary += $" {failed} 件は分割できませんでした。";
        SetStatus(summary);

        // 1 件ならそのフォルダー、複数なら出力フォルダーが並んでいる場所を「保存先」とする
        var finished = targets.Where(j => j.State == JobState.Done && j.OutputDirectory != null).ToList();
        if (finished.Count > 0)
        {
            _lastOutput = finished.Count == 1
                ? finished[0].OutputDirectory!
                : Path.GetDirectoryName(finished[0].OutputDirectory!) ?? finished[0].OutputDirectory!;
        }
        UpdateButtons();

        if (_closeWhenFinished)
        {
            Close();
            return;
        }
        if (_chkOpen.Checked && finished.Count > 0 && _lastOutput != null)
            OpenFolder(_lastOutput);
    }

    private void MarkFailed(Job job, string status)
    {
        job.State = JobState.Failed;
        SetJobStatus(job, status, Theme.Error);
        job.Item.ToolTipText = job.FilePath + "\n" + status;   // 状態の欄に収まらない理由は、行に乗せたときに全文を見せる
    }

    private void OpenFolder(string dir)
    {
        try
        {
            Process.Start(new ProcessStartInfo { FileName = dir, UseShellExecute = true });
        }
        catch (Exception ex)
        {
            SetStatus("フォルダーを開けませんでした: " + ex.Message);
        }
    }

    private void SetStatus(string text) => _status.Text = text;

    private void UpdateButtons()
    {
        bool idle = !_running;
        bool any = _jobs.Count > 0;
        _dropZone.Visible = !any;
        _list.Visible = any;
        _btnAdd.Enabled = idle;
        _btnRemove.Enabled = idle && _list.SelectedItems.Count > 0;
        _btnClear.Enabled = idle && any;
        _rbSame.Enabled = idle;
        _rbCustom.Enabled = idle;
        _outField.Active = idle && _rbCustom.Checked;
        _btnBrowse.Enabled = idle && _rbCustom.Checked;
        _chkOpen.Enabled = idle;
        _btnSplit.Enabled = idle && _jobs.Any(j => j.State != JobState.Done);
        _btnCancel.Visible = _running;
        _openLink.Visible = idle && _lastOutput != null;
    }

    private void OnFormClosing(object? sender, FormClosingEventArgs e)
    {
        if (!_running) return;
        var answer = MessageBox.Show(this, "分割の途中です。中止して閉じますか？", Text,
            MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2);
        e.Cancel = true;   // 進行中の 1 件が止まってから閉じる (書きかけを残さないため)
        if (answer == DialogResult.Yes)
        {
            _closeWhenFinished = true;
            _cts?.Cancel();
        }
    }

    // ---- ここから開発用 (--screenshot) ----

    /// <summary>分割の途中か (--screenshot が終わりを待つのに使う)。</summary>
    public bool IsBusy => _running;

    /// <summary>終わった後にフォルダーを開かないようにする。</summary>
    public void DisableOpenFolder() => _chkOpen.Checked = false;

    /// <summary>利用者の邪魔をしないよう、画面の外に・前面に出さず・タスクバーにも出さずに開く。Show の前に呼ぶ。</summary>
    public void ShowOffscreen()
    {
        _offscreen = true;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        Location = new Point(-30000, -30000);
    }

    /// <summary>
    /// 画面を PNG に保存する。利用者のデスクトップ上なら PrintWindow (テーマ込みの実際の見た目)、
    /// SSH の先 (session 0) では DrawToBitmap (テーマなしの見た目・配置の確認用)。
    /// </summary>
    public void SaveScreenshot(string path) => SaveScreenshot(this, path);

    public static void SaveScreenshot(Form form, string path)
    {
        using var bitmap = CaptureWindow(form);
        bitmap.Save(path, ImageFormat.Png);
    }

    private static Bitmap CaptureWindow(Form form)
    {
        if (Process.GetCurrentProcess().SessionId != 0)
        {
            // 画面の外に開いた窓には WM_PAINT が来ず、部品の描画は PrintWindow の中で起きる。最初の 1 回は、部品が描き終わる前の
            // 白い部分が混じることがある (2026-12-06 に実測: 1 回目は 15 回中 3 回・2 回目以降は 30 回中 0 回) ので、
            // 続けて 2 回同じ絵になるまで撮り直す。
            Bitmap? previous = null;
            for (int attempt = 0; attempt < 6; attempt++)
            {
                var current = Print(form);
                if (current == null) break;
                if (previous != null && SamePixels(previous, current))
                {
                    previous.Dispose();
                    return current;
                }
                previous?.Dispose();
                previous = current;
                for (int i = 0; i < 5; i++) { Application.DoEvents(); Thread.Sleep(20); }
            }
            if (previous != null) return previous;
        }
        var drawn = new Bitmap(form.Width, form.Height);
        form.DrawToBitmap(drawn, new Rectangle(0, 0, form.Width, form.Height));
        return drawn;
    }

    private static Bitmap? Print(Form form)
    {
        var bitmap = new Bitmap(form.Width, form.Height, PixelFormat.Format32bppArgb);
        bool printed;
        using (var g = Graphics.FromImage(bitmap))
        {
            var hdc = g.GetHdc();
            try { printed = PrintWindow(form.Handle, hdc, 2 /* PW_RENDERFULLCONTENT */); }
            finally { g.ReleaseHdc(hdc); }
        }
        if (printed) return bitmap;
        bitmap.Dispose();
        return null;
    }

    private static bool SamePixels(Bitmap a, Bitmap b)
    {
        if (a.Size != b.Size) return false;
        var area = new Rectangle(0, 0, a.Width, a.Height);
        var da = a.LockBits(area, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        var db = b.LockBits(area, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        try
        {
            int length = Math.Abs(da.Stride) * da.Height;
            var ba = new byte[length];
            var bb = new byte[length];
            System.Runtime.InteropServices.Marshal.Copy(da.Scan0, ba, 0, length);
            System.Runtime.InteropServices.Marshal.Copy(db.Scan0, bb, 0, length);
            return ba.AsSpan().SequenceEqual(bb);
        }
        finally
        {
            a.UnlockBits(da);
            b.UnlockBits(db);
        }
    }

    [DllImport("user32.dll")]
    private static extern bool PrintWindow(IntPtr hwnd, IntPtr hdc, uint flags);
}
