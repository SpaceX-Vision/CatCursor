$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$publish = Join-Path $root 'dist/windows'
$zip = Join-Path $root 'dist/CatCursor-Windows-x64.zip'
dotnet publish "$PSScriptRoot/CatCursor.csproj" -c Release -o $publish
if ($LASTEXITCODE -ne 0) { throw 'dotnet publish failed' }
Compress-Archive -LiteralPath "$publish/CatCursor.exe","$root/LICENSE","$root/README.md" -DestinationPath $zip -Force
Get-FileHash -LiteralPath $zip -Algorithm SHA256
