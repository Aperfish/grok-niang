$ErrorActionPreference='Stop'
$source=Split-Path $PSScriptRoot -Parent
. (Join-Path $source 'runtime\update-helper.ps1') -FunctionsOnly
$root=Join-Path ([IO.Path]::GetTempPath()) ('gn-entry-'+[Guid]::NewGuid().ToString('N'))
$app=Join-Path $root 'app';$data=Join-Path $root 'state';$script:entryAgent=Join-Path $root 'agent'
foreach($p in @($app,$data,$script:entryAgent)){$null=[IO.Directory]::CreateDirectory($p)}
function Get-WidgetUpdateAgentDir{return $script:entryAgent}
$checks=0
function Assert([bool]$Value,[string]$Name){if(!$Value){throw $Name};$script:checks++}
function Reject([scriptblock]$Action,[string]$Name){try{& $Action|Out-Null}catch{$script:checks++;return};throw $Name}
try{
 $config=@{appDir=$app;dataDir=$data;updateAgent=$script:entryAgent;version='1.3.5'}
 Write-WidgetSupervisorJson (Join-Path $app 'installation.json') $config
 function Test-WidgetScriptHost {return $true}
 $info=Get-WidgetSupervisorInfo $app
 Write-WidgetSupervisorJson (Join-Path $script:entryAgent 'binding.json') @{sid=$info.Sid;appDir=$app;dataDir=$data}
 $wscript=Join-Path $env:WINDIR 'System32\wscript.exe'
 $powerShell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
 $system=Join-Path $env:WINDIR 'System32'
 Assert ($info.Execute-ieq $wscript) 'Task must launch without opening a console'
 Assert ($info.WorkingDirectory-ieq $script:entryAgent) 'Stable script directory changed'
 Assert ($info.Arguments-ceq ('"'+(Join-Path $script:entryAgent 'agent-supervisor.vbs')+'"')) 'Task must wait for the hidden supervisor'
 $script:entryTask=[pscustomobject]@{TaskName=$info.TaskName;TaskPath=$info.TaskPath;State='Running';Principal=@{UserId=$info.Sid;LogonType='Interactive';RunLevel='Limited'};Actions=@(@{Execute=$info.Execute;Arguments=$info.Arguments;WorkingDirectory=$info.WorkingDirectory})}
 Assert-WidgetSupervisorTaskIdentity $script:entryTask $info;$checks++
 $shortcut=Get-WidgetAgentEntry $script:entryAgent -Startup
 Assert ($shortcut.Execute-ieq $wscript -and $shortcut.Arguments-ceq ('"'+(Join-Path $script:entryAgent 'agent-launch.vbs')+'"')) 'Startup fallback must also run hidden'
 Assert (Test-WidgetStartupShortcutIdentity @{TargetPath=$shortcut.Execute;Arguments=$shortcut.Arguments} $app) 'Startup fallback rejected'
 foreach($arguments in @((Get-WidgetAgentPowerShellArguments $script:entryAgent),(Get-WidgetAgentLegacyEncodedArguments $script:entryAgent))){
  $action=@{Execute=$powerShell;Arguments=$arguments;WorkingDirectory=$system}
  $legacy=[pscustomobject]@{TaskName=$info.TaskName;TaskPath=$info.TaskPath;Principal=$script:entryTask.Principal;Actions=@($action)}
  Assert-WidgetSupervisorTaskIdentity $legacy $info;$checks++
  Assert (Test-WidgetStartupShortcutIdentity @{TargetPath=$powerShell;Arguments=$arguments} $app) 'Old PowerShell shortcut rejected'
  $action.Execute=$wscript
  Reject {Assert-WidgetSupervisorTaskIdentity $legacy $info} 'PowerShell arguments accepted for WScript'
 }
 function Test-WidgetScriptHost {return $false}
 $fallback=Get-WidgetSupervisorInfo $app
 Assert ($fallback.Execute-ieq $powerShell -and $fallback.WorkingDirectory-ieq $system -and $fallback.Arguments-ceq (Get-WidgetAgentPowerShellArguments $script:entryAgent)) 'Missing PowerShell fallback'
 Assert-WidgetSupervisorTaskIdentity $script:entryTask $fallback;$checks++
 function Test-WidgetScriptHost {return $true}
 $script:entryTask.Actions[0].Arguments+=' -File C:\foreign.ps1'
 Reject {Assert-WidgetSupervisorTaskIdentity $script:entryTask $info} 'Extra task arguments accepted'
 $script:entryTask.Actions[0].Arguments=$info.Arguments
 $script:entryTask.Principal.RunLevel='Highest'
 Reject {Assert-WidgetSupervisorTaskIdentity $script:entryTask $info} 'Elevated task accepted'
 $script:entryTask.Principal.RunLevel='Limited'
 function Get-CimInstance {param($ClassName,[string]$Filter)
  if($Filter-eq ('ProcessId='+$PID)){return [pscustomobject]@{ProcessId=$PID;Name='powershell.exe';CreationDate=$script:entryStarted;CommandLine=('powershell.exe '+(Get-WidgetAgentPowerShellArguments $script:entryAgent))}}
  return @()
 }
 function Get-ScheduledTask{return $script:entryTask}
 function Stop-ScheduledTask{throw 'Recovery entry attempted to stop its own task'}
 Stop-WidgetSupervisorTask $app;$checks++
 function Assert-WidgetHostPlugin{}
 $script:entryStarted=(Get-Process -Id $PID).StartTime.ToUniversalTime()
 Write-WidgetSupervisorJson (Join-Path $data 'supervisor-status.json') @{pid=$PID;processStartedAt=$script:entryStarted.ToString('o');at=[DateTime]::UtcNow.ToString('o');paused=$false;widgetRunning=$false;visibleWindows=0}
 Wait-WidgetUpdatedHealth @{appDir=$app;dataDir=$data;version='1.3.5';installStartedAt=$script:entryStarted.AddSeconds(-1).ToString('o')};$checks++
 Write-Output ('PASS: '+$checks+' hidden task, independent startup, legacy migration, recovery and updater health assertions')
}finally{
 $resolved=[IO.Path]::GetFullPath($root)
 if(!$resolved.StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Unsafe entry fixture cleanup'}
 Remove-Item -LiteralPath $resolved -Recurse -Force
}
