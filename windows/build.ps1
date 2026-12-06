# Windows でテストと発行を行う (PowerShell で windows\build.ps1)。
#   -TestOnly  テストだけ
#   -SkipTests 発行だけ
# 発行物: <リポジトリ>\dist\PdfPageSplitter.exe (1 ファイル・.NET デスクトップ ランタイムは PC に入っているものを使う)
param([switch]$TestOnly, [switch]$SkipTests)

[Console]::OutputEncoding = [Text.Encoding]::UTF8
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root
$env:DOTNET_NOLOGO = '1'
$env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
$env:DOTNET_CLI_UI_LANGUAGE = 'en'

function Step([string]$name, [scriptblock]$body) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    & $body
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        Write-Output ("[{0}] NG exit={1} {2} ms" -f $name, $code, $sw.ElapsedMilliseconds)
        exit $code
    }
    Write-Output ("[{0}] ok {1} ms" -f $name, $sw.ElapsedMilliseconds)
}

if (-not $SkipTests) {
    Step 'test' { dotnet run --project tests\PdfPageSplitter.Tests -c Release -v q }
}
if (-not $TestOnly) {
    Step 'publish' {
        dotnet publish src\PdfPageSplitter -c Release -r win-x64 --self-contained false `
            -p:PublishSingleFile=true -p:DebugType=none -o dist -v q
    }
    Get-ChildItem dist | ForEach-Object { Write-Output ("  dist\{0}  {1:N0} bytes" -f $_.Name, $_.Length) }
}
