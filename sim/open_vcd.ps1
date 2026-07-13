param(
    [string]$VcdPath = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($VcdPath)) {
    $VcdPath = Join-Path $PSScriptRoot "tb_hp_filter.vcd"
}

if (-not (Test-Path $VcdPath)) {
    throw "VCD file not found: $VcdPath"
}

$gtkwaveCmd = Get-Command gtkwave -ErrorAction SilentlyContinue
if ($null -eq $gtkwaveCmd) {
    $gtkwaveCmd = Get-Command gtkwave.exe -ErrorAction SilentlyContinue
}

if ($null -ne $gtkwaveCmd) {
    Start-Process -FilePath $gtkwaveCmd.Source -ArgumentList "`"$VcdPath`""
    Write-Host "[OK] GTKWave opened: $VcdPath"
    exit 0
}

$commonPath = "C:\Program Files\gtkwave\bin\gtkwave.exe"
if (Test-Path $commonPath) {
    Start-Process -FilePath $commonPath -ArgumentList "`"$VcdPath`""
    Write-Host "[OK] GTKWave opened: $VcdPath"
    exit 0
}

throw "Cannot find gtkwave executable. Add GTKWave to PATH or edit open_vcd.ps1 with your gtkwave.exe path."
