param([string]$PreviewDirectory,[string]$TestRoot=$PSScriptRoot)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase
$appDir=Split-Path $TestRoot -Parent
. ([ScriptBlock]::Create([IO.File]::ReadAllText((Join-Path $appDir 'runtime\quote-layout.ps1'),[Text.Encoding]::UTF8)))
Initialize-WidgetQuoteLayouts $appDir
$tokens=$null;$parseErrors=$null
$source=[IO.File]::ReadAllText((Join-Path $appDir 'widget.ps1'),[Text.Encoding]::UTF8)
$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw ($parseErrors|Out-String)}
foreach($name in @('Set-Facing','Reset-Label','Format-ResetTime','Format-ResetDisplay','Update-QuotaReset','Format-WidgetCents','Next-Bubble','Click-Character','Get-QuotaRows','Test-QuotaPage','Test-NextQuotaPage','Update-QuotaPage','Set-ResetTimeMode','Restart-SceneTtl','Tick-Scene','Apply-Scene','Update-BubbleTooltip','Update-Quota')){
  $definition=$ast.Find({param($node)$node-is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name-eq $name},$true)
  . ([ScriptBlock]::Create($definition.Extent.Text))
}
$accountSource=[IO.File]::ReadAllText((Join-Path $appDir 'runtime\account.ps1'),[Text.Encoding]::UTF8)
$accountAst=[Management.Automation.Language.Parser]::ParseInput($accountSource,[ref]$tokens,[ref]$parseErrors)
. ([ScriptBlock]::Create($accountAst.Find({param($node)$node-is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name-eq 'Test-WidgetNeedsLogin'},$true).Extent.Text))
function Assert-Equal($actual,$expected,[string]$message){if($actual-ne $expected){throw "$message : expected '$expected', got '$actual'"}}
$script:dataDir=Join-Path ([IO.Path]::GetTempPath()) ('grok-niang-widget-test-'+[Guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $script:dataDir
$script:window=[Windows.Markup.XamlReader]::Parse([IO.File]::ReadAllText((Join-Path $appDir 'widget.xaml'),[Text.Encoding]::UTF8))
$script:ui=@{}
foreach($name in @('Root','Girl','Bubble','SceneText','QuotaText','Refresh','TotalRow','TotalLabel','TotalLeft','TotalBar','FirstRow','FirstLabel','FirstLeft','FirstBar','ThirdRow','ThirdLabel','ThirdLeft','ThirdBar','FirstReset','ThirdReset','TotalReset','Status','LiveDot','Header','QuoteText')){$script:ui[$name]=$script:window.FindName($name)}
foreach($name in @('FacingScale','TextFacingScale','MenuButton')){$script:ui[$name]=$script:window.FindName($name)}
$script:ui.Girl.Source=[Windows.Media.Imaging.BitmapImage]::new([Uri](Join-Path $appDir 'assets\grok-niang.png'))
$script:bubbleMode='quota';$script:quotaPage='First';$script:status=$null;$script:statusStamp=0
$script:resetTimeMode='fixed';$script:resetPhaseTimer=$null;$script:collapsed=$true;$script:closeCount=0
function Hide-Quota {
  $script:collapsed=$true;$script:sceneDeadline=0;$script:closeCount++
  if($script:resetPhaseTimer){$script:resetPhaseTimer.Stop();$script:resetPhaseTimer=$null}
}
$now=[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$cycleEnd=[Math]::Floor($now/1000)+345600
$total=@{kind='included';used=25;remaining=75;resetsAt=$cycleEnd;usedCents=500;limitCents=2000}
$first=@{kind='first-party';used=10;remaining=90;resetsAt=$cycleEnd}
$third=@{kind='third-party';used=0;remaining=100;resetsAt=$cycleEnd}
$all=@($total,$first,$third)
function Set-Snapshot($snapshot){
  [IO.File]::WriteAllText((Join-Path $script:dataDir 'status.json'),($snapshot|ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
  $script:statusStamp=0;Update-Quota
}
function Save-Preview([string]$name,[double]$scale=1){
  if(!$PreviewDirectory){return}
  $null=New-Item -ItemType Directory -Path $PreviewDirectory -Force
  $size=[int][Math]::Round(350*$scale);$viewport=$script:window.Content
  $viewport.Measure([Windows.Size]::new($size,$size));$viewport.Arrange([Windows.Rect]::new(0,0,$size,$size));$viewport.UpdateLayout()
  $render=[Windows.Media.Imaging.RenderTargetBitmap]::new($size,$size,96,96,[Windows.Media.PixelFormats]::Pbgra32)
  $render.Render($viewport);$encoder=[Windows.Media.Imaging.PngBitmapEncoder]::new()
  $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($render))
  $stream=[IO.File]::Create((Join-Path $PreviewDirectory ($name+'.png')))
  try{$encoder.Save($stream)}finally{$stream.Dispose()}
}
function Assert-QuotaLayout {
  $scene=$script:window.FindName('SceneText');$root=$script:ui.Root
  $root.Measure([Windows.Size]::new(350,350));$root.Arrange([Windows.Rect]::new(0,0,350,350));$root.UpdateLayout()
  $header=$script:ui.Header;$headerOrigin=$header.TranslatePoint([Windows.Point]::new(0,0),$scene)
  if($headerOrigin.X-lt -0.5 -or $headerOrigin.X+$header.ActualWidth-gt $scene.ActualWidth+0.5 -or $header.ActualHeight-gt 16.5){throw 'Quota title escapes its single-line bounds'}
  $refresh=$script:ui.Refresh;$refreshOrigin=$refresh.TranslatePoint([Windows.Point]::new(0,0),$scene)
  if($headerOrigin.X+$header.ActualWidth+3-gt $refreshOrigin.X){throw 'Refresh button overlaps title or loses its gap'}
  if([Math]::Abs(($headerOrigin.Y+$header.ActualHeight/2)-($refreshOrigin.Y+$refresh.ActualHeight/2))-gt 0.5){throw 'Refresh and title are not on the same line'}
  if($refreshOrigin.X+$refresh.ActualWidth-gt $scene.ActualWidth+0.5){throw 'Refresh escapes the text area'}
  if(!$refresh.IsHitTestVisible){throw 'Refresh is blocked by a non-interactive ancestor'}
  $buttonCenter=$refresh.TranslatePoint([Windows.Point]::new($refresh.ActualWidth/2,$refresh.ActualHeight/2),$root)
  $hit=$root.InputHitTest($buttonCenter)
  while($hit -and $hit-ne $refresh){$hit=[Windows.Media.VisualTreeHelper]::GetParent($hit)}
  if($hit-ne $refresh){throw "Refresh cannot receive pointer input: center=$buttonCenter visible=$($refresh.IsVisible) root=$($root.IsVisible) hit=$($root.InputHitTest($buttonCenter))"}
  $controls=@($script:ui.Status)
  foreach($prefix in @('Total','First','Third')){if($script:ui[$prefix+'Row'].Visibility-eq [Windows.Visibility]::Visible){$controls+=@($script:ui[$prefix+'Label'],$script:ui[$prefix+'Left'],$script:ui[$prefix+'Bar'],$script:ui[$prefix+'Reset'])}}
  foreach($control in $controls){
    if($control.Visibility-ne [Windows.Visibility]::Visible){continue}
    $origin=$control.TranslatePoint([Windows.Point]::new(0,0),$scene)
    if($origin.X-lt -0.5 -or $origin.Y-lt -0.5 -or $origin.X+$control.ActualWidth-gt $scene.ActualWidth+0.5 -or $origin.Y+$control.ActualHeight-gt $scene.ActualHeight+0.5){throw "$($control.Name) escapes the bubble text area"}
    if($control-is [Windows.Controls.TextBlock]){
      if($control.FontSize-lt 12){throw "$($control.Name) is too small to read"}
      $typeface=[Windows.Media.Typeface]::new($control.FontFamily,$control.FontStyle,$control.FontWeight,$control.FontStretch)
      $formatted=[Windows.Media.FormattedText]::new($control.Text,[Globalization.CultureInfo]::InvariantCulture,[Windows.FlowDirection]::LeftToRight,$typeface,$control.FontSize,$control.Foreground)
      if($control.TextWrapping-eq [Windows.TextWrapping]::NoWrap -and $formatted.Width-gt $control.ActualWidth+0.5){throw "$($control.Name) is horizontally clipped: $($control.Text)"}
    }
    $bottom=$control.TranslatePoint([Windows.Point]::new(0,$control.ActualHeight),$root).Y
    if($bottom-gt [Windows.Controls.Canvas]::GetTop($script:ui.Girl)-2){throw "$($control.Name) overlaps the character"}
  }
}
try{
  # An invisible test HWND makes IsVisible/input routing real without flashing
  # a second widget on the desktop. Preview rendering still targets its content.
  $script:window.Opacity=0;$script:window.Show()
  $localClock=[DateTime]::new(2026,10,5,23,30,0)
  $clock=[DateTimeOffset]::new($localClock,[TimeZoneInfo]::Local.GetUtcOffset($localClock)).ToUnixTimeSeconds()
  Assert-Equal (Format-ResetTime ($clock+1200) $clock) '今日 23:50 重置' 'Machine-local same-day reset'
  Assert-Equal (Format-ResetTime ($clock+2400) $clock) '明日 00:10 重置' 'Machine-local midnight boundary'
  $localWeek=[DateTime]::new(2026,10,12,12,0,0)
  $weeklyTimestamp=[DateTimeOffset]::new($localWeek,[TimeZoneInfo]::Local.GetUtcOffset($localWeek)).ToUnixTimeSeconds()
  Assert-Equal (Format-ResetTime $weeklyTimestamp $clock) '10-12 12:00 重置' 'Weekly reset includes local date'
  Assert-Equal (Format-ResetTime $clock $clock) '重置已到，等待更新' 'Reached reset waits for new snapshot'
  $utcClock=[DateTimeOffset]::Parse('2026-10-05T23:30:00Z').ToUnixTimeSeconds()
  $utcReset=[DateTimeOffset]::Parse('2026-10-06T00:10:00Z').ToUnixTimeSeconds()
  foreach($case in @(
    @{id='UTC';expected='明日 00:10 重置'},
    @{id='China Standard Time';expected='今日 08:10 重置'},
    @{id='Eastern Standard Time';expected='今日 20:10 重置'},
    @{id='Nepal Standard Time';expected='今日 05:55 重置'},
    @{id='Line Islands Standard Time';expected='今日 14:10 重置'}
  )){
    $zone=[TimeZoneInfo]::FindSystemTimeZoneById($case.id)
    Assert-Equal (Format-ResetTime $utcReset $utcClock $zone) $case.expected ('Local date in '+$case.id)
  }
  $springClock=[DateTimeOffset]::Parse('2026-03-08T05:30:00Z').ToUnixTimeSeconds()
  $springReset=[DateTimeOffset]::Parse('2026-03-08T08:30:00Z').ToUnixTimeSeconds()
  Assert-Equal (Format-ResetTime $springReset $springClock ([TimeZoneInfo]::FindSystemTimeZoneById('Eastern Standard Time'))) '今日 04:30 重置' 'Daylight saving uses the reset date offset'
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;planLabel='Pro';windows=$all}
  Apply-Scene
  Assert-Equal $script:ui.LiveDot.Visibility Collapsed 'Header status dot stays hidden when quota bubble opens'
  Assert-Equal $script:ui.TotalRow.Visibility Visible 'Included quota is visible'
  Assert-Equal $script:ui.FirstRow.Visibility Visible 'The first page shows the own models'
  Assert-Equal $script:ui.ThirdRow.Visibility Collapsed 'The other models wait on the second page'
  Assert-Equal $script:ui.TotalLeft.Text '75%' 'Included percentage'
  Assert-Equal $script:ui.TotalBar.Width 138 'Included remaining bar'
  $root=$script:ui.Root;$root.Measure([Windows.Size]::new(350,350));$root.Arrange([Windows.Rect]::new(0,0,350,350));$root.UpdateLayout()
  # Each page has two rows on the same places; only the upper one changes.
  $places=@{}
  foreach($page in @('First','Third')){
    $script:quotaPage=$page;Apply-Scene;$root.UpdateLayout()
    $other=if($page-eq 'First'){'Third'}else{'First'}
    Assert-Equal $script:ui[$page+'Row'].Visibility Visible 'The chosen page is shown'
    Assert-Equal $script:ui[$other+'Row'].Visibility Collapsed 'The other page is hidden'
    Assert-Equal $script:ui.TotalRow.Visibility Visible 'The total stays on every page'
    $last=0
    foreach($prefix in @($page,'Total')){
      $number=$script:ui[$prefix+'Left'];$track=$script:ui[$prefix+'Bar'].Parent;$reset=$script:ui[$prefix+'Reset']
      $corner=$number.TranslatePoint([Windows.Point]::new($number.ActualWidth,$number.ActualHeight),$root)
      $start=$track.TranslatePoint([Windows.Point]::new(0,0),$root);$end=$track.TranslatePoint([Windows.Point]::new($track.ActualWidth,$track.ActualHeight),$root)
      if([Math]::Abs($corner.X-$end.X)-gt 1 -or $corner.Y-gt $end.Y){throw ($prefix+' number is not above the right end of its track')}
      if($reset.TranslatePoint([Windows.Point]::new(0,0),$root).Y-lt $end.Y){throw ($prefix+' reset time is not below its track')}
      if($start.Y-le $last){throw 'Rows are not stacked'};$last=$end.Y
      Assert-Equal $track.ActualWidth 184 'Every track uses the full width'
      Assert-Equal $number.Foreground.ToString() $script:ui.Header.Foreground.ToString() 'Numbers and title share one colour'
      $slot=if($prefix-eq 'Total'){'Total'}else{'Model'}
      if($places[$slot]){Assert-Equal "$start" $places[$slot] 'Rows do not jump between pages'}else{$places[$slot]="$start"}
    }
    Assert-QuotaLayout;Save-Preview ('page-'+$page)
  }
  Assert-Equal $script:ui.ThirdBar.Width 184 'A full quota fills its track'
  $script:quotaPage='First';Apply-Scene
  Assert-QuotaLayout
  if(!$script:bubbleTooltipText.Text.Contains('本机时间')){throw 'Exact local reset timezone missing from tooltip'}
  $cycleLocal=[DateTimeOffset]::FromUnixTimeSeconds([long]$cycleEnd).ToLocalTime().ToString('yyyy-MM-dd HH:mm zzz')
  if(!$script:bubbleTooltipText.Text.Contains($cycleLocal)){throw 'Tooltip does not use the machine timezone'}
  Save-Preview 'quota'
  Save-Preview 'quota-large' 2
  foreach($scale in @(0.6,1,1.4,2.5)){Save-Preview ('scale-'+$scale) $scale}
  $script:window.FindName('FacingScale').ScaleX=-1;$script:window.FindName('TextFacingScale').ScaleX=-1
  Save-Preview 'quota-left'
  $script:window.FindName('FacingScale').ScaleX=1;$script:window.FindName('TextFacingScale').ScaleX=1

  $script:collapsed=$false
  Restart-SceneTtl 0 $now
  Assert-Equal $script:sceneDeadline ($now+5000) 'Original five-second display is retained'
  Assert-Equal $script:resetTimeMode countdown 'Opening begins with relative time'
  Assert-Equal $script:ui.TotalReset.Text (Reset-Label ($cycleEnd-[Math]::Floor($now/1000))) 'First half shows countdown'
  Assert-QuotaLayout;Save-Preview 'first-half-countdown'
  Tick-Scene ($now+1999)
  Assert-Equal $script:resetTimeMode countdown 'Countdown remains just before midpoint'
  Tick-Scene ($now+2000)
  Assert-Equal $script:resetTimeMode fixed 'Both rows switch at midpoint'
  Assert-Equal $script:ui.TotalReset.Text (Format-ResetTime $cycleEnd ([Math]::Floor(($now+2000)/1000))) 'Last three seconds show local reset time'
  Update-Quota
  Assert-Equal $script:resetTimeMode fixed 'Quota refresh does not reset phase'
  Assert-Equal $script:ui.TotalLeft.Text '75%' 'Phase switch keeps quota percentage'
  Assert-Equal $script:ui.TotalBar.Width 138 'Phase switch keeps quota bar'
  Assert-QuotaLayout;Save-Preview 'second-half-fixed'
  Tick-Scene ($now+4999)
  Assert-Equal $script:collapsed $false 'Second half stays visible until deadline'
  Tick-Scene ($now+5000)
  Assert-Equal $script:collapsed $true 'Bubble closes at original deadline'
  Tick-Scene ($now+5001)
  Assert-Equal $script:closeCount 1 'Deadline closes once'

  $script:collapsed=$false
  Restart-SceneTtl 520 $now
  Assert-Equal $script:sceneStartedAt ($now+520) 'Opening animation is excluded from readable time'
  Tick-Scene ($now+2519)
  Assert-Equal $script:resetTimeMode countdown 'Opening delay preserves entire first half'
  Tick-Scene ($now+2520)
  Assert-Equal $script:resetTimeMode fixed 'Midpoint follows opening animation'
  $oldPhaseTimer=$script:resetPhaseTimer
  Restart-SceneTtl 0 ($now+3500)
  Assert-Equal $oldPhaseTimer.IsEnabled $false 'Restart cancels old phase timer'
  Assert-Equal $script:resetTimeMode countdown 'Reopening or refresh restarts countdown'
  Tick-Scene ($now+5499)
  Assert-Equal $script:resetTimeMode countdown 'Restart preserves two new seconds of countdown'
  Tick-Scene ($now+5520)
  Assert-Equal $script:collapsed $false 'Old deadline cannot close refreshed bubble'
  Assert-Equal $script:resetTimeMode fixed 'New midpoint follows restarted scene'
  $script:bubbleMode='quote'
  Restart-SceneTtl 0 $now
  Assert-Equal $script:resetPhaseTimer $null 'Quote scene has no quota phase timer'
  Tick-Scene ($now+2000)
  Assert-Equal $script:resetTimeMode countdown 'Quote scene cannot switch quota reset labels'
  $script:bubbleMode='quota'

  # Exercise the actual WPF timer; do not change production state or system time.
  Restart-SceneTtl
  $frame=[Windows.Threading.DispatcherFrame]::new()
  $finishTimer=[Windows.Threading.DispatcherTimer]::new()
  $finishTimer.Interval=[TimeSpan]::FromMilliseconds(2300)
  $finishTimer.Add_Tick({param($timer,$event)$timer.Stop();$frame.Continue=$false})
  $finishTimer.Start()
  [Windows.Threading.Dispatcher]::PushFrame($frame)
  Assert-Equal $script:resetTimeMode fixed 'Native WPF timer switches without quota polling'
  Assert-Equal $script:resetPhaseTimer.IsEnabled $true 'Phase timer reserves three seconds for the date'
  $nativePhaseTimer=$script:resetPhaseTimer
  $frame=[Windows.Threading.DispatcherFrame]::new()
  $finishTimer.Interval=[TimeSpan]::FromMilliseconds(2950)
  $finishTimer.Start()
  [Windows.Threading.Dispatcher]::PushFrame($frame)
  Assert-Equal $script:collapsed $true 'Native timer automatically closes at the five-second deadline'
  Assert-Equal $nativePhaseTimer.IsEnabled $false 'Closing stops the phase timer'

  foreach($seconds in @(1,3540,3599,86399,604799,2678399)){
    $edge=@{kind='included';used=25;remaining=75;resetsAt=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()+$seconds}
    foreach($mode in @('countdown','fixed')){
      $script:resetTimeMode=$mode
      Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@($edge,$first,$third)}
      Assert-QuotaLayout
    }
  }
  foreach($remaining in @(0,0.1,99.9,100)){
    $edge=@{kind='included';used=100-$remaining;remaining=$remaining;resetsAt=$cycleEnd}
    Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@($edge,$first,$third)}
    Assert-QuotaLayout
  }

  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;planLabel='Pro';windows=$all;onDemand=@{usedCents=250;limitCents=$null}}
  $tip=$script:bubbleTooltipText.Text
  foreach($part in @('当前套餐：Pro','总额度：已用 25%，剩余 75%（$5.00 / $20.00）','自家模型：已用 10%，剩余 90%','其他模型：已用 0%，剩余 100%','超额用量：$2.50')){if(!$tip.Contains($part)){throw "Tooltip lacks: $part"}}
  Assert-Equal $script:ui.Header.Text 'Pro · 剩余额度' 'Title names the plan'
  foreach($plan in @('Premium','Enterprise','Business','Pro 试用')){
    foreach($state in @(@($true,'剩余额度'),@($false,'上次额度'))){
      $snapshot=@{ok=$true;queryOk=$state[0];observedAt=$now;planLabel=$plan;windows=$all}
      if(!$state[0]){$snapshot.error='查询超时'}
      Set-Snapshot $snapshot
      Assert-Equal $script:ui.Header.Text ($plan+' · '+$state[1]) 'Title names the plan and state'
      $free=[Windows.Controls.TextBlock]::new();$free.Text=$script:ui.Header.Text;$free.FontSize=$script:ui.Header.FontSize;$free.FontWeight=$script:ui.Header.FontWeight;$free.FontFamily=$script:ui.Header.FontFamily
      $free.Measure([Windows.Size]::new([double]::PositiveInfinity,[double]::PositiveInfinity))
      if($free.DesiredSize.Width-gt $script:ui.Header.MaxWidth){throw ('Title is cut off: '+$free.Text+' '+$free.DesiredSize.Width)}
    }
  }
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;planLabel='未知套餐';windows=$all}
  Assert-Equal $script:ui.Header.Text '剩余额度' 'An unknown plan is not named'
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;planLabel='Pro';windows=$all;onDemand=@{usedCents=250;limitCents=$null}}
  if(!$script:ui.Header.ToolTip.Contains('Pro')){throw 'Plan missing from title tooltip'}

  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@($total)}
  Assert-Equal $script:ui.FirstRow.Visibility Collapsed 'A row the service did not send is hidden'
  Assert-Equal $script:ui.ThirdRow.Visibility Collapsed 'No value is invented for a missing row'
  if($script:bubbleTooltipText.Text.Contains('自家模型')){throw 'Hidden row leaked into tooltip'}
  Assert-QuotaLayout;Save-Preview 'total-only'

  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@(@{kind='included';used=25;remaining=75;resetsAt=$null})}
  Assert-Equal $script:ui.TotalLeft.Text '75%' 'Missing reset keeps percentage'
  Assert-Equal $script:ui.TotalReset.Text '未提供重置时间' 'Missing reset label'
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;period='weekly';windows=@(@{kind='included';used=25;remaining=75;resetsAt=$null})}
  Assert-Equal $script:ui.TotalReset.Text '每周重置' 'Weekly reset label'
  Assert-Equal $script:ui.TotalLabel.Text '每周额度' 'Weekly total label'
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@(@{kind='included';used=25;remaining=75;resetsAt=$null})}
  Assert-Equal $script:ui.TotalLabel.Text '总额度' 'Total label of other plans'
  Assert-Equal $script:ui.TotalReset.ToolTip $null 'Old reset tooltip is cleared'
  Assert-QuotaLayout

  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=($now-300000);windows=$all}
  Assert-Equal $script:ui.Header.Text '剩余额度' 'A normal refresh interval is not stale'
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=($now-661000);windows=$all}
  Assert-Equal $script:ui.Header.Text '上次剩余额度' 'Two missed refreshes are labelled as previous'
  Set-Snapshot @{ok=$true;queryOk=$false;observedAt=$now;errorCode='TIMEOUT';error='查询超时';windows=$all}
  Assert-Equal $script:ui.TotalLeft.Text '75%' 'Same-account snapshot stays visible after a failure'
  Assert-Equal $script:ui.Header.Text '上次剩余额度' 'Cached data is labelled as previous'
  Assert-QuotaLayout

  # Every message the worker can show must fit without covering the character.
  $messages=(& node --input-type=module -e "import {pathToFileURL} from 'node:url';const m=await import(pathToFileURL(process.argv[1]));process.stdout.write(Buffer.from(JSON.stringify(Object.entries(m.errorMessages).map(([code,text])=>({code,text})))).toString('base64'))" (Join-Path $appDir 'runtime\usage.mjs'))
  $messages=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($messages))|ConvertFrom-Json
  if(@($messages).Count-lt 10){throw 'Error messages were not loaded'}
  foreach($message in $messages){
    Set-Snapshot @{ok=$false;queryOk=$false;errorCode=$message.code;error=$message.text;windows=@()}
    Assert-Equal $script:ui.Status.Visibility Visible 'The reason is visible in the bubble'
    Assert-Equal $script:ui.Status.Text $message.text 'The reason is unchanged'
    foreach($name in @('TotalRow','FirstRow','ThirdRow')){Assert-Equal $script:ui[$name].Visibility Collapsed 'No empty quota row beside a message'}
    Assert-Equal $script:ui.Header.Text $(if($message.code-in @('NOT_LOGGED_IN','CHALLENGE')){'需要登录'}else{'暂无法读取'}) 'Title matches the state'
    Assert-QuotaLayout;Save-Preview ('message-'+$message.code)
  }
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=$all}
  Assert-Equal $script:ui.Status.Visibility Collapsed 'Recovered quota replaces the message'

  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@(@{kind='included';used=25;remaining=75;resetsAt=[Math]::Floor($now/1000)-60})}
  Assert-Equal $script:ui.TotalLeft.Text '—' 'Expired quota is not shown as live remaining'
  Assert-Equal $script:ui.TotalBar.Width 0 'Expired remaining bar is empty'
  Assert-QuotaLayout

  foreach($side in @('left','right')){
    $script:side=$side;Set-Facing
    Assert-Equal $script:ui.Refresh.RenderTransform.Value.M11 1 'Refresh must not be mirrored twice'
    Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=$all}
    Assert-QuotaLayout
    foreach($scale in @(0.6,1,1.4,2.5)){Save-Preview ('refresh-'+$side+'-'+$scale) $scale}
  }

  # Clicking the bubble while signed out opens the sign-in window, not a quote.
  $script:logins=0;$script:scenes=0
  function Start-WidgetLogin {$script:logins++}
  function Switch-Scene([string]$mode,[string]$Page='First') {$script:scenes++;$script:bubbleMode=$mode;if($mode-eq 'quota'){$script:quotaPage=$Page}}
  function Show-Quota {$script:collapsed=$false;$script:bubbleMode='quota';$script:quotaPage='First'}
  $script:collapsed=$false;$script:bubbleMode='quota'
  function State {"$($script:bubbleMode),$($script:quotaPage),$($script:collapsed)"}
  # Clicking the character opens the first page, then turns the pages.
  $script:collapsed=$true;$script:bubbleTapAdvance=$false
  foreach($expected in @('quota,First,False','quota,Third,False','quota,First,False')){Click-Character;Assert-Equal (State) $expected 'Character click turns the page'}
  # Clicking the bubble goes on from the second page to a quote and closes.
  foreach($expected in @('quota,Third,False','quote,Third,False')){Next-Bubble;Assert-Equal (State) $expected 'Bubble click turns the page, then shows a quote'}
  Next-Bubble;Assert-Equal $script:collapsed $true 'The last bubble click closes it'
  # With a single model group there is no second page to turn to.
  Set-Snapshot @{ok=$true;queryOk=$true;observedAt=$now;windows=@($total,$third)};Show-Quota;Update-QuotaPage
  Assert-Equal $script:ui.ThirdRow.Visibility Visible 'The only model group is shown'
  Click-Character;Assert-Equal (State) 'quota,First,False' 'No empty page is shown'
  Next-Bubble;Assert-Equal $script:bubbleMode 'quote' 'The empty page is skipped'
  $script:scenes=0;$script:bubbleMode='quota'
  Set-Snapshot @{ok=$false;queryOk=$false;errorCode='NOT_LOGGED_IN';error='x';windows=@()}
  Next-Bubble;Assert-Equal "$script:logins,$script:scenes" '1,0' 'Signed-out click opens the sign-in window'
  $script:collapsed=$true
  [IO.File]::WriteAllText((Join-Path $script:dataDir 'status.json'),'broken',[Text.UTF8Encoding]::new($false))
  Update-Quota
  Assert-Equal $script:status $null 'Malformed snapshot cannot retain the previous account'
  Remove-Item -LiteralPath (Join-Path $script:dataDir 'status.json')
  Update-Quota
  Assert-Equal $script:status $null 'Removed snapshot is cleared'
  Assert-Equal $script:ui.TotalRow.Visibility Visible 'Loading is not treated as unsupported'
  Write-Output 'PASS: two reset phases, native midpoint timer, restart and close timing, local dates, five timezones, daylight saving, layout and quota edge cases'
}finally{
  foreach($timer in @($script:resetPhaseTimer,$finishTimer)){if($timer){$timer.Stop()}}
  $script:window.Close()
  if([IO.Path]::GetFullPath($script:dataDir).StartsWith([IO.Path]::GetFullPath([IO.Path]::GetTempPath()),[StringComparison]::OrdinalIgnoreCase)){
    Remove-Item -LiteralPath $script:dataDir -Recurse -Force
  }
}
