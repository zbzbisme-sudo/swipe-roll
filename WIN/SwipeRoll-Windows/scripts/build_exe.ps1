$ErrorActionPreference = "Stop"

Write-Host "1/2 正在检查 .NET 8 SDK..."
dotnet --version

Write-Host "2/2 正在编译独立单文件 Windows 应用 (dist\SwipeRoll.exe)..."
dotnet publish SwipeRoll.Win.csproj `
  -c Release `
  -r win-x64 `
  --self-contained true `
  -p:PublishSingleFile=true `
  -p:IncludeNativeLibrariesForSelfExtract=true `
  -o dist

Write-Host "打包完成：$(Resolve-Path dist\SwipeRoll.exe)"
