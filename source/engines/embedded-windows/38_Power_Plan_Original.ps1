. "$PSScriptRoot\_Common.ps1"
Start-TaC9Log "38_TaC9_Original_Power_Plan"
Assert-Admin

try {
    Write-Host "=== TaC-_-9 Power Plan (Original) ===" -ForegroundColor Cyan
    Write-Host "Imports, activates, and verifies TaC-_-9 Power Plan (Original) from every Windows app route." -ForegroundColor Yellow

    $planName = "TaC-_-9 Power Plan (Original)"
    $preferredGuid = "4c3cb9dc-17c2-4504-b684-96782ee696a7"

    function Get-TaC9ExistingPowerPlanGuid {
        param([string]$PreferredGuid)
        $lines = @(powercfg /list 2>&1)
        if ($LASTEXITCODE -ne 0) { throw "Could not read the installed power plans. $($lines -join ' ')" }
        # Plan identities are fixed: V2 and Original must never adopt each other's scheme.
        foreach ($line in $lines) {
            $m = [regex]::Match($line, "[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}")
            if ($m.Success -and $m.Value -ieq $PreferredGuid) { return $m.Value }
        }
        return $null
    }

    function Set-TaC9AcIdleThreshold {
        param([string]$PlanGuid,[string]$SettingGuid,[int]$Value,[string]$SettingName)
        $processorGuid = '54533251-82be-4824-96c1-47b60b740d00'
        $setOutput = @(powercfg /setacvalueindex $PlanGuid $processorGuid $SettingGuid $Value 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not set $SettingName to $Value%. Power plan activation was not attempted. $($setOutput -join ' ')"
        }
        $readback = @(powercfg /qh $PlanGuid $processorGuid $SettingGuid 2>&1)
        if ($LASTEXITCODE -ne 0) {
            throw "Could not verify $SettingName. Power plan activation was not attempted. $($readback -join ' ')"
        }
        # Numeric threshold queries end in AC and DC values, following min/max/increment.
        # Match the numeric format so verification also works with localized Windows text.
        $queryText = $readback -join "`n"
        $indexes = [regex]::Matches($queryText, '(?im)0x([0-9a-f]{1,8})\s*$')
        if ($queryText -notmatch [regex]::Escape($SettingGuid) -or $indexes.Count -ne 5) {
            throw "Windows returned an unrecognized $SettingName result. Power plan activation was not attempted."
        }
        $actual = [Convert]::ToUInt32($indexes[3].Groups[1].Value, 16)
        if ($actual -ne $Value) {
            throw "$SettingName did not apply: expected $Value%, read back $actual%. Power plan activation was not attempted."
        }
    }

    function Find-TaC9PowerPlanFile {
        $candidates = New-Object System.Collections.Generic.List[string]
        try { $candidates.Add((Join-Path (Split-Path -Parent $PSScriptRoot) "Included Files\PowerPlan\TaC-_-9s_PowerPlan_Original.pow")) } catch {}
        try { if ($env:TAC9_BUNDLE_ROOT) { $candidates.Add((Join-Path $env:TAC9_BUNDLE_ROOT "Apps\Windows\Included Files\PowerPlan\TaC-_-9s_PowerPlan_Original.pow")) } } catch {}
        try { $candidates.Add((Join-Path (Get-Location).Path "Included Files\PowerPlan\TaC-_-9s_PowerPlan_Original.pow")) } catch {}
        try { $candidates.Add((Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "Apps\Windows\Included Files\PowerPlan\TaC-_-9s_PowerPlan_Original.pow")) } catch {}
        foreach ($p in $candidates) {
            if (-not [string]::IsNullOrWhiteSpace($p) -and (Test-Path -LiteralPath $p)) { return $p }
        }
        # Last-resort bounded search in the bundle root only; do not scan whole drive.
        try {
            if ($env:TAC9_BUNDLE_ROOT -and (Test-Path -LiteralPath $env:TAC9_BUNDLE_ROOT)) {
                $found = Get-ChildItem -LiteralPath $env:TAC9_BUNDLE_ROOT -Recurse -Filter "TaC-_-9s_PowerPlan_Original.pow" -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($found) { return [string]$found.FullName }
            }
        } catch {}
        return $null
    }

    $guid = Get-TaC9ExistingPowerPlanGuid -PreferredGuid $preferredGuid
    $planFile = Find-TaC9PowerPlanFile

    if (-not $guid) {
        if (-not $planFile) { throw "Power plan file missing. Expected Included Files\PowerPlan\TaC-_-9s_PowerPlan_Original.pow in this app build." }
        Write-Host "Power plan not found. Importing from: $planFile" -ForegroundColor Yellow
        # Import only under this runner's assigned identity; never accept a generated GUID.
        $importOutput = @(powercfg -import $planFile $preferredGuid 2>&1)
        $importExitCode = $LASTEXITCODE
        foreach ($line in $importOutput) { Write-Host $line }
        if ($importExitCode -ne 0) { throw "Could not import $planName under its assigned GUID. $($importOutput -join ' ')" }
        Start-Sleep -Milliseconds 700
        $guid = Get-TaC9ExistingPowerPlanGuid -PreferredGuid $preferredGuid
    } else {
        Write-Host "TaC-_-9 power plan already exists. GUID: $guid" -ForegroundColor Green
    }

    if (-not $guid) { throw "Could not locate or import the TaC-_-9 Power Plan GUID." }

    $renameOutput = @(powercfg -changename $guid $planName 2>&1)
    if ($LASTEXITCODE -ne 0) { throw "Could not name the plan $planName. Power plan activation was not attempted. $($renameOutput -join ' ')" }
    $namedPlans = @(powercfg /list 2>&1)
    if ($LASTEXITCODE -ne 0 -or -not @($namedPlans | Where-Object { $_ -match [regex]::Escape($guid) -and $_ -match [regex]::Escape("($planName)") }).Count) {
        throw "Could not verify the plan name $planName. Power plan activation was not attempted."
    }

    # Existing schemes skip import, so enforce these values on both paths before activation.
    # Keep the scheme's battery thresholds and all other idle settings unchanged.
    Set-TaC9AcIdleThreshold -PlanGuid $guid -SettingGuid '7b224883-b3cc-4d79-819f-8374152cbe7c' -Value 100 -SettingName 'AC processor idle promote threshold'
    Set-TaC9AcIdleThreshold -PlanGuid $guid -SettingGuid '4b92d758-5a24-4851-a470-815d78aee119' -Value 100 -SettingName 'AC processor idle demote threshold'

    Write-Host "Activating $planName ($guid)..." -ForegroundColor Yellow
    powercfg /setactive $guid | Out-Null

    $SUB_PROCESSOR  = "54533251-82be-4824-96c1-47b60b740d00"
    $PROCTHROTTLEMIN = "893dee8e-2bef-41e0-89c6-b55d0929964c"
    $PROCTHROTTLEMAX = "bc5038f7-23e0-4960-96da-33abaf5935ec"

    powercfg /setacvalueindex $guid $SUB_PROCESSOR $PROCTHROTTLEMIN 5 | Out-Null
    powercfg /setdcvalueindex $guid $SUB_PROCESSOR $PROCTHROTTLEMIN 5 | Out-Null
    powercfg /setacvalueindex $guid $SUB_PROCESSOR $PROCTHROTTLEMAX 100 | Out-Null
    powercfg /setdcvalueindex $guid $SUB_PROCESSOR $PROCTHROTTLEMAX 100 | Out-Null
    powercfg /S $guid | Out-Null

    $active = (powercfg /getactivescheme 2>$null | Out-String)
    Write-Host $active
    if ($active -notmatch [regex]::Escape($guid)) {
        throw "TaC-_-9 Power Plan (Original) imported but did not become active. Active scheme output: $active"
    }

    Write-Host "Success. $planName is imported and active." -ForegroundColor Green
    Write-Host "Minimum CPU = 5% | Maximum CPU = 100%" -ForegroundColor Green
    Write-Host "AC idle promote = 100% | AC idle demote = 100% (verified)" -ForegroundColor Green
} catch {
    Write-Host "SCRIPT ERROR:" -ForegroundColor Red
    Write-Host ($_ | Out-String) -ForegroundColor Red
    exit 1
} finally {
    Stop-TaC9Log
}
