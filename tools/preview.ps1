# 在局域网里预览：构建 Flutter Web 并用 Node 起一个静态服务。
# 用法：powershell -ExecutionPolicy Bypass -File tools/preview.ps1
$ErrorActionPreference = 'Stop'

$flutter = 'C:\ddsh\flutter\bin\flutter.bat'
if (-not (Test-Path $flutter)) { throw "找不到 Flutter：$flutter" }

# 国内镜像，避免从 storage.googleapis.com 拉产物（实测慢 20 倍）
$env:FLUTTER_STORAGE_BASE_URL = 'https://storage.flutter-io.cn'

Push-Location (Split-Path $PSScriptRoot -Parent)
try {
    & $flutter build web --release --base-href /
    if ($LASTEXITCODE -ne 0) { throw "flutter build web 失败（$LASTEXITCODE）" }
    node tools/serve.js 8080 build/web
}
finally {
    Pop-Location
}
