# 打卡小猫 · 对话模块
# 由 pet-app.ps1 点源使用：输入栏、单个气泡回复、思考云、API、工具、看屏幕。
# 配置在 %APPDATA%\CheckinPet\chat.json，最近的对话在 chat-history.json。
# 这个文件不启动窗口，可以单独在无界面测试里点源。

Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
Add-Type -AssemblyName System.Drawing -ErrorAction Stop
Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop

$script:PetChatConfigPathDefault = Join-Path (Join-Path $env:APPDATA 'CheckinPet') 'chat.json'
$script:PetChatHistoryPathDefault = Join-Path (Join-Path $env:APPDATA 'CheckinPet') 'chat-history.json'
$script:PetChatDshCredentialsDefault = Join-Path $env:USERPROFILE '.dsh\.credentials.yaml'
$script:PetChatReplyLimit = 44
$script:PetChatToolRoundsMax = 2

# 界面节点（Initialize-PetChat 里从窗口里取）
$script:ChatBar = $null
$script:ChatInput = $null
$script:ChatPlaceholder = $null
$script:ChatSendButton = $null
$script:ChatEyeButton = $null
$script:ChatEyePath = $null
$script:ChatEyePupil = $null
$script:ChatThinkingHint = $null
$script:ChatThinkDot1 = $null
$script:ChatThinkDot2 = $null
$script:ChatThinkDot3 = $null
$script:ChatThinkBob = $null
$script:PetChatMenuScreen = $null
$script:PetChatSettingsDialog = $null
$script:PetChatSettingsSaveButton = $null

# 状态
$script:PetChatConfig = $null
$script:PetChatHistory = @()
$script:PetChatSeeScreen = $false
$script:PetChatBusy = $false
$script:PetChatApiMessages = @()
$script:PetChatRounds = 0
$script:PetChatHttpClient = $null
$script:PetChatTask = $null
$script:PetChatCts = $null
$script:PetChatPollTimer = $null
$script:PetChatStopwatch = $null
$script:PetChatRequestTimeoutMs = 45000
$script:PetChatTimedOut = $false
$script:PetChatThinkTimer = $null
$script:PetChatThinkFrame = 0
$script:PetChatThinkBobAnim = $null
$script:PetChatAppIndex = $null
$script:PetChatLastReply = ''
$script:PetChatLastError = ''
$script:PetChatPendingUser = ''
$script:ChatBubble = $null
$script:ChatBubbleTimer = $null
$script:PetChatClosing = $false

# ---------------------------------------------------------------- 配置

function Get-PetChatDefaultConfig {
  return @{
    version = 1
    baseUrl = 'https://api.deepseek.com'
    model = 'deepseek-flash'
    apiKey = ''
    apiKeyEnv = 'DEEPSEEK_API_KEY'
    useDshKey = $true
    maxTokens = 300
    timeoutSeconds = 45
    historyMessages = 12
    seeScreen = $false
    capture = @{
      target = 'all'
      maxWidth = 1280
      quality = 72
      hidePet = $true
    }
    persona = ''
  }
}

function Get-PetChatValue {
  param($Object, [string]$Name, $Default = $null)
  if ($null -eq $Object) { return $Default }
  if ($Object -is [System.Collections.IDictionary]) {
    if ($Object.Contains($Name)) { return $Object[$Name] }
    return $Default
  }
  $property = $Object.PSObject.Properties[$Name]
  if ($null -eq $property) { return $Default }
  return $property.Value
}

function Read-PetChatConfig {
  param([string]$Path = '')
  if ([string]::IsNullOrWhiteSpace($Path)) { $Path = $script:PetChatConfigPathDefault }
  $config = Get-PetChatDefaultConfig
  if (-not (Test-Path -LiteralPath $Path)) { return $config }
  try {
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
  } catch {
    return $config
  }
  foreach ($field in @('baseUrl', 'model', 'apiKey', 'apiKeyEnv', 'persona')) {
    $value = Get-PetChatValue $raw $field $null
    if ($null -ne $value) { $config[$field] = [string]$value }
  }
  foreach ($field in @('useDshKey', 'seeScreen')) {
    $value = Get-PetChatValue $raw $field $null
    if ($null -ne $value) { $config[$field] = [bool]$value }
  }
  foreach ($field in @('maxTokens', 'timeoutSeconds', 'historyMessages')) {
    $value = Get-PetChatValue $raw $field $null
    if ($null -ne $value) { $config[$field] = [int]$value }
  }
  $capture = Get-PetChatValue $raw 'capture' $null
  if ($null -ne $capture) {
    $target = [string](Get-PetChatValue $capture 'target' $config.capture.target)
    if (@('all', 'primary', 'cursor') -contains $target) { $config.capture.target = $target }
    $config.capture.maxWidth = [int](Get-PetChatValue $capture 'maxWidth' $config.capture.maxWidth)
    $config.capture.quality = [int](Get-PetChatValue $capture 'quality' $config.capture.quality)
    $hide = Get-PetChatValue $capture 'hidePet' $null
    if ($null -ne $hide) { $config.capture.hidePet = [bool]$hide }
  }
  if ([string]::IsNullOrWhiteSpace($config.baseUrl)) { $config.baseUrl = 'https://api.deepseek.com' }
  if ([string]::IsNullOrWhiteSpace($config.model)) { $config.model = 'deepseek-flash' }
  if ([string]::IsNullOrWhiteSpace($config.apiKeyEnv)) { $config.apiKeyEnv = 'DEEPSEEK_API_KEY' }
  $config.maxTokens = [math]::Max(32, [math]::Min(2048, [int]$config.maxTokens))
  $config.timeoutSeconds = [math]::Max(10, [math]::Min(120, [int]$config.timeoutSeconds))
  $config.historyMessages = [math]::Max(0, [math]::Min(40, [int]$config.historyMessages))
  $config.capture.maxWidth = [math]::Max(480, [math]::Min(2560, [int]$config.capture.maxWidth))
  $config.capture.quality = [math]::Max(35, [math]::Min(95, [int]$config.capture.quality))
  return $config
}

function Save-PetChatConfig {
  param($Config, [string]$Path = '')
  if ($null -eq $Config) { return }
  if ([string]::IsNullOrWhiteSpace($Path)) { $Path = $script:PetChatConfigPathDefault }
  $json = $Config | ConvertTo-Json -Depth 8
  $dir = Split-Path -Parent $Path
  if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-PetChatEndpoint {
  param([string]$BaseUrl)
  $url = ([string]$BaseUrl).Trim()
  if ([string]::IsNullOrWhiteSpace($url)) { $url = 'https://api.deepseek.com' }
  $url = $url.TrimEnd('/')
  if ($url -match '(?i)/chat/completions$') { return $url }
  return $url + '/chat/completions'
}

function Test-PetChatDeepSeekEndpoint {
  param([string]$Endpoint)
  try {
    $uri = [System.Uri]$Endpoint
    return ($uri.Host -match '(?i)(^|\.)deepseek\.com$')
  } catch {
    return $false
  }
}

# 密钥来源：chat.json → 环境变量 → 本机 DSH 登录（仅 DeepSeek 地址）。
function Get-PetChatKey {
  param($Config, [string]$DshCredentialsPath = '')
  if ($null -eq $Config) { return @{ Key = ''; Source = '' } }
  $key = [string](Get-PetChatValue $Config 'apiKey' '')
  if (-not [string]::IsNullOrWhiteSpace($key)) { return @{ Key = $key.Trim(); Source = 'config' } }
  $baseUrl = [string](Get-PetChatValue $Config 'baseUrl' '')
  $isDeepSeek = $false
  try { $isDeepSeek = Test-PetChatDeepSeekEndpoint (Get-PetChatEndpoint $baseUrl) } catch { }
  $envName = [string](Get-PetChatValue $Config 'apiKeyEnv' 'DEEPSEEK_API_KEY')
  if (-not [string]::IsNullOrWhiteSpace($envName)) {
    $envKey = [Environment]::GetEnvironmentVariable($envName)
    if (-not [string]::IsNullOrWhiteSpace($envKey)) {
      # 默认的 DEEPSEEK_API_KEY 只给 DeepSeek 用；自定义接口请写 apiKey 或改用别的环境变量名
      if ($envName -ne 'DEEPSEEK_API_KEY' -or $isDeepSeek) {
        return @{ Key = $envKey.Trim(); Source = ('env:' + $envName) }
      }
    }
  }
  if (-not [bool](Get-PetChatValue $Config 'useDshKey' $true)) { return @{ Key = ''; Source = '' } }
  if (-not $isDeepSeek) { return @{ Key = ''; Source = '' } }
  if ([string]::IsNullOrWhiteSpace($DshCredentialsPath)) { $DshCredentialsPath = $script:PetChatDshCredentialsDefault }
  if (-not (Test-Path -LiteralPath $DshCredentialsPath)) { return @{ Key = ''; Source = '' } }
  try {
    $text = Get-Content -LiteralPath $DshCredentialsPath -Raw -Encoding UTF8
    $match = [regex]::Match($text, '(?m)^\s*DEEPSEEK_API_KEY\s*:\s*(.+?)\s*$')
    if ($match.Success) {
      $value = $match.Groups[1].Value.Trim().Trim([char[]]@('"', "'"))
      if ($value.StartsWith('sk-') -and $value.Length -ge 20) { return @{ Key = $value; Source = 'dsh' } }
    }
  } catch { }
  return @{ Key = ''; Source = '' }
}

function Get-PetChatKeyLabel {
  param($Config)
  $info = Get-PetChatKey $Config
  if (-not [string]::IsNullOrWhiteSpace([string]$info.Key)) {
    switch -Wildcard ($info.Source) {
      'config' { return '已保存的 Key' }
      'env:*' { return '环境变量 ' + $info.Source.Substring(4) }
      'dsh' { return '本机 DSH 登录' }
      default { return '已配置 Key' }
    }
  }
  if (-not (Test-PetChatNeedsKey $Config)) { return '自定义接口（可以不带 Key）' }
  return '还没有 Key'
}

# DeepSeek 地址必须有 Key；自定义/本地接口允许不带 Key，由接口自己决定。
function Test-PetChatNeedsKey {
  param($Config)
  if ($null -eq $Config) { return $true }
  $endpoint = Get-PetChatEndpoint ([string](Get-PetChatValue $Config 'baseUrl' 'https://api.deepseek.com'))
  return (Test-PetChatDeepSeekEndpoint $endpoint)
}

# ---------------------------------------------------------------- 对话上下文

function Get-PetChatSystemPrompt {
  param($Config, $State)
  $name = '小黑'
  $cat = Get-PetChatValue $State 'cat' $null
  $catName = Get-PetChatValue $cat 'name' ''
  if (-not [string]::IsNullOrWhiteSpace([string]$catName)) { $name = [string]$catName }
  $points = Get-PetChatValue $cat 'points' 0
  $clock = (Get-Date).ToString('yyyy年M月d日 HH:mm')
  $screenLine = '这一轮没有屏幕截图。'
  if ($script:PetChatSeeScreen) { $screenLine = '你正开着“看屏幕”，这一轮会附上用户当前的屏幕截图。' }

  # 让猫真的知道今天发生了什么，而不是只有名字和积分
  $now = Get-PetNow
  $progress = Get-PetTodayProgress $State $now
  $streak = Get-PetStreak $State $now
  $care = Get-PetCare $State $now
  $level = Get-PetLevel $State
  $levelTitle = Get-PetLevelTitle $State
  $gap = Get-PetGapDays $State $now
  $weeklyItems = @(Get-PetPeriodGoalItems $State 'weekly')
  $monthlyItems = @(Get-PetPeriodGoalItems $State 'monthly')
  $weeklyDone = 0
  foreach ($goalItem in $weeklyItems) { if ([bool]$goalItem.done) { $weeklyDone += 1 } }
  $monthlyDone = 0
  foreach ($goalItem in $monthlyItems) { if ([bool]$goalItem.done) { $monthlyDone += 1 } }
  $moodText = '现在不饿也不脏。'
  if ($care.smelly) { $moodText = '身上有点味道，想洗澡。' }
  elseif ($care.hungry) { $moodText = '肚子饿了，想吃东西。' }

  $todayRecords = @{}
  if ($State.ContainsKey('checkins') -and $State.checkins.ContainsKey((Get-PetDateKey $now))) {
    $todayRecords = $State.checkins[(Get-PetDateKey $now)]
  }
  $missing = @()
  foreach ($section in $State.sections) {
    foreach ($item in $section.items) {
      if (-not $todayRecords.ContainsKey($item.id)) { $missing += [string]$item.title }
    }
  }
  $missingText = '今天清单已经全部打完了。'
  if ($missing.Count -gt 0) { $missingText = '今天还没打的条目：' + (($missing | Select-Object -First 6) -join '、') }

  $diaryText = ''
  $latestDiary = Get-PetLatestDiary $State
  if ($null -ne $latestDiary) {
    $flat = ([string]$latestDiary.text -replace "`r?`n", ' ')
    if ($flat.Length -gt 50) { $flat = $flat.Substring(0, 50) + '…' }
    $diaryText = "你最近一篇日记（$($latestDiary.key)）：$flat"
  }
  $gapText = ''
  if ($gap -ge 2) { $gapText = "用户已经 $gap 天没来了，别责怪，先让他今天勾一条就好。" }

  $prompt = @"
你叫$name，是住在用户桌面右下角的一只黑猫桌宠，现在 Lv.$level（$levelTitle），有 $points 积分。今天是 $clock。
今天的打卡：$($progress.done)/$($progress.total) 条，连续打卡 $streak 天。$moodText
$missingText
本周目标 $($weeklyItems.Count) 条（完成 $weeklyDone 条）；本月目标 $($monthlyItems.Count) 条（完成 $monthlyDone 条）。
$diaryText
$gapText
说话要求：非常短，像桌宠一样口语化，最多两句、总共不超过 $($script:PetChatReplyLimit) 个汉字；不要用列表、标题、Markdown、代码块或成串的表情符号，可以偶尔说“喵”。
你能看到随消息附上的屏幕截图：结合画面回答用户，只说你确实看见的内容，看不清就直说，不要编造。截图里右下角那只猫是你自己，忽略它。
$screenLine
你可以使用工具：打开电脑上的软件、打开网址、打开文件或文件夹、控制播放/暂停/上一首/下一首/静音；也可以替用户打卡（checkin，item 是条目名）、查今天的进度（get_progress）、加一条周/月目标（add_goal，kind 是 weekly 或 monthly）。用户说“英语单词打完了”“今天还差什么”“这周想读完一本书”时就调用工具，不要假装做过；找不到条目就把候选告诉他。不要打开与请求无关的东西，也不要做删除、安装、关机这类危险操作。
如果用户让你看屏幕但这一轮没有截图，就提醒他点一下输入框右边的眼睛按钮。
用户只是闲聊时，就自然、简短地回应，不要主动提工具或截图。
"@
  $persona = [string](Get-PetChatValue $Config 'persona' '')
  if (-not [string]::IsNullOrWhiteSpace($persona)) { $prompt = $prompt + "`n额外的性格设定：" + $persona.Trim() }
  return $prompt
}

function New-PetChatMessages {
  param($Config, $History, [string]$Text, [string]$ImageBase64 = '', $State)
  $messages = New-Object System.Collections.ArrayList
  [void]$messages.Add(@{ role = 'system'; content = (Get-PetChatSystemPrompt -Config $Config -State $State) })
  $max = [int](Get-PetChatValue $Config 'historyMessages' 12)
  $items = @($History)
  if ($max -gt 0 -and $items.Count -gt $max) {
    $items = @($items[($items.Count - $max)..($items.Count - 1)])
  } elseif ($max -eq 0) {
    $items = @()
  }
  foreach ($item in $items) {
    $role = [string](Get-PetChatValue $item 'role' '')
    $content = [string](Get-PetChatValue $item 'content' '')
    if (@('user', 'assistant') -notcontains $role) { continue }
    if ([string]::IsNullOrWhiteSpace($content)) { continue }
    [void]$messages.Add(@{ role = $role; content = $content })
  }
  if ([string]::IsNullOrWhiteSpace($ImageBase64)) {
    [void]$messages.Add(@{ role = 'user'; content = $Text })
  } else {
    $withNote = $Text + "`n（附上一张刚刚截下的屏幕截图，供你参考。）"
    [void]$messages.Add(@{
        role = 'user'
        content = @(
          @{ type = 'text'; text = $withNote },
          @{ type = 'image_url'; image_url = @{ url = ('data:image/jpeg;base64,' + $ImageBase64) } }
        )
      })
  }
  return $messages.ToArray()
}

function Test-PetChatScreenIntent {
  param([string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
  return ($Text -match '(屏幕|画面|视频|截图|镜头|影片|电影|直播|网课|桌面|看剧|动漫)')
}

function Limit-PetChatReply {
  param([string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return '喵？' }
  $clean = $Text -replace "`r", ' ' -replace "`n", ' '
  $clean = $clean -replace '```[\s\S]*?```', ' '
  $clean = $clean -replace '\*\*|__|`', ''
  $clean = $clean -replace '(?m)^\s*[-*+]\s+', ''
  $clean = $clean -replace '(?m)^\s*#+\s*', ''
  $clean = ($clean -replace '\s+', ' ').Trim()
  $clean = $clean.Trim([char[]]@('"', '“', '”', "'", '「', '」'))
  if ([string]::IsNullOrWhiteSpace($clean)) { return '喵？' }
  $limit = [int]$script:PetChatReplyLimit
  if ($clean.Length -le $limit) { return $clean }
  $cut = $limit
  $punct = '。！？!?～~，,、；;：:'
  for ($index = [math]::Min($clean.Length - 1, $limit); $index -ge 24; $index -= 1) {
    if ($punct.IndexOf($clean[$index]) -ge 0) {
      $cut = $index + 1
      break
    }
  }
  return ($clean.Substring(0, $cut).TrimEnd() + '…')
}

# ---------------------------------------------------------------- 对话历史

function Read-PetChatHistory {
  param([string]$Path = '')
  if ([string]::IsNullOrWhiteSpace($Path)) { $Path = $script:PetChatHistoryPathDefault }
  if (-not (Test-Path -LiteralPath $Path)) { return @() }
  try {
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
  } catch {
    return @()
  }
  $items = @()
  if ($raw -is [array]) {
    $items = @($raw)
  } else {
    $messages = Get-PetChatValue $raw 'messages' $null
    if ($null -ne $messages) { $items = @($messages) }
  }
  $out = New-Object System.Collections.ArrayList
  foreach ($item in $items) {
    $role = [string](Get-PetChatValue $item 'role' '')
    $content = [string](Get-PetChatValue $item 'content' '')
    if (@('user', 'assistant') -notcontains $role) { continue }
    if ([string]::IsNullOrWhiteSpace($content)) { continue }
    if ($content.Length -gt 500) { $content = $content.Substring(0, 500) }
    [void]$out.Add(@{ role = $role; content = $content; at = [long](Get-PetChatValue $item 'at' 0) })
  }
  $list = @($out.ToArray())
  if ($list.Count -gt 24) { $list = @($list[($list.Count - 24)..($list.Count - 1)]) }
  return $list
}

function Save-PetChatHistory {
  param([string]$Path = '')
  if ([string]::IsNullOrWhiteSpace($Path)) { $Path = $script:PetChatHistoryPathDefault }
  $data = @{ version = 1; messages = @($script:PetChatHistory) }
  $json = $data | ConvertTo-Json -Depth 6
  $dir = Split-Path -Parent $Path
  if (-not [string]::IsNullOrWhiteSpace($dir) -and -not (Test-Path -LiteralPath $dir)) {
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
  }
  [System.IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Add-PetChatHistory {
  param([string]$Role, [string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return }
  $item = @{ role = $Role; content = $Text; at = (Get-PetNow) }
  $script:PetChatHistory = @($script:PetChatHistory) + @($item)
  if ($script:PetChatHistory.Count -gt 24) {
    $script:PetChatHistory = @($script:PetChatHistory[($script:PetChatHistory.Count - 24)..($script:PetChatHistory.Count - 1)])
  }
  Save-PetChatHistory
}

function Clear-PetChatHistory {
  $script:PetChatHistory = @()
  try {
    if (Test-Path -LiteralPath $script:PetChatHistoryPathDefault) {
      Remove-Item -LiteralPath $script:PetChatHistoryPathDefault -Force
    }
  } catch { }
  Set-PetChatBubble '刚才聊的我都忘掉啦' 6
}

# ---------------------------------------------------------------- 请求体与 HTTP

function New-PetChatBody {
  param($Config, $Messages, [switch]$OfferTools)
  $body = @{
    model = [string](Get-PetChatValue $Config 'model' 'deepseek-flash')
    messages = @($Messages)
    max_tokens = [int](Get-PetChatValue $Config 'maxTokens' 300)
    temperature = 0.75
    stream = $false
  }
  $endpoint = Get-PetChatEndpoint ([string](Get-PetChatValue $Config 'baseUrl' 'https://api.deepseek.com'))
  if (Test-PetChatDeepSeekEndpoint $endpoint) {
    # 桌宠要快：把深度思考关掉，避免等十几秒。
    $body.thinking = @{ type = 'disabled' }
  }
  if ($OfferTools) {
    $body.tools = @(Get-PetChatToolDefs)
    $body.tool_choice = 'auto'
  }
  return $body
}

function Get-PetChatHttpError {
  param([string]$Body, [System.Exception]$Exception)
  if (-not [string]::IsNullOrWhiteSpace($Body)) {
    try {
      $json = $Body | ConvertFrom-Json
      $errorObject = Get-PetChatValue $json 'error' $null
      $message = [string](Get-PetChatValue $errorObject 'message' '')
      if (-not [string]::IsNullOrWhiteSpace($message)) { return $message }
    } catch { }
    $short = $Body.Trim()
    if ($short.Length -gt 240) { $short = $short.Substring(0, 240) }
    return $short
  }
  if ($null -ne $Exception) {
    $base = $Exception.GetBaseException()
    if ($base -is [System.Threading.Tasks.TaskCanceledException] -or $base -is [System.OperationCanceledException]) {
      return '请求超时了'
    }
    return $base.Message
  }
  return '未知错误'
}

function Invoke-PetChatCompletion {
  param($Config, $Messages, [switch]$OfferTools, [string]$Key = '', [int]$TimeoutSeconds = 0)
  if ($null -eq $Config) { $Config = Get-PetChatDefaultConfig }
  if ([string]::IsNullOrWhiteSpace($Key)) {
    $keyInfo = Get-PetChatKey $Config
    $Key = [string]$keyInfo.Key
  }
  if ([string]::IsNullOrWhiteSpace($Key) -and (Test-PetChatNeedsKey $Config)) { throw '还没有配置 API Key' }
  if ($TimeoutSeconds -le 0) { $TimeoutSeconds = [int](Get-PetChatValue $Config 'timeoutSeconds' 45) }
  $endpoint = Get-PetChatEndpoint ([string](Get-PetChatValue $Config 'baseUrl' 'https://api.deepseek.com'))
  $body = New-PetChatBody -Config $Config -Messages $Messages -OfferTools:$OfferTools
  $json = $body | ConvertTo-Json -Depth 24 -Compress
  $client = New-Object System.Net.Http.HttpClient
  $client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
  $response = $null
  $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
  try {
    $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, $endpoint)
    if (-not [string]::IsNullOrWhiteSpace($Key)) {
      $request.Headers.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Bearer', $Key)
    }
    $request.Content = New-Object System.Net.Http.StringContent($json, [System.Text.Encoding]::UTF8, 'application/json')
    $response = $client.SendAsync($request).GetAwaiter().GetResult()
    $bytes = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    $stopwatch.Stop()
    $ok = $response.IsSuccessStatusCode
    $status = [int]$response.StatusCode
    if (-not $ok) { throw ('HTTP ' + $status + '：' + (Get-PetChatHttpError $text $null)) }
    $parsed = $text | ConvertFrom-Json
    $choices = @(Get-PetChatValue $parsed 'choices' @())
    if ($choices.Count -eq 0) { throw '接口没有返回内容' }
    $message = Get-PetChatValue $choices[0] 'message' $null
    $toolCalls = Get-PetChatValue $message 'tool_calls' $null
    $content = [string](Get-PetChatValue $message 'content' '')
    return @{
      Ok = $true
      Message = $message
      Content = $content
      ToolCalls = $toolCalls
      Usage = Get-PetChatValue $parsed 'usage' $null
      LatencyMs = $stopwatch.ElapsedMilliseconds
      Raw = $parsed
    }
  } catch {
    $stopwatch.Stop()
    throw (Get-PetChatHttpError '' $_.Exception)
  } finally {
    if ($null -ne $response) { $response.Dispose() }
    $client.Dispose()
  }
}

function Reset-PetChatHttpClient {
  if ($null -ne $script:PetChatHttpClient) {
    try { $script:PetChatHttpClient.Dispose() } catch { }
    $script:PetChatHttpClient = $null
  }
}

function Get-PetChatCaptureLabel {
  param($Config)
  $capture = Get-PetChatValue $Config 'capture' $null
  $target = [string](Get-PetChatValue $capture 'target' 'all')
  switch ($target) {
    'primary' { return '主屏幕' }
    'cursor' { return '鼠标所在屏幕' }
    default { return '所有屏幕' }
  }
}

# 日志里出现 Key / Bearer 时自动打码，避免 API 报错把密钥带进 error.log
function Protect-PetChatSecret {
  param([string]$Text)
  if ([string]::IsNullOrEmpty($Text)) { return $Text }
  $clean = $Text -replace '(?i)\bsk-[A-Za-z0-9_\-]{6,}', 'sk-****'
  $clean = $clean -replace '(?i)(Bearer\s+)[A-Za-z0-9._\-]{6,}', '$1****'
  $clean = $clean -replace '(?i)((?:api[_-]?key|access[_-]?token|secret)\s*[=:]\s*)[^\s,;]{6,}', '$1****'
  return $clean
}

function Write-PetChatLog {
  param([string]$Text)
  try {
    $dir = Split-Path -Parent $script:PetChatConfigPathDefault
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $safe = Protect-PetChatSecret $Text
    Add-Content -LiteralPath (Join-Path $dir 'error.log') -Value ("[" + (Get-Date -Format 's') + '][chat] ' + $safe) -Encoding UTF8
  } catch { }
}

# ---------------------------------------------------------------- 看屏幕

function Capture-PetChatScreen {
  param($Config, $Window = $null)
  if ($null -eq $Config) { $Config = Get-PetChatDefaultConfig }
  $capture = Get-PetChatValue $Config 'capture' $null
  $target = [string](Get-PetChatValue $capture 'target' 'all')
  $maxWidth = [int](Get-PetChatValue $capture 'maxWidth' 1280)
  $quality = [int](Get-PetChatValue $capture 'quality' 72)
  $hidePet = [bool](Get-PetChatValue $capture 'hidePet' $true)
  switch ($target) {
    'primary' { $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds }
    'cursor' { $bounds = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position).Bounds }
    default { $bounds = [System.Windows.Forms.SystemInformation]::VirtualScreen }
  }
  if ($bounds.Width -le 0 -or $bounds.Height -le 0) { throw '屏幕尺寸无效' }
  $hidden = $false
  $oldLeft = 0.0
  try {
    if ($null -ne $Window -and $hidePet -and $Window.Visibility -eq 'Visible') {
      # 不能把 ShowDialog 里的窗口设成 Hidden（会让模态循环结束），先把它挪到屏幕外
      $oldLeft = [double]$Window.Left
      $Window.Left = -20000
      try { $Window.Dispatcher.Invoke([Action] { }, [System.Windows.Threading.DispatcherPriority]::Render) } catch { }
      Start-Sleep -Milliseconds 90
      $hidden = $true
    }
    $source = New-Object System.Drawing.Bitmap([int]$bounds.Width, [int]$bounds.Height, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
      $graphics = [System.Drawing.Graphics]::FromImage($source)
      try {
        $graphics.CopyFromScreen($bounds.X, $bounds.Y, 0, 0, (New-Object System.Drawing.Size($source.Width, $source.Height)))
      } finally {
        $graphics.Dispose()
      }
      $sourceWidth = $source.Width
      $sourceHeight = $source.Height
      $scaled = $source
      $scaledOwned = $false
      $resultWidth = $source.Width
      $resultHeight = $source.Height
      if ($sourceWidth -gt $maxWidth) {
        $ratio = $maxWidth / $sourceWidth
        $newWidth = [math]::Max(1, [int][math]::Round($sourceWidth * $ratio))
        $newHeight = [math]::Max(1, [int][math]::Round($sourceHeight * $ratio))
        $newBitmap = New-Object System.Drawing.Bitmap($newWidth, $newHeight, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $scaledOwned = $true
        $resultWidth = $newWidth
        $resultHeight = $newHeight
        $scaleGraphics = [System.Drawing.Graphics]::FromImage($newBitmap)
        try {
          $scaleGraphics.CompositingQuality = [System.Drawing.Drawing2D.CompositingQuality]::HighQuality
          $scaleGraphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
          $scaleGraphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
          $scaleGraphics.DrawImage($source, 0, 0, $newWidth, $newHeight)
        } finally {
          $scaleGraphics.Dispose()
        }
        $scaled = $newBitmap
      }
      try {
        $codec = @([System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' })[0]
        $encoderParameters = New-Object System.Drawing.Imaging.EncoderParameters(1)
        $encoderParameters.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$quality)
        $stream = New-Object System.IO.MemoryStream
        try {
          $scaled.Save($stream, $codec, $encoderParameters)
          $bytes = $stream.ToArray()
        } finally {
          $stream.Dispose()
        }
      } finally {
        if ($scaledOwned) { $scaled.Dispose() }
      }
    } finally {
      $source.Dispose()
    }
    return @{
      Base64 = [Convert]::ToBase64String($bytes)
      Width = $resultWidth
      Height = $resultHeight
      SourceWidth = $bounds.Width
      SourceHeight = $bounds.Height
      Bytes = $bytes.Length
    }
  } finally {
    if ($hidden -and $null -ne $Window) {
      $Window.Left = $oldLeft
      try { $Window.UpdateLayout() } catch { }
    }
  }
}

# ---------------------------------------------------------------- 打开软件 / 文件

function ConvertTo-PetChatAppKey {
  param([string]$Text)
  $value = ([string]$Text).ToLowerInvariant()
  if ([string]::IsNullOrWhiteSpace($value)) { return '' }
  $value = $value -replace '\s+', ''
  $value = $value -replace '[\（\）\(\)\[\]【】]', ''
  $value = $value -replace '快捷方式$', ''
  $value = $value -replace '64位$', ''
  $value = $value -replace '[·._\-]', ''
  return $value
}

function Get-PetChatAppRoots {
  return @(
    @{ Path = (Join-Path $env:USERPROFILE 'Desktop'); Label = '桌面' },
    @{ Path = (Join-Path $env:PUBLIC 'Desktop'); Label = '公共桌面' },
    @{ Path = (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'); Label = '开始菜单' },
    @{ Path = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'); Label = '开始菜单' }
  )
}

function Get-PetChatAppIndex {
  param($Roots = $null, [switch]$SkipStartApps)
  if ($null -eq $Roots) { $Roots = Get-PetChatAppRoots }
  $items = New-Object System.Collections.ArrayList
  $seen = @{}
  foreach ($root in @($Roots)) {
    $path = [string](Get-PetChatValue $root 'Path' '')
    if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path)) { continue }
    try {
      $files = @(Get-ChildItem -LiteralPath $path -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq '.lnk' -or $_.Extension -eq '.url' -or $_.Extension -eq '.exe' })
    } catch {
      $files = @()
    }
    foreach ($file in $files) {
      $name = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
      $key = ConvertTo-PetChatAppKey $name
      if ([string]::IsNullOrWhiteSpace($key)) { continue }
      if ($seen.ContainsKey($key)) { continue }
      $seen[$key] = $true
      [void]$items.Add(@{ Name = $name; Key = $key; Kind = 'shortcut'; Path = $file.FullName; Source = [string](Get-PetChatValue $root 'Label' '') })
    }
  }
  if (-not $SkipStartApps) {
    try {
      $apps = @(Get-StartApps -ErrorAction Stop)
    } catch {
      $apps = @()
    }
    foreach ($app in $apps) {
      $name = [string](Get-PetChatValue $app 'Name' '')
      $key = ConvertTo-PetChatAppKey $name
      if ([string]::IsNullOrWhiteSpace($key)) { continue }
      if ($seen.ContainsKey($key)) { continue }
      $seen[$key] = $true
      [void]$items.Add(@{ Name = $name; Key = $key; Kind = 'uwp'; AppId = [string](Get-PetChatValue $app 'AppID' ''); Source = '应用列表' })
    }
  }
  return $items.ToArray()
}

function Get-PetChatAppQuery {
  param([string]$Query)
  $value = ([string]$Query).Trim()
  $value = $value -replace '^(帮我|请|麻烦|给我|替我|你可以|能不能|可以)?\s*(打开|启动|运行|开启|开)\s*', ''
  $value = $value -replace '^(一下|下)\s*', ''
  $value = $value -replace '(一下|吧|呀|啊|呗|喵|谢谢|软件|程序|应用|这个)+$', ''
  $value = $value.Trim()
  if ([string]::IsNullOrWhiteSpace($value)) { $value = ([string]$Query).Trim() }
  return $value
}

function Find-PetChatApp {
  param([string]$Query, $Roots = $null, [switch]$SkipStartApps)
  $query = Get-PetChatAppQuery $Query
  $key = ConvertTo-PetChatAppKey $query
  if ([string]::IsNullOrWhiteSpace($key)) {
    return @{ Ok = $false; Message = '没说要打开什么'; Candidates = @(); Target = $null }
  }
  if ($null -eq $Roots) {
    if ($null -eq $script:PetChatAppIndex) { $script:PetChatAppIndex = Get-PetChatAppIndex }
    $index = @($script:PetChatAppIndex)
  } else {
    $index = @(Get-PetChatAppIndex -Roots $Roots -SkipStartApps:$SkipStartApps)
  }
  $matches = New-Object System.Collections.ArrayList
  foreach ($item in $index) {
    $nameKey = [string](Get-PetChatValue $item 'Key' '')
    if ([string]::IsNullOrWhiteSpace($nameKey)) { continue }
    $score = 0
    if ($nameKey -eq $key) { $score = 100 }
    elseif ($nameKey.StartsWith($key)) { $score = 85 }
    elseif ($nameKey.Contains($key)) { $score = 70 }
    elseif ($key.Length -ge 2 -and $nameKey.Length -ge 2 -and $key.Contains($nameKey)) { $score = 60 }
    if ($score -gt 0) { [void]$matches.Add(@{ Score = $score; App = $item }) }
  }
  if ($matches.Count -eq 0) {
    return @{ Ok = $false; Message = ('没找到「' + $query + '」'); Candidates = @(); Target = $null }
  }
  $sorted = @($matches | Sort-Object -Property @{ Expression = { $_.Score }; Descending = $true }, @{ Expression = { ([string]$_.App.Name).Length }; Descending = $false })
  $best = [int]$sorted[0].Score
  $top = @($sorted | Where-Object { [int]$_.Score -eq $best })
  $names = New-Object System.Collections.ArrayList
  foreach ($entry in $sorted) {
    $name = [string](Get-PetChatValue $entry.App 'Name' '')
    if (-not $names.Contains($name)) { [void]$names.Add($name) }
    if ($names.Count -ge 5) { break }
  }
  if ($top.Count -gt 1) {
    $topNames = @($top | ForEach-Object { [string](Get-PetChatValue $_.App 'Name' '') })
    return @{ Ok = $false; Message = '有好几个都对得上'; Candidates = @($topNames); Target = $null }
  }
  if ($best -lt 60) {
    return @{ Ok = $false; Message = ('没找到「' + $query + '」'); Candidates = @($names.ToArray()); Target = $null }
  }
  return @{ Ok = $true; Message = ''; Candidates = @($names.ToArray()); Target = $sorted[0].App }
}

function Start-PetChatApp {
  param($Target, [switch]$NoLaunch)
  if ($null -eq $Target) { throw '没有目标' }
  if ($NoLaunch) { return }
  $kind = [string](Get-PetChatValue $Target 'Kind' 'shortcut')
  if ($kind -eq 'uwp') {
    $appId = [string](Get-PetChatValue $Target 'AppId' '')
    if ([string]::IsNullOrWhiteSpace($appId)) { throw '应用 ID 是空的' }
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('shell:AppsFolder\' + $appId) -ErrorAction Stop
    return
  }
  $path = [string](Get-PetChatValue $Target 'Path' '')
  if ([string]::IsNullOrWhiteSpace($path)) { throw '快捷方式路径是空的' }
  Start-Process -FilePath $path -ErrorAction Stop
}

function Send-PetChatMediaKey {
  param([byte]$VirtualKey)
  if (-not ('PetChat.MediaKeys' -as [type])) {
    Add-Type -Namespace PetChat -Name MediaKeys -MemberDefinition @'
[DllImport("user32.dll")]
public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, System.UIntPtr dwExtraInfo);
'@
  }
  [PetChat.MediaKeys]::keybd_event($VirtualKey, 0, 0, [UIntPtr]::Zero)
  [PetChat.MediaKeys]::keybd_event($VirtualKey, 0, 2, [UIntPtr]::Zero)
}

# ---------------------------------------------------------------- 工具

function Get-PetChatToolDefs {
  return @(
    @{
      type = 'function'
      function = @{
        name = 'open_app'
        description = '在电脑上打开一个软件：会先找桌面快捷方式、开始菜单和系统应用列表。用户说“打开微信”“开一下记事本”时用它。'
        parameters = @{
          type = 'object'
          properties = @{
            query = @{ type = 'string'; description = '软件名称，例如 微信、Chrome、记事本、网易云音乐' }
          }
          required = @('query')
        }
      }
    },
    @{
      type = 'function'
      function = @{
        name = 'open_url'
        description = '用默认浏览器打开一个 http 或 https 网址。'
        parameters = @{
          type = 'object'
          properties = @{
            url = @{ type = 'string'; description = '完整网址，必须以 http:// 或 https:// 开头' }
          }
          required = @('url')
        }
      }
    },
    @{
      type = 'function'
      function = @{
        name = 'open_path'
        description = '打开电脑上的一个文件或文件夹（资源管理器里打开）。'
        parameters = @{
          type = 'object'
          properties = @{
            path = @{ type = 'string'; description = '文件或文件夹的完整路径，可以包含环境变量' }
          }
          required = @('path')
        }
      }
    },
    @{
      type = 'function'
      function = @{
        name = 'media_control'
        description = '控制当前正在播放的视频或音乐：播放/暂停、下一首、上一首、静音。'
        parameters = @{
          type = 'object'
          properties = @{
            action = @{ type = 'string'; enum = @('play_pause', 'next', 'prev', 'mute'); description = '要执行的动作' }
          }
          required = @('action')
        }
      }
    },
    @{
      type = 'function'
      function = @{
        name = 'checkin'
        description = '替用户给今天的一条打卡打勾。item 填条目名，比如“英语单词”；不确定全名可以先用大致说法。'
        parameters = @{
          type = 'object'
          properties = @{
            item = @{ type = 'string'; description = '要打卡的条目名，尽量用用户原话' }
          }
          required = @('item')
        }
      }
    },
    @{
      type = 'function'
      function = @{
        name = 'get_progress'
        description = '查今天完成了几条、还差哪几条、连续打卡几天、积分、周目标和月目标进度。'
        parameters = @{
          type = 'object'
          properties = @{}
          required = @()
        }
      }
    },
    @{
      type = 'function'
      function = @{
        name = 'add_goal'
        description = '添加一条用户自己写的周目标或月目标。kind 只能是 weekly 或 monthly。'
        parameters = @{
          type = 'object'
          properties = @{
            kind  = @{ type = 'string'; enum = @('weekly', 'monthly'); description = 'weekly 是本周，monthly 是本月' }
            title = @{ type = 'string'; description = '目标内容，比如“读完一本书”' }
          }
          required = @('kind', 'title')
        }
      }
    }
  )
}

function ConvertTo-PetChatArguments {
  param($Arguments)
  if ($null -eq $Arguments) { return @{} }
  if ($Arguments -is [string]) {
    try { return ($Arguments | ConvertFrom-Json) } catch { return @{} }
  }
  return $Arguments
}

function Get-PetChatToolArg {
  param($Arguments, [string]$Name)
  return (Get-PetChatValue (ConvertTo-PetChatArguments $Arguments) $Name '')
}

function ConvertTo-PetChatToolResult {
  param($Object)
  return ($Object | ConvertTo-Json -Depth 5 -Compress)
}

function Invoke-PetChatTool {
  param([string]$Name, $Arguments)
  try {
    switch ($Name) {
      'open_app' {
        $query = [string](Get-PetChatToolArg $Arguments 'query')
        if ([string]::IsNullOrWhiteSpace($query)) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '没有给软件名字' })
        }
        $found = Find-PetChatApp -Query $query
        if (-not $found.Ok) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = $found.Message; candidates = @($found.Candidates) })
        }
        Start-PetChatApp -Target $found.Target
        return (ConvertTo-PetChatToolResult @{ ok = $true; message = ('已经打开 ' + $found.Target.Name) })
      }
      'open_url' {
        $url = [string](Get-PetChatToolArg $Arguments 'url')
        if ($url -notmatch '^(?i)https?://') {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '只支持 http 或 https 网址' })
        }
        Start-Process -FilePath $url -ErrorAction Stop
        return (ConvertTo-PetChatToolResult @{ ok = $true; message = '网址打开了' })
      }
      'open_path' {
        $path = [string](Get-PetChatToolArg $Arguments 'path')
        if ([string]::IsNullOrWhiteSpace($path)) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '没有给路径' })
        }
        $path = [Environment]::ExpandEnvironmentVariables($path.Trim())
        if ($path.StartsWith('~')) { $path = $path.Replace('~', $env:USERPROFILE) }
        if (-not (Test-Path -LiteralPath $path)) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '这个路径不存在' })
        }
        $extension = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
        if (@('.exe', '.bat', '.cmd', '.ps1', '.msi', '.vbs', '.js', '.jse', '.wsf', '.scr', '.com', '.pif', '.lnk') -contains $extension) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '这个类型不直接用「打开路径」运行；要开软件请用 open_app' })
        }
        Start-Process -FilePath $path -ErrorAction Stop
        return (ConvertTo-PetChatToolResult @{ ok = $true; message = '路径打开了' })
      }
      'media_control' {
        $action = [string](Get-PetChatToolArg $Arguments 'action')
        $keys = @{ play_pause = 0xB3; next = 0xB0; prev = 0xB1; mute = 0xAD }
        if (-not $keys.ContainsKey($action)) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '不认识这个播放动作' })
        }
        Send-PetChatMediaKey -VirtualKey ([byte]$keys[$action])
        return (ConvertTo-PetChatToolResult @{ ok = $true; message = '按了 ' + $action })
      }
      'checkin' {
        $query = ([string](Get-PetChatToolArg $Arguments 'item')).Trim()
        if ([string]::IsNullOrWhiteSpace($query)) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '没有给条目名' })
        }
        $sectionHit = $null
        $itemHit = $null
        foreach ($section in $script:State.sections) {
          foreach ($item in $section.items) {
            if ([string]$item.title -eq $query) { $sectionHit = $section; $itemHit = $item; break }
          }
          if ($null -ne $itemHit) { break }
        }
        if ($null -eq $itemHit) {
          foreach ($section in $script:State.sections) {
            foreach ($item in $section.items) {
              $title = [string]$item.title
              if ($title.Contains($query) -or $query.Contains($title)) { $sectionHit = $section; $itemHit = $item; break }
            }
            if ($null -ne $itemHit) { break }
          }
        }
        if ($null -eq $itemHit) {
          $titles = @()
          foreach ($section in $script:State.sections) {
            foreach ($item in $section.items) { $titles += [string]$item.title }
          }
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = '没找到这条打卡，把候选告诉用户'; candidates = @($titles | Select-Object -First 8) })
        }
        $checkinResult = Do-CheckIn $script:State $sectionHit.id $itemHit.id
        Save-PetState -State $script:State -Path $script:StatePath
        Update-Ui
        return (ConvertTo-PetChatToolResult @{ ok = [bool]$checkinResult.Ok; message = [string]$checkinResult.Text; item = [string]$itemHit.title })
      }
      'get_progress' {
        $now = Get-PetNow
        $progress = Get-PetTodayProgress $script:State $now
        $todayKey = Get-PetDateKey $now
        $todayRecords = @{}
        if ($script:State.checkins.ContainsKey($todayKey)) { $todayRecords = $script:State.checkins[$todayKey] }
        $doneItems = @()
        $missingItems = @()
        foreach ($section in $script:State.sections) {
          foreach ($item in $section.items) {
            if ($todayRecords.ContainsKey($item.id)) { $doneItems += [string]$item.title }
            else { $missingItems += [string]$item.title }
          }
        }
        return (ConvertTo-PetChatToolResult @{
          ok        = $true
          today     = "$($progress.done)/$($progress.total)"
          done      = $doneItems
          missing   = $missingItems
          streak    = (Get-PetStreak $script:State $now)
          points    = $script:State.cat.points
          level     = (Get-PetLevel $script:State)
          levelName = (Get-PetLevelTitle $script:State)
          weekly    = @(Get-PetPeriodGoalItems $script:State 'weekly')
          monthly   = @(Get-PetPeriodGoalItems $script:State 'monthly')
        })
      }
      'add_goal' {
        $kind = ([string](Get-PetChatToolArg $Arguments 'kind')).Trim().ToLowerInvariant()
        if (@('weekly', 'monthly') -notcontains $kind) {
          return (ConvertTo-PetChatToolResult @{ ok = $false; message = 'kind 只能是 weekly 或 monthly' })
        }
        $goalTitle = [string](Get-PetChatToolArg $Arguments 'title')
        $goalResult = Add-PetPeriodGoalItem $script:State $kind $goalTitle
        Save-PetState -State $script:State -Path $script:StatePath
        Update-Ui
        return (ConvertTo-PetChatToolResult @{ ok = [bool]$goalResult.Ok; message = [string]$goalResult.Text; kind = $kind })
      }
      default {
        return (ConvertTo-PetChatToolResult @{ ok = $false; message = '没有这个工具' })
      }
    }
  } catch {
    return (ConvertTo-PetChatToolResult @{ ok = $false; message = ('操作失败：' + $_.Exception.Message) })
  }
}

# ---------------------------------------------------------------- 界面小工具

function Update-PetChatPlaceholder {
  if ($null -eq $script:ChatPlaceholder -or $null -eq $script:ChatInput) { return }
  if ([string]::IsNullOrEmpty([string]$script:ChatInput.Text)) {
    $script:ChatPlaceholder.Visibility = 'Visible'
  } else {
    $script:ChatPlaceholder.Visibility = 'Collapsed'
  }
}

function Update-PetChatEyeVisual {
  if ($null -eq $script:ChatEyeButton) { return }
  $converter = New-Object System.Windows.Media.BrushConverter
  $label = Get-PetChatCaptureLabel $script:PetChatConfig
  if ($script:PetChatSeeScreen) {
    $script:ChatEyeButton.Background = $converter.ConvertFromString('#1B1B21')
    $script:ChatEyePath.Stroke = $converter.ConvertFromString('#FFFFFF')
    $script:ChatEyePupil.Fill = $converter.ConvertFromString('#FFFFFF')
    $script:ChatEyeButton.ToolTip = '正在看屏幕：' + $label + '（点一下关掉）'
  } else {
    $script:ChatEyeButton.Background = $converter.ConvertFromString('#00FFFFFF')
    $script:ChatEyePath.Stroke = $converter.ConvertFromString('#6B7280')
    $script:ChatEyePupil.Fill = $converter.ConvertFromString('#6B7280')
    $script:ChatEyeButton.ToolTip = '看屏幕：下一句会附上「' + $label + '」整屏截图'
  }
  if ($null -ne $script:PetChatMenuScreen) {
    $script:PetChatMenuScreen.IsChecked = $script:PetChatSeeScreen
  }
}

function Set-PetChatSeeScreen {
  param([bool]$On, [switch]$NoSave)
  $script:PetChatSeeScreen = $On
  if ($null -ne $script:PetChatConfig) { $script:PetChatConfig.seeScreen = $On }
  $label = Get-PetChatCaptureLabel $script:PetChatConfig
  if (-not $NoSave) {
    if ($null -ne $script:PetChatConfig) { Save-PetChatConfig $script:PetChatConfig }
    if ($On) { Set-PetChatBubble ('我睁大眼睛啦：会截「' + $label + '」整屏，不想让我看就再点一下。') 8 }
    else { Set-PetChatBubble '好，我不偷看屏幕了' 6 }
  }
  Update-PetChatEyeVisual
}

function Set-PetChatBubble {
  param([string]$Text, [int]$Seconds = 0)
  $script:ChatBubble = $Text
  if ($null -ne (Get-Variable -Name 'BubbleText' -Scope Script -ErrorAction SilentlyContinue)) {
    $BubbleText.Text = $Text
  }
  if ($null -ne (Get-Variable -Name 'SayText' -Scope Script -ErrorAction SilentlyContinue)) {
    $SayText.Text = $Text
  }
  if ($null -ne $script:ChatBubbleTimer) {
    $script:ChatBubbleTimer.Stop()
    $script:ChatBubbleTimer = $null
  }
  if ($Seconds -gt 0) {
    $script:ChatBubbleTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ChatBubbleTimer.Interval = [TimeSpan]::FromSeconds($Seconds)
    $script:ChatBubbleTimer.Add_Tick({
      $script:ChatBubbleTimer.Stop()
      $script:ChatBubbleTimer = $null
      $script:ChatBubble = $null
      Update-Ui
    })
    $script:ChatBubbleTimer.Start()
  }
}

function Start-PetChatThinking {
  $script:PetChatBusy = $true
  Set-PetChatBubble '想一下…'
  if ($null -ne $script:ChatSendButton) { $script:ChatSendButton.IsEnabled = $false }
  if ($null -ne $script:ChatThinkingHint) {
    $script:ChatThinkingHint.Visibility = 'Visible'
    if ($null -eq $script:ChatThinkBob) {
      $script:ChatThinkBob = New-Object System.Windows.Media.TranslateTransform
      $script:ChatThinkingHint.RenderTransform = $script:ChatThinkBob
    }
    $bob = New-Object System.Windows.Media.Animation.DoubleAnimation
    $bob.From = 0
    $bob.To = -3
    $bob.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(760))
    $bob.AutoReverse = $true
    $bob.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $bob.EasingFunction = (New-Ease 'EaseInOut')
    $script:ChatThinkBob.BeginAnimation($script:TranslateYProperty, $bob)
  }
  if ($null -ne $script:HeadRotate) {
    Animate-Rotate -Transform $script:HeadRotate -From $script:HeadRotate.Angle -To 6 -Ms 280 -Hold
  }
  if ($null -ne $script:EarRotate) {
    Animate-Rotate -Transform $script:EarRotate -From $script:EarRotate.Angle -To -5 -Ms 280 -Hold
  }
  if ($null -ne $script:PetChatThinkTimer) { $script:PetChatThinkTimer.Stop() }
  $script:PetChatThinkFrame = 0
  $script:PetChatThinkTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:PetChatThinkTimer.Interval = [TimeSpan]::FromMilliseconds(300)
  $script:PetChatThinkTimer.Add_Tick({
    $script:PetChatThinkFrame = ($script:PetChatThinkFrame + 1) % 3
    for ($index = 0; $index -lt 3; $index += 1) {
      $dot = $null
      if ($index -eq 0) { $dot = $script:ChatThinkDot1 }
      elseif ($index -eq 1) { $dot = $script:ChatThinkDot2 }
      else { $dot = $script:ChatThinkDot3 }
      if ($null -ne $dot) {
        if ($index -eq $script:PetChatThinkFrame) { $dot.Opacity = 1 } else { $dot.Opacity = 0.28 }
      }
    }
  })
  $script:PetChatThinkTimer.Start()
}

function Stop-PetChatThinking {
  $script:PetChatBusy = $false
  if ($null -ne $script:PetChatThinkTimer) {
    $script:PetChatThinkTimer.Stop()
    $script:PetChatThinkTimer = $null
  }
  if ($null -ne $script:ChatThinkingHint) {
    $script:ChatThinkingHint.Visibility = 'Collapsed'
  }
  if ($null -ne $script:ChatThinkBob) {
    $script:ChatThinkBob.BeginAnimation($script:TranslateYProperty, $null)
    $script:ChatThinkBob.Y = 0
  }
  foreach ($dot in @($script:ChatThinkDot1, $script:ChatThinkDot2, $script:ChatThinkDot3)) {
    if ($null -ne $dot) { $dot.Opacity = 1 }
  }
  if ($null -ne $script:HeadRotate) {
    Animate-Rotate -Transform $script:HeadRotate -From $script:HeadRotate.Angle -To 0 -Ms 240
  }
  if ($null -ne $script:EarRotate) {
    Animate-Rotate -Transform $script:EarRotate -From $script:EarRotate.Angle -To 0 -Ms 240
  }
  if ($null -ne $script:ChatSendButton) { $script:ChatSendButton.IsEnabled = $true }
  if ($script:ChatBubble -eq '想一下…') {
    $script:ChatBubble = $null
    if (-not $script:PetChatClosing) { Update-Ui }
  }
}

function Finish-PetChatReply {
  param([string]$Text)
  Stop-PetChatThinking
  $script:PetChatRounds = 0
  $script:PetChatLastReply = $Text
  if (-not [string]::IsNullOrWhiteSpace($script:PetChatPendingUser)) {
    Add-PetChatHistory 'user' $script:PetChatPendingUser
    $script:PetChatPendingUser = ''
  }
  Add-PetChatHistory 'assistant' $Text
  Set-PetChatBubble $Text 45
  if (Get-Command Start-CatNod -ErrorAction SilentlyContinue) { Start-CatNod }
}

function Fail-PetChatReply {
  param([string]$ErrorText)
  Stop-PetChatThinking
  $script:PetChatRounds = 0
  $script:PetChatLastError = $ErrorText
  $script:PetChatPendingUser = ''
  $message = '网络好像不太顺，等下再试喵…'
  if ($ErrorText -match '(超时|取消|太久|timeout|canceled)') { $message = '等太久了，我先歇一下喵…' }
  elseif ($ErrorText -match '(API Key|401|403|Unauthorized)') { $message = '这个 Key 好像不太对，右键「对话设置」看看' }
  Set-PetChatBubble $message 24
  Write-PetChatLog $ErrorText
}

# ---------------------------------------------------------------- 请求流程

function Start-PetChatPoll {
  if ($null -ne $script:PetChatPollTimer) { $script:PetChatPollTimer.Stop() }
  $script:PetChatPollTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:PetChatPollTimer.Interval = [TimeSpan]::FromMilliseconds(120)
  $script:PetChatPollTimer.Add_Tick({ Update-PetChatTask })
  $script:PetChatPollTimer.Start()
}

function Start-PetChatRequest {
  param($Messages, [bool]$OfferTools = $true)
  $config = $script:PetChatConfig
  if ($null -eq $config) { $config = Get-PetChatDefaultConfig }
  $keyInfo = Get-PetChatKey $config
  if ([string]::IsNullOrWhiteSpace([string]$keyInfo.Key) -and (Test-PetChatNeedsKey $config)) {
    Fail-PetChatReply '还没有配置 API Key'
    return
  }
  $endpoint = Get-PetChatEndpoint ([string](Get-PetChatValue $config 'baseUrl' 'https://api.deepseek.com'))
  $body = New-PetChatBody -Config $config -Messages $Messages -OfferTools:$OfferTools
  $json = $body | ConvertTo-Json -Depth 24 -Compress
  try {
    if ($null -eq $script:PetChatHttpClient) {
      $script:PetChatHttpClient = New-Object System.Net.Http.HttpClient
      $script:PetChatHttpClient.Timeout = [System.Threading.Timeout]::InfiniteTimeSpan
    }
    $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, $endpoint)
    if (-not [string]::IsNullOrWhiteSpace([string]$keyInfo.Key)) {
      $request.Headers.Authorization = New-Object System.Net.Http.Headers.AuthenticationHeaderValue('Bearer', [string]$keyInfo.Key)
    }
    $request.Content = New-Object System.Net.Http.StringContent($json, [System.Text.Encoding]::UTF8, 'application/json')
    $cts = New-Object System.Threading.CancellationTokenSource
    $script:PetChatCts = $cts
    $script:PetChatTask = $script:PetChatHttpClient.SendAsync($request, $cts.Token)
    $script:PetChatStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $script:PetChatTimedOut = $false
    $script:PetChatRequestTimeoutMs = [math]::Max(10000, [int](Get-PetChatValue $config 'timeoutSeconds' 45) * 1000)
    $script:PetChatApiMessages = @($Messages)
    Start-PetChatPoll
  } catch {
    Fail-PetChatReply ('发不出去：' + $_.Exception.Message)
  }
}

function Update-PetChatTask {
  $task = $script:PetChatTask
  if ($null -eq $task) {
    if ($null -ne $script:PetChatPollTimer) { $script:PetChatPollTimer.Stop() }
    return
  }
  if (-not $task.IsCompleted) {
    if ($null -ne $script:PetChatStopwatch -and $script:PetChatStopwatch.ElapsedMilliseconds -gt $script:PetChatRequestTimeoutMs -and -not $script:PetChatTimedOut) {
      $script:PetChatTimedOut = $true
      if ($null -ne $script:PetChatCts) {
        try { $script:PetChatCts.Cancel() } catch { }
      }
    }
    return
  }
  if ($null -ne $script:PetChatPollTimer) { $script:PetChatPollTimer.Stop() }
  $script:PetChatTask = $null
  $cts = $script:PetChatCts
  $script:PetChatCts = $null
  $response = $null
  try {
    if ($task.IsCanceled) { throw '请求超时了' }
    if ($task.IsFaulted) {
      $base = $task.Exception.GetBaseException()
      throw (Get-PetChatHttpError '' $base)
    }
    $response = $task.Result
    $ok = $response.IsSuccessStatusCode
    $status = [int]$response.StatusCode
    $bytes = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    $text = [System.Text.Encoding]::UTF8.GetString($bytes)
    if (-not $ok) { throw ('HTTP ' + $status + '：' + (Get-PetChatHttpError $text $null)) }
    $parsed = $text | ConvertFrom-Json
    $choices = @(Get-PetChatValue $parsed 'choices' @())
    if ($choices.Count -eq 0) { throw '接口没有返回内容' }
    $message = Get-PetChatValue $choices[0] 'message' $null
    $toolCalls = Get-PetChatValue $message 'tool_calls' $null
    if ($null -ne $toolCalls -and @($toolCalls).Count -gt 0 -and $script:PetChatRounds -lt $script:PetChatToolRoundsMax) {
      $script:PetChatRounds += 1
      $assistantCalls = @()
      foreach ($call in @($toolCalls)) {
        $function = Get-PetChatValue $call 'function' $null
        $assistantCalls += @{
          id = [string](Get-PetChatValue $call 'id' '')
          type = 'function'
          function = @{
            name = [string](Get-PetChatValue $function 'name' '')
            arguments = [string](Get-PetChatValue $function 'arguments' '{}')
          }
        }
      }
      $script:PetChatApiMessages += @{ role = 'assistant'; content = $null; tool_calls = $assistantCalls }
      foreach ($call in @($toolCalls)) {
        $function = Get-PetChatValue $call 'function' $null
        $toolName = [string](Get-PetChatValue $function 'name' '')
        $rawArguments = [string](Get-PetChatValue $function 'arguments' '{}')
        $liveProbe = Get-Variable -Name 'ChatLiveProbe' -Scope Script -ErrorAction SilentlyContinue
        if ($null -ne $liveProbe -and [bool]$liveProbe.Value) {
          try { Add-Content -LiteralPath (Join-Path $script:ChatLiveDir 'live.log') -Value ('toolcall=' + $toolName + ' ' + $rawArguments) -Encoding UTF8 } catch { }
        }
        $result = Invoke-PetChatTool -Name $toolName -Arguments $rawArguments
        $script:PetChatApiMessages += @{ role = 'tool'; tool_call_id = [string](Get-PetChatValue $call 'id' ''); content = $result }
        if ($toolName -eq 'open_app') {
          $query = [string](Get-PetChatToolArg $rawArguments 'query')
          if (-not [string]::IsNullOrWhiteSpace($query)) {
            Set-PetChatBubble ('我去开一下' + $query + '…')
          }
        } else {
          Set-PetChatBubble '我看看…'
        }
      }
      Start-PetChatRequest -Messages $script:PetChatApiMessages -OfferTools ($script:PetChatRounds -lt $script:PetChatToolRoundsMax)
      return
    }
    $content = [string](Get-PetChatValue $message 'content' '')
    if ([string]::IsNullOrWhiteSpace($content)) { $content = '喵…' }
    Finish-PetChatReply (Limit-PetChatReply $content)
  } catch {
    Fail-PetChatReply $_.Exception.Message
  } finally {
    if ($null -ne $response) { $response.Dispose() }
    if ($null -ne $cts) { $cts.Dispose() }
  }
}

function Start-PetChatSend {
  if ($script:PetChatBusy) { return }
  if ($null -eq $script:ChatInput) { return }
  $text = ([string]$script:ChatInput.Text).Trim()
  if ([string]::IsNullOrWhiteSpace($text)) { return }
  $config = $script:PetChatConfig
  if ($null -eq $config) { $config = Get-PetChatDefaultConfig }
  $keyInfo = Get-PetChatKey $config
  if ([string]::IsNullOrWhiteSpace([string]$keyInfo.Key) -and (Test-PetChatNeedsKey $config)) {
    Set-PetChatBubble '先给我配个 API Key 吧，右键「对话设置」'
    Show-PetChatSettings
    $config = $script:PetChatConfig
    if ($null -eq $config) { return }
    $keyInfo = Get-PetChatKey $config
    if ([string]::IsNullOrWhiteSpace([string]$keyInfo.Key) -and (Test-PetChatNeedsKey $config)) { return }
  }
  $script:ChatInput.Clear()
  Update-PetChatPlaceholder
  $historyBefore = @($script:PetChatHistory)
  $script:PetChatPendingUser = $text
  Start-PetChatThinking
  $imageBase64 = ''
  $note = ''
  $wantsScreen = $script:PetChatSeeScreen -or (Test-PetChatScreenIntent $text)
  if ($wantsScreen) {
    Set-PetChatBubble ('正在看屏幕（' + (Get-PetChatCaptureLabel $config) + '）…')
    try {
      $shot = Capture-PetChatScreen -Config $config -Window $window
      $imageBase64 = [string]$shot.Base64
      $liveProbe = Get-Variable -Name 'ChatLiveProbe' -Scope Script -ErrorAction SilentlyContinue
      if ($null -ne $liveProbe -and [bool]$liveProbe.Value -and -not [string]::IsNullOrWhiteSpace($imageBase64)) {
        try {
          [System.IO.File]::WriteAllBytes((Join-Path $script:ChatLiveDir 'screen-capture.jpg'), [Convert]::FromBase64String($imageBase64))
        } catch { }
      }
    } catch {
      $note = "`n（这次没截到屏幕，抱歉。）"
      Write-PetChatLog ('截图失败：' + $_.Exception.Message)
      Set-PetChatBubble '没截到屏幕，我再想想…'
    }
  }
  $messages = New-PetChatMessages -Config $config -History $historyBefore -Text ($text + $note) -ImageBase64 $imageBase64 -State $script:State
  $script:PetChatRounds = 0
  $script:PetChatApiMessages = @($messages)
  Start-PetChatRequest -Messages $messages -OfferTools $true
}

function Stop-PetChat {
  $script:PetChatClosing = $true
  if ($null -ne $script:PetChatPollTimer) {
    $script:PetChatPollTimer.Stop()
    $script:PetChatPollTimer = $null
  }
  if ($null -ne $script:PetChatThinkTimer) {
    $script:PetChatThinkTimer.Stop()
    $script:PetChatThinkTimer = $null
  }
  if ($null -ne $script:ChatBubbleTimer) {
    $script:ChatBubbleTimer.Stop()
    $script:ChatBubbleTimer = $null
  }
  if ($null -ne $script:PetChatCts) {
    try { $script:PetChatCts.Cancel() } catch { }
  }
  Reset-PetChatHttpClient
  Save-PetChatHistory
}

# ---------------------------------------------------------------- 设置窗口

function Show-PetChatSettings {
  if ($null -eq $window) { return }
  $config = $script:PetChatConfig
  if ($null -eq $config) { $config = Get-PetChatDefaultConfig }
  $dialog = New-Object System.Windows.Window
  $dialog.Title = '小黑 · 对话设置'
  $dialog.Width = 390
  $dialog.Height = 540
  $dialog.ResizeMode = 'NoResize'
  $dialog.WindowStyle = 'ToolWindow'
  $dialog.Topmost = $true
  $dialog.Owner = $window
  $dialog.WindowStartupLocation = 'CenterOwner'
  $dialog.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F7F8FB')
  $dialog.FontFamily = $window.FontFamily
  $panel = New-Object System.Windows.Controls.StackPanel
  $panel.Margin = [System.Windows.Thickness]::new(16, 14, 16, 14)
  $scroll = New-Object System.Windows.Controls.ScrollViewer
  $scroll.VerticalScrollBarVisibility = 'Auto'
  $scroll.HorizontalScrollBarVisibility = 'Disabled'
  $scroll.Content = $panel
  $dialog.Content = $scroll

  $title = New-Object System.Windows.Controls.TextBlock
  $title.Text = '对话设置'
  $title.FontSize = 15
  $title.FontWeight = [System.Windows.FontWeights]::Bold
  $title.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1B1B21')
  $panel.Children.Add($title) | Out-Null

  $intro = New-Object System.Windows.Controls.TextBlock
  $intro.Text = '默认 DeepSeek；也可填任意 OpenAI 兼容接口，如 https://api.openai.com/v1、http://127.0.0.1:11434/v1（Ollama，可无 Key）。'
  $intro.FontSize = 10.5
  $intro.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
  $intro.TextWrapping = 'Wrap'
  $intro.Margin = [System.Windows.Thickness]::new(0, 3, 0, 10)
  $panel.Children.Add($intro) | Out-Null

  function Add-ChatSettingLabel([string]$Text) {
    $label = New-Object System.Windows.Controls.TextBlock
    $label.Text = $Text
    $label.FontSize = 10.5
    $label.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
    $label.Margin = [System.Windows.Thickness]::new(0, 8, 0, 3)
    $panel.Children.Add($label) | Out-Null
  }

  Add-ChatSettingLabel '接口地址（OpenAI 兼容）'
  $baseBox = New-Object System.Windows.Controls.TextBox
  $baseBox.Text = [string]$config.baseUrl
  $baseBox.FontSize = 12
  $baseBox.Padding = [System.Windows.Thickness]::new(6, 4, 6, 4)
  $panel.Children.Add($baseBox) | Out-Null

  Add-ChatSettingLabel '模型'
  $modelBox = New-Object System.Windows.Controls.TextBox
  $modelBox.Text = [string]$config.model
  $modelBox.FontSize = 12
  $modelBox.Padding = [System.Windows.Thickness]::new(6, 4, 6, 4)
  $panel.Children.Add($modelBox) | Out-Null

  Add-ChatSettingLabel 'API Key'
  $keyBox = New-Object System.Windows.Controls.PasswordBox
  $keyBox.FontSize = 12
  $keyBox.Padding = [System.Windows.Thickness]::new(6, 4, 6, 4)
  $panel.Children.Add($keyBox) | Out-Null
  $keyHint = New-Object System.Windows.Controls.TextBlock
  $keyHint.Text = '当前：' + (Get-PetChatKeyLabel $config) + '。留空 = 不修改；自定义接口可以不带 Key，Key 只存在本机 chat.json。'
  $keyHint.FontSize = 10
  $keyHint.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#9AA3B2')
  $keyHint.TextWrapping = 'Wrap'
  $keyHint.Margin = [System.Windows.Thickness]::new(0, 3, 0, 0)
  $panel.Children.Add($keyHint) | Out-Null

  $clearKey = New-Object System.Windows.Controls.CheckBox
  $clearKey.Content = '清除已保存的 Key（改用环境变量 / DSH 登录）'
  $clearKey.FontSize = 10.5
  $clearKey.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
  $clearKey.IsEnabled = -not [string]::IsNullOrWhiteSpace([string]$config.apiKey)
  $panel.Children.Add($clearKey) | Out-Null

  $useDsh = New-Object System.Windows.Controls.CheckBox
  $useDsh.Content = '没有 Key 时沿用本机 DSH 登录的 DeepSeek Key（仅 DeepSeek 地址）'
  $useDsh.FontSize = 10.5
  $useDsh.IsChecked = [bool]$config.useDshKey
  $useDsh.Margin = [System.Windows.Thickness]::new(0, 8, 0, 0)
  $panel.Children.Add($useDsh) | Out-Null

  Add-ChatSettingLabel '看屏幕时截哪一块'
  $targetBox = New-Object System.Windows.Controls.ComboBox
  $targetBox.FontSize = 11.5
  foreach ($pair in @(@('所有屏幕', 'all'), @('主屏幕', 'primary'), @('鼠标所在屏幕', 'cursor'))) {
    $item = New-Object System.Windows.Controls.ComboBoxItem
    $item.Content = $pair[0]
    $item.Tag = $pair[1]
    $targetBox.Items.Add($item) | Out-Null
    if ($pair[1] -eq [string]$config.capture.target) { $targetBox.SelectedItem = $item }
  }
  if ($null -eq $targetBox.SelectedItem) { $targetBox.SelectedIndex = 0 }
  $panel.Children.Add($targetBox) | Out-Null

  $hidePet = New-Object System.Windows.Controls.CheckBox
  $hidePet.Content = '截图时先把小猫藏起来（画面更干净）'
  $hidePet.FontSize = 10.5
  $hidePet.IsChecked = [bool]$config.capture.hidePet
  $hidePet.Margin = [System.Windows.Thickness]::new(0, 8, 0, 0)
  $panel.Children.Add($hidePet) | Out-Null

  $status = New-Object System.Windows.Controls.TextBlock
  $status.Text = ''
  $status.FontSize = 10.5
  $status.TextWrapping = 'Wrap'
  $status.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0)
  $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
  $panel.Children.Add($status) | Out-Null

  $buttons = New-Object System.Windows.Controls.StackPanel
  $buttons.Orientation = 'Horizontal'
  $buttons.HorizontalAlignment = 'Right'
  $buttons.Margin = [System.Windows.Thickness]::new(0, 12, 0, 0)
  $testButton = New-Object System.Windows.Controls.Button
  $testButton.Style = $window.FindResource('GhostButton')
  $testButton.Content = '测试连接'
  $testButton.FontSize = 11
  $testButton.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
  $buttons.Children.Add($testButton) | Out-Null
  $cancelButton = New-Object System.Windows.Controls.Button
  $cancelButton.Style = $window.FindResource('GhostButton')
  $cancelButton.Content = '取消'
  $cancelButton.FontSize = 11
  $cancelButton.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
  $buttons.Children.Add($cancelButton) | Out-Null
  $saveButton = New-Object System.Windows.Controls.Button
  $saveButton.Style = $window.FindResource('DarkButton')
  $saveButton.Content = '保存'
  $saveButton.FontSize = 11
  $buttons.Children.Add($saveButton) | Out-Null
  $panel.Children.Add($buttons) | Out-Null

  $script:PetChatSettingsDialog = $dialog
  $script:PetChatSettingsSaveButton = $saveButton

  $testButton.Add_Click({
    $testConfig = $script:PetChatConfig
    if ($null -eq $testConfig) { $testConfig = Get-PetChatDefaultConfig }
    $testConfig = $testConfig.Clone()
    $testConfig.baseUrl = $baseBox.Text.Trim()
    $testConfig.model = $modelBox.Text.Trim()
    $testConfig.maxTokens = 40
    if (-not [string]::IsNullOrWhiteSpace($keyBox.Password)) { $testConfig.apiKey = $keyBox.Password.Trim() }
    $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
    $status.Text = '正在连接…'
    $dialog.Cursor = [System.Windows.Input.Cursors]::Wait
    try { $dialog.Dispatcher.Invoke([Action] { }, [System.Windows.Threading.DispatcherPriority]::Render) } catch { }
    try {
      $testMessages = @(
        @{ role = 'system'; content = '只回一个字：喵' },
        @{ role = 'user'; content = '你好' }
      )
      $result = Invoke-PetChatCompletion -Config $testConfig -Messages $testMessages -TimeoutSeconds 20
      $status.Text = '连接成功：' + $result.Content + '（' + $result.LatencyMs + ' ms）'
      $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#2F7D4F')
    } catch {
      $status.Text = '连接失败：' + (Protect-PetChatSecret $_.Exception.Message)
      $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#B4453A')
    } finally {
      $dialog.Cursor = [System.Windows.Input.Cursors]::Arrow
    }
  })

  $cancelButton.Add_Click({ $dialog.Close() })
  $saveButton.Add_Click({
    $baseUrl = $baseBox.Text.Trim()
    if ($baseUrl -notmatch '^(?i)https?://') {
      $status.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#B4453A')
      $status.Text = '接口地址要以 http:// 或 https:// 开头'
      return
    }
    $model = $modelBox.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($model)) { $model = 'deepseek-flash' }
    $config.baseUrl = $baseUrl
    $config.model = $model
    if ($clearKey.IsChecked) {
      $config.apiKey = ''
    } elseif (-not [string]::IsNullOrWhiteSpace($keyBox.Password)) {
      $config.apiKey = $keyBox.Password.Trim()
    }
    $config.useDshKey = [bool]$useDsh.IsChecked
    $selected = $targetBox.SelectedItem
    if ($null -ne $selected) { $config.capture.target = [string]$selected.Tag }
    $config.capture.hidePet = [bool]$hidePet.IsChecked
    Save-PetChatConfig $config
    Reset-PetChatHttpClient
    $script:PetChatConfig = $config
    Update-PetChatEyeVisual
    $dialog.Close()
    Set-PetChatBubble '设置好了，喵' 6
  })

  [void]$dialog.ShowDialog()
  $script:PetChatSettingsDialog = $null
  $script:PetChatSettingsSaveButton = $null
}

# ---------------------------------------------------------------- 初始化

function Initialize-PetChat {
  $script:PetChatConfig = Read-PetChatConfig
  $script:PetChatHistory = @(Read-PetChatHistory)
  $script:PetChatSeeScreen = [bool]$script:PetChatConfig.seeScreen
  $script:ChatBubble = $null
  $script:ChatBar = $window.FindName('ChatBar')
  $script:ChatInput = $window.FindName('ChatInput')
  $script:ChatPlaceholder = $window.FindName('ChatPlaceholder')
  $script:ChatSendButton = $window.FindName('ChatSendButton')
  $script:ChatEyeButton = $window.FindName('ChatEyeButton')
  $script:ChatEyePath = $window.FindName('ChatEyePath')
  $script:ChatEyePupil = $window.FindName('ChatEyePupil')
  $script:ChatThinkingHint = $window.FindName('ThinkingHint')
  $script:ChatThinkDot1 = $window.FindName('ThinkDot1')
  $script:ChatThinkDot2 = $window.FindName('ThinkDot2')
  $script:ChatThinkDot3 = $window.FindName('ThinkDot3')
  $script:ChatInput.MaxLength = 300
  Update-PetChatPlaceholder
  Update-PetChatEyeVisual
  if ($null -ne $script:ChatSendButton) { $script:ChatSendButton.ToolTip = '发送（Enter）' }
  $script:ChatSendButton.Add_Click({ Start-PetChatSend })
  $script:ChatInput.Add_KeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.Key -eq [System.Windows.Input.Key]::Return) {
      $shift = [System.Windows.Input.Keyboard]::Modifiers -band [System.Windows.Input.ModifierKeys]::Shift
      if ($shift -ne 0) { return }
      $eventArgs.Handled = $true
      Start-PetChatSend
    } elseif ($eventArgs.Key -eq [System.Windows.Input.Key]::Escape) {
      $script:ChatInput.Clear()
      $eventArgs.Handled = $true
    }
  })
  $script:ChatInput.Add_TextChanged({ Update-PetChatPlaceholder })
  $script:ChatEyeButton.Add_Click({ Set-PetChatSeeScreen (-not $script:PetChatSeeScreen) })
  $script:ChatBar.Add_MouseLeftButtonDown({
    if ($null -ne $script:ChatInput) { [void]$script:ChatInput.Focus() }
    if ($null -ne $window) { [void]$window.Activate() }
  })
  $script:ChatInput.Add_GotKeyboardFocus({
    if ($null -ne $window) { [void]$window.Activate() }
  })
}
