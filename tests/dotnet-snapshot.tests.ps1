. (Join-Path $PSScriptRoot '..\scripts\powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters @{} -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$temporary = Join-Path $root ('.test-output\dotnet-snapshot-' + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temporary) | Out-Null
$script:Passed = 0

function Assert-True([bool]$Condition, [string]$Name) {
    if (-not $Condition) { throw "FAILED: $Name" }
    $script:Passed++
}
function New-Fixture([string]$Name, [string]$Step) {
    $fixture = Join-Path $temporary $Name
    foreach ($path in @('scripts', "snapshots\dotnet\$Step\Controllers", "snapshots\dotnet\$Step\Views", 'dotnet\Controllers', 'dotnet\Views')) {
        [IO.Directory]::CreateDirectory((Join-Path $fixture $path)) | Out-Null
    }
    foreach ($file in @("apply-dotnet-$Step-snapshot.ps1", 'dotnet-snapshot.ps1', 'powershell-bootstrap.ps1')) {
        Copy-Item -LiteralPath (Join-Path $root "scripts\$file") -Destination (Join-Path $fixture 'scripts')
    }
    Set-Content -LiteralPath (Join-Path $fixture "snapshots\dotnet\$Step\ContosoUniversity.csproj") -Value snapshot -NoNewline
    Set-Content -LiteralPath (Join-Path $fixture "snapshots\dotnet\$Step\.snapshot-hidden") -Value snapshot-hidden -NoNewline
    Set-Content -LiteralPath (Join-Path $fixture 'dotnet\ContosoUniversity.csproj') -Value original -NoNewline
    return $fixture
}
function Invoke-SnapshotScript([string]$Fixture, [string]$Step, [string]$Location = $Fixture) {
    Push-Location $Location
    try {
        $result = & pwsh -NoLogo -NoProfile -File (Join-Path $Fixture "scripts\apply-dotnet-$Step-snapshot.ps1") 2>&1
        $code = $LASTEXITCODE
    }
    finally {
        Pop-Location
    }
    return [pscustomobject]@{ Code = $code; Output = ($result -join "`n") }
}

try {
    foreach ($step in @('03', '04-1', '04-2', '05')) {
        $success = New-Fixture "success-$step" $step
        $result = Invoke-SnapshotScript $success $step
        Assert-True ($result.Code -eq 0) "$step successful apply exit code: $($result.Output)"
        Assert-True ((Get-Content -LiteralPath (Join-Path $success "dotnet-$step\ContosoUniversity.csproj") -Raw) -eq 'original') "$step original app is backed up"
        Assert-True ((Get-Content -LiteralPath (Join-Path $success 'dotnet\ContosoUniversity.csproj') -Raw) -eq 'snapshot') "$step snapshot replaces app"
        Assert-True ((Get-Content -LiteralPath (Join-Path $success 'dotnet\.snapshot-hidden') -Raw) -eq 'snapshot-hidden') "$step hidden files are copied"
        Assert-True ((Get-Content -LiteralPath (Join-Path $success "snapshots\dotnet\$step\ContosoUniversity.csproj") -Raw) -eq 'snapshot') "$step snapshot source is preserved"
        Assert-True (@(Get-ChildItem -LiteralPath $success -Filter '.dotnet-snapshot-*' -Force).Count -eq 0) "$step staging directory is removed"

        $existingBackup = New-Fixture "existing-backup-$step" $step
        [IO.Directory]::CreateDirectory((Join-Path $existingBackup "dotnet-$step")) | Out-Null
        Set-Content -LiteralPath (Join-Path $existingBackup "dotnet-$step\marker.txt") -Value do-not-overwrite -NoNewline
        $result = Invoke-SnapshotScript $existingBackup $step
        Assert-True ($result.Code -ne 0) "$step existing backup is rejected"
        Assert-True ((Get-Content -LiteralPath (Join-Path $existingBackup "dotnet-$step\marker.txt") -Raw) -eq 'do-not-overwrite') "$step existing backup is preserved"
        Assert-True ((Get-Content -LiteralPath (Join-Path $existingBackup 'dotnet\ContosoUniversity.csproj') -Raw) -eq 'original') "$step app is unchanged after rejection"
    }

    $wrongLocation = New-Fixture 'wrong-location' '03'
    $result = Invoke-SnapshotScript $wrongLocation '03' (Join-Path $wrongLocation 'dotnet')
    Assert-True ($result.Code -ne 0 -and $result.Output -like '*workshop repository root*') 'running outside the workshop root is rejected'
    Assert-True ((Get-Content -LiteralPath (Join-Path $wrongLocation 'dotnet\ContosoUniversity.csproj') -Raw) -eq 'original') 'app is unchanged outside the workshop root'

    $incomplete = New-Fixture 'incomplete-snapshot' '04-1'
    Remove-Item -LiteralPath (Join-Path $incomplete 'snapshots\dotnet\04-1\Views')
    $result = Invoke-SnapshotScript $incomplete '04-1'
    Assert-True ($result.Code -ne 0 -and $result.Output -like '*04-1 snapshot*') 'incomplete snapshot is rejected'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $incomplete 'dotnet-04-1'))) 'incomplete snapshot creates no backup'

    . (Join-Path $root 'scripts\dotnet-snapshot.ps1')
    $retrySource = Join-Path $temporary 'retry-source'
    $retryDestination = Join-Path $temporary 'retry-destination'
    [IO.Directory]::CreateDirectory($retrySource) | Out-Null
    $script:MoveAttempts = 0
    function Move-DotnetSnapshotDirectory([string]$Source, [string]$Destination) {
        $script:MoveAttempts++
        if ($script:MoveAttempts -le 2) {
            throw [UnauthorizedAccessException]::new('Temporary access denied')
        }
        [IO.Directory]::Move($Source, $Destination)
    }
    Move-DotnetSnapshotWithRetry $retrySource $retryDestination
    Assert-True ($script:MoveAttempts -eq 3) 'transient access errors are retried'
    Assert-True (Test-Path -LiteralPath $retryDestination -PathType Container) 'retry moves the directory'

    $retrySource = Join-Path $temporary 'non-retry-source'
    [IO.Directory]::CreateDirectory($retrySource) | Out-Null
    $script:MoveAttempts = 0
    function Move-DotnetSnapshotDirectory([string]$Source, [string]$Destination) {
        $script:MoveAttempts++
        throw [IO.IOException]::new('Non-retryable error')
    }
    $failed = $false
    try { Move-DotnetSnapshotWithRetry $retrySource (Join-Path $temporary 'non-retry-destination') }
    catch { $failed = $true }
    Assert-True ($failed -and $script:MoveAttempts -eq 1) 'non-retryable errors are reported immediately'

    $conflictDestination = Join-Path $temporary 'conflicting-destination'
    $script:MoveAttempts = 0
    function Move-DotnetSnapshotDirectory([string]$Source, [string]$Destination) {
        $script:MoveAttempts++
        [IO.Directory]::CreateDirectory($Destination) | Out-Null
        throw [UnauthorizedAccessException]::new('Destination appeared')
    }
    $failed = $false
    try { Move-DotnetSnapshotWithRetry $retrySource $conflictDestination }
    catch { $failed = $true }
    Assert-True ($failed -and $script:MoveAttempts -eq 1 -and
        (Test-Path -LiteralPath $conflictDestination -PathType Container)) 'a conflicting destination is not retried or overwritten'

    $lockedApp = New-Fixture 'locked-app-05' '05'
    . (Join-Path $lockedApp 'scripts\dotnet-snapshot.ps1')
    function Move-DotnetSnapshotDirectory([string]$Source, [string]$Destination) {
        if ($Source -like '*\dotnet') { throw [UnauthorizedAccessException]::new('App folder in use') }
        [IO.Directory]::Move($Source, $Destination)
    }
    $failureMessage = ''
    Push-Location $lockedApp
    try { Invoke-ApplyDotnetSnapshot '05' }
    catch { $failureMessage = $_.Exception.Message }
    finally { Pop-Location }
    Assert-True ($failureMessage -like '*dotnet build-server shutdown*App folder in use*') 'a locked app folder explains how to release it'
    Assert-True ((Get-Content -LiteralPath (Join-Path $lockedApp 'dotnet\ContosoUniversity.csproj') -Raw) -eq 'original') 'a locked app folder is left in place'
    Assert-True (@(Get-ChildItem -LiteralPath $lockedApp -Filter '.dotnet-snapshot-*' -Force).Count -eq 0) 'staging is removed when the app folder is locked'

    $failureFixture = New-Fixture 'persistent-move-failure-04-2' '04-2'
    . (Join-Path $failureFixture 'scripts\dotnet-snapshot.ps1')
    $script:MoveAttempts = 0
    function Move-DotnetSnapshotDirectory([string]$Source, [string]$Destination) {
        if ($Source -like '*\dotnet') { [IO.Directory]::Move($Source, $Destination); return }
        $script:MoveAttempts++
        throw [UnauthorizedAccessException]::new('Persistent access denied')
    }
    $failureMessage = ''
    Push-Location $failureFixture
    try { Invoke-ApplyDotnetSnapshot '04-2' }
    catch { $failureMessage = $_.Exception.Message }
    finally { Pop-Location }
    Assert-True ($script:MoveAttempts -eq 10 -and $failureMessage -like '*restored*Persistent access denied*') 'persistent access errors are reported after bounded retries'
    Assert-True ((Get-Content -LiteralPath (Join-Path $failureFixture 'dotnet\ContosoUniversity.csproj') -Raw) -eq 'original') 'the original app is restored after persistent failure'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $failureFixture 'dotnet-04-2'))) 'the backup name is removed after restoring the original'

    Write-Host "PASS: $script:Passed .NET snapshot checks"
}
finally {
    Remove-Item -LiteralPath $temporary -Recurse -Force -ErrorAction Stop
}
