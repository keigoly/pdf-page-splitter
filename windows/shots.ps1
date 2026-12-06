# 発行済みの dist\PdfPageSplitter.exe の画面を PNG に保存する (デスクトップにログインした状態で実行する)。
# アプリの --screenshot は窓を画面の外に・前面に出さずに開くので、利用者の作業の邪魔をしない。
# 保存先: <リポジトリ>\artifacts\shots\ (dark-/light- の empty・files・done、dark-password、light-password-wrong、log.txt)
# 使う PDF: tests\PdfPageSplitter.Tests\fixtures\ の実物 (一時フォルダーへ写して使い、終わったら消す)
#   -Samples <フォルダー>  README 用。そのフォルダーの見本の PDF (docs\images\make_samples.py) を使い、pub-*.png を保存する。
#                          保存先は「元の PDF と同じ場所」のままにするので、画面にフォルダーの名前が写らない
param([string]$Samples = '')

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot
$exe  = Join-Path $root 'dist\PdfPageSplitter.exe'
$out  = Join-Path $root 'artifacts\shots'
$work = Join-Path $env:TEMP 'pdf-page-splitter-shots'
$log  = Join-Path $out 'log.txt'

if (-not (Test-Path -LiteralPath $exe)) { exit 1 }
if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $work 'in'), $out | Out-Null
Copy-Item -Path (Join-Path $root 'tests\PdfPageSplitter.Tests\fixtures\*.pdf') -Destination (Join-Path $work 'in')

function Shot([string]$name, [string[]]$arguments) {
    $p = Start-Process -FilePath $exe -ArgumentList $arguments -Wait -PassThru
    Add-Content -Path $log -Encoding UTF8 -Value ("{0} exit={1}" -f $name, $p.ExitCode)
}
function Quote([string]$s) { '"' + $s + '"' }

$all = Get-ChildItem (Join-Path $work 'in') -Filter *.pdf | ForEach-Object { Quote $_.FullName }
# パスワードを聞かれるもの (rc4-user) は、入力待ちで止まるので分割には回さない
$runnable = Get-ChildItem (Join-Path $work 'in') -Filter *.pdf | Where-Object { $_.Name -notmatch 'user' } | ForEach-Object { Quote $_.FullName }

Add-Content -Path $log -Encoding UTF8 -Value ("session=" + [Diagnostics.Process]::GetCurrentProcess().SessionId)
if ($Samples -ne '') {
    $pub = Join-Path $work 'pub'
    New-Item -ItemType Directory -Force -Path $pub | Out-Null
    Copy-Item -Path (Join-Path $Samples '*.pdf') -Destination $pub
    $files = Get-ChildItem $pub -Filter *.pdf | ForEach-Object { Quote $_.FullName }
    # パスワードを聞かれるものは、入力待ちで止まるので分割には回さない
    $open = Get-ChildItem $pub -Filter *.pdf | Where-Object { $_.Name -notmatch 'パスワード' } | ForEach-Object { Quote $_.FullName }
    foreach ($t in 'dark', 'light') {
        Shot "pub-$t-empty" @('--theme', $t, '--screenshot', (Quote (Join-Path $out "pub-$t-empty.png")))
        Shot "pub-$t-files" (@('--theme', $t, '--screenshot', (Quote (Join-Path $out "pub-$t-files.png"))) + $files)
        Shot "pub-$t-done"  (@('--theme', $t, '--screenshot', (Quote (Join-Path $out "pub-$t-done.png")), '--run') + $open)
        Get-ChildItem $pub -Directory | Remove-Item -Recurse -Force
    }
    Shot 'pub-dark-password' @('--theme', 'dark', '--screenshot-password', (Quote (Join-Path $out 'pub-dark-password.png')))
    Shot 'pub-light-about' @('--theme', 'light', '--screenshot-about', (Quote (Join-Path $out 'pub-light-about.png')))
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    Set-Content -Path (Join-Path $out 'done.txt') -Value 'done'
    exit 0
}
foreach ($t in 'dark', 'light') {
    Shot "$t-empty" @('--theme', $t, '--screenshot', (Quote (Join-Path $out "$t-empty.png")))
    Shot "$t-files" (@('--theme', $t, '--screenshot', (Quote (Join-Path $out "$t-files.png"))) + $all)
    Shot "$t-done"  (@('--theme', $t, '--screenshot', (Quote (Join-Path $out "$t-done.png")), '--run', '--out', (Quote (Join-Path $work "out-$t"))) + $runnable)
}
Shot 'dark-password' @('--theme', 'dark', '--screenshot-password', (Quote (Join-Path $out 'dark-password.png')))
Shot 'dark-about' @('--theme', 'dark', '--screenshot-about', (Quote (Join-Path $out 'dark-about.png')))
Shot 'light-password-wrong' @('--theme', 'light', '--screenshot-password', (Quote (Join-Path $out 'light-password-wrong.png')), '--run')

Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
Set-Content -Path (Join-Path $out 'done.txt') -Value 'done'
