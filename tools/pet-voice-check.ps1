$ErrorActionPreference = 'Stop'
$path = Join-Path (Split-Path -Parent $PSCommandPath) '..\desktop-pet\pet-app.ps1'
$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) { throw "parse errors: $($parseErrors[0].Message)" }

$wanted = @('Get-PetVoicePacks', 'Initialize-PetVoice', 'Initialize-PetVoiceClips', 'Play-PetVoiceClip', 'Stop-PetVoice', 'Invoke-PetVoice')
$pieces = New-Object System.Collections.ArrayList
foreach ($node in $ast.FindAll({ param($n) $true }, $true)) {
  if ($node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $wanted -contains $node.Name) {
    [void]$pieces.Add($node.Extent.Text)
  }
  if ($node -is [System.Management.Automation.Language.AssignmentStatementAst]) {
    $left = $node.Left.Extent.Text
    if ($left -eq '$script:VoiceWorkerScript' -or $left -eq '$script:VoicePitch' -or $left -eq '$script:VoiceRate') {
      [void]$pieces.Add($node.Extent.Text)
    }
  }
}
"extracted pieces: $($pieces.Count)"
$scriptText = $pieces -join "`n`n"
$block = [scriptblock]::Create($scriptText)

# 这些脚本变量在桌宠里是 $script: 作用域，这里用同样的方式初始化
. $block

$script:VoiceQueue = $null
$script:VoiceStatus = $null
$script:VoiceWorker = $null
$script:VoiceHandle = $null
$script:VoiceReady = $false
$script:VoiceSource = 'none'
$script:VoiceClips = @{}
$script:VoiceClipVoice = ''
$script:VoicePlayer = $null
$script:VoicePacks = @()
$script:VoicePack = 'system'
$script:VoiceClipLabel = ''
$script:VoiceClipDir = 'X:\no-such-voice-dir'

# 这个脚本放在 tools 下，$PSScriptRoot 指向 tools，正好跳过 desktop-pet\voice，
# 因此下面验证的是「配音包缺失时」的实时合成兜底路径。
$sw = [Diagnostics.Stopwatch]::StartNew()
$ok = Initialize-PetVoice
"init=$ok ms=$($sw.ElapsedMilliseconds) source=$($script:VoiceSource) engine=$($script:VoiceStatus.engine) voice=$($script:VoiceStatus.voice)"
if (-not $ok) { throw 'voice init failed' }

$sw.Restart()
Invoke-PetVoice '喵…摸摸头嘛'
while ($script:VoiceStatus.spoken -lt 1 -and $sw.ElapsedMilliseconds -lt 15000) { Start-Sleep -Milliseconds 50 }
"spoken=$($script:VoiceStatus.spoken) after=$($sw.ElapsedMilliseconds)ms last=$($script:VoiceStatus.last) err=$($script:VoiceStatus.error)"

# 连发两句：第二句应该被丢掉，不排队
Invoke-PetVoice '抱一下下，就一下下'
Invoke-PetVoice '今天也最喜欢你了'
Start-Sleep -Milliseconds 300
"queue count during speak: $($script:VoiceQueue.Count)"

$sw.Restart()
while ($script:VoiceStatus.spoken -lt 2 -and $sw.ElapsedMilliseconds -lt 20000) { Start-Sleep -Milliseconds 100 }
"second spoken=$($script:VoiceStatus.spoken) err=$($script:VoiceStatus.error)"

Stop-PetVoice
"after stop: ready=$($script:VoiceReady) worker=$($null -ne $script:VoiceWorker)"
