[CmdletBinding()]
param([string]$ResourceGroup, [string]$WebApp, [switch]$Help)
. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
if ($MyInvocation.InvocationName -eq '.') { throw 'Execute this helper; do not dot-source it.' }
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args
if ($bootstrap.Handled) { exit $bootstrap.Code }
$options = [hashtable]::new($PSBoundParameters, [StringComparer]::OrdinalIgnoreCase)
$remaining = $args
. (Join-Path $PSScriptRoot 'dotnet-deployment.ps1')
try { Invoke-DotnetDeployment status -Options $options -RemainingArguments $remaining }
catch { Write-DotnetDeploymentMessage FAIL $_.Exception.Message; exit 1 }
exit 0
