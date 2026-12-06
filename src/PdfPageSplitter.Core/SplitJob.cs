using System.Diagnostics;
using System.Text.Encodings.Web;
using System.Text.Json;

namespace PdfPageSplitter.Core;

/// <summary>
/// 追跡用のログ (1 行 1 JSON)。場所は %LOCALAPPDATA%\PdfPageSplitter\logs\split.jsonl。
/// 環境変数 PDF_PAGE_SPLITTER_LOG_DIR で置き場を変えられる (テスト用)。
/// 項目: ts / requestId / phase / ok / ms / file / pages / output / error。
/// </summary>
public static class JsonlLog
{
    private static readonly object Gate = new();
    private const long MaxBytes = 2 * 1024 * 1024;

    private static readonly JsonSerializerOptions Json = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    public static string LogDirectory
    {
        get
        {
            var env = Environment.GetEnvironmentVariable("PDF_PAGE_SPLITTER_LOG_DIR");
            if (!string.IsNullOrWhiteSpace(env))
                return env;
            return Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "PdfPageSplitter", "logs");
        }
    }

    public static string FilePath => Path.Combine(LogDirectory, "split.jsonl");

    public static void Write(
        string requestId, string phase, bool ok, long ms,
        string? file = null, int? pages = null, string? output = null, string? error = null)
    {
        try
        {
            var row = new Dictionary<string, object?>
            {
                ["ts"] = DateTimeOffset.Now.ToString("yyyy-MM-ddTHH:mm:ss.fffzzz"),
                ["requestId"] = requestId,
                ["phase"] = phase,
                ["ok"] = ok,
                ["ms"] = ms,
            };
            if (file != null) row["file"] = file;
            if (pages != null) row["pages"] = pages;
            if (output != null) row["output"] = output;
            if (error != null) row["error"] = error;
            var line = JsonSerializer.Serialize(row, Json) + "\n";

            lock (Gate)
            {
                Directory.CreateDirectory(LogDirectory);
                var path = FilePath;
                var info = new FileInfo(path);
                if (info.Exists && info.Length > MaxBytes)
                    File.Move(path, Path.Combine(LogDirectory, "split.1.jsonl"), overwrite: true);
                File.AppendAllText(path, line);
            }
        }
        catch
        {
            // ログが書けなくても分割そのものは止めない
        }
    }
}

/// <summary>分割 1 件をログ付きで実行する。画面とコマンド行の両方がここを通る。</summary>
public static class SplitJob
{
    public static string NewRequestId() => Guid.NewGuid().ToString("N")[..8];

    public static SplitResult Run(
        string requestId,
        string inputPath,
        SplitOptions? options = null,
        IProgress<SplitProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        var sw = Stopwatch.StartNew();
        JsonlLog.Write(requestId, "split.start", true, 0, file: inputPath);
        try
        {
            var result = PdfSplitter.Split(inputPath, options, progress, cancellationToken);
            JsonlLog.Write(requestId, "split.done", true, sw.ElapsedMilliseconds,
                file: inputPath, pages: result.PageCount, output: result.OutputDirectory);
            return result;
        }
        catch (OperationCanceledException)
        {
            JsonlLog.Write(requestId, "split.canceled", false, sw.ElapsedMilliseconds, file: inputPath, error: "canceled");
            throw;
        }
        catch (PdfPasswordRequiredException ex)
        {
            JsonlLog.Write(requestId, "split.password", false, sw.ElapsedMilliseconds, file: inputPath,
                error: ex.WrongPassword ? "wrong password" : "password required");
            throw;
        }
        catch (Exception ex)
        {
            JsonlLog.Write(requestId, "split.failed", false, sw.ElapsedMilliseconds, file: inputPath,
                error: $"{ex.GetType().Name}: {ex.Message}");
            throw;
        }
    }
}
