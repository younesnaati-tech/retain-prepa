$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$repoRoot    = "C:\Users\younes\Desktop\QCM_MPSI"
$manifestUrl = "https://github.com/younesnaati-tech/retain-prepa/releases/download/packs-latest/manifest.json"
$otaDir      = Join-Path $repoRoot "ota_release"
$assetsDir   = Join-Path $repoRoot "mobile-app\assets\packs"
$publishPs1  = Join-Path $repoRoot "scripts\publish_ota.ps1"
$updateMan   = Join-Path $repoRoot "scripts\update_manifest.py"
$pythonExe   = "C:\Users\younes\Desktop\QCM_MPSI_flop\venv\Scripts\python.exe"
$adb         = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
$pkg         = "com.example.mobile_app"

if (Test-Path -LiteralPath $assetsDir) {
  Get-ChildItem -LiteralPath $assetsDir -Filter "mpsi-*.json" | ForEach-Object {
    $dest = Join-Path $otaDir $_.Name
    if (-not (Test-Path -LiteralPath $dest)) {
      Copy-Item -LiteralPath $_.FullName -Destination $dest
      Write-Host "Copie vers ota_release : $($_.Name)"
    }
  }
}

if (Test-Path -LiteralPath $updateMan) {
  Get-ChildItem -LiteralPath $otaDir -Filter "mpsi-*.json" | ForEach-Object {
    & $pythonExe $updateMan --packs-dir $otaDir --file $_.FullName
  }
}

Get-ChildItem -LiteralPath $otaDir -Filter "mpsi-*.json" | ForEach-Object {
  $j = Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
  [PSCustomObject]@{
    File      = $_.Name
    Matiere   = $j.matiere
    Chapitre  = $j.chapitre
    Questions = @($j.questions).Count
  }
} | Format-Table -AutoSize

powershell.exe -NoProfile -ExecutionPolicy Bypass -File $publishPs1

try {
  $remote = Invoke-RestMethod -Uri $manifestUrl -TimeoutSec 15
  Write-Host "Manifest distant OK : $manifestUrl"
} catch {
  Write-Warning "Verification manifest distant impossible : $($_.Exception.Message)"
}

if (Test-Path -LiteralPath $adb) {
  $devices = & $adb devices 2>$null | Select-String "device$"
  if ($devices) {
    & $adb shell "am force-stop $pkg; monkey -p $pkg -c android.intent.category.LAUNCHER 1"
  }
}
