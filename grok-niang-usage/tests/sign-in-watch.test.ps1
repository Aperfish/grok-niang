$ErrorActionPreference='Stop'
# Replays page addresses through the sign-in rule of the login window. No
# browser is started and nothing is requested.
$runtime=Join-Path (Split-Path $PSScriptRoot -Parent) 'runtime'
$sdk=Join-Path $runtime 'webview2'
$core=Join-Path $sdk 'Microsoft.Web.WebView2.Core.dll';$forms=Join-Path $sdk 'Microsoft.Web.WebView2.WinForms.dll'
$null=[Reflection.Assembly]::LoadFrom($core);$null=[Reflection.Assembly]::LoadFrom($forms)
Add-Type -Path (Join-Path $runtime 'grok-browser.cs') -ReferencedAssemblies @('System.dll','System.Core.dll','System.Drawing.dll','System.Windows.Forms.dll',$core,$forms) -IgnoreWarnings
$checks=0
function Assert([bool]$Value,[string]$Name){if(!$Value){throw $Name};$script:checks++}
# Returns the first address the rule accepts, or an empty string.
function Get-FirstAccepted([string[]]$Urls){
  $watch=[GrokNiangSignInWatch]::new()
  foreach($url in $Urls){$watch.Starting($url);if($watch.Finished($url)){return $url}}
  return ''
}
$leave=@('https://cursor.com/api/auth/login','https://api.workos.com/user_management/authorize','https://accounts.spacexsi.com/sign-in','https://accounts.google.com/v3/signin/identifier')
$return=@('https://accounts.spacexsi.com/account','https://authenticate.cursor.sh/sso/oauth/oidc/x/callback','https://cursor.com/api/auth/callback?code=x','https://cursor.com/sign-in/check')
# The order seen in a real sign-in on 2026-12-28; it ended on /agents.
Assert ((Get-FirstAccepted ($leave+$return+@('https://cursor.com/agents')))-eq 'https://cursor.com/agents') 'A sign-in that ends on /agents is recognized'
foreach($page in @('https://cursor.com/dashboard','https://www.cursor.com/dashboard/usage','https://cursor.com/cn/dashboard','https://cursor.com/','https://cursor.com/onboarding')){
  Assert ((Get-FirstAccepted ($leave+$return+@($page)))-eq $page) ('Landing page is recognized: '+$page)
}
Assert ((Get-FirstAccepted @('https://cursor.com/dashboard'))-eq 'https://cursor.com/dashboard') 'An existing sign-in is recognized at once'
Assert ((Get-FirstAccepted ($leave+@('https://cursor.com/','https://cursor.com/pricing')))-eq '') 'Leaving the sign-in half way is not a sign-in'
Assert ((Get-FirstAccepted ($leave+$return))-eq '') 'The check page itself is not the end'
Assert ((Get-FirstAccepted ($leave+@('https://cursor.com/api/auth/callback?error=x','https://cursor.com/sign-in?error=x')))-eq '') 'A refused sign-in is not accepted'
Assert ([GrokNiangWeb]::IsGrokDashboard('https://grok.com/dashboard/api/dashboard/v2/usage-status')) 'The weekly usage address is allowed'
foreach($url in @('http://grok.com/dashboard','https://grok.com/','https://grok.com/dashboards','https://grok.com.example.org/dashboard','https://x.grok.com/dashboard','https://grok.com:8443/dashboard')){Assert (![GrokNiangWeb]::IsGrokDashboard($url)) ('Refused: '+$url)}
Assert ((Get-FirstAccepted @('https://cursor.com.example.org/dashboard','http://cursor.com/dashboard','https://accounts.google.com/dashboard'))-eq '') 'Other hosts and plain HTTP are not accepted'
Write-Output ('PASS: '+$checks+' sign-in recognition assertions')
