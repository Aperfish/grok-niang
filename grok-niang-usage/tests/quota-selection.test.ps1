param([string]$AppRoot,[string]$ResultFile)
$ErrorActionPreference='Stop'
if(!$AppRoot){$AppRoot=Split-Path $PSScriptRoot -Parent}
$source=[IO.File]::ReadAllText((Join-Path $AppRoot 'widget.ps1'),[Text.Encoding]::UTF8)
$tokens=$null;$parseErrors=$null;$ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw 'Widget source does not parse'}
foreach($name in @('Get-QuotaRows')){
 $definition=$ast.Find({param($node)$node-is [Management.Automation.Language.FunctionDefinitionAst]-and $node.Name-eq $name},$true)
 if(!$definition){throw ('Missing quota function: '+$name)}
 . ([scriptblock]::Create($definition.Extent.Text))
}
$cases=@(
 @{name='empty';windows=@();total=$null;first=$null;third=$null},
 @{name='all';windows=@(@{id='c';kind='third-party'},@{id='a';kind='included'},@{id='b';kind='first-party'});total='a';first='b';third='c'},
 @{name='total-only';windows=@(@{id='a';kind='included'});total='a';first=$null;third=$null},
 @{name='models-only';windows=@(@{id='b';kind='first-party'},@{id='c';kind='third-party'});total=$null;first='b';third='c'},
 @{name='unknown-kind';windows=@(@{id='x';kind='future'},@{id='a';kind='included'});total='a';first=$null;third=$null}
)
$failures=@();$rows=@()
foreach($case in $cases){
 $script:status=(@{windows=$case.windows}|ConvertTo-Json -Depth 6)|ConvertFrom-Json
 $before=$script:status|ConvertTo-Json -Depth 8 -Compress
 $types=@(foreach($window in $script:status.windows){$window.PSObject.TypeNames-join '|'});
 $got=@(Get-QuotaRows)
 if($got.Count-ne 3 -or ($got.prefix-join ',')-ne 'Total,First,Third' -or $got[0].window.id-ne $case.total -or $got[1].window.id-ne $case.first -or $got[2].window.id-ne $case.third){$failures+=('Selection differs for '+$case.name)}
 if(($script:status|ConvertTo-Json -Depth 8 -Compress)-ne $before){$failures+=('Quota values changed for '+$case.name)}
 $afterTypes=@(foreach($window in $script:status.windows){$window.PSObject.TypeNames-join '|'})
 if(($types-join ';')-cne ($afterTypes-join ';')){$failures+=('Cached object type metadata changed for '+$case.name)}
 $rows+=@{name=$case.name;labels=@($got.label)}
}
$script:status='{"windows":[{"kind":"included","used":25,"remaining":75},{"kind":"first-party","used":10,"remaining":90}]}'|ConvertFrom-Json
$before=@($script:status.windows|ForEach-Object{$_.PSObject.TypeNames.Count})
for($i=0;$i-lt 1000;$i++){$null=Get-QuotaRows}
$after=@($script:status.windows|ForEach-Object{$_.PSObject.TypeNames.Count})
if(($before-join ',')-ne ($after-join ',')){$failures+=('Repeated selection grows type metadata: '+($before-join ',')+' -> '+($after-join ','))}
$result=@{passed=($failures.Count-eq 0);powerShellVersion=$PSVersionTable.PSVersion.ToString();functionalCases=$rows;iterations=1000;typeCountsBefore=$before;typeCountsAfter=$after;failures=$failures}
if($ResultFile){[IO.File]::WriteAllText($ResultFile,($result|ConvertTo-Json -Depth 7),[Text.UTF8Encoding]::new($false))}
if($failures.Count){throw ($failures-join [Environment]::NewLine)}
Write-Output 'PASS: five quota selection cases; original values and cached type metadata unchanged after 1000 selections'
