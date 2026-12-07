param(
    [string]$TestName = "ALL",
    [int]$FifoAsync = 1,
    [int]$WriteWidth = 32,
    [int]$ReadWidth = 32,
    [int]$WriteDepth = 64,
    [int]$FwftMode = 1,
    [int]$SyncStages = 2,
    [int]$ProgFull = 48,
    [int]$ProgEmpty = 8,
    [int]$FirstWordMsb = 1,
    [string]$MetricsFile = "build/uvm_depth_metrics.csv"
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Set-Location $root

if (!(Test-Path 'build')) { New-Item -ItemType Directory -Path 'build' | Out-Null }

if (!(Get-Command vlog -ErrorAction SilentlyContinue)) {
    if (Test-Path 'C:\modeltech64_10.5\win64\vlog.exe') {
        $env:Path = "C:\modeltech64_10.5\win64;$env:Path"
    } else {
        throw "ModelSim vlog not found"
    }
}
if ($env:FIFO_GCC_BIN -and (Test-Path $env:FIFO_GCC_BIN)) {
    $env:Path = "$env:FIFO_GCC_BIN;$env:Path"
} elseif (Test-Path 'C:\Qt\Tools\mingw730_64\bin\gcc.exe') {
    $env:Path = "C:\Qt\Tools\mingw730_64\bin;$env:Path"
}

$simroot = Split-Path (Split-Path (Get-Command vlog).Source)
$lib = 'build/msim'
if (!(Test-Path $lib)) { vlib $lib }

vlog -work $lib (Get-ChildItem 'rtl/*.v').FullName | Out-Null
if ($LASTEXITCODE) { throw 'RTL compile failed' }

vlog -sv -work $lib +define+UVM_NO_DPI "+incdir+$simroot/verilog_src/uvm-1.2/src" `
    "$simroot/verilog_src/uvm-1.2/src/uvm_pkg.sv" `
    tb/uvm/fifo_if.sv tb/uvm/fifo_uvm_pkg.sv tb/uvm/uvm_tb_top.sv | Out-Null
if ($LASTEXITCODE) { throw 'UVM compile failed' }

function Invoke-UvmCase {
    param(
        [string]$TName, [int]$Async, [int]$WW, [int]$RW, [int]$WD,
        [int]$Fwft, [int]$PF, [int]$PE, [int]$Msb = 1, [string]$MFile = ""
    )
    $log = "build/uvm_${TName}_w${WW}r${RW}d${WD}f${Fwft}.log"
    $vargs = @('-c', '-lib', $lib, 'uvm_tb_top',
        "-gFIFO_ASYNC=$Async", "-gWRITE_WIDTH=$WW", "-gREAD_WIDTH=$RW",
        "-gWRITE_DEPTH=$WD", "-gFWFT_MODE=$Fwft", "-gSYNC_STAGES=$SyncStages",
        "-gPROG_FULL_THRESH=$PF", "-gPROG_EMPTY_THRESH=$PE", "-gFIRST_WORD_MSB=$Msb",
        "+UVM_TESTNAME=$TName", '-l', $log)
    if ($MFile) { $vargs += "+METRICS_FILE=$MFile" }
    $vargs += @('-do', 'run -all; quit -f')

    & vsim @vargs | Out-Null
    if ($LASTEXITCODE) { throw "vsim exited $LASTEXITCODE on $TName (see $log)" }
    if (!(Select-String -Path $log -Pattern '\[PASS\]')) {
        Get-Content $log | Select-Object -Last 30
        throw "UVM PASS not found in $log"
    }
    if (Select-String -Path $log -Pattern 'FIFO_ASSERT|UVM_(FATAL|ERROR)\s*:\s*[1-9]') {
        Get-Content $log | Select-String -Pattern 'ERROR|FATAL|ASSERT'
        throw "UVM reported errors in $log"
    }
    $sum = (Select-String -Path $log -Pattern '\[SB_SUMMARY\]|\[COV\]').Line
    Write-Host "PASS [$TName] (Async=$Async W=${WW}->${RW} D=$WD FWFT=$Fwft)"
    foreach ($s in $sum) { Write-Host "  $s" }
}

if ($TestName -eq "ALL") {
    if (Test-Path $MetricsFile) { Remove-Item $MetricsFile }
    Set-Content -Path $MetricsFile -Value "case_name,core,pdf_min_depth,fifo_depth,peak_live_occ,first_lat_ns,burst_dur_ns,wr_words,rd_words" -Encoding ascii

    # All 8 distinct depth scenarios from fifodepthcalculationmadeeasy2.pdf (Cases 1..10)
    # Note: Case 5 & 7 use WRITE_DEPTH=16 (matching Xilinx FIFO Generator min depth=16
    # to cover 2-FF CDC + BRAM round-trip latency with zero full-backpressure stalls).
    Invoke-UvmCase "fifo_pdf_case1_test"    1 32  32   64   1 48  8 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case3_test"    1 32  32  128   1 96 16 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case5_test"    1 32  32   16   1 12  2 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case6_test"    1 32  32   32   1 24  4 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case7_test"    1 32  32   16   1 12  2 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case8_test"    1 32  32   64   1 48  8 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case9_test"    1 32  32   64   1 48  8 1 $MetricsFile
    Invoke-UvmCase "fifo_pdf_case10_test"   1 32  32  128   1 96 16 1 $MetricsFile

    # Also verify Standard mode (FWFT=0) on Case 1 & Flag/Ovf/Udf/Reset Stress (100% coverage)
    Invoke-UvmCase "fifo_pdf_case1_test"    1 32  32   64   0 48  8 1 ""
    Invoke-UvmCase "fifo_stress_flags_test" 1 32  32   32   1 24  4 1 ""
    Invoke-UvmCase "fifo_stress_flags_test" 1 32  32   32   0 24  4 1 ""

    # Asymmetric width tests: 32->256 (user's exact asyn_fifo_20260802 geometry) & 256->32
    Invoke-UvmCase "fifo_asym_test"         1 32 256  256   1 192 8 1 ""
    Invoke-UvmCase "fifo_asym_test"         1 32 256  256   0 192 8 1 ""
    Invoke-UvmCase "fifo_asym_test"         1 256 32   32   1  24 8 1 ""
    Invoke-UvmCase "fifo_asym_test"         1 256 32   32   0  24 8 1 ""

    # Single-clock synchronous mode (FIFO_ASYNC=0) in both FWFT & Standard modes
    Invoke-UvmCase "fifo_sync_test"         0 32  32   32   1  24 4 1 ""
    Invoke-UvmCase "fifo_sync_test"         0 32  32   32   0  24 4 1 ""

    Write-Host "ALL 17 UVM 1.2 TESTCASES PASSED"
} else {
    Invoke-UvmCase $TestName $FifoAsync $WriteWidth $ReadWidth $WriteDepth $FwftMode $ProgFull $ProgEmpty $FirstWordMsb ""
}
