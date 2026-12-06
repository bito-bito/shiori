# Flutter 启动包装：把缓存/临时目录都指到工作区内，避开受限环境对用户目录的写入限制。
# 用法：powershell -ExecutionPolicy Bypass -File tools/fl.ps1 <flutter 子命令...>
$ErrorActionPreference = 'Stop'

$root = 'C:\ddsh'
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'   # 国内镜像，比 googleapis 快 20 倍
$env:APPDATA      = Join-Path $root 'appdata'
$env:LOCALAPPDATA = Join-Path $root 'localappdata'
$env:TEMP         = Join-Path $root 'temp'
$env:TMP          = Join-Path $root 'temp'
$env:PUB_CACHE    = Join-Path $root 'pub-cache'

foreach ($d in @($env:APPDATA, $env:LOCALAPPDATA, $env:TEMP, $env:PUB_CACHE)) {
    New-Item -ItemType Directory -Force -Path $d | Out-Null
}

$flutter = Join-Path $root 'flutter\bin\flutter.bat'
if (-not (Test-Path $flutter)) { throw "找不到 Flutter：$flutter" }

& $flutter @args
exit $LASTEXITCODE
