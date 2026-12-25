param(
    [int]$StartIndex = 0,
    [int]$Count = 100
)

$ErrorActionPreference = "Stop"

# ------------------------------------------------------------
# PROJECT PATHS
# ------------------------------------------------------------

$ProjectRoot = Split-Path -Parent $PSScriptRoot
Set-Location $ProjectRoot

$LogDirectory = Join-Path $ProjectRoot "logs\mnist_100"
$ResultsFile = Join-Path $LogDirectory "results.csv"
$SimulationFile = Join-Path $ProjectRoot "mnist_end_to_end_test.vvp"

New-Item -ItemType Directory -Force -Path $LogDirectory | Out-Null

# ------------------------------------------------------------
# CHECK REQUIRED TOOLS
# ------------------------------------------------------------

foreach ($Tool in @("python", "iverilog", "vvp")) {
    if (-not (Get-Command $Tool -ErrorAction SilentlyContinue)) {
        Write-Host "ERROR: $Tool was not found." -ForegroundColor Red
        Write-Host "Activate the OSS CAD Suite environment and try again."
        exit 1
    }
}

# ------------------------------------------------------------
# RUN EXTERNAL COMMAND AND CAPTURE OUTPUT
# ------------------------------------------------------------

function Invoke-NativeCommand {
    param(
        [string]$FilePath,
        [string[]]$Arguments
    )

    $Output = & $FilePath @Arguments 2>&1
    $ExitCode = $LASTEXITCODE

    $OutputText = ($Output | ForEach-Object {
        $_.ToString()
    }) -join "`r`n"

    if ($ExitCode -ne 0) {
        throw @"
Command failed:
$FilePath $($Arguments -join ' ')

Exit code: $ExitCode

Output:
$OutputText
"@
    }

    return $OutputText
}

# ------------------------------------------------------------
# COMPILE END-TO-END TESTBENCH
# ------------------------------------------------------------

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "COMPILING MNIST END-TO-END TESTBENCH"
Write-Host "========================================" -ForegroundColor Cyan

$CompileArguments = @(
    "-g2012",
    "-Wall",
    "-s", "mnist_end_to_end_tb",
    "-o", $SimulationFile,

    "hardware\rtl\mac_pe.v",
    "hardware\rtl\systolic_pe.v",
    "hardware\rtl\systolic_array_accum.v",
    "hardware\rtl\accumulator_buffer.v",
    "hardware\rtl\k_tile_accumulator_controller.v",
    "hardware\rtl\simd_postprocess.v",
    "hardware\rtl\accelerator_streaming_simd_top.v",
    "hardware\tb\mnist_end_to_end_tb.v"
)

try {
    $CompileOutput = Invoke-NativeCommand `
        -FilePath "iverilog" `
        -Arguments $CompileArguments

    Write-Host "Compilation successful." -ForegroundColor Green
}
catch {
    Write-Host "COMPILATION FAILED" -ForegroundColor Red
    Write-Host $_.Exception.Message
    exit 1
}

# ------------------------------------------------------------
# VALIDATION RESULT STORAGE
# ------------------------------------------------------------

$Results = @()

$VerifiedCount = 0
$FailedCount = 0
$ErrorCount = 0

$EndIndex = $StartIndex + $Count - 1

# ------------------------------------------------------------
# RUN VALIDATION FOR EACH IMAGE
# ------------------------------------------------------------

for ($Image = $StartIndex; $Image -le $EndIndex; $Image++) {

    Write-Host ""
    Write-Host "========================================" -ForegroundColor Cyan
    Write-Host "VALIDATING IMAGE ${Image}"
    Write-Host "========================================" -ForegroundColor Cyan

    $ImageLog = @()

    $ExpectedLabel = -1
    $ChecksPassed = 0
    $ChecksFailed = 0
    $Status = "ERROR"

    try {

        # ----------------------------------------------------
        # STEP 1: EXPORT FIRST-LAYER TILES
        # ----------------------------------------------------

        Write-Host "Exporting first-layer tiles..."

        $FirstOutput = Invoke-NativeCommand `
            -FilePath "python" `
            -Arguments @(
                "software\mnist\export_first_layer_tiles.py",
                "--image-index",
                "$Image"
            )

        $ImageLog += "FIRST-LAYER TILE EXPORT"
        $ImageLog += $FirstOutput

        if ($FirstOutput -notmatch "Expected label:\s*(\d+)") {
            throw "Could not extract expected label from first-layer exporter."
        }

        $ExpectedLabel = [int]$Matches[1]

        Write-Host "Expected label: $ExpectedLabel"

        # ----------------------------------------------------
        # STEP 2: EXPORT FIRST-LAYER REQUANTIZATION VECTORS
        # ----------------------------------------------------

        Write-Host "Exporting first-layer requantization vectors..."

        $RequantOutput = Invoke-NativeCommand `
            -FilePath "python" `
            -Arguments @(
                "software\mnist\export_first_layer_requant.py",
                "--image-index",
                "$Image"
            )

        $ImageLog += ""
        $ImageLog += "FIRST-LAYER REQUANTIZATION EXPORT"
        $ImageLog += $RequantOutput

        # ----------------------------------------------------
        # STEP 3: EXPORT SECOND-LAYER VECTORS
        # ----------------------------------------------------

        Write-Host "Exporting second-layer vectors..."

        $SecondOutput = Invoke-NativeCommand `
            -FilePath "python" `
            -Arguments @(
                "software\mnist\export_second_layer.py",
                "--image-index",
                "$Image"
            )

        $ImageLog += ""
        $ImageLog += "SECOND-LAYER EXPORT"
        $ImageLog += $SecondOutput

        # ----------------------------------------------------
        # STEP 4: RUN RTL SIMULATION
        # ----------------------------------------------------

        Write-Host "Running hardware simulation..."

        $SimulationOutput = Invoke-NativeCommand `
            -FilePath "vvp" `
            -Arguments @(
                $SimulationFile,
                "+IMAGE=$Image",
                "+LABEL=$ExpectedLabel"
            )

        $ImageLog += ""
        $ImageLog += "END-TO-END HARDWARE SIMULATION"
        $ImageLog += $SimulationOutput

        # ----------------------------------------------------
        # STEP 5: EXTRACT TEST RESULTS
        # ----------------------------------------------------

        if ($SimulationOutput -match "Checks passed:\s*(\d+)") {
            $ChecksPassed = [int]$Matches[1]
        }
        else {
            throw "Could not find Checks passed in simulation output."
        }

        if ($SimulationOutput -match "Checks failed:\s*(\d+)") {
            $ChecksFailed = [int]$Matches[1]
        }
        else {
            throw "Could not find Checks failed in simulation output."
        }

        # ----------------------------------------------------
        # STEP 6: DETERMINE IMAGE STATUS
        # ----------------------------------------------------

        if (
            $ChecksFailed -eq 0 -and
            $SimulationOutput -match "RESULT:\s*END-TO-END INFERENCE VERIFIED"
        ) {
            $Status = "VERIFIED"
            $VerifiedCount++

            Write-Host ""
            Write-Host "IMAGE ${Image}: VERIFIED" -ForegroundColor Green
            Write-Host "Expected label: $ExpectedLabel"
            Write-Host "Checks passed: $ChecksPassed"
            Write-Host "Checks failed: $ChecksFailed"
        }
        else {
            $Status = "FAILED"
            $FailedCount++

            Write-Host ""
            Write-Host "IMAGE ${Image}: FAILED" -ForegroundColor Red
            Write-Host "Expected label: $ExpectedLabel"
            Write-Host "Checks passed: $ChecksPassed"
            Write-Host "Checks failed: $ChecksFailed"
        }
    }
    catch {

        $Status = "ERROR"
        $ErrorCount++

        $ImageLog += ""
        $ImageLog += "ERROR"
        $ImageLog += $_.Exception.Message

        Write-Host ""
        Write-Host "IMAGE ${Image}: ERROR" -ForegroundColor Red
        Write-Host $_.Exception.Message
    }

    # --------------------------------------------------------
    # SAVE INDIVIDUAL IMAGE LOG
    # --------------------------------------------------------

    $LogFile = Join-Path $LogDirectory "image_$Image.log"

    $ImageLog | Out-File -FilePath $LogFile -Encoding utf8

    # --------------------------------------------------------
    # SAVE RESULT RECORD
    # --------------------------------------------------------

    $Results += [PSCustomObject]@{
        Image          = $Image
        ExpectedLabel  = $ExpectedLabel
        ChecksPassed   = $ChecksPassed
        ChecksFailed   = $ChecksFailed
        Status         = $Status
        LogFile        = "image_$Image.log"
    }
}

# ------------------------------------------------------------
# EXPORT CSV REPORT
# ------------------------------------------------------------

$Results | Export-Csv `
    -Path $ResultsFile `
    -NoTypeInformation `
    -Encoding utf8

# ------------------------------------------------------------
# FINAL SUMMARY
# ------------------------------------------------------------

Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "MNIST VALIDATION SUMMARY"
Write-Host "========================================" -ForegroundColor Cyan

Write-Host "Images tested: $Count"
Write-Host "Verified:      $VerifiedCount" -ForegroundColor Green
Write-Host "Failed:        $FailedCount" -ForegroundColor Red
Write-Host "Errors:        $ErrorCount" -ForegroundColor Yellow

$SuccessRate = 0

if ($Count -gt 0) {
    $SuccessRate = [math]::Round(
        ($VerifiedCount / $Count) * 100,
        2
    )
}

Write-Host "Verification rate: $SuccessRate%"

Write-Host ""
Write-Host "CSV report: $ResultsFile"
Write-Host "Individual logs: $LogDirectory"

Write-Host ""
Write-Host "========================================"

if ($VerifiedCount -eq $Count) {
    Write-Host "ALL IMAGES VERIFIED SUCCESSFULLY" -ForegroundColor Green
}
else {
    Write-Host "VALIDATION COMPLETED WITH ISSUES" -ForegroundColor Yellow
}

Write-Host "========================================"