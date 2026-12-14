[CmdletBinding()]
param()

. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args -DotSourced ($MyInvocation.InvocationName -eq '.')
if ($bootstrap.Handled) { exit $bootstrap.Code }
. (Join-Path $PSScriptRoot 'dotnet-snapshot.ps1')

if ($MyInvocation.InvocationName -ne '.') {
    try {
        Invoke-ApplyDotnetSnapshot '04-2'
        exit 0
    }
    catch {
        Write-WorkshopMessage "[FAIL] $($_.Exception.Message)"
        exit 1
    }
}
