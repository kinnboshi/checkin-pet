# 打卡小猫桌面版 · 对话模块无界面测试
# 用法：powershell -File tools\pet-chat-test.ps1 [-Live]
param([switch]$Live)

$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSCommandPath) '..\desktop-pet\pet-core.ps1')
. (Join-Path (Split-Path -Parent $PSCommandPath) '..\desktop-pet\pet-chat.ps1')

$script:failures = 0
$script:checks = 0
function Check {
  param([string]$Name, [bool]$Condition, [string]$Detail = '')
  $script:checks += 1
  if ($Condition) { return }
  $script:failures += 1
  Write-Output ("FAIL {0} {1}" -f $Name, $Detail)
}
function Equal {
  param([string]$Name, $Actual, $Expected)
  Check $Name ($Actual -eq $Expected) ("actual=" + $Actual + " expected=" + $Expected)
}

$dir = Join-Path $env:TEMP ('pet-chat-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $dir -Force | Out-Null

try {
  # ---------------------------------------------------------------- 配置
  $cfg = Get-PetChatDefaultConfig
  Equal '默认模型' $cfg.model 'deepseek-flash'
  Equal '默认接口' $cfg.baseUrl 'https://api.deepseek.com'
  Equal '默认截图宽度' $cfg.capture.maxWidth 1280
  Equal '默认看屏幕关闭' $cfg.seeScreen $false

  $cfgPath = Join-Path $dir 'chat.json'
  $cfg.baseUrl = 'https://example.com/v1'
  $cfg.model = 'test-model'
  $cfg.maxTokens = 9999
  $cfg.timeoutSeconds = 3
  $cfg.historyMessages = 99
  $cfg.capture.target = 'cursor'
  $cfg.capture.maxWidth = 5000
  $cfg.seeScreen = $true
  Save-PetChatConfig -Config $cfg -Path $cfgPath
  Check '配置写出来了' (Test-Path -LiteralPath $cfgPath)
  $loaded = Read-PetChatConfig -Path $cfgPath
  Equal '配置模型回读' $loaded.model 'test-model'
  Equal 'max_tokens 被夹紧' $loaded.maxTokens 2048
  Equal '超时被夹紧' $loaded.timeoutSeconds 10
  Equal '历史条数被夹紧' $loaded.historyMessages 40
  Equal '截图宽度被夹紧' $loaded.capture.maxWidth 2560
  Equal '截图目标回读' $loaded.capture.target 'cursor'
  Equal '看屏幕开关回读' $loaded.seeScreen $true
  $missing = Read-PetChatConfig -Path (Join-Path $dir 'missing.json')
  Equal '缺失配置回到默认' $missing.model 'deepseek-flash'

  # ---------------------------------------------------------------- 接口地址
  Equal '默认地址' (Get-PetChatEndpoint 'https://api.deepseek.com') 'https://api.deepseek.com/chat/completions'
  Equal '带 v1 的地址' (Get-PetChatEndpoint 'https://api.openai.com/v1/') 'https://api.openai.com/v1/chat/completions'
  Equal '完整地址不重复' (Get-PetChatEndpoint 'https://x.test/chat/completions') 'https://x.test/chat/completions'
  Check '识别 DeepSeek 地址' (Test-PetChatDeepSeekEndpoint 'https://api.deepseek.com/chat/completions')
  Check '识别非 DeepSeek 地址' (-not (Test-PetChatDeepSeekEndpoint 'https://api.openai.com/v1/chat/completions'))

  # ---------------------------------------------------------------- 密钥
  $credPath = Join-Path $dir 'credentials.yaml'
  $fakeKey = 'sk-' + ('a' * 32)
  $credText = "version: 1`nrefs:`n  DEEPSEEK_API_KEY: $fakeKey`n"
  [System.IO.File]::WriteAllText($credPath, $credText, (New-Object System.Text.UTF8Encoding($false)))
  $keyCfg = Get-PetChatDefaultConfig
  $keyInfo = Get-PetChatKey -Config $keyCfg -DshCredentialsPath $credPath
  Equal 'DSH 密钥来源' $keyInfo.Source 'dsh'
  Check 'DSH 密钥读到了' ($keyInfo.Key.StartsWith('sk-'))
  $fakeCfg = Get-PetChatDefaultConfig
  $fakeCfg.baseUrl = 'https://deepseek.evil.example'
  $fakeInfo = Get-PetChatKey -Config $fakeCfg -DshCredentialsPath $credPath
  Equal '仿冒域名不给 DSH 密钥' $fakeInfo.Source ''
  $keyCfg.apiKey = 'sk-' + ('b' * 32)
  $keyInfo = Get-PetChatKey -Config $keyCfg -DshCredentialsPath $credPath
  Equal '配置里的 Key 优先' $keyInfo.Source 'config'
  $keyCfg.apiKey = ''
  $keyCfg.useDshKey = $false
  $keyInfo = Get-PetChatKey -Config $keyCfg -DshCredentialsPath $credPath
  Equal '关掉 DSH 后没有 Key' $keyInfo.Source ''
  $env:PETCHAT_TEST_KEY = 'sk-env-123456789012345678901234567890'
  $envCfg = Get-PetChatDefaultConfig
  $envCfg.apiKeyEnv = 'PETCHAT_TEST_KEY'
  $envCfg.useDshKey = $false
  $envInfo = Get-PetChatKey -Config $envCfg -DshCredentialsPath $credPath
  Equal '环境变量来源' $envInfo.Source 'env:PETCHAT_TEST_KEY'
  Equal '环境变量 Key' $envInfo.Key 'sk-env-123456789012345678901234567890'
  Remove-Item Env:PETCHAT_TEST_KEY -ErrorAction SilentlyContinue
  Equal 'Key 来源文字' (Get-PetChatKeyLabel $keyCfg) '还没有 Key'
  Check 'DeepSeek 地址需要 Key' (Test-PetChatNeedsKey (Get-PetChatDefaultConfig))
  $customCfg = Get-PetChatDefaultConfig
  $customCfg.baseUrl = 'http://127.0.0.1:11434/v1'
  $customCfg.apiKey = ''
  Check '自定义接口可以不带 Key' (-not (Test-PetChatNeedsKey $customCfg))
  Equal '自定义接口 Key 说明' (Get-PetChatKeyLabel $customCfg) '自定义接口（可以不带 Key）'
  $oldDeepKey = [Environment]::GetEnvironmentVariable('DEEPSEEK_API_KEY', 'Process')
  [Environment]::SetEnvironmentVariable('DEEPSEEK_API_KEY', 'sk-deepseek-env-123456789012345678901234', 'Process')
  $leakCfg = Get-PetChatDefaultConfig
  $leakCfg.baseUrl = 'http://127.0.0.1:11434/v1'
  $leakInfo = Get-PetChatKey $leakCfg
  Equal 'DeepSeek 环境变量不发到自定义接口' $leakInfo.Source ''
  if ([string]::IsNullOrWhiteSpace($oldDeepKey)) {
    [Environment]::SetEnvironmentVariable('DEEPSEEK_API_KEY', $null, 'Process')
  } else {
    [Environment]::SetEnvironmentVariable('DEEPSEEK_API_KEY', $oldDeepKey, 'Process')
  }

  # ---------------------------------------------------------------- 上下文
  $state = Read-PetState -Path (Join-Path $dir 'chat-state.json')
  $state.cat.name = '豆豆'
  $state.cat.points = 7
  $history = New-Object System.Collections.ArrayList
  for ($index = 1; $index -le 20; $index += 1) {
    $role = if ($index % 2 -eq 0) { 'user' } else { 'assistant' }
    [void]$history.Add(@{ role = $role; content = ('旧消息' + $index); at = $index })
  }
  $limitCfg = Get-PetChatDefaultConfig
  $limitCfg.historyMessages = 4
  $msgs = @(New-PetChatMessages -Config $limitCfg -History $history -Text '新问题' -State $state)
  Equal 'system + 4 条历史 + 当前问题' $msgs.Count 6
  Check '提示词里有名字' ($msgs[0].content.Contains('豆豆'))
  Check '提示词里有今日进度' ($msgs[0].content.Contains('今天的打卡'))
  Check '提示词里有等级称号' ($msgs[0].content.Contains('Lv.'))
  Check '提示词里有没打的条目' ($msgs[0].content.Contains('阅读 20 分钟'))
  Equal '最后一条是当前问题' $msgs[$msgs.Count - 1].content '新问题'
  Equal '历史截断取最后 4 条' $msgs[1].content '旧消息17'
  $imgMsgs = @(New-PetChatMessages -Config $limitCfg -History @() -Text '看看屏幕' -ImageBase64 'QUJD' -State $state)
  $imageContent = @($imgMsgs[$imgMsgs.Count - 1].content)
  Equal '图片消息两段' $imageContent.Count 2
  Equal '图片类型' $imageContent[1].type 'image_url'
  Check '图片是 data URL' ($imageContent[1].image_url.url.StartsWith('data:image/jpeg;base64,'))
  Check '图片消息带截图说明' ($imageContent[0].text.Contains('截图'))

  $longReply = Limit-PetChatReply ('喵' * 100)
  Check '回复不超过 45 字' ($longReply.Length -le 45) ("len=" + $longReply.Length)
  Check '长回复以省略号收尾' ($longReply.EndsWith('…'))
  Equal '短回复原样保留' (Limit-PetChatReply '喵，好呀') '喵，好呀'
  Equal '空回复兜底' (Limit-PetChatReply '') '喵？'
  Check '屏幕意图：屏幕' (Test-PetChatScreenIntent '帮我看看屏幕上是什么')
  Check '屏幕意图：视频' (Test-PetChatScreenIntent '这个视频在讲啥')
  Check '屏幕意图：普通聊天' (-not (Test-PetChatScreenIntent '今天吃什么'))

  $fakeSecret = ('e' * 16)
  $fakeBearer = 'Bearer ' + ('f' * 18)
  $redacted = Protect-PetChatSecret ('oops sk-' + $fakeSecret + ' ' + $fakeBearer + ' api_key=zzzzzzzzzz')
  Check '日志隐藏 sk- Key' (-not $redacted.Contains($fakeSecret))
  Check '日志保留打码标记' ($redacted.Contains('sk-****'))
  Check '日志隐藏 Bearer' (-not $redacted.Contains('f' * 18))
  Check '日志隐藏 api_key' (-not $redacted.Contains('zzzzzzzzzz'))
  Equal '截图范围文字：全部' (Get-PetChatCaptureLabel (Get-PetChatDefaultConfig)) '所有屏幕'
  $primaryCfg = Get-PetChatDefaultConfig
  $primaryCfg.capture.target = 'primary'
  Equal '截图范围文字：主屏' (Get-PetChatCaptureLabel $primaryCfg) '主屏幕'
  $cursorCfg = Get-PetChatDefaultConfig
  $cursorCfg.capture.target = 'cursor'
  Equal '截图范围文字：鼠标屏' (Get-PetChatCaptureLabel $cursorCfg) '鼠标所在屏幕'

  $oldLogPath = $script:PetChatConfigPathDefault
  $script:PetChatConfigPathDefault = Join-Path $dir 'logs\chat.json'
  Write-PetChatLog ('failed with sk-' + $fakeSecret + ' and ' + $fakeBearer)
  $logText = Get-Content -LiteralPath (Join-Path $dir 'logs\error.log') -Raw -Encoding UTF8
  Check 'error.log 里没有 Key' (-not $logText.Contains($fakeSecret))
  Check 'error.log 里有打码' ($logText.Contains('sk-****'))
  $script:PetChatConfigPathDefault = $oldLogPath

  # ---------------------------------------------------------------- 应用搜索
  Equal '应用名归一化' (ConvertTo-PetChatAppKey '微信（快捷方式）') '微信'
  Equal '查询去掉打开' (Get-PetChatAppQuery '帮我打开微信') '微信'
  Equal '查询去掉软件' (Get-PetChatAppQuery '启动一下微信软件') '微信'
  $appsDir = Join-Path $dir 'Desktop'
  New-Item -ItemType Directory -Path $appsDir -Force | Out-Null
  foreach ($name in @('微信', '微信开发者工具', '记事本', '工具甲', '工具乙')) {
    Set-Content -LiteralPath (Join-Path $appsDir ($name + '.lnk')) -Value '' -Encoding ASCII
  }
  $roots = @(@{ Path = $appsDir; Label = '测试桌面' })
  $found = Find-PetChatApp -Query '打开微信' -Roots $roots -SkipStartApps
  Check '找到微信' $found.Ok
  Equal '微信名称' $found.Target.Name '微信'
  $foundLong = Find-PetChatApp -Query '打开微信开发者工具' -Roots $roots -SkipStartApps
  Equal '找到更长的名字' $foundLong.Target.Name '微信开发者工具'
  $ambiguous = Find-PetChatApp -Query '工具' -Roots $roots -SkipStartApps
  Check '多个匹配时不乱开' (-not $ambiguous.Ok)
  Check '给出候选' (@($ambiguous.Candidates).Count -ge 2)
  $missingApp = Find-PetChatApp -Query '不存在的软件' -Roots $roots -SkipStartApps
  Check '找不到时返回失败' (-not $missingApp.Ok)

  # ---------------------------------------------------------------- 工具
  Equal '工具数量' (@(Get-PetChatToolDefs).Count) 7
  $toolNames = @(Get-PetChatToolDefs | ForEach-Object { $_.function.name })
  Check '有打卡工具' ($toolNames -contains 'checkin') ''
  Check '有查进度工具' ($toolNames -contains 'get_progress') ''
  Check '有加目标工具' ($toolNames -contains 'add_goal') ''
  $addGoalDef = @(Get-PetChatToolDefs | Where-Object { $_.function.name -eq 'add_goal' })[0]
  Check '加目标只接受周/月' (@($addGoalDef.function.parameters.properties.kind.enum) -join ',' -eq 'weekly,monthly') ''
  $badUrl = Invoke-PetChatTool -Name 'open_url' -Arguments '{"url":"ftp://example.com/x"}' | ConvertFrom-Json
  Equal '拒绝非 http 网址' $badUrl.ok $false
  $unknownTool = Invoke-PetChatTool -Name 'no_such_tool' -Arguments '{}' | ConvertFrom-Json
  Equal '未知工具被拒绝' $unknownTool.ok $false
  $badPath = Invoke-PetChatTool -Name 'open_path' -Arguments (@{ path = (Join-Path $dir 'nope') } | ConvertTo-Json -Compress) | ConvertFrom-Json
  Equal '不存在的路径被拒绝' $badPath.ok $false
  $fakeExe = Join-Path $dir 'fake.exe'
  Set-Content -LiteralPath $fakeExe -Value '' -Encoding ASCII
  $blockedPath = Invoke-PetChatTool -Name 'open_path' -Arguments (@{ path = $fakeExe } | ConvertTo-Json -Compress) | ConvertFrom-Json
  Equal 'exe 路径不被直接运行' $blockedPath.ok $false

  # 造一个假快捷方式，验证“打开软件”不会真开用户程序
  $toolMarker = Join-Path $dir 'tool-marker.txt'
  $toolVbs = Join-Path $dir 'pet-tool-test.vbs'
  $vbsText = 'CreateObject("Scripting.FileSystemObject").CreateTextFile("' + $toolMarker + '", True).WriteLine "opened"'
  Set-Content -LiteralPath $toolVbs -Value $vbsText -Encoding ASCII
  $toolLnk = Join-Path $dir 'PetChatToolProbe.lnk'
  $shell = New-Object -ComObject WScript.Shell
  $shortcut = $shell.CreateShortcut($toolLnk)
  $shortcut.TargetPath = 'wscript.exe'
  $shortcut.Arguments = '"' + $toolVbs + '"'
  $shortcut.Save()
  $script:PetChatAppIndex = @(@{ Name = 'PetChatToolProbe'; Key = 'petchattoolprobe'; Kind = 'shortcut'; Path = $toolLnk; Source = '测试' })
  $toolResult = Invoke-PetChatTool -Name 'open_app' -Arguments '{"query":"PetChatToolProbe"}' | ConvertFrom-Json
  Check '工具报告已打开' $toolResult.ok
  Start-Sleep -Milliseconds 1200
  Check '假程序真的被启动了' (Test-Path -LiteralPath $toolMarker)
  $script:PetChatAppIndex = $null

  # ---------------------------------------------------------------- 历史
  $historyPath = Join-Path $dir 'history.json'
  $script:PetChatHistory = @(
    @{ role = 'user'; content = '你好，小猫'; at = 1 },
    @{ role = 'assistant'; content = '喵！'; at = 2 }
  )
  Save-PetChatHistory -Path $historyPath
  $readHistory = @(Read-PetChatHistory -Path $historyPath)
  Equal '历史条数' $readHistory.Count 2
  Equal '中文历史回读' $readHistory[0].content '你好，小猫'
  Equal '助手历史回读' $readHistory[1].content '喵！'

  # ---------------------------------------------------------------- 截图
  $shot = Capture-PetChatScreen -Config (Get-PetChatDefaultConfig) -Window $null
  Check '截图有数据' ($shot.Bytes -gt 10000) ("bytes=" + $shot.Bytes)
  Check '截图宽度受限' ($shot.Width -le 1280) ("w=" + $shot.Width)
  $shotBytes = [Convert]::FromBase64String($shot.Base64)
  Check '截图是 JPEG' ($shotBytes[0] -eq 0xFF -and $shotBytes[1] -eq 0xD8)

  # ---------------------------------------------------------------- 真接口（可选）
  if ($Live) {
    $liveCfg = Get-PetChatDefaultConfig
    $keyInfo = Get-PetChatKey $liveCfg
    if ([string]::IsNullOrWhiteSpace([string]$keyInfo.Key)) {
      Write-Output 'SKIP live（没有可用的 API Key）'
    } else {
      $liveState = @{ cat = @{ name = '小黑'; points = 0 } }
      $liveMsgs = @(New-PetChatMessages -Config $liveCfg -History @() -Text '用一句话夸夸我' -State $liveState)
      $liveReply = Invoke-PetChatCompletion -Config $liveCfg -Messages $liveMsgs -TimeoutSeconds 30
      Check '真接口返回内容' (-not [string]::IsNullOrWhiteSpace($liveReply.Content))
      Check '真接口响应很快' ($liveReply.LatencyMs -lt 20000) ("ms=" + $liveReply.LatencyMs)
      $visionMsgs = @(New-PetChatMessages -Config $liveCfg -History @() -Text '看看屏幕上是什么，一句话' -ImageBase64 $shot.Base64 -State $liveState)
      $visionReply = Invoke-PetChatCompletion -Config $liveCfg -Messages $visionMsgs -TimeoutSeconds 45
      Check '图片接口返回内容' (-not [string]::IsNullOrWhiteSpace($visionReply.Content))
      $toolMsgs = @(
        @{ role = 'system'; content = '你是桌宠，可以调用工具。' },
        @{ role = 'user'; content = '帮我打开微信' }
      )
      $toolReply = Invoke-PetChatCompletion -Config $liveCfg -Messages $toolMsgs -OfferTools -TimeoutSeconds 30
      Check '接口返回工具调用' ($null -ne $toolReply.ToolCalls)
      if ($null -ne $toolReply.ToolCalls) {
        Equal '工具名是 open_app' $toolReply.ToolCalls[0].function.name 'open_app'
      }
    }
  }
} finally {
  Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
}

$summary = "checks=$($script:checks) failures=$($script:failures)"
Write-Output $summary
if ($script:failures -gt 0) { exit 1 }
exit 0
