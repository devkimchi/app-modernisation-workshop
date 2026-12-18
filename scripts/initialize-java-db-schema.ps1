[CmdletBinding()]
param([string]$ResourceGroup, [string]$WebApp, [string]$WorkerApp, [string]$Server, [string]$Database, [string[]]$SqlPath, [switch]$Help)
. (Join-Path $PSScriptRoot 'powershell-bootstrap.ps1')
if ($MyInvocation.InvocationName -eq '.') { throw 'Execute this helper; do not dot-source it.' }
$bootstrap = Initialize-WorkshopScript -ScriptPath $PSCommandPath -BoundParameters $PSBoundParameters -RemainingArguments $args
if ($bootstrap.Handled) { exit $bootstrap.Code }
$options = [hashtable]::new($PSBoundParameters, [StringComparer]::OrdinalIgnoreCase)
$remaining = $args
. (Join-Path $PSScriptRoot 'java-deployment.ps1')
try { Invoke-JavaDeployment schema -Options $options -RemainingArguments $remaining }
catch { Write-JavaDeploymentMessage FAIL $_.Exception.Message; exit 1 }
exit 0
