using System.Diagnostics;
using PdfSharp.Pdf;
using PdfSharp.Pdf.IO;

namespace PdfPageSplitter.Core;

/// <summary>分割の指定。</summary>
public sealed record SplitOptions
{
    /// <summary>出力フォルダーを作る場所。null か空なら元の PDF と同じ場所。</summary>
    public string? OutputRoot { get; init; }

    /// <summary>開くのにパスワードが要る PDF 用。</summary>
    public string? Password { get; init; }
}

/// <summary>進み具合 (Done / Total ページ)。</summary>
public sealed record SplitProgress(string InputPath, int Done, int Total);

/// <summary>分割の結果。</summary>
public sealed record SplitResult(
    string InputPath,
    string OutputDirectory,
    int PageCount,
    IReadOnlyList<string> Files,
    long ElapsedMs);

/// <summary>分割できなかったときの例外 (利用者に見せてよい文面を持つ)。</summary>
public class PdfSplitException : Exception
{
    public PdfSplitException(string message, Exception? inner = null) : base(message, inner) { }
}

/// <summary>開くのにパスワードが要る。WrongPassword = 渡したパスワードが違った。</summary>
public sealed class PdfPasswordRequiredException : PdfSplitException
{
    public bool WrongPassword { get; }

    public PdfPasswordRequiredException(bool wrongPassword, Exception? inner = null)
        : base(wrongPassword ? "パスワードが違います。" : "この PDF を開くにはパスワードが必要です。", inner)
    {
        WrongPassword = wrongPassword;
    }
}

/// <summary>PDF を 1 ページずつ別のファイルに分ける。</summary>
public static class PdfSplitter
{
    /// <summary>出力フォルダー名の末尾。「資料.pdf」→「資料_pages」。</summary>
    public const string FolderSuffix = "_pages";

    /// <summary>ページ数を返す。</summary>
    public static int GetPageCount(string inputPath, string? password = null)
    {
        using var doc = Open(Path.GetFullPath(inputPath), password);
        return doc.PageCount;
    }

    /// <summary>
    /// inputPath を 1 ページずつに分け、「&lt;元の名前&gt;_pages」フォルダーへ「&lt;元の名前&gt;_p001.pdf」の形で保存する。
    /// 既にあるフォルダーは上書きせず「_pages (2)」のように別名にする。
    /// 途中で失敗・中止したときは、書きかけのフォルダーを残さない (全部できるか、何も残らないか)。
    /// </summary>
    public static SplitResult Split(
        string inputPath,
        SplitOptions? options = null,
        IProgress<SplitProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        options ??= new SplitOptions();
        var sw = Stopwatch.StartNew();
        var full = Path.GetFullPath(inputPath);

        using var input = Open(full, options.Password);
        int total = input.PageCount;
        if (total <= 0)
            throw new PdfSplitException("この PDF にはページがありません。");

        var stem = Path.GetFileNameWithoutExtension(full);
        var root = string.IsNullOrWhiteSpace(options.OutputRoot)
            ? Path.GetDirectoryName(full)!
            : Path.GetFullPath(options.OutputRoot);

        string finalDir;
        string tempDir;
        try
        {
            Directory.CreateDirectory(root);
            finalDir = UniqueDirectory(Path.Combine(root, stem + FolderSuffix));
            tempDir = finalDir + ".partial-" + Guid.NewGuid().ToString("N")[..8];
            Directory.CreateDirectory(tempDir);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or NotSupportedException)
        {
            throw new PdfSplitException($"保存先を作れませんでした: {ex.Message}", ex);
        }

        int digits = Math.Max(3, total.ToString().Length);
        var names = new List<string>(total);
        int current = 0;
        try
        {
            for (int i = 0; i < total; i++)
            {
                cancellationToken.ThrowIfCancellationRequested();
                current = i + 1;
                var name = $"{stem}_p{current.ToString("D" + digits)}.pdf";
                using (var output = new PdfDocument())
                {
                    if (input.Version is >= 12 and <= 20)
                        output.Version = input.Version;
                    output.AddPage(input.Pages[i]);
                    output.Save(Path.Combine(tempDir, name));
                }
                names.Add(name);
                progress?.Report(new SplitProgress(full, current, total));
            }
            Directory.Move(tempDir, finalDir);
        }
        catch (OperationCanceledException)
        {
            TryDeleteDirectory(tempDir);
            throw;
        }
        catch (Exception ex)
        {
            TryDeleteDirectory(tempDir);
            throw new PdfSplitException($"{current} ページ目の書き出しに失敗しました: {ex.Message}", ex);
        }

        sw.Stop();
        var files = names.Select(n => Path.Combine(finalDir, n)).ToList();
        return new SplitResult(full, finalDir, total, files, sw.ElapsedMilliseconds);
    }

    private static PdfDocument Open(string fullPath, string? password)
    {
        if (!File.Exists(fullPath))
            throw new PdfSplitException($"ファイルが見つかりません: {fullPath}");

        // PDFsharp 6.2.4 は、暗号化の情報 (/Encrypt) が trailer に直接書かれた PDF (MuPDF 系のツールが作る) を
        // 暗号化されていないものとして読み、復号しないままのページを「成功」として書き出す (2026-12-06 に実測)。
        // 壊れた PDF を黙って作らないよう、その書き方を見つけたら開く前に止める。
        bool directEncrypt;
        try
        {
            directEncrypt = HasDirectEncryptDictionary(fullPath);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            throw new PdfSplitException($"ファイルを読めませんでした: {ex.Message}", ex);
        }
        if (directEncrypt)
            throw new PdfSplitException("この PDF は暗号化の書き方が特殊で、このアプリでは正しく分割できません（壊れた PDF を作らないよう中止しました）。");

        bool asked = false;     // PDFsharp がパスワードを求めてきた
        bool supplied = false;  // こちらがパスワードを渡した
        try
        {
            PdfDocument? doc = PdfReader.Open(fullPath, PdfDocumentOpenMode.Import, args =>
            {
                asked = true;
                if (!string.IsNullOrEmpty(password) && !supplied)
                {
                    supplied = true;
                    args.Password = password;
                }
                else
                {
                    args.Abort = true;
                }
            });
            // PDFsharp 6.2.4 は、パスワードの問い合わせを Abort で打ち切ると例外ではなく null を返す (2026-12-06 に実測)
            if (doc is null)
                throw new PdfPasswordRequiredException(wrongPassword: supplied);
            return doc;
        }
        catch (PdfSplitException)
        {
            throw;
        }
        catch (Exception ex) when (asked)
        {
            throw new PdfPasswordRequiredException(wrongPassword: supplied, ex);
        }
        catch (Exception ex)
        {
            throw new PdfSplitException($"PDF として開けませんでした: {ex.Message}", ex);
        }
    }

    /// <summary>
    /// ファイルの中に「/Encrypt &lt;&lt; ... &gt;&gt;」(暗号化の辞書が参照ではなく直接書かれた形) があるか。
    /// 一般的な書き方「/Encrypt 12 0 R」(参照) は PDFsharp が正しく扱うので、ここでは拾わない。
    /// </summary>
    internal static bool HasDirectEncryptDictionary(string path)
    {
        ReadOnlySpan<byte> key = "/Encrypt"u8;
        const int Tail = 256;   // 次の読み込みへ持ち越す長さ (キーと後ろの空白が境目をまたいでも見つけるため)
        using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16, FileOptions.SequentialScan);
        var buffer = new byte[1 << 20];
        int carried = 0;
        while (true)
        {
            int read = stream.Read(buffer, carried, buffer.Length - carried);
            bool last = read == 0;
            int length = carried + read;
            var span = buffer.AsSpan(0, length);
            int searchEnd = last ? length : length - Tail;
            int pos = 0;
            while (pos < searchEnd)
            {
                int found = span[pos..].IndexOf(key);
                if (found < 0) break;
                found += pos;
                if (found >= searchEnd) break;   // 持ち越した先でもう一度調べる
                int next = found + key.Length;
                while (next < length && IsPdfWhitespace(span[next])) next++;
                if (next + 1 < length && span[next] == (byte)'<' && span[next + 1] == (byte)'<')
                    return true;
                pos = found + key.Length;
            }
            if (last) return false;
            carried = Math.Min(Tail, length);
            span[(length - carried)..].CopyTo(buffer);
        }
    }

    private static bool IsPdfWhitespace(byte b) => b is 0x20 or 0x0A or 0x0D or 0x09 or 0x0C or 0x00;

    /// <summary>path が空いていればそのまま、あれば「path (2)」「path (3)」… の最初に空いている名前。</summary>
    private static string UniqueDirectory(string path)
    {
        if (!Directory.Exists(path) && !File.Exists(path))
            return path;
        for (int n = 2; ; n++)
        {
            var candidate = $"{path} ({n})";
            if (!Directory.Exists(candidate) && !File.Exists(candidate))
                return candidate;
        }
    }

    private static void TryDeleteDirectory(string dir)
    {
        try
        {
            if (Directory.Exists(dir))
                Directory.Delete(dir, recursive: true);
        }
        catch
        {
            // 片付けの失敗で元の例外を隠さない
        }
    }
}
