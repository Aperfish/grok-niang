# Copyright (c) 2026 Gryphus-Triune (Claude-Niang adaptations and additions)
# Adapted for Grok-Niang from Claude-Niang (MIT).
param(
  [ValidateSet('fetch','login','logout','check')][string]$Mode='fetch',
  [Parameter(Mandatory=$true)][string]$DataDir,
  [string]$OutFile='',
  [int]$TimeoutSeconds=45
)
# Grok娘的小浏览器（Microsoft Edge WebView2）。
#  fetch  ：后台读取 cursor.com 的额度摘要；与 grok.com 共用的套餐再读 grok.com 的每周用量
#           （只读，读取时页面脚本关闭，不自动处理网页验证）
#  login  ：打开可见的登录窗口，用户自己登录一次
#  logout ：清除这个小浏览器里的登录状态
#  check  ：检查 WebView2 运行时与组件
# 输出始终是一段 JSON（写到 -OutFile，或标准输出）。不输出 Cookie 或令牌。
$ErrorActionPreference='Stop'
$started=[Diagnostics.Stopwatch]::StartNew()
$utf8=[Text.UTF8Encoding]::new($false)

function Write-BrowserResult($Value){
  $Value['v']=1;$Value['mode']=$Mode;$Value['durationMs']=[int]$started.ElapsedMilliseconds
  $json=$Value|ConvertTo-Json -Depth 8 -Compress
  if($OutFile){
    $directory=[IO.Path]::GetDirectoryName($OutFile)
    if($directory){[IO.Directory]::CreateDirectory($directory)|Out-Null}
    $temp=$OutFile+'.tmp'
    [IO.File]::WriteAllText($temp,$json,$utf8)
    if([IO.File]::Exists($OutFile)){[IO.File]::Delete($OutFile)}
    [IO.File]::Move($temp,$OutFile)
  }else{
    [Console]::OutputEncoding=$utf8
    [Console]::Out.Write($json)
  }
}

function Get-BrowserProfileDir {
  return [IO.Path]::GetFullPath((Join-Path (Split-Path ([IO.Path]::GetFullPath($DataDir).TrimEnd('\')) -Parent) 'webview'))
}
# A random id per sign-in. It says nothing about the account.
function Write-BrowserSession([string]$State){
  $null=[IO.Directory]::CreateDirectory($DataDir)
  $file=Join-Path $DataDir 'session.json';$temp=$file+'.'+[Guid]::NewGuid().ToString('N')+'.tmp'
  [IO.File]::WriteAllText($temp,(@{id=[Guid]::NewGuid().ToString('N');state=$State;at=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()}|ConvertTo-Json -Compress),$utf8)
  if([IO.File]::Exists($file)){[IO.File]::Replace($temp,$file,[System.Management.Automation.Language.NullString]::Value)}else{[IO.File]::Move($temp,$file)}
}

function Initialize-BrowserTypes {
  $sdk=Join-Path $PSScriptRoot 'webview2'
  $core=Join-Path $sdk 'Microsoft.Web.WebView2.Core.dll'
  $forms=Join-Path $sdk 'Microsoft.Web.WebView2.WinForms.dll'
  foreach($file in @($core,$forms,(Join-Path $PSScriptRoot 'grok-browser.cs'))){
    if(!(Test-Path -LiteralPath $file)){throw [IO.FileNotFoundException]::new('missing '+$file)}
  }
  # A downloaded ZIP marks these DLLs as "from the internet" and .NET then refuses
  # to load them (0x80131515). The installer clears the mark; repeat it here for
  # files replaced later. Unmarked files are left as they are.
  foreach($file in @(Get-ChildItem -LiteralPath $sdk -Recurse -File -Filter '*.dll' -ErrorAction SilentlyContinue)){try{Unblock-File -LiteralPath $file.FullName -ErrorAction Stop}catch{}}
  Add-Type -AssemblyName System.Windows.Forms,System.Drawing
  if(!('GrokNiangAssemblyResolver' -as [type])){
    Add-Type -IgnoreWarnings -TypeDefinition @'
using System;using System.IO;using System.Reflection;
public static class GrokNiangAssemblyResolver {
 static string folder;
 public static void Register(string sdk){
  if(folder!=null)return;
  folder=sdk;
  AppDomain.CurrentDomain.AssemblyResolve+=Resolve;
 }
 static Assembly Resolve(object sender,ResolveEventArgs e){
  string name=new AssemblyName(e.Name).Name;
  if(!name.StartsWith("Microsoft.Web.WebView2",StringComparison.OrdinalIgnoreCase))return null;
  string path=Path.Combine(folder,name+".dll");
  return File.Exists(path)?Assembly.LoadFrom(path):null;
 }
}
'@
  }
  [GrokNiangAssemblyResolver]::Register($sdk)
  $null=[Reflection.Assembly]::LoadFrom($core)
  $null=[Reflection.Assembly]::LoadFrom($forms)
  if(!('GrokNiangWeb' -as [type])){
    $references=@('System.dll','System.Core.dll','System.Drawing.dll','System.Windows.Forms.dll',$core,$forms)
    Import-BrowserHelperAssembly (Join-Path $PSScriptRoot 'grok-browser.cs') $references
  }
  [GrokNiangWeb]::PrepareLoader($sdk)
}

# Each quota read is a short-lived PowerShell. Compile the helper once and keep
# the DLL (keyed by the source), instead of running the C# compiler every read.
# Any problem with the cached copy falls back to the plain in-memory Add-Type.
function Import-BrowserHelperAssembly([string]$Source,[string[]]$References){
  $cacheDir=Join-Path (Split-Path $profileDir -Parent) 'cache'
  $temp=$null
  try{
    $sha=[Security.Cryptography.SHA256]::Create()
    try{
      $seed=[Text.Encoding]::UTF8.GetBytes(([Environment]::Version.ToString())+'|'+($References-join '|')+'|'+([IO.FileInfo]::new($References[-2])).Length+'|')
      $bytes=[byte[]]($seed+[IO.File]::ReadAllBytes($Source))
      $key=([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').Substring(0,24).ToLowerInvariant()
    }finally{$sha.Dispose()}
    $cached=Join-Path $cacheDir ('grok-browser-'+$key+'.dll')
    if(!(Test-Path -LiteralPath $cached)){
      $null=[IO.Directory]::CreateDirectory($cacheDir)
      $temp=Join-Path $cacheDir ('build-'+[Guid]::NewGuid().ToString('N')+'.dll')
      $provider=New-Object Microsoft.CSharp.CSharpCodeProvider
      try{
        $parameters=New-Object System.CodeDom.Compiler.CompilerParameters
        $parameters.GenerateInMemory=$false;$parameters.GenerateExecutable=$false;$parameters.OutputAssembly=$temp;$parameters.TreatWarningsAsErrors=$false
        foreach($reference in $References){$null=$parameters.ReferencedAssemblies.Add($reference)}
        $results=$provider.CompileAssemblyFromFile($parameters,[string[]]@($Source))
      }finally{$provider.Dispose()}
      if(!$results.Errors.HasErrors -and (Test-Path -LiteralPath $temp)){
        # Another helper may have finished first; either copy is identical.
        try{[IO.File]::Move($temp,$cached)}catch{}
        foreach($old in @(Get-ChildItem -LiteralPath $cacheDir -Filter 'grok-browser-*.dll' -ErrorAction SilentlyContinue)){
          if($old.FullName-ine $cached){try{Remove-Item -LiteralPath $old.FullName -ErrorAction Stop}catch{}}
        }
      }
    }
    if(Test-Path -LiteralPath $cached){
      try{$null=[Reflection.Assembly]::LoadFrom($cached)}
      catch{Remove-Item -LiteralPath $cached -ErrorAction SilentlyContinue}
    }
  }catch{
  }finally{
    if($temp){Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
  }
  if(!('GrokNiangWeb' -as [type])){
    Add-Type -Path $Source -ReferencedAssemblies $References -IgnoreWarnings
  }
}

function Get-BrowserErrorCode([string]$Message){
  if($Message-match 'WebView2RuntimeNotFound|compatible Webview2 Runtime|0x80070002') {return 'NO_WEBVIEW2'}
  if($Message-match 'timed out'){return 'TIMEOUT'}
  return 'BROWSER_ERROR'
}

function ConvertTo-RequestRecord($Response){
  return @{url=$Response.Url;status=$Response.Status;contentType=$Response.ContentType;cfMitigated=$Response.CfMitigated;retryAfter=$Response.RetryAfter;body=$Response.Body;bodyEncoding=$Response.BodyEncoding;error=$Response.Error}
}

# The profile is used by one helper at a time; a fetch never waits for the
# visible login window.
$profileDir=Get-BrowserProfileDir
$lockStream=$null
function Enter-BrowserLock {
  $null=[IO.Directory]::CreateDirectory($profileDir)
  try{
    $script:lockStream=[IO.File]::Open(($profileDir.TrimEnd('\')+'.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    return $true
  }catch{return $false}
}

try{
  if($Mode-eq 'check'){
    try{Initialize-BrowserTypes}catch{Write-BrowserResult @{ok=$false;errorCode='NO_SDK';error=$_.Exception.Message};exit 1}
    $version=[GrokNiangWeb]::RuntimeVersion()
    if(!$version){Write-BrowserResult @{ok=$false;errorCode='NO_WEBVIEW2';error='WebView2 runtime not found'};exit 1}
    Write-BrowserResult @{ok=$true;runtimeVersion=$version;profileDir=$profileDir;architecture=[GrokNiangWeb]::Architecture()};exit 0
  }

  try{Initialize-BrowserTypes}catch{Write-BrowserResult @{ok=$false;errorCode='NO_SDK';error=$_.Exception.Message};exit 1}
  $runtime=[GrokNiangWeb]::RuntimeVersion()
  if(!$runtime){Write-BrowserResult @{ok=$false;errorCode='NO_WEBVIEW2';error='WebView2 runtime not found'};exit 1}
  $lockDeadline=[DateTime]::UtcNow.AddSeconds($(if($Mode-in @('login','logout')){30}else{0}))
  $locked=Enter-BrowserLock
  while(!$locked -and [DateTime]::UtcNow-lt $lockDeadline){Start-Sleep -Milliseconds 150;$locked=Enter-BrowserLock}
  if(!$locked){Write-BrowserResult @{ok=$false;errorCode='BROWSER_BUSY';error='内置浏览器正忙，请关闭已有登录窗口或等查询结束后再试'};exit 1}
  [GrokNiangWeb]::EnableDpiAwareness()
  $timeout=[Math]::Max(10,$TimeoutSeconds)*1000

  if($Mode-eq 'login'){
    [Windows.Forms.Application]::EnableVisualStyles()
    $form=[GrokNiangLoginForm]::new($profileDir,'https://cursor.com/dashboard')
    [Windows.Forms.Application]::Run($form)
    if($form.SignedIn){Write-BrowserSession 'signed-in'}
    Write-BrowserResult @{ok=[bool]$form.SignedIn;signedIn=[bool]$form.SignedIn;error=$form.Failure;runtimeVersion=$runtime}
    exit 0
  }

  $session=$null
  try{
    $session=[GrokNiangWebSession]::Open($profileDir,$timeout)
    if($Mode-eq 'logout'){
      $session.SignOut(15000);Write-BrowserSession 'signed-out'
      Write-BrowserResult @{ok=$true;signedOut=$true;runtimeVersion=$runtime}
      exit 0
    }
    # fetch
    $usage=$session.Get('https://cursor.com/api/usage-summary',$timeout)
    $requests=@{usage=(ConvertTo-RequestRecord $usage)}
    # Keep this list in step with unifiedPlans in runtime/plan.mjs.
    $unifiedPlans='premium|plus|super|unified_ultra'
    if($usage.Status-eq 200 -and $usage.Body-match ('membershipType\\?"\s*:\s*\\?"('+$unifiedPlans+')\\?"')){
      $weeklyUrl='https://grok.com/dashboard/api/dashboard/v2/usage-status?scope=user'
      $weekly=$session.Get($weeklyUrl,20000)
      # No grok.com session yet, or it has ended: let cursor.com renew it once.
      if(!$weekly.CfMitigated -and ($weekly.Status-in @(401,403) -or ($weekly.Status-ge 300 -and $weekly.Status-lt 400))){
        if($session.OpenGrokSession(20000)){$weekly=$session.Get($weeklyUrl,20000)}
      }
      $requests.weekly=ConvertTo-RequestRecord $weekly
    }
    Write-BrowserResult @{ok=$true;runtimeVersion=$runtime;requests=$requests}
    exit 0
  }finally{if($session){$session.Dispose()}}
}catch{
  $message=$_.Exception.ToString()
  try{Write-BrowserResult @{ok=$false;errorCode=(Get-BrowserErrorCode $message);error=$_.Exception.Message}}catch{}
  exit 1
}finally{
  if($lockStream){$lockStream.Dispose()}
}
