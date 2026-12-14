. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters @{} -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }

function Test-DotnetSnapshotApp([string]$Path) {
    return (Test-Path -LiteralPath (Join-Path $Path 'ContosoUniversity.csproj') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $Path 'Controllers') -PathType Container) -and
        (Test-Path -LiteralPath (Join-Path $Path 'Views') -PathType Container)
}

function Move-DotnetSnapshotDirectory([string]$Source, [string]$Destination) {
    [IO.Directory]::Move($Source, $Destination)
}

function Move-DotnetSnapshotWithRetry([string]$Source, [string]$Destination) {
    # Antivirus scans and file indexing can briefly lock files that were just copied.
    for ($attempt = 1; $attempt -le 10; $attempt++) {
        try {
            Move-DotnetSnapshotDirectory $Source $Destination
            return
        }
        catch {
            $exception = $_.Exception
            if ($exception -is [System.Management.Automation.MethodInvocationException] -and $exception.InnerException) {
                $exception = $exception.InnerException
            }
            if ($attempt -eq 10 -or $exception.HResult -notin @(-2147024891, -2147024864, -2147024863) -or
                -not (Test-Path -LiteralPath $Source -PathType Container) -or
                (Test-Path -LiteralPath $Destination)) {
                throw
            }
            Start-Sleep -Milliseconds 250
        }
    }
}

function Invoke-ApplyDotnetSnapshot {
    param([Parameter(Mandatory)][ValidateSet('03', '04-1', '04-2', '05')][string]$Step)
    $workshopRoot = Split-Path $PSScriptRoot -Parent
    $appRoot = Join-Path $workshopRoot 'dotnet'
    $snapshot = Join-Path $workshopRoot "snapshots\dotnet\$Step"
    $backup = Join-Path $workshopRoot "dotnet-$Step"
    $currentDirectory = [IO.Path]::GetFullPath((Get-Location).ProviderPath).TrimEnd('\', '/')
    $expectedDirectory = [IO.Path]::GetFullPath($workshopRoot).TrimEnd('\', '/')
    if (-not [string]::Equals($currentDirectory, $expectedDirectory, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Run this script from the workshop repository root.'
    }

    $appItem = Get-Item -LiteralPath $appRoot -Force -ErrorAction Stop
    if (-not $appItem.PSIsContainer -or ($appItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        -not (Test-DotnetSnapshotApp $appRoot)) {
        throw 'The .NET application directory is missing or does not have the expected structure.'
    }
    if (-not (Test-Path -LiteralPath $snapshot -PathType Container) -or -not (Test-DotnetSnapshotApp $snapshot)) {
        throw "The .NET $Step snapshot is missing or does not have the expected structure."
    }
    if (Test-Path -LiteralPath $backup) {
        throw "The dotnet-$Step backup already exists. It will not be overwritten."
    }

    $staging = Join-Path $workshopRoot (".dotnet-snapshot-$Step-" + [guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($staging) | Out-Null
    try {
        Get-ChildItem -LiteralPath $snapshot -Force -ErrorAction Stop |
            Copy-Item -Destination $staging -Recurse -Force -ErrorAction Stop
        try {
            Move-DotnetSnapshotWithRetry $appRoot $backup
        }
        catch {
            throw "Could not move the dotnet application to dotnet-$Step. Close programs that use the folder, such as Modernize CLI, IIS Express, editors or build servers (dotnet build-server shutdown), and retry. $($_.Exception.Message)"
        }
        try {
            Move-DotnetSnapshotWithRetry $staging $appRoot
        }
        catch {
            $applyError = $_.Exception.Message
            try {
                [IO.Directory]::Move($backup, $appRoot)
            }
            catch {
                throw "Could not apply the snapshot or restore the original application. The original remains in dotnet-$Step. $($_.Exception.Message)"
            }
            throw "Could not apply the snapshot. The original application has been restored. $applyError"
        }
        Write-WorkshopMessage "[PASS] The original .NET application is backed up in dotnet-$Step."
        Write-WorkshopMessage "[PASS] The .NET $Step snapshot is now the dotnet application."
    }
    finally {
        if (Test-Path -LiteralPath $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction Stop
        }
    }
}
