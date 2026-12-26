$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$publish = Join-Path $root 'dist/native'
$zip = Join-Path $root 'dist/CatCursor-Windows-x64.zip'
& "$PSScriptRoot/native/build.cmd"
if ($LASTEXITCODE -ne 0) { throw 'Native build failed' }
Compress-Archive -LiteralPath "$publish/CatCursor.exe","$root/LICENSE","$root/README.md" -DestinationPath $zip -Force
Get-FileHash -LiteralPath $zip -Algorithm SHA256
