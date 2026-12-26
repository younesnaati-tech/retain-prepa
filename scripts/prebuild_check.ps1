param(
    [switch]$BuildWebWasm,
    [switch]$BuildApk
)

$ErrorActionPreference = "Stop"
$root = "C:\Users\younes\Desktop\QCM_MPSI"
$env:PYTHONPATH = $root

Set-Location $root
python "$root\scripts\check_all_packs.py"
if ($LASTEXITCODE -ne 0) {
    throw "Validation des packs ou manifest en echec."
}

Set-Location "$root\mobile-app"
if ($BuildWebWasm) {
    flutter build web --wasm
}
if ($BuildApk) {
    flutter build apk --release
}
