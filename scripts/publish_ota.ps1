param(
  [string]$Repo           = "younesnaati-tech/retain-prepa",
  [string]$SourcePacksDir = "C:\Users\younes\Desktop\QCM_MPSI\mobile-app\assets\packs",
  [string]$ReleaseDir     = "C:\Users\younes\Desktop\QCM_MPSI\ota_release",
  [string]$Tag            = "packs-latest"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

New-Item -ItemType Directory -Force -Path $ReleaseDir | Out-Null

# 1. Copier les packs JSON (hors manifest)
Get-ChildItem $SourcePacksDir -Filter "*.json" |
  Where-Object Name -ne "manifest.json" |
  Copy-Item -Destination $ReleaseDir -Force

# 2. Calculer SHA-256 et écrire manifest.json (UTF-8 sans BOM)
$packs = @(
  Get-ChildItem $ReleaseDir -Filter "*.json" |
    Where-Object Name -ne "manifest.json" |
    ForEach-Object {
      @{
        file   = $_.Name
        sha256 = (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower()
      }
    }
)

$manifestObj = [ordered]@{
  version    = [int][DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
  updated_at = (Get-Date).ToUniversalTime().ToString("o")
  packs      = $packs
}
$manifestJson = $manifestObj | ConvertTo-Json -Depth 4
$manifestPath = Join-Path $ReleaseDir "manifest.json"
[System.IO.File]::WriteAllText($manifestPath, $manifestJson, [System.Text.UTF8Encoding]::new($false))

# 3. Publier / écraser les assets sur GitHub Releases
$files = @(Get-ChildItem $ReleaseDir -Filter "*.json" | ForEach-Object { $_.FullName })
if ($files.Count -eq 0) {
  throw "Aucun fichier .json trouvé dans $ReleaseDir"
}

& gh release view $Tag -R $Repo *> $null
if ($LASTEXITCODE -ne 0) {
  & gh release create $Tag $files -R $Repo --title "QCM Packs (Auto OTA)" --notes "Publication automatique OTA"
} else {
  & gh release upload $Tag $files -R $Repo --clobber
}