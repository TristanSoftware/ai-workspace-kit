#requires -Version 5.1

function Get-CheckoutLockingProcess([string]$File) {
    if ([IO.Path]::DirectorySeparatorChar -eq '\') {
        if (-not ('WorkspaceSetup.RestartManager' -as [type])) {
            Add-Type -LiteralPath (Join-Path $PSScriptRoot 'RestartManager.cs')
        }
        foreach ($identity in [WorkspaceSetup.RestartManager]::GetFileProcesses($File)) {
            if ($identity.Id -eq $PID) { continue }
            try {
                $process = Get-Process -Id $identity.Id -ErrorAction SilentlyContinue
                if ($process -and $process.StartTime.ToFileTimeUtc() -eq $identity.StartFileTime) { $process }
            } catch [ArgumentException], [InvalidOperationException], [ComponentModel.Win32Exception] {
                # The process exited or its identity is inaccessible.
                Write-Verbose $_.Exception.Message
            }
        }
        return
    }

    $lsof = Get-Command lsof -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $lsof) { return }
    $PSNativeCommandUseErrorActionPreference = $false
    $ErrorActionPreference = 'Continue'
    $processId = 0
    $reported = @{}
    # A descriptor without a reported lock is insufficient to identify a blocker.
    foreach ($field in (& $lsof.Source -Fpl -- $File 2>$null)) {
        if ($field -match '^p([0-9]+)$') { $processId = [int]$Matches[1] }
        if ($field -match '^l[rwux]$' -and $processId -gt 1 -and $processId -ne $PID -and -not $reported.ContainsKey($processId)) {
            $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
            if ($process -and $process.StartTime) {
                $reported[$processId] = $true
                $process
            }
        }
    }
}

function Request-CheckoutLockRetry(
    [string]$Problem,
    [string]$File,
    [switch]$NonInteractive,
    $UserInterface = $Host.UI
) {
    $recovery = 'Close applications using the checkout, then rerun the same setup command.'
    if ($NonInteractive -or $WhatIfPreference -or
        ($UserInterface -eq $Host.UI -and $Host.Name -eq 'ConsoleHost' -and [Console]::IsInputRedirected)) {
        throw "$Problem`n$recovery"
    }

    [Management.Automation.Host.ChoiceDescription[]]$choices = @([Management.Automation.Host.ChoiceDescription]::new('&Retry', 'Check the checkout again.'))
    if ($File) {
        $choices += [Management.Automation.Host.ChoiceDescription]::new('&Stop process', 'Find the process using the locked file and ask before stopping it.')
    }
    $choices += [Management.Automation.Host.ChoiceDescription]::new('&Cancel', 'Cancel setup.')
    [Management.Automation.Host.ChoiceDescription[]]$confirmation = @(
        [Management.Automation.Host.ChoiceDescription]::new('&Yes', 'Stop this process and retry setup.')
        [Management.Automation.Host.ChoiceDescription]::new('&No', 'Leave this process running.')
    )

    while ($true) {
        try {
            $action = $UserInterface.PromptForChoice('Checkout is busy', "$Problem`nClose applications using the checkout before retrying.", $choices, $choices.Count - 1)
        } catch {
            throw "$Problem`n$recovery"
        }
        if ($action -eq 0) { return }
        if ($action -ne 1 -or -not $File) { throw "Setup cancelled. $Problem" }

        try {
            $processes = @(Get-CheckoutLockingProcess $File)
        } catch {
            Write-Warning "Could not identify the process using '$File'. $($_.Exception.Message)"
            continue
        }
        if (-not $processes.Count) {
            Write-Warning "No process holding '$File' could be verified. Close the application manually or retry."
            continue
        }

        foreach ($process in $processes) {
            $target = "$($process.ProcessName) (PID $($process.Id))"
            $startTime = $process.StartTime
            $answer = $UserInterface.PromptForChoice('Confirm process stop',
                "Stop $target using '$File'? Unsaved changes in that process may be lost.", $confirmation, 1)
            if ($answer -ne 0) { continue }

            try {
                # The file or PID may have been released while confirmation was pending.
                $current = Get-CheckoutLockingProcess $File | Where-Object {
                    $_.Id -eq $process.Id -and $_.StartTime -eq $startTime
                } | Select-Object -First 1
                if (-not $current) { return }
                Stop-Process -InputObject $current -Confirm:$false -ErrorAction Stop
            } catch {
                Write-Warning "Could not stop $target. $($_.Exception.Message)"
                break
            }
            return
        }
    }
}
