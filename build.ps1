# Đóng gói Kitchen Designer thành .rbz và tạo update.json
#   .\build.ps1                                   -> dist\KitchenDesigner_vX.Y.Z.rbz + dist\update.json
#   .\build.ps1 -Notes "- Thêm tủ góc"            -> ghi chú hiển thị cho người dùng khi cập nhật
#   .\build.ps1 -BaseUrl "https://host/folder/"   -> thư mục online chứa file .rbz
#   .\build.ps1 -Install                          -> cài thẳng vào SketchUp 2024 trên máy này
param(
  [string]$Notes = "",
  [string]$BaseUrl = "",
  [switch]$Install
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$root = $PSScriptRoot
$src  = Join-Path $root 'src'
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

$verLine = Get-Content (Join-Path $src 'kitchen_designer\version.rb') -Encoding UTF8 | Select-String "VERSION\s*=\s*'([^']+)'"
$version = $verLine.Matches[0].Groups[1].Value
$name = "KitchenDesigner_v$version.rbz"
$out  = Join-Path $dist $name
if (Test-Path $out) { Remove-Item $out -Confirm:$false }

$zip = [IO.Compression.ZipFile]::Open($out, 'Create')
try {
  Get-ChildItem $src -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring($src.Length + 1).Replace('\', '/')
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $rel)
  }
} finally { $zip.Dispose() }

if ($BaseUrl -and -not $BaseUrl.EndsWith('/')) { $BaseUrl += '/' }
$manifest = [ordered]@{ version = $version; url = "$BaseUrl$name"; notes = $Notes } | ConvertTo-Json
[IO.File]::WriteAllText((Join-Path $dist 'update.json'), $manifest, (New-Object Text.UTF8Encoding $false))

Write-Output "Đã tạo: $out"
Write-Output "Đã tạo: $(Join-Path $dist 'update.json')"

if ($Install) {
  $plugins = Join-Path $env:APPDATA 'SketchUp\SketchUp 2024\SketchUp\Plugins'
  Copy-Item (Join-Path $src 'kitchen_designer.rb') $plugins -Force
  Copy-Item (Join-Path $src 'kitchen_designer') $plugins -Recurse -Force
  Write-Output "Đã cài vào: $plugins"
}
