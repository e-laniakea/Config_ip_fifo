$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Set-Location $root

if (!(Test-Path 'build'))   { New-Item -ItemType Directory -Path 'build'   | Out-Null }
if (!(Test-Path 'results')) { New-Item -ItemType Directory -Path 'results' | Out-Null }

if (!(Get-Command vlog -ErrorAction SilentlyContinue)) {
    if (Test-Path 'C:\modeltech64_10.5\win64\vlog.exe') {
        $env:Path = "C:\modeltech64_10.5\win64;$env:Path"
    } else {
        throw "ModelSim vlog not found"
    }
}

$lib = 'build/msim_sweep'
if (!(Test-Path $lib)) { vlib $lib }
$rtl = (Get-ChildItem 'rtl/*.v').FullName

vlog -work $lib $rtl | Out-Null
if ($LASTEXITCODE) { throw 'RTL compile failed' }
vlog -sv -work $lib tb/sweep/sweep_tb.sv tb/sweep/axis_tb.sv | Out-Null
if ($LASTEXITCODE) { throw 'Sweep TB compile failed' }

# Matrix: (async, WW, RW, WD, fwft, sync_stages, use_bram, msb)
$cases = @(
    @(1,  8,   8,  16, 0, 2, 0, 1),
    @(1,  8,   8,  16, 1, 2, 0, 1),
    @(1, 32,  32,  64, 0, 2, 1, 1),
    @(1, 32,  32,  64, 1, 2, 1, 1),
    @(1, 32,  32,  64, 1, 3, 1, 1),
    @(1, 32,  32,  64, 0, 2, 0, 1),
    @(1, 32,  32,  64, 1, 2, 0, 1),
    @(0, 32,  32,  64, 0, 2, 1, 1),
    @(0, 32,  32,  64, 1, 2, 1, 1),
    @(0, 32,  32,  32, 1, 2, 0, 1),
    @(1, 16,  32,  32, 0, 2, 1, 1),
    @(1, 16,  32,  32, 1, 2, 1, 1),
    @(1, 32,  16,  16, 0, 2, 1, 1),
    @(1, 32,  16,  16, 1, 2, 1, 1),
    @(1, 16,  64,  64, 0, 2, 1, 1),
    @(1, 16,  64,  64, 1, 2, 1, 0),
    @(1, 64,  16,  16, 0, 2, 1, 1),
    @(1, 64,  16,  16, 1, 2, 1, 0),
    @(1, 32, 256, 128, 0, 2, 1, 1),
    @(1, 32, 256, 128, 1, 2, 1, 1),
    @(1, 32, 256, 128, 1, 2, 1, 0),
    @(1,256,  32,  16, 0, 2, 1, 1),
    @(1,256,  32,  16, 1, 2, 1, 1),
    @(1,256,  32,  16, 1, 2, 1, 0),
    @(0, 32, 256, 128, 1, 2, 1, 1),
    @(0,256,  32,  16, 1, 2, 1, 1)
)

$lines = @()
foreach ($c in $cases) {
    $a,$ww,$rw,$wd,$fw,$ss,$br,$msb = $c
    $res = vsim -c -lib $lib sweep_tb "-gFIFO_ASYNC=$a" "-gWRITE_WIDTH=$ww" "-gREAD_WIDTH=$rw" `
        "-gWRITE_DEPTH=$wd" "-gFWFT_MODE=$fw" "-gSYNC_STAGES=$ss" "-gUSE_BRAM=$br" "-gFIRST_WORD_MSB=$msb" `
        -do 'run -all; quit -f'
    if ($LASTEXITCODE) { throw ($res -join "`n") }
    $m = $res | Select-String -Pattern '^#\s*(PASS .*)' | Select-Object -First 1
    if (!$m -or ($res -match 'Fatal:|Error:')) { throw ($res -join "`n") }
    $line = $m.Matches[0].Groups[1].Value.Trim()
    Write-Host $line
    $lines += $line
}

# Run AXI4-Stream wrapper test
$resAxis = vsim -c -lib $lib axis_tb -do 'run -all; quit -f'
if ($LASTEXITCODE) { throw ($resAxis -join "`n") }
$mA = $resAxis | Select-String -Pattern '^#\s*(PASS .*)' | Select-Object -First 1
if (!$mA -or ($resAxis -match 'Fatal:|Error:')) { throw ($resAxis -join "`n") }
$axisLine = $mA.Matches[0].Groups[1].Value.Trim()
Write-Host $axisLine
$lines += $axisLine

$lines | Set-Content results/sweep_summary.txt -Encoding ascii
Write-Host "ALL $($lines.Count) SWEEP + AXIS CONFIGURATIONS PASSED"
