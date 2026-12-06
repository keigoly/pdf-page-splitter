using PdfSharp.Drawing;
using PdfSharp.Pdf;
using PdfSharp.Pdf.IO;

namespace PdfPageSplitter.Core;

/// <summary>
/// インストールした実物が動くかの点検 (PdfPageSplitter.exe --selftest)。
/// 一時フォルダーに 3 ページの PDF を作り、分割して、3 個・各 1 ページ・順番どおりを確かめてから消す。
/// </summary>
public static class SelfTest
{
    public static (bool Ok, string Detail) Run()
    {
        var dir = Path.Combine(Path.GetTempPath(), "pdf-page-splitter-selftest-" + Guid.NewGuid().ToString("N")[..8]);
        try
        {
            Directory.CreateDirectory(dir);
            var pdf = Path.Combine(dir, "自己テスト.pdf");
            using (var doc = new PdfDocument())
            {
                for (int i = 1; i <= 3; i++)
                {
                    var page = doc.AddPage();
                    page.Width = XUnit.FromPoint(200 + 10 * i);
                    page.Height = XUnit.FromPoint(300);
                }
                doc.Save(pdf);
            }

            var result = PdfSplitter.Split(pdf);
            if (result.Files.Count != 3)
                return (false, $"3 個のはずが {result.Files.Count} 個");
            for (int i = 1; i <= 3; i++)
            {
                using var page = PdfReader.Open(result.Files[i - 1], PdfDocumentOpenMode.Import);
                if (page.PageCount != 1)
                    return (false, $"{i} 個目が {page.PageCount} ページ");
                if (Math.Abs(page.Pages[0].Width.Point - (200 + 10 * i)) > 0.01)
                    return (false, $"{i} 個目の中身が元の {i} ページ目と違う");
            }
            return (true, $"3 ページの PDF を 3 個に分割できた ({result.ElapsedMs} ms)");
        }
        catch (Exception ex)
        {
            return (false, $"{ex.GetType().Name}: {ex.Message}");
        }
        finally
        {
            try { Directory.Delete(dir, recursive: true); } catch { /* 片付けの失敗は無視 */ }
        }
    }
}
