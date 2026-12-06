using System.Diagnostics;
using System.Text.Encodings.Web;
using System.Text.Json;
using PdfPageSplitter.Core;

namespace PdfPageSplitter;

/// <summary>
/// 起動の仕方:
///   PdfPageSplitter.exe [PDF...]                  画面を開く (PDF を渡すと一覧に並んだ状態で開く)
///   PdfPageSplitter.exe --run PDF...              画面を開いてすぐ分割を始める (右クリックの「送る」用)
///   PdfPageSplitter.exe --cli [--out フォルダー] [--password パスワード] [--report 結果.json] PDF...
///                                                 画面を出さずに分割する。終了コード 0 = 全部成功 / 1 = 失敗あり / 2 = 指定の誤り
///   PdfPageSplitter.exe --selftest [--report 結果.json]   動作点検 (画面無し・終了コード 0 = OK)
///   PdfPageSplitter.exe --screenshot 画像.png [--run] [PDF...]   画面を PNG に保存して終わる (開発用。--run を付けると分割し終えた画面)
///   PdfPageSplitter.exe --screenshot-password 画像.png [--run]   パスワードの入力欄を PNG に保存して終わる (開発用。--run で「違います」の版)
///   PdfPageSplitter.exe --screenshot-about 画像.png   「このアプリについて」を PNG に保存して終わる (開発用)
///   --theme light|dark   配色を固定する (既定は Windows の「アプリのモード」に合わせる)
/// </summary>
internal static class Program
{
    private sealed class Options
    {
        public List<string> Files { get; } = new();
        public bool AutoRun, Cli, SelfTest;
        public string? OutputRoot, Password, Report, Screenshot, ScreenshotPassword, ScreenshotAbout, ColorTheme, Error;

        public static Options Parse(string[] args)
        {
            var o = new Options();
            for (int i = 0; i < args.Length; i++)
            {
                var a = args[i];
                string? Next() => i + 1 < args.Length ? args[++i] : null;
                switch (a)
                {
                    case "--run": o.AutoRun = true; break;
                    case "--cli": o.Cli = true; break;
                    case "--selftest": o.SelfTest = true; break;
                    case "--out": o.OutputRoot = Next() ?? Fail(o, a); break;
                    case "--password": o.Password = Next() ?? Fail(o, a); break;
                    case "--report": o.Report = Next() ?? Fail(o, a); break;
                    case "--screenshot": o.Screenshot = Next() ?? Fail(o, a); break;
                    case "--screenshot-password": o.ScreenshotPassword = Next() ?? Fail(o, a); break;
                    case "--screenshot-about": o.ScreenshotAbout = Next() ?? Fail(o, a); break;
                    case "--theme": o.ColorTheme = Next() ?? Fail(o, a); break;
                    default:
                        if (a.StartsWith("--", StringComparison.Ordinal)) o.Error = $"分からない指定です: {a}";
                        else o.Files.Add(a);
                        break;
                }
            }
            return o;
        }

        private static string? Fail(Options o, string name)
        {
            o.Error = $"{name} の後ろに値がありません";
            return null;
        }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        var o = Options.Parse(args);

        if (o.SelfTest) return RunSelfTest(o);
        if (o.Cli) return RunCli(o);

        // 配色は最初の画面を作る前に決める (Theme と標準の部品の両方がこれに従う)
        Application.SetColorMode(o.ColorTheme switch
        {
            "light" => SystemColorMode.Classic,
            "dark" => SystemColorMode.Dark,
            _ => SystemColorMode.System,
        });
        ApplicationConfiguration.Initialize();
        Application.SetUnhandledExceptionMode(UnhandledExceptionMode.CatchException);
        Application.ThreadException += (_, e) =>
        {
            JsonlLog.Write("-", "ui.error", false, 0, error: e.Exception.ToString());
            MessageBox.Show("予期しないエラーが起きました。\n\n" + e.Exception.Message, "PDF ページ分割",
                MessageBoxButtons.OK, MessageBoxIcon.Error);
        };

        if (o.Error != null)
        {
            MessageBox.Show(o.Error, "PDF ページ分割", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return 2;
        }

        if (o.ScreenshotPassword != null)
        {
            using var dialog = PasswordDialog.CreateOffscreen("パスワード付きの資料 2026.pdf", wrongPassword: o.AutoRun);
            dialog.Show();
            for (int i = 0; i < 20; i++) { Application.DoEvents(); Thread.Sleep(20); }
            MainForm.SaveScreenshot(dialog, o.ScreenshotPassword);
            return 0;
        }

        if (o.ScreenshotAbout != null)
        {
            using var about = AboutDialog.CreateOffscreen();
            about.Show();
            for (int i = 0; i < 20; i++) { Application.DoEvents(); Thread.Sleep(20); }
            MainForm.SaveScreenshot(about, o.ScreenshotAbout);
            return 0;
        }

        using var form = new MainForm(o.Files, o.AutoRun, o.OutputRoot);
        if (o.Screenshot != null)
        {
            // --run と一緒に渡すと、画面の「分割する」と同じ道を最後まで通してから保存する (画面の道の点検に使う)
            form.DisableOpenFolder();
            form.ShowOffscreen();
            form.Show();
            var until = Stopwatch.StartNew();
            while (until.ElapsedMilliseconds < 1500 || (form.IsBusy && until.ElapsedMilliseconds < 120_000))
            {
                Application.DoEvents();   // ページ数の読み取りと分割が終わるのを待つ
                Thread.Sleep(20);
            }
            for (int i = 0; i < 15; i++)   // 終わった直後の描き直しが済むのを待つ
            {
                Application.DoEvents();
                Thread.Sleep(20);
            }
            form.SaveScreenshot(o.Screenshot);
            return 0;
        }

        Application.Run(form);
        return 0;
    }

    private static int RunCli(Options o)
    {
        if (o.Error != null || o.Files.Count == 0)
        {
            WriteReport(o.Report, new { ok = false, error = o.Error ?? "PDF が指定されていません", results = Array.Empty<object>() });
            return 2;
        }

        var requestId = SplitJob.NewRequestId();
        var results = new List<object>();
        bool allOk = true;
        foreach (var file in o.Files)
        {
            var sw = Stopwatch.StartNew();
            try
            {
                var r = SplitJob.Run(requestId, file, new SplitOptions { OutputRoot = o.OutputRoot, Password = o.Password });
                results.Add(new { file = r.InputPath, ok = true, pages = r.PageCount, output = r.OutputDirectory, ms = r.ElapsedMs });
            }
            catch (Exception ex)
            {
                allOk = false;
                results.Add(new { file, ok = false, error = ex.Message, ms = sw.ElapsedMilliseconds });
            }
        }
        WriteReport(o.Report, new { ok = allOk, requestId, results });
        return allOk ? 0 : 1;
    }

    private static int RunSelfTest(Options o)
    {
        var sw = Stopwatch.StartNew();
        var (ok, detail) = SelfTest.Run();
        JsonlLog.Write(SplitJob.NewRequestId(), "selftest", ok, sw.ElapsedMilliseconds, error: ok ? null : detail);
        WriteReport(o.Report, new
        {
            ok,
            detail,
            version = typeof(Program).Assembly.GetName().Version?.ToString(),
            runtime = Environment.Version.ToString(),
        });
        return ok ? 0 : 1;
    }

    private static void WriteReport(string? path, object report)
    {
        if (string.IsNullOrEmpty(path)) return;
        try
        {
            var json = JsonSerializer.Serialize(report, new JsonSerializerOptions
            {
                Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
                WriteIndented = true,
            });
            File.WriteAllText(path, json);
        }
        catch
        {
            // 結果ファイルが書けなくても終了コードで成否は伝わる
        }
    }
}
