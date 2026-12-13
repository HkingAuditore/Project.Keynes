# Run from a VS x64 developer shell. The Android target never selects a device implicitly.
param(
    [Parameter(Mandatory)][string]$Models,
    [ValidateSet('Windows','Android')][string]$Platform='Windows',
    [string]$Serial='',
    [string]$Ndk=$env:ANDROID_NDK_ROOT
)
$ErrorActionPreference='Stop'
$source=Join-Path $PSScriptRoot 'vectors.cpp'
$out=Join-Path ([IO.Path]::GetTempPath()) ('pkml-'+[guid]::NewGuid().ToString('N'))
New-Item -Type Directory -Path $out | Out-Null
function Check-Run { if ($LASTEXITCODE -ne 0) { throw "Command failed: $LASTEXITCODE" } }
if ($Platform -eq 'Windows') {
    & cl /nologo /std:c++17 /EHsc /O2 $source "/Fo:$out/vectors.obj" "/Fe:$out/vectors.exe"
    Check-Run
    foreach ($name in 'linear','tiny','small') {
        & "$out/vectors.exe" "$Models/$name.pkml" "$Models/$name.vectors"
        Check-Run
    }
} else {
    $cc=Join-Path $Ndk 'toolchains/llvm/prebuilt/windows-x86_64/bin/aarch64-linux-android26-clang++.cmd'
    & $cc -O2 -std=c++17 -static-libstdc++ $source -o "$out/vectors"
    Check-Run
    if (!$Serial) { Write-Output "Built $out/vectors; no device verification"; return }
    $abi=(& adb -s $Serial shell getprop ro.product.cpu.abi).Trim()
    Check-Run
    if ($abi -ne 'arm64-v8a') { throw "ARM64 required; found $abi" }
    $dir='/data/local/tmp/'+(Split-Path $out -Leaf)
    & adb -s $Serial shell mkdir $dir
    Check-Run
    & adb -s $Serial push "$out/vectors" "$dir/vectors"
    Check-Run
    & adb -s $Serial shell chmod 700 "$dir/vectors"
    Check-Run
    foreach ($name in 'linear','tiny','small') {
        & adb -s $Serial push "$Models/$name.pkml" "$Models/$name.vectors" "$dir/"
        Check-Run
        & adb -s $Serial shell "$dir/vectors" "$dir/$name.pkml" "$dir/$name.vectors"
        Check-Run
    }
}
