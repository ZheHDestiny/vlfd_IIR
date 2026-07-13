param(
    [switch]$OpenWave,
    [string]$TraceCsv = "",
    [int]$TraceStart = 0,
    [int]$TraceCount = 1000,
    [string]$TestMode = "all"
)

$ErrorActionPreference = "Stop"

$simDir = $PSScriptRoot
$rootDir = Split-Path -Parent $simDir
$srcFile = Join-Path $rootDir "src\hp_filter.v"
# prefer SystemVerilog tb when present
$tbFileSv = Join-Path $simDir "tb_hp_filter.sv"
$tbFileV = Join-Path $simDir "tb_hp_filter.v"
if (Test-Path $tbFileSv) {
    $tbFile = $tbFileSv
} elseif (Test-Path $tbFileV) {
    $tbFile = $tbFileV
} else {
    $tbFile = $tbFileV # will error later
}

# pattern for generated VCD(s)
$vcdPattern = Join-Path $simDir "tb_hp_filter_*.vcd"
$tbInputFile = Join-Path $simDir "tb_driver_input.txt"

if ([string]::IsNullOrWhiteSpace($TraceCsv)) {
    $TraceCsv = Join-Path $rootDir "test\driver_trace_generated_dense.csv"
}

if (-not (Test-Path $srcFile)) {
    throw "RTL file not found: $srcFile"
}
if (-not (Test-Path $tbFile)) {
    throw "Testbench file not found: $tbFile"
}
if ($TestMode -eq 'trace' -and -not (Test-Path $TraceCsv)) {
    throw "Trace CSV not found: $TraceCsv"
}

Push-Location $simDir
try {
    Remove-Item -ErrorAction SilentlyContinue "tb_hp_filter*.vcd", "sim_hp", "sim_hp.vvp", "xvlog.pb", "xelab.pb", "xsim.jou", "xsim.log", "webtalk.log", "webtalk.jou"

    if ($TraceStart -lt 0) {
        throw "TraceStart must be >= 0"
    }
    if ($TraceCount -le 0) {
        throw "TraceCount must be > 0"
    }

    if ($TestMode -eq 'trace') {
        $rows = Import-Csv -Path $TraceCsv
        if (-not $rows -or $rows.Count -eq 0) {
            throw "Trace CSV has no rows: $TraceCsv"
        }
        if ($TraceStart -ge $rows.Count) {
            throw "TraceStart ($TraceStart) out of range, total rows=$($rows.Count)"
        }

        $end = [Math]::Min($rows.Count - 1, $TraceStart + $TraceCount - 1)
        $slice = $rows[$TraceStart..$end]
        $vals = foreach ($r in $slice) {
            [int]$r.input_sample
        }
        Set-Content -Path $tbInputFile -Value ($vals -join [Environment]::NewLine) -Encoding ascii
        Write-Host "[SIM] Generated TB input from trace: $tbInputFile (rows $TraceStart..$end)"
    }

    $hasIverilog = $null -ne (Get-Command iverilog -ErrorAction SilentlyContinue)
    $hasVvp = $null -ne (Get-Command vvp -ErrorAction SilentlyContinue)
    $hasXvlog = $null -ne (Get-Command xvlog -ErrorAction SilentlyContinue)
    $hasXelab = $null -ne (Get-Command xelab -ErrorAction SilentlyContinue)
    $hasXsim = $null -ne (Get-Command xsim -ErrorAction SilentlyContinue)

    if ($hasIverilog -and $hasVvp) {
        Write-Host "[SIM] Using Icarus Verilog (iverilog + vvp)..."
        & iverilog -o sim_hp.vvp $srcFile $tbFile
        if ($TestMode -ne "") {
            $env:TESTMODE = $TestMode
        }
        & vvp sim_hp.vvp
        Remove-Item Env:TESTMODE -ErrorAction SilentlyContinue
    }
    elseif ($hasXvlog -and $hasXelab -and $hasXsim) {
        Write-Host "[SIM] Using Vivado command-line simulator (xvlog + xelab + xsim)..."
        # if tb is SystemVerilog (.sv) enable -sv flag
        if ($tbFile.ToLower().EndsWith('.sv')) {
            Write-Host "[SIM] xvlog: enabling -sv for SystemVerilog testbench"
            & xvlog -sv $srcFile $tbFile
        } else {
            & xvlog $srcFile $tbFile
        }
        & xelab tb_hp_filter -s tb_hp_filter_sim
        if ($TestMode -ne "") {
            $env:TESTMODE = $TestMode
        }
        & xsim tb_hp_filter_sim -runall
        Remove-Item Env:TESTMODE -ErrorAction SilentlyContinue
    }
    else {
        throw "No supported simulator found. Install Icarus Verilog or ensure Vivado CLI tools are in PATH."
    }

    $vcds = Get-ChildItem -Path $vcdPattern -ErrorAction SilentlyContinue
    if (-not $vcds -or $vcds.Count -eq 0) {
        throw "Simulation finished, but no tb_hp_filter_*.vcd files were generated in $simDir"
    }

    $vcdNames = $vcds | ForEach-Object { $_.Name }
    Write-Host "[OK] VCD(s) generated: $($vcdNames -join ', ')"

    if ($OpenWave) {
        # open the first VCD found
        $firstVcd = $vcds[0].FullName
        & (Join-Path $simDir "open_vcd.ps1") -VcdPath $firstVcd
    }
}
finally {
    Pop-Location
}
