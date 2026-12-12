param(
    [switch]$SkipSim,
    [switch]$SkipSynth
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Set-Location $root

$vivado = 'C:\Xilinx\Vivado\2022.2\bin\vivado.bat'
if (!(Test-Path $vivado)) {
    $cmd = Get-Command vivado -ErrorAction SilentlyContinue
    if ($cmd) { $vivado = $cmd.Source } else { throw "Vivado executable not found" }
}

$python = 'C:\Python310\python.exe'
if (!(Test-Path $python)) {
    $cmd = Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { $python = $cmd.Source } else { throw "Python executable not found" }
}

$options = @()
if (-not $SkipSim) {
    Write-Host "Running UVM 1.2 suite to generate build/uvm_depth_metrics.csv..."
    & .\scripts\run_uvm.ps1 -TestName ALL
    if ($LASTEXITCODE) { throw "UVM suite failed" }
}

if (-not $SkipSim) {
    Write-Host "Running Xilinx FIFO Generator v13.2 behavioral benchmark in Vivado XSim..."
    & $vivado -mode batch -nojournal -nolog -source bench/vivado/xfifo_sim.tcl
    if ($LASTEXITCODE) { throw "Vivado XSim benchmark failed" }
    $options += "--fresh-sim"
}

if (-not $SkipSynth) {
    Write-Host "Running Vivado Artix-7 OOC synthesis comparison..."
    & $vivado -mode batch -nojournal -nolog -source bench/vivado/synth_compare.tcl
    if ($LASTEXITCODE) { throw "Vivado OOC synthesis comparison failed" }
    $options += "--fresh-synth"
}

Write-Host "Parsing metrics and generating comparison figures..."
& $python bench/compare.py @options
if ($LASTEXITCODE) { throw "bench/compare.py failed" }

Write-Host "BENCHMARK SUITE COMPLETE."
