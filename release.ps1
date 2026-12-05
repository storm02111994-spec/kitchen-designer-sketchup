# Phát hành bản mới lên GitHub
#   1. Sửa VERSION trong src\kitchen_designer\version.rb (ví dụ 1.2.0)
#   2. .\release.ps1 -Notes "- Thêm tủ góc L`n- Sửa lỗi ..."
# Script sẽ: đóng gói .rbz, cập nhật update.json, commit + push, tạo GitHub Release kèm file .rbz.
param(
  [Parameter(Mandatory = $true)][string]$Notes,
  [switch]$Install
)
$ErrorActionPreference = 'Stop'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
Set-Location $PSScriptRoot

$repo = (& gh repo view --json nameWithOwner --jq .nameWithOwner).Trim()
$verLine = Get-Content 'src\kitchen_designer\version.rb' -Encoding UTF8 | Select-String "VERSION\s*=\s*'([^']+)'"
$version = $verLine.Matches[0].Groups[1].Value
$tag = "v$version"

& git rev-parse -q --verify "refs/tags/$tag" | Out-Null
if ($LASTEXITCODE -eq 0) { throw "Tag $tag đã tồn tại. Hãy tăng VERSION trong version.rb trước." }

if (Test-Path -LiteralPath $Notes -PathType Leaf) { $Notes = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $Notes), [Text.Encoding]::UTF8) }
$Notes = $Notes.Replace('`n', "`n").Trim()
& "$PSScriptRoot\build.ps1" -Notes $Notes -BaseUrl "https://github.com/$repo/releases/download/$tag/" -Install:$Install
Copy-Item 'dist\update.json' 'update.json' -Force

& git add -A
& git commit -m "Phát hành $tag"
& git tag $tag
& git push origin HEAD --tags
if ($LASTEXITCODE -ne 0) { throw 'git push thất bại.' }

& gh release create $tag "dist\KitchenDesigner_$tag.rbz" --title "Kitchen Designer $tag" --notes $Notes
if ($LASTEXITCODE -ne 0) { throw 'Tạo GitHub Release thất bại.' }
Write-Output "Đã phát hành ${tag}: https://github.com/$repo/releases/tag/$tag"
