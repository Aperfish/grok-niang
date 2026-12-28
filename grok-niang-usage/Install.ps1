param([switch]$CheckOnly,[string]$UpdateToken)
$ErrorActionPreference='Stop'
$appDir=$PSScriptRoot
. (Join-Path $appDir 'runtime\supervisor-task.ps1')
. (Join-Path $appDir 'runtime\update-common.ps1')
. (Join-Path $appDir 'runtime\install-preflight.ps1')
. (Join-Path $appDir 'runtime\host-plugin.ps1')
$config=Get-WidgetInstallPreflight -SourceDir $appDir -AppDir $appDir
if($CheckOnly){@{ok=$true;appDir=$appDir;pluginDir=(Get-WidgetHostPluginDir);startupShortcut=$config.startupShortcut}|ConvertTo-Json;return}
$lock=Enter-WidgetUpdateLock -Token $UpdateToken
try {
  $journal=Read-WidgetUpdateJson (Join-Path (Get-WidgetUpdateAgentDir) 'update-transaction.json')
  if(!$UpdateToken -and $journal -and $journal.phase-notin @('committed','rolled-back')){throw 'Recover the unfinished update before installing.'}
  $config=Get-WidgetInstallPreflight -SourceDir $appDir -AppDir $appDir
  $null=New-Item -ItemType Directory -Path $config.dataDir -Force
  Stop-WidgetSupervisorTask -AppDir $appDir -Configuration $config
  Stop-WidgetGui -AppDir $appDir -DataDir $config.dataDir
  Install-WidgetUpdateAgent $appDir $config.dataDir
  Write-WidgetSupervisorJson (Join-Path $appDir 'installation.json') $config
  Get-ChildItem -LiteralPath (Join-Path $appDir 'runtime\webview2') -Recurse -File -Filter '*.dll'|Unblock-File
  Install-WidgetHostPlugin $config
  Assert-WidgetHostPlugin $config
  $link=(New-Object -ComObject WScript.Shell).CreateShortcut($config.startupShortcut)
  # Startup is an independent fallback if the scheduled action cannot run.
  $link.TargetPath=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $link.Arguments=Get-WidgetAgentPowerShellArguments $config.updateAgent
  $link.WorkingDirectory=Join-Path $env:WINDIR 'System32'
  $link.WindowStyle=7
  $link.Description='Grok Niang: Grok Build quota widget'
  $link.Save()
  $task=Register-WidgetSupervisorTask -AppDir $appDir
  Write-Output ('Grok Niang '+$config.version+' registered; supervisor started: '+$task.TaskName)
} finally {Exit-WidgetUpdateLock $lock}
