using System.Diagnostics;
using System.Text;
using PdfPageSplitter.Core;
using PdfSharp.Drawing;
using PdfSharp.Pdf;
using PdfSharp.Pdf.IO;

// 分割ロジックのテスト。外部の枠組みは使わず、終了コード 0 = 全部通過。
// 実行: dotnet run --project tests/PdfPageSplitter.Tests -c Release

Console.OutputEncoding = Encoding.UTF8;

var work = Path.Combine(Path.GetTempPath(), "pdf-page-splitter-tests-" + Guid.NewGuid().ToString("N")[..8]);
Directory.CreateDirectory(work);
Environment.SetEnvironmentVariable("PDF_PAGE_SPLITTER_LOG_DIR", Path.Combine(work, "logs"));

int passed = 0, failed = 0;

void Check(bool condition, string what)
{
    if (condition) { passed++; }
    else { failed++; Console.WriteLine($"  NG: {what}"); }
}

void Test(string name, Action body)
{
    int before = failed;
    var sw = Stopwatch.StartNew();
    try { body(); }
    catch (Exception ex) { failed++; Console.WriteLine($"  NG: 例外 {ex.GetType().Name}: {ex.Message}"); }
    Console.WriteLine($"{(failed == before ? "ok  " : "FAIL")} {name} ({sw.ElapsedMilliseconds} ms)");
}

T? Throws<T>(Action body) where T : Exception
{
    try { body(); }
    catch (T ex) { return ex; }
    catch (Exception ex) { Console.WriteLine($"  NG: 期待と違う例外 {ex.GetType().Name}: {ex.Message}"); }
    return null;
}

// ページごとに大きさを変えた PDF を作る (i ページ目の幅 = 200 + 10*i pt)。中身が入れ替わっていないかを大きさで見分ける。
string MakePdf(string dir, string name, int pages, string? userPassword = null)
{
    Directory.CreateDirectory(dir);
    var path = Path.Combine(dir, name);
    using var doc = new PdfDocument();
    for (int i = 1; i <= pages; i++)
    {
        var page = doc.AddPage();
        page.Width = XUnit.FromPoint(200 + 10 * (i % 50));
        page.Height = XUnit.FromPoint(300 + i % 7);
    }
    if (userPassword != null)
        doc.SecuritySettings.UserPassword = userPassword;
    doc.Save(path);
    return path;
}

(int pages, double width, double height) Inspect(string path)
{
    using var doc = PdfReader.Open(path, PdfDocumentOpenMode.Import);
    var p = doc.Pages[0];
    return (doc.PageCount, p.Width.Point, p.Height.Point);
}

Test("5 ページを 5 個に分ける (名前・ページ数・順番)", () =>
{
    var dir = Path.Combine(work, "basic");
    var pdf = MakePdf(dir, "sample.pdf", 5);
    var r = PdfSplitter.Split(pdf);
    Check(r.PageCount == 5, "PageCount == 5");
    Check(r.OutputDirectory == Path.Combine(dir, "sample_pages"), $"出力先 = sample_pages (実際: {r.OutputDirectory})");
    var files = Directory.GetFiles(r.OutputDirectory).Select(Path.GetFileName).OrderBy(n => n).ToArray();
    Check(files.SequenceEqual(new[] { "sample_p001.pdf", "sample_p002.pdf", "sample_p003.pdf", "sample_p004.pdf", "sample_p005.pdf" }),
        "ファイル名が sample_p001〜p005: " + string.Join(",", files));
    for (int i = 1; i <= 5; i++)
    {
        var (pages, w, h) = Inspect(r.Files[i - 1]);
        Check(pages == 1, $"p{i} は 1 ページ");
        Check(Math.Abs(w - (200 + 10 * i)) < 0.01 && Math.Abs(h - (300 + i % 7)) < 0.01, $"p{i} の大きさが元の {i} ページ目と同じ ({w}x{h})");
    }
    Check(File.Exists(pdf), "元の PDF は残っている");
    Check(Directory.GetDirectories(dir).Length == 1, "書きかけのフォルダーが残っていない");
});

Test("同じ PDF をもう一度分けても上書きしない", () =>
{
    var dir = Path.Combine(work, "basic");
    var pdf = Path.Combine(dir, "sample.pdf");
    var first = Path.Combine(dir, "sample_pages", "sample_p001.pdf");
    var stamp = File.GetLastWriteTimeUtc(first);
    var r2 = PdfSplitter.Split(pdf);
    Check(r2.OutputDirectory == Path.Combine(dir, "sample_pages (2)"), $"2 回目は sample_pages (2) (実際: {r2.OutputDirectory})");
    var r3 = PdfSplitter.Split(pdf);
    Check(r3.OutputDirectory == Path.Combine(dir, "sample_pages (3)"), "3 回目は sample_pages (3)");
    Check(File.GetLastWriteTimeUtc(first) == stamp, "1 回目のファイルは触られていない");
});

Test("保存先を指定する (無いフォルダーは作る)", () =>
{
    var pdf = MakePdf(Path.Combine(work, "custom"), "in.pdf", 3);
    var outRoot = Path.Combine(work, "custom-out", "nested");
    var r = PdfSplitter.Split(pdf, new SplitOptions { OutputRoot = outRoot });
    Check(r.OutputDirectory == Path.Combine(outRoot, "in_pages"), "指定した場所に in_pages");
    Check(Directory.GetFiles(r.OutputDirectory).Length == 3, "3 個");
    Check(Directory.GetDirectories(Path.Combine(work, "custom")).Length == 0, "元の場所には何も作らない");
});

Test("日本語と空白を含む名前", () =>
{
    var pdf = MakePdf(Path.Combine(work, "日本語 フォルダー"), "資料 その1（最終）.pdf", 2);
    var r = PdfSplitter.Split(pdf);
    Check(Path.GetFileName(r.OutputDirectory) == "資料 その1（最終）_pages", "フォルダー名");
    Check(File.Exists(Path.Combine(r.OutputDirectory, "資料 その1（最終）_p002.pdf")), "ファイル名");
});

Test("1 ページだけの PDF", () =>
{
    var pdf = MakePdf(Path.Combine(work, "single"), "one.pdf", 1);
    var r = PdfSplitter.Split(pdf);
    Check(r.Files.Count == 1 && Inspect(r.Files[0]).pages == 1, "1 個できる");
});

Test("1200 ページ (桁数が 4 桁になる・順番が保たれる)", () =>
{
    var pdf = MakePdf(Path.Combine(work, "big"), "big.pdf", 1200);
    int reports = 0, last = 0;
    var r = PdfSplitter.Split(pdf, null, new SyncProgress(p => { reports++; last = p.Done; }));
    Check(r.PageCount == 1200 && Directory.GetFiles(r.OutputDirectory).Length == 1200, "1200 個");
    Check(File.Exists(Path.Combine(r.OutputDirectory, "big_p0001.pdf")) && File.Exists(Path.Combine(r.OutputDirectory, "big_p1200.pdf")), "4 桁の連番");
    Check(reports == 1200 && last == 1200, "進み具合が 1200 回届く");
    var sorted = Directory.GetFiles(r.OutputDirectory).OrderBy(f => f, StringComparer.Ordinal).ToArray();
    foreach (int i in new[] { 1, 9, 10, 99, 100, 999, 1000, 1200 })
    {
        var (pages, w, _) = Inspect(sorted[i - 1]);
        Check(pages == 1 && Math.Abs(w - (200 + 10 * (i % 50))) < 0.01, $"名前順の {i} 番目が元の {i} ページ目");
    }
    Console.WriteLine($"     1200 ページ: {r.ElapsedMs} ms");
});

Test("パスワード付き (無し → 要求 / 違う → 違う / 正しい → 分割)", () =>
{
    var pdf = MakePdf(Path.Combine(work, "locked"), "locked.pdf", 3, userPassword: "himitsu");
    var e1 = Throws<PdfPasswordRequiredException>(() => PdfSplitter.Split(pdf));
    Check(e1 is { WrongPassword: false }, "パスワード無し → 要求");
    var e2 = Throws<PdfPasswordRequiredException>(() => PdfSplitter.Split(pdf, new SplitOptions { Password = "chigau" }));
    Check(e2 is { WrongPassword: true }, "違うパスワード → WrongPassword");
    var e3 = Throws<PdfPasswordRequiredException>(() => PdfSplitter.GetPageCount(pdf));
    Check(e3 != null, "ページ数の取得でも要求");
    Check(Directory.GetDirectories(Path.Combine(work, "locked")).Length == 0, "失敗時にフォルダーを作らない");
    var r = PdfSplitter.Split(pdf, new SplitOptions { Password = "himitsu" });
    Check(r.PageCount == 3 && Directory.GetFiles(r.OutputDirectory).Length == 3, "正しいパスワードで 3 個");
    Check(PdfSplitter.GetPageCount(pdf, "himitsu") == 3, "正しいパスワードでページ数 3");
});

Test("途中で中止すると何も残らない", () =>
{
    var dir = Path.Combine(work, "cancel");
    var pdf = MakePdf(dir, "c.pdf", 20);
    using var cts = new CancellationTokenSource();
    var ex = Throws<OperationCanceledException>(() =>
        PdfSplitter.Split(pdf, null, new SyncProgress(p => { if (p.Done == 3) cts.Cancel(); }), cts.Token));
    Check(ex != null, "OperationCanceledException");
    Check(Directory.GetDirectories(dir).Length == 0, "書きかけ・完成どちらのフォルダーも無い");
    var r = PdfSplitter.Split(pdf);
    Check(Path.GetFileName(r.OutputDirectory) == "c_pages" && r.PageCount == 20, "中止の後にやり直すと c_pages に 20 個");
});

Test("PDF でないファイル・無いファイル", () =>
{
    var dir = Path.Combine(work, "bad");
    Directory.CreateDirectory(dir);
    var txt = Path.Combine(dir, "not-a-pdf.pdf");
    File.WriteAllText(txt, "これは PDF ではありません");
    var e1 = Throws<PdfSplitException>(() => PdfSplitter.Split(txt));
    Check(e1 != null && e1 is not PdfPasswordRequiredException, "PDF でない → PdfSplitException");
    var e2 = Throws<PdfSplitException>(() => PdfSplitter.Split(Path.Combine(dir, "missing.pdf")));
    Check(e2 != null && e2.Message.Contains("見つかりません"), "無いファイル → 見つかりません");
    var empty = Path.Combine(dir, "empty.pdf");
    File.WriteAllBytes(empty, Array.Empty<byte>());
    Check(Throws<PdfSplitException>(() => PdfSplitter.Split(empty)) != null, "0 バイト → PdfSplitException");
    Check(Directory.GetDirectories(dir).Length == 0, "失敗時にフォルダーを作らない");
});

Test("保存先がファイルと同じ名前で塞がっているとき", () =>
{
    var dir = Path.Combine(work, "blocked");
    var pdf = MakePdf(dir, "b.pdf", 2);
    File.WriteAllText(Path.Combine(dir, "b_pages"), "同じ名前のファイル");
    var r = PdfSplitter.Split(pdf);
    Check(Path.GetFileName(r.OutputDirectory) == "b_pages (2)", "b_pages (2) に逃がす");
});

Test("ログに requestId・フェーズ・所要時間・成否が残る", () =>
{
    var pdf = MakePdf(Path.Combine(work, "log"), "l.pdf", 2);
    var id = SplitJob.NewRequestId();
    SplitJob.Run(id, pdf);
    Throws<PdfSplitException>(() => SplitJob.Run(id, Path.Combine(work, "log", "none.pdf")));
    var lines = File.ReadAllLines(JsonlLog.FilePath).Where(l => l.Contains(id)).ToArray();
    Check(lines.Length == 4, $"4 行 (start/done/start/failed) 実際 {lines.Length}");
    Check(lines.Any(l => l.Contains("\"phase\":\"split.done\"") && l.Contains("\"ok\":true") && l.Contains("\"pages\":2") && l.Contains("\"ms\":")), "done の行");
    Check(lines.Any(l => l.Contains("\"phase\":\"split.failed\"") && l.Contains("\"ok\":false") && l.Contains("\"error\":")), "failed の行");
});

// ---- ここから: 中身 (描画の命令) が壊れていないかを見るテスト ----

// path の pageIndex ページ目の描画命令 (展開後のバイト列)。
byte[] ContentBytes(string path, int pageIndex = 0, string? password = null)
{
    using var doc = password == null
        ? PdfReader.Open(path, PdfDocumentOpenMode.Import)
        : PdfReader.Open(path, password, PdfDocumentOpenMode.Import);
    return doc.Pages[pageIndex].Contents.CreateSingleContent().Stream.UnfilteredValue;
}

// ページごとに違う四角を描いた PDF (中身のあるページ)。
string MakeDrawnPdf(string dir, string name, int pages, string? userPassword = null, bool aes256 = false)
{
    Directory.CreateDirectory(dir);
    var path = Path.Combine(dir, name);
    using var doc = new PdfDocument();
    for (int i = 1; i <= pages; i++)
    {
        var page = doc.AddPage();
        using var gfx = XGraphics.FromPdfPage(page);
        gfx.DrawRectangle(XBrushes.Black, 10, 10, 20 + i * 7, 15);
    }
    if (userPassword != null)
    {
        doc.SecuritySettings.UserPassword = userPassword;
        if (aes256) doc.SecurityHandler.SetEncryptionToV5();
    }
    doc.Save(path);
    return path;
}

Test("暗号化された PDF (PDFsharp 製・既定の方式 / AES-256) を分けても中身が壊れない", () =>
{
    var dir = Path.Combine(work, "drawn");
    var plain = MakeDrawnPdf(dir, "plain.pdf", 4);
    var rc4 = MakeDrawnPdf(dir, "enc-default.pdf", 4, "pw");
    var aes = MakeDrawnPdf(dir, "enc-aes256.pdf", 4, "pw", aes256: true);
    Check(Throws<PdfPasswordRequiredException>(() => PdfSplitter.Split(aes)) != null, "AES-256 もパスワードを要求する");
    var rPlain = PdfSplitter.Split(plain);
    var rRc4 = PdfSplitter.Split(rc4, new SplitOptions { Password = "pw" });
    var rAes = PdfSplitter.Split(aes, new SplitOptions { Password = "pw" });
    for (int i = 0; i < 4; i++)
    {
        var source = ContentBytes(plain, i);
        Check(source.Length > 0 && Encoding.Latin1.GetString(source).Contains(" re"), $"p{i + 1}: 元のページに四角の描画がある");
        Check(ContentBytes(rPlain.Files[i]).SequenceEqual(source), $"p{i + 1}: 暗号化なし → 元と同じ中身");
        Check(ContentBytes(rRc4.Files[i]).SequenceEqual(source), $"p{i + 1}: 既定の暗号化 → 元と同じ中身");
        Check(ContentBytes(rAes.Files[i]).SequenceEqual(source), $"p{i + 1}: AES-256 → 元と同じ中身");
    }
    Check(!ContentBytes(plain, 0).SequenceEqual(ContentBytes(plain, 1)), "ページごとに中身が違う (比較が意味を持つ)");
});

Test("ほかのツールが作った実物 (MuPDF・pypdf) を分けても中身が壊れない", () =>
{
    var dir = Path.Combine(work, "fixtures");
    Directory.CreateDirectory(dir);
    foreach (var f in Directory.GetFiles(Path.Combine(AppContext.BaseDirectory, "fixtures"), "*.pdf"))
        File.Copy(f, Path.Combine(dir, Path.GetFileName(f)));
    var plain = Path.Combine(dir, "plain.pdf");

    var rPlain = PdfSplitter.Split(plain);
    Check(Throws<PdfPasswordRequiredException>(() => PdfSplitter.Split(Path.Combine(dir, "rc4-user.pdf"))) is { WrongPassword: false }, "rc4-user はパスワードを要求する");
    var rUser = PdfSplitter.Split(Path.Combine(dir, "rc4-user.pdf"), new SplitOptions { Password = "pw123" });
    var rOwner = PdfSplitter.Split(Path.Combine(dir, "rc4-owner.pdf"));
    Check(rPlain.PageCount == 3 && rUser.PageCount == 3 && rOwner.PageCount == 3, "どれも 3 ページ");
    for (int i = 0; i < 3; i++)
    {
        var source = ContentBytes(plain, i);
        Check(source.Length > 0, $"p{i + 1}: 元のページに中身がある");
        Check(ContentBytes(rPlain.Files[i]).SequenceEqual(source), $"p{i + 1}: plain → 元と同じ中身");
        Check(ContentBytes(rUser.Files[i]).SequenceEqual(source), $"p{i + 1}: rc4-user → 元と同じ中身");
        Check(ContentBytes(rOwner.Files[i]).SequenceEqual(source), $"p{i + 1}: rc4-owner → 元と同じ中身");
    }
});

Test("/Encrypt が trailer に直接書かれた PDF は、壊れたものを作らずに止める", () =>
{
    var dir = Path.Combine(work, "direct");
    Directory.CreateDirectory(dir);
    foreach (var name in new[] { "direct-aes256-user.pdf", "direct-aes128-owner.pdf" })
    {
        var pdf = Path.Combine(dir, name);
        File.Copy(Path.Combine(AppContext.BaseDirectory, "fixtures", name), pdf);
        var e1 = Throws<PdfSplitException>(() => PdfSplitter.Split(pdf));
        Check(e1 != null && e1 is not PdfPasswordRequiredException && e1.Message.Contains("暗号化"), $"{name}: 分割を止める");
        var e2 = Throws<PdfSplitException>(() => PdfSplitter.Split(pdf, new SplitOptions { Password = "pw123" }));
        Check(e2 != null && e2.Message.Contains("暗号化"), $"{name}: パスワードを渡しても止める");
        Check(Throws<PdfSplitException>(() => PdfSplitter.GetPageCount(pdf)) != null, $"{name}: ページ数の取得も止める");
    }
    Check(Directory.GetDirectories(dir).Length == 0, "フォルダーを作らない");
});

Test("/Encrypt の書き方の見分け (読み込みの境目をまたぐ場合を含む)", () =>
{
    var dir = Path.Combine(work, "scan");
    Directory.CreateDirectory(dir);
    bool Scan(string name, params byte[][] parts)
    {
        var path = Path.Combine(dir, name);
        using (var fs = File.Create(path))
            foreach (var part in parts) fs.Write(part);
        return PdfSplitter.HasDirectEncryptDictionary(path);
    }
    byte[] A(string s) => Encoding.ASCII.GetBytes(s);
    byte[] Fill(int n) => Enumerable.Repeat((byte)'x', n).ToArray();
    const int Chunk = 1 << 20;

    Check(Scan("direct.bin", A("trailer<</Size 9/Encrypt<</Filter/Standard>>>>")), "直接 (空白なし) → true");
    Check(Scan("direct-sp.bin", A("/Encrypt \r\n\t << /V 5 >>")), "直接 (空白あり) → true");
    Check(!Scan("ref.bin", A("trailer<</Size 9/Encrypt 12 0 R>>")), "参照 → false");
    Check(!Scan("meta.bin", A("<</EncryptMetadata true/Filter/Standard>>")), "/EncryptMetadata だけ → false");
    Check(!Scan("empty.bin"), "空のファイル → false");
    Check(!Scan("eof.bin", A("xxxx/Encrypt")), "キーで終わる → false");
    Check(!Scan("eof2.bin", A("xxxx/Encrypt <")), "< 1 個で終わる → false");
    foreach (int shift in new[] { 0, 1, 4, 8, 9, 10, 11, 200, 255, 256, 257, 300 })
    {
        Check(Scan($"edge-{shift}.bin", Fill(Chunk - shift), A("/Encrypt <<"), Fill(5000)), $"境目の {shift} バイト手前から始まる直接 → true");
        Check(!Scan($"edge-ref-{shift}.bin", Fill(Chunk - shift), A("/Encrypt 3 0 R"), Fill(5000)), $"境目の {shift} バイト手前から始まる参照 → false");
    }
    Check(Scan("far.bin", Fill(3 * Chunk + 123), A("/EncryptMetadata true /Encrypt 5 0 R /Encrypt\n<<"), Fill(10)), "3 回目の読み込みより後ろ → true");
    Check(Scan("tail-end.bin", Fill(Chunk + 7), A("/Encrypt<<")), "ファイルの最後 → true");
});

try { Directory.Delete(work, recursive: true); } catch { /* 片付けの失敗は無視 */ }

Console.WriteLine();
Console.WriteLine($"結果: {passed} 通過 / {failed} 失敗");
return failed == 0 ? 0 : 1;

/// <summary>Progress&lt;T&gt; と違い、呼び出し元のスレッドでその場で呼ぶ。</summary>
sealed class SyncProgress(Action<SplitProgress> onReport) : IProgress<SplitProgress>
{
    public void Report(SplitProgress value) => onReport(value);
}
