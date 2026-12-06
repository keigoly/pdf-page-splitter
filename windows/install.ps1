# dist\ の発行物を、いまのユーザーの領域へインストールする (管理者権限は不要・何度実行しても同じ結果)。
#   置き場所          %LOCALAPPDATA%\Programs\PdfPageSplitter\PdfPageSplitter.exe
#   スタートメニュー  「PDF ページ分割」
#   右クリック「送る」「PDF をページごとに分割」(渡した PDF をすぐ分割する)
#   -Uninstall        上の 3 つを消す (ログ %LOCALAPPDATA%\PdfPageSplitter\logs は残す)
# アプリが起動中でも入れ替えられる: 動いている exe は名前を変えて退避し (PdfPageSplitter.old-*.exe)、新しい exe を置く。
# 起動中の画面は古いままなので、開き直すと新しい版になる。退避した古い exe は次のインストールのときに消す。
# ショートカットのアイコンは exe ではなく、置き場所に写した app-<中身のハッシュ>.ico を指す。
#   タスクバーは「ショートカットのアイコンの指定 (ファイル名,番号)」ごとに絵を覚えていて、exe の中の絵が変わっても読み直さない
#   (2026-12-06 に実測: exe,0 のままだと古い絵が残り、別名の .ico に向けたら起動中のまますぐ変わった)。
#   絵が変わるとファイル名が変わるので、覚えられた古い絵に当たらない。古い app-*.ico は消さない (どこかに写されたショートカットが指しているかもしれないため)。
# 記録: %LOCALAPPDATA%\PdfPageSplitter\logs\install.jsonl
param([switch]$Uninstall)

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$ErrorActionPreference = 'Stop'

$root     = Split-Path -Parent $PSScriptRoot
$dist     = Join-Path $root 'dist'
$dest     = Join-Path $env:LOCALAPPDATA 'Programs\PdfPageSplitter'
$exe      = Join-Path $dest 'PdfPageSplitter.exe'
$startLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'PDF ページ分割.lnk'
$sendLnk  = Join-Path ([Environment]::GetFolderPath('SendTo')) 'PDF をページごとに分割.lnk'
$iconSrc  = Join-Path $root 'src\PdfPageSplitter\app.ico'
$pinned   = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
$logDir   = Join-Path $env:LOCALAPPDATA 'PdfPageSplitter\logs'
$runId    = [Guid]::NewGuid().ToString('N').Substring(0, 8)

function Write-Log([string]$phase, [bool]$ok, [long]$ms, [string]$detail) {
    try {
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        $row = [ordered]@{ ts = (Get-Date).ToString('o'); requestId = $runId; phase = $phase; ok = $ok; ms = $ms; detail = $detail }
        $line = ($row | ConvertTo-Json -Compress) + "`n"
        [IO.File]::AppendAllText((Join-Path $logDir 'install.jsonl'), $line, (New-Object Text.UTF8Encoding($false)))
    } catch { }
}

function Step([string]$phase, [scriptblock]$body) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $detail = & $body
        Write-Log $phase $true $sw.ElapsedMilliseconds "$detail"
        Write-Output ("[{0}] ok {1} ms  {2}" -f $phase, $sw.ElapsedMilliseconds, $detail)
    } catch {
        Write-Log $phase $false $sw.ElapsedMilliseconds $_.Exception.Message
        Write-Output ("[{0}] NG {1} ms  {2}" -f $phase, $sw.ElapsedMilliseconds, $_.Exception.Message)
        exit 1
    }
}

function Assert-NotRunning {
    $running = Get-Process -Name 'PdfPageSplitter' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }
    if ($running) { throw 'アプリが起動中です。閉じてからもう一度実行してください。' }
}

function New-Shortcut([string]$path, [string]$arguments, [string]$description) {
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($path)
    $lnk.TargetPath = $exe
    $lnk.Arguments = $arguments
    $lnk.WorkingDirectory = $dest
    $lnk.Description = $description
    $lnk.IconLocation = $script:iconLocation
    $lnk.Save()
}

if ($Uninstall) {
    Step 'uninstall' {
        Assert-NotRunning
        $removed = @()
        foreach ($p in @($startLnk, $sendLnk)) { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force; $removed += (Split-Path -Leaf $p) } }
        if (Test-Path -LiteralPath $dest) { Remove-Item -LiteralPath $dest -Recurse -Force; $removed += $dest }
        if ($removed.Count -eq 0) { 'もともと入っていません' } else { '消したもの: ' + ($removed -join ' / ') }
    }
    exit 0
}

Step 'install.copy' {
    if (-not (Test-Path -LiteralPath (Join-Path $dist 'PdfPageSplitter.exe'))) { throw "発行物がありません: $dist (先に build.ps1)" }
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    # 前回までに退避した古い exe を片付ける (まだ動いていて消せないものは残す)
    Get-ChildItem -LiteralPath $dest -Filter 'PdfPageSplitter.old-*.exe' | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
    $note = ''
    $running = Get-Process -Name 'PdfPageSplitter' -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe }
    if ($running) {
        Rename-Item -LiteralPath $exe -NewName ("PdfPageSplitter.old-$runId.exe")
        $note = ' / 起動中のアプリは古い版のまま (開き直すと新しい版になる)'
    }
    Copy-Item -Path (Join-Path $dist '*') -Destination $dest -Recurse -Force
    $v = (Get-Item -LiteralPath $exe).VersionInfo.ProductVersion
    "$exe (版 $v)$note"
}
$script:iconLocation = "$exe,0"
Step 'install.icon' {
    if (-not (Test-Path -LiteralPath $iconSrc)) { return "アイコンの元 ($iconSrc) が無いので exe の絵を使う" }
    $hash = (Get-FileHash -LiteralPath $iconSrc -Algorithm SHA256).Hash.Substring(0, 8).ToLower()
    $ico = Join-Path $dest "app-$hash.ico"
    $state = '既にある'
    if (-not (Test-Path -LiteralPath $ico)) { Copy-Item -LiteralPath $iconSrc -Destination $ico; $state = '新しく置いた' }
    $script:iconLocation = "$ico,0"
    "$ico ($state)"
}
Step 'install.shortcuts' {
    New-Shortcut $startLnk '' 'PDF を 1 ページずつ別のファイルに分ける'
    New-Shortcut $sendLnk '--run' '選んだ PDF を 1 ページずつ別のファイルに分ける'
    # タスクバーにピン留めされていたら、その写しのアイコンも同じものへ向け直す
    $repinned = 0
    if (Test-Path -LiteralPath $pinned) {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($file in (Get-ChildItem -LiteralPath $pinned -Filter '*.lnk')) {
            $lnk = $shell.CreateShortcut($file.FullName)
            if ($lnk.TargetPath -eq $exe -and $lnk.IconLocation -ne $script:iconLocation) { $lnk.IconLocation = $script:iconLocation; $lnk.Save(); $repinned++ }
        }
    }
    (Split-Path -Leaf $startLnk) + ' / ' + (Split-Path -Leaf $sendLnk) + " / アイコン $script:iconLocation" + $(if ($repinned) { " / ピン留め $repinned 件も更新" } else { '' })
}
