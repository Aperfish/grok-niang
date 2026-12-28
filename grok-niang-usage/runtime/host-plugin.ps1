# Registers Grok-Niang as a user-local Grok Build plugin: a "stop" hook for the
# reply reminder and the read-only quota tool. Only this folder is written; the
# user's own ~/.cursor/hooks.json and mcp.json are never touched.
$script:hostPluginFiles=@('.cursor-plugin\plugin.json','hooks\hooks.json','.mcp.json','grok-niang-owner.json')
function Get-WidgetHostPluginDir {
  $profileDir=[Environment]::GetFolderPath('UserProfile')
  if(!$profileDir){throw 'User profile folder unavailable.'}
  return Join-Path $profileDir '.cursor\plugins\local\grok-niang'
}
function Assert-WidgetHostPluginOwner([string]$PluginDir,[string]$AppDir) {
  if(!(Test-Path -LiteralPath $PluginDir)){return}
  Assert-WidgetNoReparsePoint $PluginDir
  $owner=Read-WidgetUpdateJson (Join-Path $PluginDir 'grok-niang-owner.json')
  if(!$owner.appDir){
    if(@(Get-ChildItem -LiteralPath $PluginDir -Force).Count){throw 'The Grok Build plugin folder grok-niang belongs to something else.'}
    return
  }
  if($owner.appDir-ine $AppDir -and (Test-Path -LiteralPath (Join-Path $owner.appDir 'widget.ps1'))){throw 'The Grok Build plugin belongs to another Grok Niang installation.'}
}
function ConvertTo-WidgetPowerShellLiteral([string]$Text){return "'"+$Text.Replace("'","''")+"'"}
function Get-WidgetHookCommand($Config) {
  # Grok Build runs hook commands in PowerShell on Windows. Pipe the event on
  # as UTF-8 and quote every path as a literal.
  $parts=@($Config.nodePath,(Join-Path $Config.appDir 'runtime\completion-hook.mjs'),$Config.dataDir)|ForEach-Object{ConvertTo-WidgetPowerShellLiteral $_}
  return '& { $OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); $input | & '+($parts-join ' ')+' }'
}
function Install-WidgetHostPlugin($Config,[string]$PluginDir=(Get-WidgetHostPluginDir)) {
  Assert-WidgetHostPluginOwner $PluginDir $Config.appDir
  foreach($name in @('.cursor-plugin','hooks')){$null=New-Item -ItemType Directory -Path (Join-Path $PluginDir $name) -Force}
  Write-WidgetSupervisorJson (Join-Path $PluginDir 'grok-niang-owner.json') @{appDir=$Config.appDir;version=$Config.version}
  Write-WidgetSupervisorJson (Join-Path $PluginDir 'hooks\hooks.json') @{version=1;hooks=@{stop=@(@{command=(Get-WidgetHookCommand $Config);timeout=5})}}
  Write-WidgetSupervisorJson (Join-Path $PluginDir '.mcp.json') @{mcpServers=@{'grok-niang-usage'=@{command=$Config.nodePath;args=@((Join-Path $Config.appDir 'runtime\mcp.mjs'))}}}
  # The manifest goes last: the app only recognizes a complete plugin.
  Copy-Item -LiteralPath (Join-Path $Config.appDir '.cursor-plugin\plugin.json') -Destination (Join-Path $PluginDir '.cursor-plugin\plugin.json') -Force
}
function Assert-WidgetHostPlugin($Config,[string]$PluginDir=(Get-WidgetHostPluginDir)) {
  $manifest=Read-WidgetUpdateJson (Join-Path $PluginDir '.cursor-plugin\plugin.json')
  $owner=Read-WidgetUpdateJson (Join-Path $PluginDir 'grok-niang-owner.json')
  $hooks=Read-WidgetUpdateJson (Join-Path $PluginDir 'hooks\hooks.json')
  if($manifest.version-ne $Config.version -or $owner.appDir-ine $Config.appDir -or @($hooks.hooks.stop)[0].command-cne (Get-WidgetHookCommand $Config)){throw 'Grok Build plugin registration is incomplete.'}
}
function Remove-WidgetHostPlugin([string]$AppDir,[string]$PluginDir=(Get-WidgetHostPluginDir)) {
  if(!(Test-Path -LiteralPath $PluginDir)){return}
  Assert-WidgetNoReparsePoint $PluginDir
  $owner=Read-WidgetUpdateJson (Join-Path $PluginDir 'grok-niang-owner.json')
  if($owner.appDir-ine $AppDir){throw 'The Grok Build plugin belongs to another installation.'}
  foreach($name in $script:hostPluginFiles){Remove-Item -LiteralPath (Join-Path $PluginDir $name) -Force -ErrorAction SilentlyContinue}
  # Anything the user added stays, and so does the folder that holds it.
  foreach($directory in @((Join-Path $PluginDir 'hooks'),(Join-Path $PluginDir '.cursor-plugin'),$PluginDir)){
    if((Test-Path -LiteralPath $directory) -and !@(Get-ChildItem -LiteralPath $directory -Force).Count){Remove-Item -LiteralPath $directory}
  }
}
