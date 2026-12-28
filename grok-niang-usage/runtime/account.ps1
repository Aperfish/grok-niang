# Copyright (c) 2026 Gryphus-Triune (Claude-Niang adaptations and additions)
# Adapted for Grok-Niang from Claude-Niang (MIT).
# Sign-in and sign-out through the widget's own small browser.
$script:loginProcess=$null;$script:logoutProcess=$null;$script:loginResultFile=$null;$script:logoutResultFile=$null
function Test-WidgetNeedsLogin {
  return [bool]($script:status -and ($script:status.errorCode-in @('NOT_LOGGED_IN','CHALLENGE')))
}
function Start-WidgetBrowserHelper([ValidateSet('login','logout')][string]$Mode,[string]$OutFile){
  $powerShell=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $arguments=@('-NoLogo','-NoProfile','-NonInteractive','-STA','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',('"'+(Join-Path $script:appDir 'runtime\grok-browser.ps1')+'"'),'-Mode',$Mode,'-DataDir',('"'+$script:dataDir+'"'),'-OutFile',('"'+$OutFile+'"'))
  return Start-Process -FilePath $powerShell -ArgumentList $arguments -WindowStyle Hidden -PassThru
}
function Test-WidgetBrowserHelperRunning {
  foreach($process in @($script:loginProcess,$script:logoutProcess)){try{if($process -and !$process.HasExited){return $true}}catch{}}
  return $false
}
function Show-WidgetNotice([string]$Text) {
  if(!$script:collapsed -and $script:bubbleMode-eq 'completion'){Dismiss-CompletionNotification}
  Open-WidgetBubble 'quote'
  $script:ui.QuoteText.Text=$Text;Fit-QuoteText;Apply-Scene;Restart-SceneTtl
}
function Start-WidgetLogin {
  if(Test-WidgetBrowserHelperRunning){Show-WidgetNotice '登录窗口已经打开啦';return}
  try{
    $script:loginResultFile=Join-Path $script:dataDir ('login-result-'+[Guid]::NewGuid().ToString('N')+'.json')
    $script:loginProcess=Start-WidgetBrowserHelper 'login' $script:loginResultFile
    Show-WidgetNotice '登录窗口正在打开，稍等一下'
  }catch{[Windows.MessageBox]::Show(('登录窗口没能打开：'+$_.Exception.Message),'Grok 娘')|Out-Null}
}
function Start-WidgetLogout {
  if(Test-WidgetBrowserHelperRunning){Show-WidgetNotice '请先关闭登录窗口';return}
  $answer=[Windows.MessageBox]::Show($script:window,'退出后 Grok 娘就读不到额度了，不影响 Grok Build 本身的登录。确定退出吗？','Grok 娘 · 退出登录',[Windows.MessageBoxButton]::YesNo,[Windows.MessageBoxImage]::Question)
  if($answer-ne [Windows.MessageBoxResult]::Yes){return}
  try{
    $script:logoutResultFile=Join-Path $script:dataDir ('logout-result-'+[Guid]::NewGuid().ToString('N')+'.json')
    $script:logoutProcess=Start-WidgetBrowserHelper 'logout' $script:logoutResultFile
  }catch{[Windows.MessageBox]::Show(('退出登录失败：'+$_.Exception.Message),'Grok 娘')|Out-Null}
}
function Get-WidgetBrowserFailure($Result) {
  if($Result.errorCode-eq 'BROWSER_BUSY'){return '正在读取额度，请过几秒再试'}
  if($Result.errorCode-eq 'NO_WEBVIEW2'){return '请先安装 Microsoft Edge WebView2'}
  if($Result.error){return [string]$Result.error}
  return $null
}
function Tick-WidgetBrowserHelpers {
  foreach($mode in @('login','logout')){
    $process=if($mode-eq 'login'){$script:loginProcess}else{$script:logoutProcess}
    if(!$process){continue}
    try{if(!$process.HasExited){continue}}catch{}
    $file=if($mode-eq 'login'){$script:loginResultFile}else{$script:logoutResultFile}
    $result=$null;try{$result=Get-Content -LiteralPath $file -Raw -Encoding UTF8|ConvertFrom-Json}catch{}
    try{$process.Dispose()}catch{}
    if($mode-eq 'login'){$script:loginProcess=$null}else{$script:logoutProcess=$null}
    Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue
    # The helper has already replaced session.json. Refreshing now drops the
    # previous account's numbers or reads the new account's.
    if($mode-eq 'login'){
      if($result.signedIn-eq $true){Request-Refresh;Show-WidgetNotice '登录成功，正在读取额度'}
      else{$reason=Get-WidgetBrowserFailure $result;if($reason){Show-WidgetNotice ('登录没有完成：'+$reason)}}
    }elseif($result.signedOut-eq $true){Request-Refresh;Show-WidgetNotice '已经退出登录'}
    else{$reason=Get-WidgetBrowserFailure $result;Show-WidgetNotice ('退出登录失败：'+$(if($reason){$reason}else{'请重试'}))}
  }
}
