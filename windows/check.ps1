# インストール済みのアプリを点検する (設定は変えない)。終了コード 0 = OK / 1 = NG。
#   1. exe があるか・版
#   2. スタートメニューと「送る」のショートカットが exe を指しているか
#   3. .NET デスクトップ ランタイム (10 以上) があるか (net10.0-windows を対象にしているため)
#   4. 自己テスト (--selftest: 一時フォルダーで 3 ページの PDF を作って分割し、結果を確かめて消す)
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$dest     = Join-Path $env:LOCALAPPDATA 'Programs\PdfPageSplitter'
$exe      = Join-Path $dest 'PdfPageSplitter.exe'
$startLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'PDF ページ分割.lnk'
$sendLnk  = Join-Path ([Environment]::GetFolderPath('SendTo')) 'PDF をページごとに分割.lnk'
$ng = 0

function Report([string]$name, [bool]$ok, [string]$detail) {
    Write-Output ("{0} {1}: {2}" -f $(if ($ok) { 'OK' } else { 'NG' }), $name, $detail)
    if (-not $ok) { $script:ng++ }
}

$hasExe = Test-Path -LiteralPath $exe
Report 'exe' $hasExe $(if ($hasExe) { "$exe (版 " + (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion + ")" } else { "無い: $exe (windows\install.ps1)" })

$shell = New-Object -ComObject WScript.Shell
foreach ($pair in @(@('スタートメニュー', $startLnk, ''), @('送る', $sendLnk, '--run'))) {
    $name, $path, $wantArgs = $pair
    if (Test-Path -LiteralPath $path) {
        $lnk = $shell.CreateShortcut($path)
        # アイコンの指定先 (「ファイル,番号」のファイル) が実在するか。無いとスタートメニューやタスクバーで絵が出ない
        $iconFile = ($lnk.IconLocation -replace ',-?\d+$', '')
        $iconOk = [bool]$iconFile -and (Test-Path -LiteralPath $iconFile)
        $ok = ($lnk.TargetPath -eq $exe) -and ($lnk.Arguments -eq $wantArgs) -and $iconOk
        Report $name $ok ("{0} -> {1} {2} / アイコン {3}{4}" -f (Split-Path -Leaf $path), $lnk.TargetPath, $lnk.Arguments, (Split-Path -Leaf $iconFile), $(if ($iconOk) { '' } else { ' (無い)' }))
    } else {
        Report $name $false "無い: $path"
    }
}

$desktop = @(& dotnet --list-runtimes 2>$null | Where-Object { $_ -match '^Microsoft\.WindowsDesktop\.App (\d+)\.' -and [int]$Matches[1] -ge 10 } | ForEach-Object { ($_ -split ' ')[1] })
Report '.NET デスクトップ ランタイム' ($desktop.Count -gt 0) $(if ($desktop.Count -gt 0) { $desktop -join ', ' } else { '10 以上が入っていません' })

if ($hasExe) {
    $report = Join-Path $env:TEMP ("pdf-page-splitter-selftest-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + ".json")
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $p = Start-Process -FilePath $exe -ArgumentList @('--selftest', '--report', "`"$report`"") -Wait -PassThru
    $detail = "終了コード $($p.ExitCode)"
    if (Test-Path -LiteralPath $report) {
        $r = Get-Content -Raw -Encoding UTF8 -LiteralPath $report | ConvertFrom-Json
        $detail = "$($r.detail) / 実行環境 .NET $($r.runtime) / 起動から $($sw.ElapsedMilliseconds) ms"
        Remove-Item -LiteralPath $report -Force
    }
    Report '自己テスト' ($p.ExitCode -eq 0) $detail
}

if ($ng -eq 0) { Write-Output 'RESULT OK' } else { Write-Output "RESULT NG ($ng 件)" }
exit $(if ($ng -eq 0) { 0 } else { 1 })
