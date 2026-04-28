$__extractedFunctionName = 'ghistory'
$__extractedCommandName = 'ghistory'
$__extractedScriptPath = $PSCommandPath
$__extractedArgs = @($args)
if ($__extractedArgs -contains '-SelfTest') {
    [pscustomobject]@{
        Function = $__extractedFunctionName
        Command = $__extractedCommandName
        Script = $__extractedScriptPath
        Exists = [bool](Test-Path -LiteralPath $__extractedScriptPath)
        Mode = 'SelfTest'
    } | ConvertTo-Json -Compress
    return
}

function ghistory {
    [CmdletBinding()]
    param(
        [switch]$Quiet,
        [switch]$NoInstall
    )

    $previousErrorActionPreference = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'

    try {
        Ensure-ProfilePowerShellModulePath

        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        } catch { }

        $targetVersion = [version]'2.4.5'
        $loadedModule = Get-Module PSReadLine -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge $targetVersion } | Sort-Object Version -Descending | Select-Object -First 1

        if (-not $loadedModule) {
            Import-Module PSReadLine -RequiredVersion 2.4.5 -Force -ErrorAction SilentlyContinue
            $loadedModule = Get-Module PSReadLine -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge $targetVersion } | Sort-Object Version -Descending | Select-Object -First 1
        }

        if (-not $loadedModule) {
            $availableModule = Get-Module -ListAvailable PSReadLine -ErrorAction SilentlyContinue |
                Where-Object { $_.Version -ge $targetVersion } |
                Sort-Object Version -Descending |
                Select-Object -First 1

            if ($availableModule) {
                Import-Module $availableModule.Path -Force -ErrorAction SilentlyContinue
                $loadedModule = Get-Module PSReadLine -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge $targetVersion } | Sort-Object Version -Descending | Select-Object -First 1
            }
        }

        if (-not $loadedModule -and -not $NoInstall) {
            if (Get-Command Install-PackageProvider -ErrorAction SilentlyContinue) {
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force -ErrorAction SilentlyContinue | Out-Null
            }

            if (Get-Command Set-PSRepository -ErrorAction SilentlyContinue) {
                Set-PSRepository -Name PSGallery -InstallationPolicy Trusted -ErrorAction SilentlyContinue
            }

            if (Get-Command Install-Module -ErrorAction SilentlyContinue) {
                Install-Module -Name PSReadLine -MinimumVersion 2.4.5 -Scope CurrentUser -Force -SkipPublisherCheck -AllowClobber -ErrorAction SilentlyContinue
            }

            Ensure-ProfilePowerShellModulePath
            Import-Module PSReadLine -MinimumVersion 2.4.5 -Force -ErrorAction SilentlyContinue
            $loadedModule = Get-Module PSReadLine -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge $targetVersion } | Sort-Object Version -Descending | Select-Object -First 1
        }

        if (-not $loadedModule) {
            $knownModulePath = 'C:\Program Files\WindowsPowerShell\Modules\PSReadLine\2.4.5\PSReadLine.psd1'
            if (Test-Path -LiteralPath $knownModulePath -PathType Leaf) {
                Import-Module $knownModulePath -Force -ErrorAction SilentlyContinue
                $loadedModule = Get-Module PSReadLine -ErrorAction SilentlyContinue | Where-Object { $_.Version -ge $targetVersion } | Sort-Object Version -Descending | Select-Object -First 1
            }
        }

        if (-not $loadedModule) {
            $result = [pscustomobject]@{
                Status = 'PSReadLineUnavailable'
                PSVersion = $PSVersionTable.PSVersion.ToString()
                Module = $null
                HistorySavePath = $null
                PredictionSource = $null
                PredictionViewStyle = $null
                Message = 'Install-Module PSReadLine failed or PowerShellGet is unavailable.'
            }
            if (-not $Quiet) { return $result }
            return
        }

        $script:ProfilePsReadLineHistory = Initialize-ProfilePsReadLineHistory
        if (-not $script:ProfilePsReadLineExitSyncRegistered) {
            Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action { try { Sync-ProfilePsReadLineHistory } catch {} } | Out-Null
            $script:ProfilePsReadLineExitSyncRegistered = $true
        }

        $powerShellArgs = @([Environment]::GetCommandLineArgs())
        $isCommandMode = $powerShellArgs -contains '-Command' -or $powerShellArgs -contains '-EncodedCommand' -or $powerShellArgs -contains '-File' -or $powerShellArgs -contains '-NonInteractive'
        $isInteractiveConsole = $Host.Name -eq 'ConsoleHost' -and [Environment]::UserInteractive -and -not $isCommandMode
        $setOptionCommand = Get-Command Set-PSReadLineOption -ErrorAction SilentlyContinue

        $optionArgs = @{
            HistorySavePath = $script:ProfilePsReadLineHistory.SessionPath
            HistorySaveStyle = 'SaveIncrementally'
            MaximumHistoryCount = 10000
            HistorySearchCursorMovesToEnd = $true
            ErrorAction = 'SilentlyContinue'
        }

        if ($setOptionCommand -and $setOptionCommand.Parameters.ContainsKey('PredictionSource')) {
            $optionArgs['PredictionSource'] = if ($isInteractiveConsole) { 'History' } else { 'None' }
        }

        if ($isInteractiveConsole -and $setOptionCommand -and $setOptionCommand.Parameters.ContainsKey('PredictionViewStyle')) {
            $optionArgs['PredictionViewStyle'] = 'ListView'
        }

        Set-PSReadLineOption @optionArgs
        Set-PSReadLineOption -Colors @{ InlinePrediction = [ConsoleColor]::DarkGray; ListPrediction = [ConsoleColor]::Yellow; ListPredictionSelected = [ConsoleColor]::Black } -ErrorAction SilentlyContinue

        if ($isInteractiveConsole -and (Get-Command Set-PSReadLineKeyHandler -ErrorAction SilentlyContinue)) {
            Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete -ErrorAction SilentlyContinue
            Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward -ErrorAction SilentlyContinue
            Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward -ErrorAction SilentlyContinue
            Set-PSReadLineKeyHandler -Key RightArrow -Function ForwardChar -ErrorAction SilentlyContinue
            Set-PSReadLineKeyHandler -Key Ctrl+RightArrow -Function ForwardWord -ErrorAction SilentlyContinue
            Set-PSReadLineKeyHandler -Key F2 -Function SwitchPredictionView -ErrorAction SilentlyContinue
        }

        $option = Get-PSReadLineOption -ErrorAction SilentlyContinue
        $result = [pscustomobject]@{
            Status = 'OK'
            PSVersion = $PSVersionTable.PSVersion.ToString()
            Module = (Get-Module PSReadLine).Version.ToString()
            HistorySavePath = $option.HistorySavePath
            HistorySaveStyle = $option.HistorySaveStyle.ToString()
            PredictionSource = $option.PredictionSource.ToString()
            PredictionViewStyle = $option.PredictionViewStyle.ToString()
            InteractiveConsole = [bool]$isInteractiveConsole
            SessionFileExists = Test-Path -LiteralPath $option.HistorySavePath -PathType Leaf
        }

        if (-not $Quiet) { return $result }
    } finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }
}

& $__extractedCommandName @__extractedArgs