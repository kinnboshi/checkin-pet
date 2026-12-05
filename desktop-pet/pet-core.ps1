# 打卡小猫 · 数据层
# 与 DSH 插件同一套模型（科目 / 条目 / 打卡 / 临时任务 / 积分 / 照顾），
# 数据保存在 %APPDATA%\CheckinPet\state.json，界面层（pet-app.ps1）只调用这里。
# 这里不引用任何界面类型，可单独无界面测试。

Set-StrictMode -Version 2.0

$script:PetPoints = @{ checkin = 10; task = 15; feed = 5; wash = 8; play = 6; name = 30 }
$script:PetDayMs = 86400000
$script:PetWeekMs = 604800000
$script:PetTaskTemplates = @(
  @{ Key = 'note'; Ttl = 14400000 },
  @{ Key = 'share'; Ttl = 28800000 },
  @{ Key = 'extra'; Ttl = 7200000 },
  @{ Key = 'review'; Ttl = 86400000 }
)
# 每日任务：今天累计打卡 3 条就发奖励（每个周期只发一次）
$script:PetGoalSpecs = @(
  @{ key = 'daily'; title = '每日任务'; target = 3; reward = 20 }
)
# 自己写内容的周目标 / 月目标：完成一个就发奖励，截止到本周 / 本月最后一天
$script:PetPeriodGoalRewards = @{ weekly = 40; monthly = 100 }

# 每日评分：打卡 40 + 完成度 20 + 临时任务 20 + 照顾 10 + 连续坚持 10 = 100
$script:PetScoreTargets = @{ checkins = 4; tasks = 2; care = 3; streak = 7 }

function Get-PetNow {
  [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
}

function Get-PetDateKey {
  param([object]$At)
  if ($null -eq $At -or $At -eq '') { $At = Get-PetNow }
  if ($At -is [datetime]) { return $At.ToString('yyyy-MM-dd') }
  if ($At -is [long] -or $At -is [int] -or $At -is [double]) {
    return ([DateTimeOffset]::FromUnixTimeMilliseconds([long]$At).LocalDateTime).ToString('yyyy-MM-dd')
  }
  return ([datetime]$At).ToString('yyyy-MM-dd')
}

function Get-PetDataPath {
  $dir = Join-Path $env:APPDATA 'CheckinPet'
  Join-Path $dir 'state.json'
}

function New-PetId {
  param([string]$Prefix)
  $Prefix + '_' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds().ToString('x') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
}

function ConvertTo-PetData {
  param($Value)
  if ($null -eq $Value) { return $null }
  if ($Value -is [System.Collections.IDictionary]) {
    $map = @{}
    foreach ($key in @($Value.Keys)) { $map[[string]$key] = ConvertTo-PetData $Value[$key] }
    return $map
  }
  if ($Value -is [System.Management.Automation.PSCustomObject]) {
    $map = @{}
    foreach ($property in $Value.PSObject.Properties) { $map[$property.Name] = ConvertTo-PetData $property.Value }
    return $map
  }
  if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
    $list = New-Object System.Collections.ArrayList
    foreach ($entry in $Value) { [void]$list.Add((ConvertTo-PetData $entry)) }
    return ,$list.ToArray()
  }
  return $Value
}

function New-PetState {
  $now = Get-PetNow
  return @{
    version     = 1
    cat         = @{
      name         = '小黑'
      named        = $false
      points       = 0
      totalEarned  = 0
      lastFedAt    = 0
      lastWashedAt = 0
      lastPlayedAt = 0
      createdAt    = $now
      taskSeq      = 0
    }
    sections    = @(
      @{ id = (New-PetId 'sec'); title = '学习'; items = @(@{ id = (New-PetId 'it'); title = '阅读 20 分钟' }) }
    )
    checkins    = @{}
    tasks       = @()
    log         = @()
    diaries     = @{}
    scores      = @{}
    goals       = @{}
    periodGoals = @{}
    paws        = @{}
    ui          = @{ left = $null; top = $null; dock = ''; entranceAt = 0; entranceBoot = '' }
    settings    = @{ voice = $true; voicePack = ''; nudge = $true; nudgeDay = ''; levelSeen = 0 }
    updatedAt   = $now
  }
}

function Repair-PetNumber {
  param($Value, [double]$Default, [double]$Min)
  if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal]) {
    $number = [double]$Value
    if ([double]::IsNaN($number) -or [double]::IsInfinity($number)) { return $Default }
    if ($number -lt $Min) { return $Min }
    return $number
  }
  return $Default
}

function Read-PetState {
  param([string]$Path = (Get-PetDataPath))
  $fresh = New-PetState
  if (-not (Test-Path -LiteralPath $Path)) { return $fresh }
  try {
    $raw = Get-Content -LiteralPath $Path -Raw -Encoding UTF8
    if ([string]::IsNullOrWhiteSpace($raw)) { return $fresh }
    $data = ConvertTo-PetData ($raw | ConvertFrom-Json)
  } catch {
    try {
      $backup = $Path + '.broken-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
      Copy-Item -LiteralPath $Path -Destination $backup -Force
    } catch { }
    return $fresh
  }
  if ($data -isnot [System.Collections.IDictionary]) { return $fresh }
  $state = New-PetState
  if ($data.Contains('cat') -and $data['cat'] -is [System.Collections.IDictionary]) {
    $cat = $data['cat']
    if ($cat.Contains('name') -and $cat['name'] -is [string] -and $cat['name'].Trim().Length -gt 0) {
      $state.cat.name = $cat['name'].Trim()
    }
    $state.cat.named = [bool]($cat.Contains('named') -and $cat['named'])
    $state.cat.points = [int](Repair-PetNumber ($(if ($cat.Contains('points')) { $cat['points'] } else { 0 })) 0 0)
    $state.cat.totalEarned = [int](Repair-PetNumber ($(if ($cat.Contains('totalEarned')) { $cat['totalEarned'] } else { 0 })) 0 0)
    $state.cat.lastFedAt = [long](Repair-PetNumber ($(if ($cat.Contains('lastFedAt')) { $cat['lastFedAt'] } else { 0 })) 0 0)
    $state.cat.lastWashedAt = [long](Repair-PetNumber ($(if ($cat.Contains('lastWashedAt')) { $cat['lastWashedAt'] } else { 0 })) 0 0)
    $state.cat.lastPlayedAt = [long](Repair-PetNumber ($(if ($cat.Contains('lastPlayedAt')) { $cat['lastPlayedAt'] } else { 0 })) 0 0)
    $state.cat.createdAt = [long](Repair-PetNumber ($(if ($cat.Contains('createdAt')) { $cat['createdAt'] } else { (Get-PetNow) })) (Get-PetNow) 0)
    $state.cat.taskSeq = [int](Repair-PetNumber ($(if ($cat.Contains('taskSeq')) { $cat['taskSeq'] } else { 0 })) 0 0)
  }
  if ($data.Contains('sections') -and $data['sections'] -is [System.Collections.IEnumerable] -and $data['sections'] -isnot [string]) {
    $sections = New-Object System.Collections.ArrayList
    foreach ($section in @($data['sections'])) {
      if ($section -isnot [System.Collections.IDictionary]) { continue }
      if (-not $section.Contains('title') -or $section['title'] -isnot [string] -or $section['title'].Trim().Length -eq 0) { continue }
      $items = New-Object System.Collections.ArrayList
      if ($section.Contains('items') -and $section['items'] -is [System.Collections.IEnumerable] -and $section['items'] -isnot [string]) {
        foreach ($item in @($section['items'])) {
          if ($item -isnot [System.Collections.IDictionary]) { continue }
          if (-not $item.Contains('title') -or $item['title'] -isnot [string] -or $item['title'].Trim().Length -eq 0) { continue }
          $itemId = if ($item.Contains('id') -and $item['id'] -is [string] -and $item['id'].Length -gt 0) { $item['id'] } else { New-PetId 'it' }
          [void]$items.Add(@{ id = $itemId; title = $item['title'].Trim() })
        }
      }
      $sectionId = if ($section.Contains('id') -and $section['id'] -is [string] -and $section['id'].Length -gt 0) { $section['id'] } else { New-PetId 'sec' }
      [void]$sections.Add(@{ id = $sectionId; title = $section['title'].Trim(); items = @($items.ToArray()) })
    }
    $state.sections = @($sections.ToArray())
  }
  if ($data.Contains('checkins') -and $data['checkins'] -is [System.Collections.IDictionary]) {
    $checkins = @{}
    foreach ($key in @($data['checkins'].Keys)) {
      if ($key -notmatch '^\d{4}-\d{2}-\d{2}$') { continue }
      $day = $data['checkins'][$key]
      if ($day -isnot [System.Collections.IDictionary]) { continue }
      $records = @{}
      foreach ($itemId in @($day.Keys)) {
        $record = $day[$itemId]
        if ($record -isnot [System.Collections.IDictionary]) { continue }
        $records[[string]$itemId] = @{
          at      = [long](Repair-PetNumber ($(if ($record.Contains('at')) { $record['at'] } else { (Get-PetNow) })) (Get-PetNow) 0)
          title   = $(if ($record.Contains('title') -and $record['title'] -is [string]) { $record['title'] } else { '' })
          section = $(if ($record.Contains('section') -and $record['section'] -is [string]) { $record['section'] } else { '' })
          taskId  = $(if ($record.Contains('taskId') -and $record['taskId'] -is [string]) { $record['taskId'] } else { '' })
        }
      }
      $checkins[[string]$key] = $records
    }
    $state.checkins = $checkins
  }
  if ($data.Contains('tasks') -and $data['tasks'] -is [System.Collections.IEnumerable] -and $data['tasks'] -isnot [string]) {
    $tasks = New-Object System.Collections.ArrayList
    foreach ($task in @($data['tasks'])) {
      if ($task -isnot [System.Collections.IDictionary]) { continue }
      if (-not $task.Contains('id') -or $task['id'] -isnot [string]) { continue }
      if (-not $task.Contains('template') -or $task['template'] -isnot [string]) { continue }
      $status = 'active'
      if ($task.Contains('status') -and @('done', 'expired', 'dropped') -contains $task['status']) { $status = $task['status'] }
      [void]$tasks.Add(@{
        id          = $task['id']
        template    = $task['template']
        item        = $(if ($task.Contains('item') -and $task['item'] -is [string]) { $task['item'] } else { '' })
        bonus       = [int](Repair-PetNumber ($(if ($task.Contains('bonus')) { $task['bonus'] } else { 15 })) 15 0)
        createdAt   = [long](Repair-PetNumber ($(if ($task.Contains('createdAt')) { $task['createdAt'] } else { (Get-PetNow) })) (Get-PetNow) 0)
        expiresAt   = [long](Repair-PetNumber ($(if ($task.Contains('expiresAt')) { $task['expiresAt'] } else { (Get-PetNow) })) (Get-PetNow) 0)
        completedAt = [long](Repair-PetNumber ($(if ($task.Contains('completedAt')) { $task['completedAt'] } else { 0 })) 0 0)
        status      = $status
      })
    }
    $state.tasks = @($tasks.ToArray())
  }
  if ($data.Contains('log') -and $data['log'] -is [System.Collections.IEnumerable] -and $data['log'] -isnot [string]) {
    $log = New-Object System.Collections.ArrayList
    foreach ($entry in @($data['log'])) {
      if ($entry -isnot [System.Collections.IDictionary]) { continue }
      if (-not $entry.Contains('kind') -or $entry['kind'] -isnot [string]) { continue }
      [void]$log.Add(@{
        at     = [long](Repair-PetNumber ($(if ($entry.Contains('at')) { $entry['at'] } else { (Get-PetNow) })) (Get-PetNow) 0)
        kind   = $entry['kind']
        points = [int](Repair-PetNumber ($(if ($entry.Contains('points')) { $entry['points'] } else { 0 })) 0 -1000)
      })
      if ($log.Count -ge 2000) { break }
    }
    $state.log = @($log.ToArray())
  }
  if ($data.Contains('diaries') -and $data['diaries'] -is [System.Collections.IDictionary]) {
    $diaries = @{}
    foreach ($key in @($data['diaries'].Keys)) {
      if ($key -notmatch '^\d{4}-\d{2}-\d{2}$') { continue }
      $entry = $data['diaries'][$key]
      if ($entry -isnot [System.Collections.IDictionary]) { continue }
      if (-not $entry.Contains('text') -or $entry['text'] -isnot [string]) { continue }
      $diaries[[string]$key] = @{
        text   = $entry['text']
        at     = [long](Repair-PetNumber ($(if ($entry.Contains('at')) { $entry['at'] } else { 0 })) 0 0)
        count  = [int](Repair-PetNumber ($(if ($entry.Contains('count')) { $entry['count'] } else { 0 })) 0 0)
        points = [int](Repair-PetNumber ($(if ($entry.Contains('points')) { $entry['points'] } else { 0 })) 0 0)
      }
    }
    $state.diaries = $diaries
  }
  if ($data.Contains('scores') -and $data['scores'] -is [System.Collections.IDictionary]) {
    $scores = @{}
    foreach ($key in @($data['scores'].Keys)) {
      if ($key -notmatch '^\d{4}-\d{2}-\d{2}$') { continue }
      $entry = $data['scores'][$key]
      if ($entry -isnot [System.Collections.IDictionary]) { continue }
      if (-not $entry.Contains('score')) { continue }
      $scores[[string]$key] = @{
        score    = [int](Repair-PetNumber $entry['score'] 0 0)
        mark     = $(if ($entry.Contains('mark') -and $entry['mark'] -is [string]) { $entry['mark'] } else { '' })
        checkins = [int](Repair-PetNumber ($(if ($entry.Contains('checkins')) { $entry['checkins'] } else { 0 })) 0 0)
        tasks    = [int](Repair-PetNumber ($(if ($entry.Contains('tasks')) { $entry['tasks'] } else { 0 })) 0 0)
        care     = [int](Repair-PetNumber ($(if ($entry.Contains('care')) { $entry['care'] } else { 0 })) 0 0)
        points   = [int](Repair-PetNumber ($(if ($entry.Contains('points')) { $entry['points'] } else { 0 })) 0 0)
        at       = [long](Repair-PetNumber ($(if ($entry.Contains('at')) { $entry['at'] } else { 0 })) 0 0)
        final    = [bool]($entry.Contains('final') -and $entry['final'])
        idle     = [bool]($entry.Contains('idle') -and $entry['idle'])
      }
    }
    $state.scores = $scores
  }
  if ($data.Contains('goals') -and $data['goals'] -is [System.Collections.IDictionary]) {
    $goals = @{}
    foreach ($key in @($data['goals'].Keys)) {
      if ($key -notmatch '^(daily|weekly|monthly):') { continue }
      $entry = $data['goals'][$key]
      if ($entry -isnot [System.Collections.IDictionary]) { continue }
      $goals[[string]$key] = @{
        at     = [long](Repair-PetNumber ($(if ($entry.Contains('at')) { $entry['at'] } else { 0 })) 0 0)
        reward = [int](Repair-PetNumber ($(if ($entry.Contains('reward')) { $entry['reward'] } else { 0 })) 0 0)
      }
    }
    $state.goals = $goals
  }
  if ($data.Contains('periodGoals') -and $data['periodGoals'] -is [System.Collections.IDictionary]) {
    $periodGoals = @{}
    foreach ($kind in @('weekly', 'monthly')) {
      if (-not $data['periodGoals'].Contains($kind)) { continue }
      $container = $data['periodGoals'][$kind]
      if ($container -isnot [System.Collections.IDictionary]) { continue }
      $items = New-Object System.Collections.ArrayList
      $rawItems = @()
      if ($container.Contains('items') -and $container['items'] -is [System.Collections.IEnumerable] -and $container['items'] -isnot [string]) {
        $rawItems = @($container['items'])
      }
      foreach ($item in $rawItems) {
        if ($item -isnot [System.Collections.IDictionary]) { continue }
        if (-not $item.Contains('title') -or $item['title'] -isnot [string] -or $item['title'].Trim().Length -eq 0) { continue }
        $itemId = if ($item.Contains('id') -and $item['id'] -is [string] -and $item['id'].Length -gt 0) { $item['id'] } else { New-PetId 'pgoal' }
        [void]$items.Add(@{
          id     = $itemId
          title  = $item['title'].Trim()
          done   = [bool]($item.Contains('done') -and $item['done'])
          doneAt = [long](Repair-PetNumber ($(if ($item.Contains('doneAt')) { $item['doneAt'] } else { 0 })) 0 0)
        })
      }
      $periodKey = ''
      if ($container.Contains('periodKey') -and $container['periodKey'] -is [string]) { $periodKey = $container['periodKey'] }
      $periodGoals[$kind] = @{ periodKey = $periodKey; items = @($items.ToArray()) }
    }
    $state.periodGoals = $periodGoals
  }
  if ($data.Contains('paws') -and $data['paws'] -is [System.Collections.IDictionary]) {
    $paws = @{}
    foreach ($key in @($data['paws'].Keys)) {
      if ($key -notmatch '^\d{4}-\d{2}-\d{2}$') { continue }
      $count = [int](Repair-PetNumber $data['paws'][$key] 0 0)
      if ($count -gt 0) { $paws[[string]$key] = $count }
    }
    $state.paws = $paws
  }
  if ($data.Contains('ui') -and $data['ui'] -is [System.Collections.IDictionary]) {
    $ui = $data['ui']
    if ($ui.Contains('left') -and $null -ne $ui['left']) { $state.ui.left = [int](Repair-PetNumber $ui['left'] 0 -10000) }
    if ($ui.Contains('top') -and $null -ne $ui['top']) { $state.ui.top = [int](Repair-PetNumber $ui['top'] 0 -10000) }
    if ($ui.Contains('dock') -and $ui['dock'] -is [string] -and @('top', 'bottom', 'left', 'right') -contains $ui['dock']) {
      $state.ui.dock = $ui['dock']
    }
    if ($ui.Contains('entranceAt')) { $state.ui.entranceAt = [long](Repair-PetNumber $ui['entranceAt'] 0 0) }
    if ($ui.Contains('entranceBoot') -and $ui['entranceBoot'] -is [string]) { $state.ui.entranceBoot = $ui['entranceBoot'] }
  }
  if ($data.Contains('settings') -and $data['settings'] -is [System.Collections.IDictionary]) {
    $settings = $data['settings']
    if ($settings.Contains('voice')) { $state.settings.voice = [bool]$settings['voice'] }
    if ($settings.Contains('voicePack') -and $settings['voicePack'] -is [string] -and $settings['voicePack'] -match '^[a-z0-9-]+$') {
      $state.settings.voicePack = [string]$settings['voicePack']
    }
    if ($settings.Contains('nudge')) { $state.settings.nudge = [bool]$settings['nudge'] }
    if ($settings.Contains('nudgeDay') -and $settings['nudgeDay'] -is [string] -and $settings['nudgeDay'] -match '^\d{4}-\d{2}-\d{2}$') {
      $state.settings.nudgeDay = [string]$settings['nudgeDay']
    }
    if ($settings.Contains('levelSeen')) { $state.settings.levelSeen = [int](Repair-PetNumber $settings['levelSeen'] 0 0) }
  }
  return $state
}

function Save-PetState {
  param($State, [string]$Path = (Get-PetDataPath))
  $dir = Split-Path -Parent $Path
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $State.updatedAt = Get-PetNow
  $json = $State | ConvertTo-Json -Depth 12
  $temp = $Path + '.tmp'
  Set-Content -LiteralPath $temp -Value $json -Encoding UTF8
  Move-Item -LiteralPath $temp -Destination $Path -Force
}

# ---------------------------------------------------------------- 只读计算

function Get-PetCare {
  param($State, [long]$Now = (Get-PetNow))
  $fedFrom = if ($State.cat.lastFedAt -gt 0) { $State.cat.lastFedAt } else { $State.cat.createdAt }
  $washedFrom = if ($State.cat.lastWashedAt -gt 0) { $State.cat.lastWashedAt } else { $State.cat.createdAt }
  $hungry = ($Now - $fedFrom) -ge $script:PetDayMs
  $smelly = ($Now - $washedFrom) -ge $script:PetWeekMs
  # 玩耍只影响那一段互动动画，结束后回到平时的样子
  $mood = 'calm'
  if ($smelly) { $mood = 'smelly' } elseif ($hungry) { $mood = 'hungry' }
  return @{ hungry = $hungry; smelly = $smelly; mood = $mood }
}

function Get-PetLevel {
  param($State)
  return 1 + [math]::Floor($State.cat.totalEarned / 100)
}

function Get-PetLevelProgress {
  param($State)
  return [int]($State.cat.totalEarned % 100)
}

# 等级不是光涨数字：每一级给一个可见的“它会的新本事”
function Get-PetLevelTitle {
  param($State)
  $level = Get-PetLevel $State
  if ($level -ge 8) { return '老伙计' }
  if ($level -ge 6) { return '会击掌' }
  if ($level -ge 5) { return '会握手' }
  if ($level -ge 4) { return '会踩奶' }
  if ($level -ge 3) { return '会翻肚皮' }
  if ($level -ge 2) { return '会蹭头' }
  return '刚认识'
}

# 今天之前最后一次打卡是几天前；今天已经打过卡或者从没打过都返回 0
function Get-PetGapDays {
  param($State, [long]$Now = (Get-PetNow))
  $today = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime.Date
  $todayKey = $today.ToString('yyyy-MM-dd')
  if ($State.checkins.ContainsKey($todayKey) -and $State.checkins[$todayKey].Count -gt 0) { return 0 }
  $cursor = $today.AddDays(-1)
  for ($days = 1; $days -le 365; $days += 1) {
    if ($State.checkins.ContainsKey($cursor.ToString('yyyy-MM-dd'))) { return $days }
    $cursor = $cursor.AddDays(-1)
  }
  return 0
}

function Get-PetTodayProgress {
  param($State, [long]$Now = (Get-PetNow))
  $key = Get-PetDateKey $Now
  $today = if ($State.checkins.ContainsKey($key)) { $State.checkins[$key] } else { @{} }
  $total = 0
  $done = 0
  foreach ($section in $State.sections) {
    foreach ($item in $section.items) {
      $total += 1
      if ($today.ContainsKey($item.id)) { $done += 1 }
    }
  }
  return @{ done = $done; total = $total }
}

function Get-PetTodayRecordCount {
  param($State, [long]$Now = (Get-PetNow))
  $key = Get-PetDateKey $Now
  if (-not $State.checkins.ContainsKey($key)) { return 0 }
  return $State.checkins[$key].Count
}

function Get-PetDayPoints {
  param($State, [string]$DateKey)
  $sum = 0
  foreach ($entry in $State.log) {
    if ($entry.points -gt 0 -and (Get-PetDateKey $entry.at) -eq $DateKey) { $sum += $entry.points }
  }
  return $sum
}

function Get-PetActiveTasks {
  param($State, [long]$Now = (Get-PetNow))
  return @($State.tasks | Where-Object { $_.status -eq 'active' -and $_.expiresAt -gt $Now } | Sort-Object expiresAt)
}

function Get-PetStreak {
  param($State, [long]$Now = (Get-PetNow))
  $cursor = (Get-Date).Date
  $hasToday = $State.checkins.ContainsKey($cursor.ToString('yyyy-MM-dd'))
  if (-not $hasToday) { $cursor = $cursor.AddDays(-1) }
  $count = 0
  while ($count -lt 500) {
    $key = $cursor.ToString('yyyy-MM-dd')
    if (-not $State.checkins.ContainsKey($key) -or $State.checkins[$key].Count -eq 0) { break }
    $count += 1
    $cursor = $cursor.AddDays(-1)
  }
  return $count
}

function Get-PetWeekDays {
  param([long]$Now = (Get-PetNow))
  $today = (Get-Date).Date
  $list = New-Object System.Collections.ArrayList
  for ($index = 6; $index -ge 0; $index -= 1) {
    $day = $today.AddDays(-$index)
    [void]$list.Add(@{ key = $day.ToString('yyyy-MM-dd'); label = $day.ToString('M/d'); weekday = [int]$day.DayOfWeek })
  }
  return @($list.ToArray())
}

function Get-PetWeekStart {
  param([long]$Now = (Get-PetNow))
  $today = (Get-Date).Date
  $offset = (([int]$today.DayOfWeek) + 6) % 7
  return $today.AddDays(-$offset)
}

function Get-PetWeekSummary {
  param($State, [long]$Now = (Get-PetNow))
  $start = Get-PetWeekStart $Now
  $startMs = ([DateTimeOffset]$start).ToUnixTimeMilliseconds()
  $total = 0
  $activeDays = 0
  $bySection = @{}
  $bestCount = 0
  $bestWeekday = -1
  for ($index = 0; $index -lt 7; $index += 1) {
    $day = $start.AddDays($index)
    $key = $day.ToString('yyyy-MM-dd')
    if (-not $State.checkins.ContainsKey($key)) { continue }
    $records = $State.checkins[$key]
    $count = $records.Count
    if ($count -le 0) { continue }
    $total += $count
    $activeDays += 1
    if ($count -gt $bestCount) { $bestCount = $count; $bestWeekday = [int]$day.DayOfWeek }
    foreach ($itemId in @($records.Keys)) {
      $name = $records[$itemId].section
      if ([string]::IsNullOrWhiteSpace($name)) { $name = '—' }
      if ($bySection.ContainsKey($name)) { $bySection[$name] += 1 } else { $bySection[$name] = 1 }
    }
  }
  $tasksDone = 0
  foreach ($task in $State.tasks) {
    if ($task.status -eq 'done' -and $task.completedAt -ge $startMs) { $tasksDone += 1 }
  }
  $points = 0
  foreach ($entry in $State.log) {
    if ($entry.points -gt 0 -and $entry.at -ge $startMs) { $points += $entry.points }
  }
  $sections = @($bySection.GetEnumerator() | Sort-Object -Property Value -Descending | ForEach-Object { @{ name = $_.Key; count = $_.Value } })
  return @{
    start = $start; total = $total; activeDays = $activeDays; tasksDone = $tasksDone
    points = $points; bestCount = $bestCount; bestWeekday = $bestWeekday; bySection = $sections
  }
}

# ---------------------------------------------------------------- 每日评分
# 一天结束时小猫给这一天打分，分数存进 state.scores；图表和面板都读这里。
# 白天打开记录时，今天的分数是实时算的（不写入），0 点后才落盘成最终分。

function Get-PetGrade {
  param([double]$Score)
  $value = [math]::Round($Score)
  if ($value -ge 90) { return @{ mark = 'S'; name = '闪闪发光'; tone = 'great'; comment = '这一天几乎全勤，我把爪子都拍红了。' } }
  if ($value -ge 78) { return @{ mark = 'A'; name = '很棒'; tone = 'good'; comment = '很棒的一天，我记在小本子上了。' } }
  if ($value -ge 62) { return @{ mark = 'B'; name = '不错'; tone = 'ok'; comment = '还不错，明天要不要再多打一条？' } }
  if ($value -ge 45) { return @{ mark = 'C'; name = '还行'; tone = 'ok'; comment = '有一点点松散，明天一起把节奏找回来。' } }
  if ($value -ge 25) { return @{ mark = 'D'; name = '有点松'; tone = 'low'; comment = '今天有点冷清，我有点想你。' } }
  if ($value -gt 0) { return @{ mark = 'E'; name = '刚起步'; tone = 'low'; comment = '只迈了一小步，但也是开始。' } }
  return @{ mark = 'F'; name = '空档'; tone = 'none'; comment = '这一天没有打卡，明天重新开始吧。' }
}

# 以某一天为终点的连续打卡天数（补算历史某天的分数时不能用“今天”的连续天数）
function Get-PetStreakEnding {
  param($State, [string]$DateKey)
  $cursor = [datetime]::ParseExact($DateKey, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
  $count = 0
  while ($count -lt 500) {
    $key = $cursor.ToString('yyyy-MM-dd')
    if (-not $State.checkins.ContainsKey($key) -or $State.checkins[$key].Count -eq 0) { break }
    $count += 1
    $cursor = $cursor.AddDays(-1)
  }
  return $count
}

# 一次把打卡 / 任务 / 照顾 / 积分按天索引好，算整年图表时不用反复扫日志
function New-PetDailyIndex {
  param($State)
  $checkins = @{}
  if ($State.ContainsKey('checkins') -and $null -ne $State.checkins) {
    foreach ($key in @($State.checkins.Keys)) {
      $day = $State.checkins[$key]
      if ($null -eq $day) { continue }
      $checkins[[string]$key] = [int]$day.Count
    }
  }
  $tasks = @{}
  if ($State.ContainsKey('tasks') -and $null -ne $State.tasks) {
    foreach ($task in @($State.tasks)) {
      if ($task.status -ne 'done' -or $task.completedAt -le 0) { continue }
      $key = Get-PetDateKey $task.completedAt
      if ($tasks.ContainsKey($key)) { $tasks[$key] += 1 } else { $tasks[$key] = 1 }
    }
  }
  $care = @{}
  $points = @{}
  if ($State.ContainsKey('log') -and $null -ne $State.log) {
    foreach ($entry in @($State.log)) {
      $key = Get-PetDateKey $entry.at
      if ($entry.points -gt 0) {
        if ($points.ContainsKey($key)) { $points[$key] += [int]$entry.points } else { $points[$key] = [int]$entry.points }
      }
      if (-not $care.ContainsKey($key)) { $care[$key] = @{ feed = 0; wash = 0; play = 0 } }
      if ($care[$key].ContainsKey($entry.kind)) { $care[$key][$entry.kind] += 1 }
    }
  }
  return @{ checkins = $checkins; tasks = $tasks; care = $care; points = $points }
}

function Get-PetDayScoreFrom {
  param($State, $Index, [string]$DateKey)
  $checkins = 0
  if ($Index.checkins.ContainsKey($DateKey)) { $checkins = [int]$Index.checkins[$DateKey] }
  $taskCount = 0
  if ($Index.tasks.ContainsKey($DateKey)) { $taskCount = [int]$Index.tasks[$DateKey] }
  $points = 0
  if ($Index.points.ContainsKey($DateKey)) { $points = [int]$Index.points[$DateKey] }
  $care = @{ feed = 0; wash = 0; play = 0 }
  if ($Index.care.ContainsKey($DateKey)) {
    $raw = $Index.care[$DateKey]
    foreach ($kind in @('feed', 'wash', 'play')) {
      if ($raw.ContainsKey($kind)) { $care[$kind] = [int]$raw[$kind] }
    }
  }
  $careKinds = 0
  $careCount = 0
  foreach ($kind in @('feed', 'wash', 'play')) {
    $careCount += $care[$kind]
    if ($care[$kind] -gt 0) { $careKinds += 1 }
  }
  $records = if ($State.checkins.ContainsKey($DateKey)) { $State.checkins[$DateKey] } else { @{} }
  $totalItems = 0
  $done = 0
  foreach ($section in @($State.sections)) {
    foreach ($item in @($section.items)) {
      $totalItems += 1
      if ($records.ContainsKey($item.id)) { $done += 1 }
    }
  }
  # 打卡目标按“当天所有条目都打完”来算，最多 4 条
  $goal = $script:PetScoreTargets.checkins
  if ($totalItems -gt 0) { $goal = [math]::Min($totalItems, $script:PetScoreTargets.checkins) }
  $checkinPart = [math]::Round([math]::Min(1.0, $checkins / $goal) * 40, 1)
  $completionPart = 0.0
  if ($totalItems -gt 0) { $completionPart = [math]::Round(($done / $totalItems) * 20, 1) }
  $taskPart = [math]::Round([math]::Min(1.0, $taskCount / $script:PetScoreTargets.tasks) * 20, 1)
  $carePart = [math]::Round([math]::Min(1.0, $careKinds / $script:PetScoreTargets.care) * 10, 1)
  $streak = Get-PetStreakEnding $State $DateKey
  $streakPart = [math]::Round([math]::Min(1.0, $streak / $script:PetScoreTargets.streak) * 10, 1)
  $total = [int][math]::Round($checkinPart + $completionPart + $taskPart + $carePart + $streakPart)
  $total = [math]::Max(0, [math]::Min(100, $total))
  $grade = Get-PetGrade $total
  $active = ($checkins -gt 0) -or ($taskCount -gt 0) -or ($careCount -gt 0)
  return @{
    key        = $DateKey
    score      = $total
    mark       = $grade.mark
    grade      = $grade.name
    tone       = $grade.tone
    comment    = $grade.comment
    checkins   = $checkins
    done       = $done
    totalItems = $totalItems
    tasks      = $taskCount
    care       = $care
    careCount  = $careCount
    points     = $points
    streak     = $streak
    active     = $active
    parts      = @(
      @{ key = 'checkin'; label = '打卡'; got = $checkinPart; max = 40 }
      @{ key = 'completion'; label = '完成度'; got = $completionPart; max = 20 }
      @{ key = 'task'; label = '临时任务'; got = $taskPart; max = 20 }
      @{ key = 'care'; label = '照顾'; got = $carePart; max = 10 }
      @{ key = 'streak'; label = '连续'; got = $streakPart; max = 10 }
    )
  }
}

function Get-PetDayScore {
  param($State, [string]$DateKey)
  return Get-PetDayScoreFrom $State (New-PetDailyIndex $State) $DateKey
}

# 存过分的日子直接用存档分（历史分数不会因为改了公式而变化）
function Get-PetDayScoreView {
  param($State, $Index, [string]$DateKey)
  $stored = if ($State.scores.ContainsKey($DateKey)) { $State.scores[$DateKey] } else { $null }
  if ($null -ne $stored) {
    $idle = $false
    if ($stored -is [System.Collections.IDictionary] -and $stored.Contains('idle')) { $idle = [bool]$stored['idle'] }
    return @{
      key    = $DateKey
      score  = [int]$stored.score
      mark   = $stored.mark
      active = (-not $idle)
      idle   = $idle
      stored = $true
      live   = $false
    }
  }
  $computed = Get-PetDayScoreFrom $State $Index $DateKey
  if (-not $computed.active) {
    return @{ key = $DateKey; score = -1; mark = ''; active = $false; idle = $false; stored = $false; live = $false }
  }
  return @{ key = $DateKey; score = [int]$computed.score; mark = $computed.mark; active = $true; idle = $false; stored = $false; live = $true }
}

# 0 点后给昨天（以及这几天漏算的日子）补上最终分；只在第一次补昨天时提醒
function Update-PetScores {
  param($State, [long]$Now = (Get-PetNow), [int]$Lookback = 60)
  if (-not $State.ContainsKey('scores') -or $null -eq $State.scores) { $State.scores = @{} }
  $index = New-PetDailyIndex $State
  $today = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime.Date
  $createdKey = Get-PetDateKey $State.cat.createdAt
  $changed = $false
  $notify = $false
  $scored = $null
  for ($offset = 1; $offset -le $Lookback; $offset += 1) {
    $key = $today.AddDays(-$offset).ToString('yyyy-MM-dd')
    $existing = if ($State.scores.ContainsKey($key)) { $State.scores[$key] } else { $null }
    if ($null -ne $existing -and [bool]$existing.final) { continue }
    $score = Get-PetDayScoreFrom $State $index $key
    # 没活动的日子也要留档（0 分、idle），不然缺勤在图表和平均分里会凭空消失；
    # 但只从领养那天开始记，别把领养前的日子算成缺勤。
    if (-not $score.active -and $null -eq $existing) {
      if ($key -lt $createdKey) { continue }
      $State.scores[$key] = @{
        score    = 0
        mark     = ''
        checkins = 0
        tasks    = 0
        care     = 0
        points   = 0
        at       = $Now
        final    = $true
        idle     = $true
      }
      $changed = $true
      continue
    }
    if (-not $score.active -and $null -ne $existing) {
      # 手动打过分但当天其实没活动：收尾成 0 分的缺勤日
      $State.scores[$key] = @{
        score = 0; mark = ''; checkins = 0; tasks = 0; care = 0; points = 0
        at = $Now; final = $true; idle = $true
      }
      $changed = $true
      continue
    }
    $State.scores[$key] = @{
      score    = $score.score
      mark     = $score.mark
      checkins = $score.checkins
      tasks    = $score.tasks
      care     = $score.careCount
      points   = $score.points
      at       = $Now
      final    = $true
    }
    $changed = $true
    if ($offset -eq 1) {
      $notify = $true
      $scored = $score
    }
  }
  $key = $today.ToString('yyyy-MM-dd')
  return @{ Changed = $changed; Notify = $notify; Score = $scored; Key = $key }
}

# 右键「给今天评分」：先算一次并记下来，0 点后会被最终分覆盖
function Set-PetManualScore {
  param($State, [long]$Now = (Get-PetNow))
  if (-not $State.ContainsKey('scores') -or $null -eq $State.scores) { $State.scores = @{} }
  $key = Get-PetDateKey $Now
  $score = Get-PetDayScore $State $key
  $State.scores[$key] = @{
    score    = $score.score
    mark     = $score.mark
    checkins = $score.checkins
    tasks    = $score.tasks
    care     = $score.careCount
    points   = $score.points
    at       = $Now
    final    = $false
  }
  return $score
}

# ---------------------------------------------------------------- 周 / 月 / 年报告

function Get-PetDayScoreRange {
  param($State, $Index, [datetime]$From, [datetime]$To, [long]$Now = (Get-PetNow))
  $todayKey = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime.ToString('yyyy-MM-dd')
  $days = New-Object System.Collections.ArrayList
  $cursor = $From.Date
  while ($cursor -le $To.Date) {
    $key = $cursor.ToString('yyyy-MM-dd')
    $view = Get-PetDayScoreView $State $Index $key
    $score = Get-PetDayScoreFrom $State $Index $key
    [void]$days.Add(@{
      key        = $key
      date       = $cursor
      score      = [int]$view.score
      mark       = $view.mark
      active     = $view.active
      idle       = $view.idle
      stored     = $view.stored
      live       = $view.live
      today      = ($key -eq $todayKey)
      checkins   = $score.checkins
      tasks      = $score.tasks
      points     = $score.points
      totalItems = $score.totalItems
      done       = $score.done
    })
    $cursor = $cursor.AddDays(1)
  }
  return @($days.ToArray())
}

# Kind: week / month / year；Shift: 0 是当前这一段，-1 是上一段
function Get-PetReport {
  param($State, [string]$Kind = 'week', [long]$Now = (Get-PetNow), [int]$Shift = 0)
  $period = 'week'
  if ($null -ne $Kind) { $period = ([string]$Kind).ToLowerInvariant() }
  if (@('week', 'month', 'year') -notcontains $period) { $period = 'week' }
  $maxShift = 52
  if ($period -eq 'month') { $maxShift = 60 }
  if ($period -eq 'year') { $maxShift = 8 }
  $offsetShift = [int]$Shift
  if ($offsetShift -gt 0) { $offsetShift = 0 }
  if ($offsetShift -lt -$maxShift) { $offsetShift = -$maxShift }
  $shift = $offsetShift
  $today = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime.Date
  $index = New-PetDailyIndex $State

  $start = $today
  $end = $today
  $title = ''
  $subtitle = ''
  $buckets = New-Object System.Collections.ArrayList

  if ($period -eq 'week') {
    $start = $today.AddDays(-((([int]$today.DayOfWeek) + 6) % 7)).AddDays(7 * $shift)
    $end = $start.AddDays(6)
    $title = $start.ToString('M/d') + ' – ' + $end.ToString('M/d')
    $subtitle = '本周'
    if ($shift -eq -1) { $subtitle = '上周' }
    elseif ($shift -lt -1) { $subtitle = (-$shift).ToString() + ' 周前' }
    $days = Get-PetDayScoreRange $State $index $start $end $Now
    $weekNames = @('日', '一', '二', '三', '四', '五', '六')
    foreach ($day in $days) {
      $dayTip = '没有记录'
      if ($day.idle) { $dayTip = '没来 · 0 分' }
      elseif ($day.score -ge 0) { $dayTip = "$($day.score) 分" }
      [void]$buckets.Add(@{
        label   = $weekNames[[int]$day.date.DayOfWeek]
        sub     = $day.date.ToString('M/d')
        score   = $day.score
        active  = $day.active
        idle    = $day.idle
        today   = $day.today
        tooltip = ($day.date.ToString('M/d') + ' · ' + $dayTip)
      })
    }
  } elseif ($period -eq 'month') {
    $anchor = [datetime]::new($today.Year, $today.Month, 1).AddMonths($shift)
    $start = $anchor
    $end = $anchor.AddMonths(1).AddDays(-1)
    $title = $anchor.ToString('yyyy 年 M 月')
    $subtitle = '本月'
    if ($shift -eq -1) { $subtitle = '上月' }
    elseif ($shift -lt -1) { $subtitle = (-$shift).ToString() + ' 个月前' }
    $days = Get-PetDayScoreRange $State $index $start $end $Now
    foreach ($day in $days) {
      $dayTip = '没有记录'
      if ($day.idle) { $dayTip = '没来 · 0 分' }
      elseif ($day.score -ge 0) { $dayTip = "$($day.score) 分" }
      [void]$buckets.Add(@{
        label   = [string]$day.date.Day
        sub     = ''
        score   = $day.score
        active  = $day.active
        idle    = $day.idle
        today   = $day.today
        tooltip = ($day.date.ToString('M/d') + ' · ' + $dayTip)
      })
    }
  } else {
    $year = $today.Year + $shift
    $start = [datetime]::new($year, 1, 1)
    $end = [datetime]::new($year, 12, 31)
    $title = $year.ToString() + ' 年'
    $subtitle = '今年'
    if ($shift -eq -1) { $subtitle = '去年' }
    elseif ($shift -lt -1) { $subtitle = (-$shift).ToString() + ' 年前' }
    $days = Get-PetDayScoreRange $State $index $start $end $Now
    for ($month = 1; $month -le 12; $month += 1) {
      $monthDays = @($days | Where-Object { $_.date.Month -eq $month -and $_.score -ge 0 -and -not $_.idle })
      $monthIdle = @($days | Where-Object { $_.date.Month -eq $month -and $_.idle }).Count
      $sum = 0
      foreach ($day in $monthDays) { $sum += $day.score }
      $monthScore = -1
      if ($monthDays.Count -gt 0) { $monthScore = [int][math]::Round($sum / $monthDays.Count) }
      $tooltip = "$month 月 · 没有记录"
      if ($monthScore -ge 0) {
        $tooltip = "$month 月 · 平均 $monthScore 分 · 打卡 $($monthDays.Count) 天"
        if ($monthIdle -gt 0) { $tooltip = $tooltip + " · 缺勤 $monthIdle 天" }
      }
      [void]$buckets.Add(@{
        label   = $month.ToString() + '月'
        sub     = ''
        score   = $monthScore
        active  = ($monthDays.Count -gt 0)
        idle    = $false
        today   = ($today.Year -eq $year -and $today.Month -eq $month)
        tooltip = $tooltip
      })
    }
  }

  # 汇总
  $scored = @($days | Where-Object { $_.score -ge 0 })
  $activeDays = @($days | Where-Object { $_.active })
  $idleDays = @($scored | Where-Object { $_.idle })
  $sum = 0
  $checkins = 0
  $tasks = 0
  $points = 0
  foreach ($day in $scored) { $sum += $day.score }
  foreach ($day in $days) {
    $checkins += $day.checkins
    $tasks += $day.tasks
    $points += $day.points
  }
  $avg = 0
  if ($scored.Count -gt 0) { $avg = [int][math]::Round($sum / $scored.Count) }
  $best = $null
  $worst = $null
  foreach ($day in $scored) {
    if ($null -eq $best -or $day.score -gt $best.score) { $best = $day }
    if ($null -eq $worst -or $day.score -lt $worst.score) { $worst = $day }
  }
  $marks = @{}
  foreach ($mark in @('S', 'A', 'B', 'C', 'D', 'E', 'F')) { $marks[$mark] = 0 }
  foreach ($day in $scored) {
    if ($day.idle) { continue }
    $grade = Get-PetGrade $day.score
    if ($marks.ContainsKey($grade.mark)) { $marks[$grade.mark] += 1 }
  }
  $bestDay = $null
  if ($null -ne $best) { $bestDay = @{ key = $best.key; label = $best.date.ToString('M/d'); score = $best.score } }
  $comment = '这段时间还没有记录，今天开始吧。'
  if ($scored.Count -gt 0) {
    if ($avg -ge 78) { $comment = '状态很好，小猫都胖了一点点。' }
    elseif ($avg -ge 62) { $comment = '整体不错，保持住这个节奏。' }
    elseif ($avg -ge 45) { $comment = '有几天比较松散，明天补回来就好。' }
    elseif ($idleDays.Count -gt $activeDays.Count) { $comment = '缺勤比打卡还多，小猫一直在等你。' }
    else { $comment = '这段时间有点冷清，小猫有点想你。' }
  }
  return @{
    kind       = $period
    shift      = $shift
    canPrev    = ($shift -gt -$maxShift)
    canNext    = ($shift -lt 0)
    title      = $title
    subtitle   = $subtitle
    start      = $start
    end        = $end
    buckets    = @($buckets.ToArray())
    days       = @($days)
    stats      = @{
      avg        = $avg
      avgLabel   = $(if ($scored.Count -gt 0) { [string]$avg } else { '—' })
      scoredDays = $scored.Count
      activeDays = $activeDays.Count
      idleDays   = $idleDays.Count
      totalDays  = @($days).Count
      checkins   = $checkins
      tasks      = $tasks
      points     = $points
      marks      = $marks
      best       = $bestDay
      worst      = $(if ($null -ne $worst) { @{ key = $worst.key; label = $worst.date.ToString('M/d'); score = $worst.score } } else { $null })
    }
    comment    = $comment
    grade      = (Get-PetGrade $avg)
  }
}

function Format-PetDuration {
  param([long]$Ms)
  if ($Ms -lt 0) { $Ms = 0 }
  $minutes = [math]::Ceiling($Ms / 60000)
  if ($minutes -lt 60) { return "$([int][math]::Max(1, $minutes)) 分钟" }
  $hours = [math]::Floor($minutes / 60)
  $rest = $minutes % 60
  if ($rest -eq 0) { return "$hours 小时" }
  return "$hours 小时 $rest 分"
}

function Get-PetTaskTitle {
  param($Task)
  $item = $Task.item
  switch ($Task.template) {
    'note' { return "用一句话记下「$item」今天的小收获" }
    'share' { return "把「$item」的成果讲给一个人听" }
    'extra' { return "为「$item」再多坚持 10 分钟" }
    'review' { return "睡前回想「$item」，写下 3 个关键词" }
    default { return "再为「$item」做一件小事" }
  }
}

function Get-PetLine {
  param($State, $Care, [long]$Now = (Get-PetNow))
  if ($Care.smelly) { return '身上有点味道，想洗个澡' }
  if ($Care.hungry) { return '肚子好饿…想吃点东西' }
  $gap = Get-PetGapDays $State $Now
  if ($gap -ge 2 -and (Get-PetTodayRecordCount $State $Now) -eq 0) {
    return "你 $gap 天没来了…今天先勾一条，就一条"
  }
  $progress = Get-PetTodayProgress $State $Now
  if ($progress.total -gt 0 -and $progress.done -ge $progress.total) { return '今天的打卡全部完成，真棒' }
  if ($progress.done -gt 0) { return "今天完成 $($progress.done)/$($progress.total)，继续" }
  return '今天也一起加油吧'
}

function Test-PetDayActivity {
  param($State, [string]$DateKey)
  if ($State.checkins.ContainsKey($DateKey) -and $State.checkins[$DateKey].Count -gt 0) { return $true }
  foreach ($task in $State.tasks) {
    if ($task.status -eq 'done' -and (Get-PetDateKey $task.completedAt) -eq $DateKey) { return $true }
  }
  return $false
}

# 写一天的日记：把当天的数据翻译成具体的句子，不再复读同一段模板
function New-PetDiary {
  param($State, [string]$DateKey, [long]$Now = (Get-PetNow), [switch]$Final)
  $records = if ($State.checkins.ContainsKey($DateKey)) { $State.checkins[$DateKey] } else { @{} }
  $titles = New-Object System.Collections.ArrayList
  foreach ($itemId in @($records.Keys)) {
    $title = $records[$itemId].title
    if (-not [string]::IsNullOrWhiteSpace($title)) { [void]$titles.Add($title) }
  }
  $tasksDone = 0
  foreach ($task in $State.tasks) {
    if ($task.status -eq 'done' -and (Get-PetDateKey $task.completedAt) -eq $DateKey) { $tasksDone += 1 }
  }
  $points = Get-PetDayPoints $State $DateKey
  $care = @{ feed = 0; wash = 0; play = 0 }
  foreach ($entry in $State.log) {
    if ((Get-PetDateKey $entry.at) -eq $DateKey -and $care.ContainsKey($entry.kind)) { $care[$entry.kind] += 1 }
  }
  $careParts = @()
  if ($care.feed -gt 0) { $careParts += "喂食 $($care.feed) 次" }
  if ($care.wash -gt 0) { $careParts += "洗漱 $($care.wash) 次" }
  if ($care.play -gt 0) { $careParts += "玩耍 $($care.play) 次" }

  $date = [datetime]::ParseExact($DateKey, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
  $lines = New-Object System.Collections.ArrayList
  [void]$lines.Add("$($date.Month) 月 $($date.Day) 日 · $($State.cat.name)")

  $goalTitles = @{ daily = '每日任务'; weekly = '周打卡任务'; monthly = '月打卡任务' }
  $doneGoals = @()
  if ($State.ContainsKey('goals') -and $null -ne $State.goals) {
    foreach ($goalKey in @($State.goals.Keys)) {
      $goalEntry = $State.goals[$goalKey]
      if ((Get-PetDateKey $goalEntry.at) -ne $DateKey) { continue }
      $tier = ([string]$goalKey -split ':')[0]
      if ($goalTitles.ContainsKey($tier)) { $doneGoals += $goalTitles[$tier] }
    }
  }

  if ($titles.Count -eq 0) {
    [void]$lines.Add('今天没有打卡，也没有临时任务。')
    if ($careParts.Count -gt 0) { [void]$lines.Add('不过你照顾了我：' + ($careParts -join '、') + '。') }
  } else {
    $sample = (@($titles | Select-Object -First 3) -join '、')
    $more = ''
    if ($titles.Count -gt 3) { $more = ' 等' }
    $totalItems = 0
    foreach ($section in $State.sections) {
      foreach ($item in $section.items) { $totalItems += 1 }
    }
    $left = [math]::Max(0, $totalItems - $titles.Count)
    $headline = "今天打了 $($titles.Count) 条卡：$sample$more。"
    if ($totalItems -gt 0 -and $left -gt 0) { $headline = $headline + "清单上还差 $left 条。" }
    elseif ($totalItems -gt 0) { $headline = $headline + '清单全打满了。' }
    [void]$lines.Add($headline)
    if ($tasksDone -gt 0) { [void]$lines.Add("完成临时任务 $tasksDone 个，今天一共赚了 $points 积分。") }
    elseif ($points -gt 0) { [void]$lines.Add("今天赚了 $points 积分。") }
    if ($doneGoals.Count -gt 0) { [void]$lines.Add('今天完成了：' + ($doneGoals -join '、') + '。') }
    if ($careParts.Count -gt 0) { [void]$lines.Add('你照顾了我：' + ($careParts -join '、') + '。') }
  }

  # 连续 / 断签：把“坚持”讲清楚
  if ($titles.Count -gt 0) {
    $streak = Get-PetStreakEnding $State $DateKey
    $gapBefore = 0
    $cursor = $date.AddDays(-1)
    for ($days = 1; $days -le 365; $days += 1) {
      if ($State.checkins.ContainsKey($cursor.ToString('yyyy-MM-dd'))) { $gapBefore = $days; break }
      $cursor = $cursor.AddDays(-1)
    }
    if ($streak -ge 2) { [void]$lines.Add("已经连续第 $streak 天了，节奏在。") }
    elseif ($gapBefore -ge 2) { [void]$lines.Add('停了 ' + ($gapBefore - 1) + ' 天，今天又接上了。') }
  }

  $dayScore = Get-PetDayScore $State $DateKey
  if ($dayScore.active) { [void]$lines.Add("今天 $($dayScore.score) 分 · $($dayScore.mark)。") }

  # 下一天的具体建议：只说一条，别灌鸡汤
  if ($titles.Count -eq 0) {
    [void]$lines.Add('明天先勾一条，哪怕只学 5 分钟，也算数。')
  } else {
    $firstTodo = ''
    foreach ($section in $State.sections) {
      foreach ($item in $section.items) {
        if (-not $records.ContainsKey($item.id)) { $firstTodo = [string]$item.title; break }
      }
      if ($firstTodo -ne '') { break }
    }
    if ($firstTodo -ne '') { [void]$lines.Add("明天先把「$firstTodo」勾掉。") }
    else { [void]$lines.Add('清单全打满了，明天可以加一条新的。') }
  }

  if ($titles.Count -eq 0) {
    $moods = @(
      '心情：今天有点安静，明天来陪我坐一会儿吧。',
      '心情：有点无聊，明天陪我一会儿吧。',
      '心情：一个人在窗边趴了一天，明天理理我。'
    )
    [void]$lines.Add($moods[$date.Day % 3])
  } elseif ($dayScore.score -ge 78) {
    [void]$lines.Add('心情：被你惦记着，尾巴一直翘着。')
  } elseif ($dayScore.score -ge 45) {
    [void]$lines.Add('心情：还行，明天再稳一点点。')
  } else {
    [void]$lines.Add('心情：有点没精神，明天多陪我一会儿吧。')
  }

  return @{
    key    = $DateKey
    text   = ($lines -join "`n")
    at     = $Now
    count  = $titles.Count
    points = $points
  }
}

# 23 点后写今天的日记；顺手补上昨天漏掉的。返回 Changed/Notify 决定是否存档与提示。
function Update-PetDiary {
  param($State, [long]$Now = (Get-PetNow))
  if (-not $State.ContainsKey('diaries')) { $State.diaries = @{} }
  $changed = $false
  $notify = $false
  $moment = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime
  $yKey = $moment.Date.AddDays(-1).ToString('yyyy-MM-dd')
  if (-not $State.diaries.ContainsKey($yKey) -and (Test-PetDayActivity $State $yKey)) {
    $State.diaries[$yKey] = New-PetDiary $State $yKey -Now $Now -Final
    $changed = $true
  }
  $todayKey = $moment.ToString('yyyy-MM-dd')
  if ($moment.Hour -ge 23) {
    $fresh = New-PetDiary $State $todayKey -Now $Now
    $existing = if ($State.diaries.ContainsKey($todayKey)) { $State.diaries[$todayKey] } else { $null }
    if ($null -eq $existing) {
      $State.diaries[$todayKey] = $fresh
      $changed = $true
      $notify = $true
    } elseif ($existing.text -ne $fresh.text) {
      $State.diaries[$todayKey] = $fresh
      $changed = $true
      $notify = $true
    }
  }
  return @{ Changed = $changed; Notify = $notify; Key = $todayKey }
}

function Get-PetLatestDiary {
  param($State)
  if (-not $State.ContainsKey('diaries') -or $null -eq $State.diaries) { return $null }
  $best = $null
  foreach ($key in @($State.diaries.Keys)) {
    if ($null -eq $best -or [string]$key -gt [string]$best.key) {
      $best = @{ key = [string]$key; text = $State.diaries[$key].text; at = $State.diaries[$key].at }
    }
  }
  return $best
}

# ---------------------------------------------------------------- 周期打卡任务
# 每天 / 每周 / 每月累计打卡条数达标就发一次奖励；周期键变化后重新开始。

function Get-PetPeriodKey {
  param([string]$Kind, [long]$Now = (Get-PetNow))
  $moment = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime
  switch ($Kind) {
    'daily' { return $moment.ToString('yyyy-MM-dd') }
    'weekly' {
      $offset = (([int]$moment.DayOfWeek) + 6) % 7
      return $moment.Date.AddDays(-$offset).ToString('yyyy-MM-dd')
    }
    'monthly' { return $moment.ToString('yyyy-MM') }
  }
  return ''
}

function Get-PetPeriodCount {
  param($State, [string]$Kind, [long]$Now = (Get-PetNow))
  if ($Kind -eq 'daily') {
    $key = Get-PetDateKey $Now
    if (-not $State.checkins.ContainsKey($key)) { return 0 }
    return $State.checkins[$key].Count
  }
  if ($Kind -eq 'weekly') {
    $moment = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime
    $offset = (([int]$moment.DayOfWeek) + 6) % 7
    $start = $moment.Date.AddDays(-$offset)
    $total = 0
    for ($index = 0; $index -lt 7; $index += 1) {
      $key = $start.AddDays($index).ToString('yyyy-MM-dd')
      if ($State.checkins.ContainsKey($key)) { $total += $State.checkins[$key].Count }
    }
    return $total
  }
  if ($Kind -eq 'monthly') {
    $prefix = ([DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime).ToString('yyyy-MM')
    $total = 0
    foreach ($key in @($State.checkins.Keys)) {
      if (([string]$key).StartsWith($prefix + '-')) { $total += $State.checkins[$key].Count }
    }
    return $total
  }
  return 0
}

function Get-PetPeriodGoals {
  param($State, [long]$Now = (Get-PetNow))
  $goals = if ($State.ContainsKey('goals') -and $null -ne $State.goals) { $State.goals } else { @{} }
  $list = New-Object System.Collections.ArrayList
  foreach ($spec in $script:PetGoalSpecs) {
    $periodKey = Get-PetPeriodKey $spec.key $Now
    $done = Get-PetPeriodCount $State $spec.key $Now
    [void]$list.Add(@{
      key       = $spec.key
      title     = $spec.title
      done      = $done
      target    = $spec.target
      reward    = $spec.reward
      periodKey = $periodKey
      awarded   = $goals.ContainsKey($spec.key + ':' + $periodKey)
      complete  = ($done -ge $spec.target)
    })
  }
  return @($list.ToArray())
}

function Update-PetGoals {
  param($State, [long]$Now = (Get-PetNow))
  if (-not $State.ContainsKey('goals') -or $null -eq $State.goals) { $State.goals = @{} }
  $hits = New-Object System.Collections.ArrayList
  foreach ($spec in $script:PetGoalSpecs) {
    $periodKey = Get-PetPeriodKey $spec.key $Now
    $storeKey = $spec.key + ':' + $periodKey
    if ($State.goals.ContainsKey($storeKey)) { continue }
    $done = Get-PetPeriodCount $State $spec.key $Now
    if ($done -lt $spec.target) { continue }
    $State.goals[$storeKey] = @{ at = $Now; reward = $spec.reward }
    $State.cat.points += $spec.reward
    $State.cat.totalEarned += $spec.reward
    Add-PetLog $State ('goal-' + $spec.key) $spec.reward
    [void]$hits.Add(@{ key = $spec.key; title = $spec.title; reward = $spec.reward; done = $done; target = $spec.target })
  }
  return @($hits.ToArray())
}

# ---------------------------------------------------------------- 自己写的周/月目标
# 每个周期一份清单，条目内容由用户自己写；周期一换（周一 / 月初）清单自动重开。

function Get-PetPeriodGoalDeadline {
  param([string]$Kind, [long]$Now = (Get-PetNow))
  $moment = [DateTimeOffset]::FromUnixTimeMilliseconds($Now).LocalDateTime
  if ($Kind -eq 'weekly') {
    $offset = (([int]$moment.DayOfWeek) + 6) % 7
    return $moment.Date.AddDays(-$offset).AddDays(7).AddTicks(-1)
  }
  if ($Kind -eq 'monthly') {
    return ([datetime]::new($moment.Year, $moment.Month, 1)).AddMonths(1).AddTicks(-1)
  }
  return $moment
}

function Sync-PetPeriodGoals {
  param($State, [long]$Now = (Get-PetNow))
  if (-not $State.ContainsKey('periodGoals') -or $null -eq $State.periodGoals) { $State.periodGoals = @{} }
  $changed = $false
  foreach ($kind in @('weekly', 'monthly')) {
    $key = Get-PetPeriodKey $kind $Now
    $container = $State.periodGoals[$kind]
    if ($null -eq $container -or $container.periodKey -ne $key) {
      $State.periodGoals[$kind] = @{ periodKey = $key; items = @() }
      $changed = $true
    }
  }
  return $changed
}

function Get-PetPeriodGoalItems {
  param($State, [string]$Kind)
  if (-not $State.ContainsKey('periodGoals') -or $null -eq $State.periodGoals) { return @() }
  $container = $State.periodGoals[$Kind]
  if ($null -eq $container) { return @() }
  return @($container.items)
}

function Get-PetPeriodGoalView {
  param($State, [string]$Kind, [long]$Now = (Get-PetNow))
  $deadline = Get-PetPeriodGoalDeadline $Kind $Now
  $label = '本周日 23:59 前'
  if ($Kind -eq 'monthly') { $label = "$($deadline.Month) 月 $($deadline.Day) 日 23:59 前" }
  return @{
    kind     = $Kind
    title    = $(if ($Kind -eq 'weekly') { '本周目标' } else { '本月目标' })
    deadline = $label
    reward   = $script:PetPeriodGoalRewards[$Kind]
    items    = @(Get-PetPeriodGoalItems $State $Kind)
  }
}

function Add-PetPeriodGoalItem {
  param($State, [string]$Kind, [string]$Title, [long]$Now = (Get-PetNow))
  if (-not $script:PetPeriodGoalRewards.ContainsKey($Kind)) { return @{ Ok = $false; Text = '没有这个目标周期' } }
  $clean = ''
  if ($null -ne $Title) { $clean = ([string]$Title).Trim() }
  if ($clean.Length -eq 0) { return @{ Ok = $false; Text = '目标内容不能为空' } }
  if ($clean.Length -gt 60) { $clean = $clean.Substring(0, 60) }
  [void](Sync-PetPeriodGoals $State $Now)
  $container = $State.periodGoals[$Kind]
  $items = New-Object System.Collections.ArrayList
  foreach ($item in @($container.items)) { [void]$items.Add($item) }
  if ($items.Count -ge 8) { return @{ Ok = $false; Text = '这个周期的目标已经够多了' } }
  [void]$items.Add(@{ id = (New-PetId 'pgoal'); title = $clean; done = $false; doneAt = 0 })
  $container.items = @($items.ToArray())
  $label = if ($Kind -eq 'weekly') { '本周' } else { '本月' }
  return @{ Ok = $true; Text = "已添加${label}目标「$clean」" }
}

function Complete-PetPeriodGoalItem {
  param($State, [string]$Kind, [string]$ItemId, [long]$Now = (Get-PetNow))
  [void](Sync-PetPeriodGoals $State $Now)
  $container = $State.periodGoals[$Kind]
  if ($null -eq $container) { return @{ Ok = $false; Text = '这个目标已经不存在了' } }
  $reward = $script:PetPeriodGoalRewards[$Kind]
  foreach ($item in @($container.items)) {
    if ($item.id -ne $ItemId) { continue }
    if ($item.done) { return @{ Ok = $false; Text = '这个目标已经完成了' } }
    $item.done = $true
    $item.doneAt = $Now
    $State.cat.points += $reward
    $State.cat.totalEarned += $reward
    Add-PetLog $State ('pgoal-' + $Kind) $reward
    Sync-PetPawCount $State $Now
    $label = if ($Kind -eq 'weekly') { '本周目标' } else { '本月目标' }
    return @{ Ok = $true; Text = "${label}完成，+$reward 积分" }
  }
  return @{ Ok = $false; Text = '这个目标已经不存在了' }
}

function Reopen-PetPeriodGoalItem {
  param($State, [string]$Kind, [string]$ItemId, [long]$Now = (Get-PetNow))
  [void](Sync-PetPeriodGoals $State $Now)
  $container = $State.periodGoals[$Kind]
  if ($null -eq $container) { return @{ Ok = $false; Text = '这个目标已经不存在了' } }
  foreach ($item in @($container.items)) {
    if ($item.id -ne $ItemId) { continue }
    if (-not $item.done) { return @{ Ok = $false; Text = '这个目标还没完成' } }
    $reward = $script:PetPeriodGoalRewards[$Kind]
    $item.done = $false
    $item.doneAt = 0
    $State.cat.points = [math]::Max(0, $State.cat.points - $reward)
    $State.cat.totalEarned = [math]::Max(0, $State.cat.totalEarned - $reward)
    Add-PetLog $State ('pgoal-undo-' + $Kind) (-$reward)
    Sync-PetPawCount $State $Now
    return @{ Ok = $true; Text = '已撤销，积分扣回' }
  }
  return @{ Ok = $false; Text = '这个目标已经不存在了' }
}

function Remove-PetPeriodGoalItem {
  param($State, [string]$Kind, [string]$ItemId, [long]$Now = (Get-PetNow))
  [void](Sync-PetPeriodGoals $State $Now)
  $container = $State.periodGoals[$Kind]
  if ($null -eq $container) { return @{ Ok = $false; Text = '这个目标已经不存在了' } }
  $kept = New-Object System.Collections.ArrayList
  $removed = $null
  foreach ($item in @($container.items)) {
    if ($item.id -eq $ItemId) { $removed = $item } else { [void]$kept.Add($item) }
  }
  if ($null -eq $removed) { return @{ Ok = $false; Text = '这个目标已经不存在了' } }
  if ($removed.done) {
    # 删掉已经完成的目标要把奖励收回，避免反复删除再完成刷积分
    $reward = $script:PetPeriodGoalRewards[$Kind]
    $State.cat.points = [math]::Max(0, $State.cat.points - $reward)
    $State.cat.totalEarned = [math]::Max(0, $State.cat.totalEarned - $reward)
    Add-PetLog $State ('pgoal-undo-' + $Kind) (-$reward)
  }
  $container.items = @($kept.ToArray())
  Sync-PetPawCount $State $Now
  return @{ Ok = $true; Text = '已删除这个目标' }
}

# ---------------------------------------------------------------- 猫爪印
# 完成一个"本周目标"就盖一个猫爪印，按周记下来（key 是那周的周一）。

function Sync-PetPawCount {
  param($State, [long]$Now = (Get-PetNow))
  if (-not $State.ContainsKey('paws') -or $null -eq $State.paws) { $State.paws = @{} }
  $key = Get-PetPeriodKey 'weekly' $Now
  $done = 0
  foreach ($item in @(Get-PetPeriodGoalItems $State 'weekly')) {
    if ([bool]$item.done) { $done += 1 }
  }
  if ($done -gt 0) { $State.paws[$key] = $done }
  elseif ($State.paws.ContainsKey($key)) { $State.paws.Remove($key) }
}

function Get-PetWeekPawCount {
  param($State, [string]$WeekKey)
  if ([string]::IsNullOrWhiteSpace($WeekKey)) { return 0 }
  if (-not $State.ContainsKey('paws') -or $null -eq $State.paws) { return 0 }
  if (-not $State.paws.ContainsKey($WeekKey)) { return 0 }
  return [int]$State.paws[$WeekKey]
}

# ---------------------------------------------------------------- 动作
# 每个动作直接修改传入的 $State，返回 @{ Ok; Text }；Text 是要显示给用户的一句话。

function Add-PetLog {
  param($State, [string]$Kind, [int]$Points)
  $list = New-Object System.Collections.ArrayList
  [void]$list.Add(@{ at = (Get-PetNow); kind = $Kind; points = $Points })
  foreach ($entry in $State.log) { [void]$list.Add($entry) }
  while ($list.Count -gt 2000) { $list.RemoveAt($list.Count - 1) }
  $State.log = @($list.ToArray())
}

function Add-PetTask {
  param($State, $Section, $Item, [long]$Now)
  $active = @(Get-PetActiveTasks $State $Now)
  if ($active.Count -ge 2) { return $null }
  $template = $script:PetTaskTemplates[$State.cat.taskSeq % $script:PetTaskTemplates.Count]
  $State.cat.taskSeq = $State.cat.taskSeq + 1
  $task = @{
    id = (New-PetId 'task'); template = $template.Key; item = $Item.title; bonus = $script:PetPoints.task
    createdAt = $Now; expiresAt = $Now + $template.Ttl; completedAt = 0; status = 'active'
  }
  $list = New-Object System.Collections.ArrayList
  [void]$list.Add($task)
  foreach ($existing in $State.tasks) { [void]$list.Add($existing) }
  while ($list.Count -gt 40) { $list.RemoveAt($list.Count - 1) }
  $State.tasks = @($list.ToArray())
  return $task
}

function Find-PetSection {
  param($State, [string]$SectionId)
  foreach ($section in $State.sections) { if ($section.id -eq $SectionId) { return $section } }
  return $null
}

function Find-PetItem {
  param($Section, [string]$ItemId)
  if ($null -eq $Section) { return $null }
  foreach ($item in $Section.items) { if ($item.id -eq $ItemId) { return $item } }
  return $null
}

function Do-CheckIn {
  param($State, [string]$SectionId, [string]$ItemId)
  $now = Get-PetNow
  $section = Find-PetSection $State $SectionId
  $item = Find-PetItem $section $ItemId
  if ($null -eq $section -or $null -eq $item) { return @{ Ok = $false; Text = '这条打卡已经不存在了' } }
  $key = Get-PetDateKey $now
  if (-not $State.checkins.ContainsKey($key)) { $State.checkins[$key] = @{} }
  $day = $State.checkins[$key]
  if ($day.ContainsKey($ItemId)) { return @{ Ok = $false; Text = '今天已经打过卡了' } }
  # 断了几天之后的第一条打卡：给一份欢迎回来的奖励，回来比完美重要。
  # 同一天只发一次（撤销再打不会重复领）。
  $comeback = 0
  if ($day.Count -eq 0) {
    $paidToday = $false
    foreach ($entry in $State.log) {
      if ($entry.kind -eq 'comeback' -and (Get-PetDateKey $entry.at) -eq $key) { $paidToday = $true; break }
    }
    if (-not $paidToday) {
      $gap = Get-PetGapDays $State $now
      if ($gap -ge 2) {
        $comeback = 15
        $State.cat.points += $comeback
        $State.cat.totalEarned += $comeback
        Add-PetLog $State 'comeback' $comeback
      }
    }
  }
  $bonusText = ''
  if ($comeback -gt 0) { $bonusText = "，回来就好再 +$comeback" }
  $day[$ItemId] = @{ at = $now; title = $item.title; section = $section.title; taskId = '' }
  $State.cat.points += $script:PetPoints.checkin
  $State.cat.totalEarned += $script:PetPoints.checkin
  Add-PetLog $State 'checkin' $script:PetPoints.checkin
  $task = Add-PetTask $State $section $item $now
  if ($null -ne $task) {
    $day[$ItemId].taskId = $task.id
    return @{ Ok = $true; Text = "打卡成功 +$($script:PetPoints.checkin) 积分$bonusText · 小猫发布了临时任务" }
  }
  return @{ Ok = $true; Text = "打卡成功 +$($script:PetPoints.checkin) 积分$bonusText" }
}

function Do-UndoCheckIn {
  param($State, [string]$SectionId, [string]$ItemId)
  $now = Get-PetNow
  $key = Get-PetDateKey $now
  if (-not $State.checkins.ContainsKey($key)) { return @{ Ok = $false; Text = '这条打卡已经不存在了' } }
  $day = $State.checkins[$key]
  if (-not $day.ContainsKey($ItemId)) { return @{ Ok = $false; Text = '这条打卡已经不存在了' } }
  if ($State.cat.points -lt $script:PetPoints.checkin) { return @{ Ok = $false; Text = '积分已经花掉了，暂时不能撤销这条打卡' } }
  $record = $day[$ItemId]
  $day.Remove($ItemId)
  if ($day.Count -eq 0) { $State.checkins.Remove($key) }
  $State.cat.points -= $script:PetPoints.checkin
  $State.cat.totalEarned = [math]::Max(0, $State.cat.totalEarned - $script:PetPoints.checkin)
  Add-PetLog $State 'undo' (-$script:PetPoints.checkin)
  if ($record.taskId) {
    foreach ($task in $State.tasks) {
      if ($task.id -eq $record.taskId -and $task.status -eq 'active') { $task.status = 'dropped' }
    }
  }
  return @{ Ok = $true; Text = "已撤销，-$($script:PetPoints.checkin) 积分" }
}

function Do-CompleteTask {
  param($State, [string]$TaskId)
  $now = Get-PetNow
  foreach ($task in $State.tasks) {
    if ($task.id -ne $TaskId) { continue }
    if ($task.status -ne 'active') { return @{ Ok = $false; Text = '这个临时任务已经结束了' } }
    if ($task.expiresAt -le $now) { $task.status = 'expired'; return @{ Ok = $false; Text = '这个临时任务已经过期了' } }
    $task.status = 'done'
    $task.completedAt = $now
    $State.cat.points += $task.bonus
    $State.cat.totalEarned += $task.bonus
    Add-PetLog $State 'task' $task.bonus
    return @{ Ok = $true; Text = "临时任务完成，额外 +$($task.bonus) 积分" }
  }
  return @{ Ok = $false; Text = '这个临时任务已经结束了' }
}

function Do-DropTask {
  param($State, [string]$TaskId)
  foreach ($task in $State.tasks) {
    if ($task.id -ne $TaskId) { continue }
    if ($task.status -ne 'active') { return @{ Ok = $false; Text = '这个临时任务已经结束了' } }
    $task.status = 'dropped'
    return @{ Ok = $true; Text = '已放弃这个临时任务' }
  }
  return @{ Ok = $false; Text = '这个临时任务已经结束了' }
}

function Do-Care {
  param($State, [string]$Kind)
  $cost = $script:PetPoints[$Kind]
  if ($null -eq $cost) { return @{ Ok = $false; Text = '没有这个动作' } }
  $now = Get-PetNow
  # 积分不够也让照顾发生：摸猫和喂饭不该被打卡绑架，付不起就先欠着
  $paid = [int]$cost
  if ($State.cat.points -lt $cost) { $paid = [int][math]::Max(0, $State.cat.points) }
  $State.cat.points -= $paid
  if ($Kind -eq 'feed') { $State.cat.lastFedAt = $now }
  if ($Kind -eq 'wash') { $State.cat.lastWashedAt = $now }
  if ($Kind -eq 'play') { $State.cat.lastPlayedAt = $now }
  Add-PetLog $State $Kind (-$paid)
  $text = '陪你玩了一会儿'
  if ($Kind -eq 'feed') { $text = '吃饱啦，尾巴都在摇' }
  if ($Kind -eq 'wash') { $text = '洗得香香的，毛毛很蓬松' }
  if ($paid -lt $cost) { $text = $text + '（这次先欠着，记得打卡还我）' }
  return @{ Ok = $true; Text = $text }
}

function Do-Rename {
  param($State, [string]$Name)
  $clean = ''
  if ($null -ne $Name) { $clean = ([string]$Name).Trim() }
  if ($clean.Length -eq 0) { return @{ Ok = $false; Text = '名字不能为空' } }
  if ($clean.Length -gt 12) { $clean = $clean.Substring(0, 12) }
  if ($clean -eq $State.cat.name) { return @{ Ok = $false; Text = '这个名字已经在用了' } }
  if ($State.cat.points -lt $script:PetPoints.name) { return @{ Ok = $false; Text = '积分不足，先去打卡攒积分吧' } }
  $State.cat.points -= $script:PetPoints.name
  $State.cat.name = $clean
  $State.cat.named = $true
  Add-PetLog $State 'name' (-$script:PetPoints.name)
  return @{ Ok = $true; Text = "从现在起，我叫「$clean」" }
}

function Do-AddSection {
  param($State, [string]$Title)
  $clean = ''
  if ($null -ne $Title) { $clean = ([string]$Title).Trim() }
  if ($clean.Length -eq 0) { return @{ Ok = $false; Text = '科目名称不能为空' } }
  if ($clean.Length -gt 40) { $clean = $clean.Substring(0, 40) }
  $State.sections = @($State.sections) + @(@{ id = (New-PetId 'sec'); title = $clean; items = @() })
  return @{ Ok = $true; Text = "已添加科目「$clean」" }
}

function Do-AddItem {
  param($State, [string]$SectionId, [string]$Title)
  $clean = ''
  if ($null -ne $Title) { $clean = ([string]$Title).Trim() }
  if ($clean.Length -eq 0) { return @{ Ok = $false; Text = '打卡内容不能为空' } }
  if ($clean.Length -gt 80) { $clean = $clean.Substring(0, 80) }
  $section = Find-PetSection $State $SectionId
  if ($null -eq $section) { return @{ Ok = $false; Text = '这个科目已经不存在了' } }
  $section.items = @($section.items) + @(@{ id = (New-PetId 'it'); title = $clean })
  return @{ Ok = $true; Text = "已添加条目「$clean」" }
}

function Do-RenameSection {
  param($State, [string]$SectionId, [string]$Title)
  $clean = ''
  if ($null -ne $Title) { $clean = ([string]$Title).Trim() }
  if ($clean.Length -eq 0) { return @{ Ok = $false; Text = '科目名称不能为空' } }
  if ($clean.Length -gt 40) { $clean = $clean.Substring(0, 40) }
  $section = Find-PetSection $State $SectionId
  if ($null -eq $section) { return @{ Ok = $false; Text = '这个科目已经不存在了' } }
  $section.title = $clean
  return @{ Ok = $true; Text = '已重命名' }
}

function Do-RenameItem {
  param($State, [string]$SectionId, [string]$ItemId, [string]$Title)
  $clean = ''
  if ($null -ne $Title) { $clean = ([string]$Title).Trim() }
  if ($clean.Length -eq 0) { return @{ Ok = $false; Text = '打卡内容不能为空' } }
  if ($clean.Length -gt 80) { $clean = $clean.Substring(0, 80) }
  $section = Find-PetSection $State $SectionId
  $item = Find-PetItem $section $ItemId
  if ($null -eq $item) { return @{ Ok = $false; Text = '这条打卡已经不存在了' } }
  $item.title = $clean
  return @{ Ok = $true; Text = '已重命名' }
}

function Do-RemoveSection {
  param($State, [string]$SectionId)
  $kept = @($State.sections | Where-Object { $_.id -ne $SectionId })
  if ($kept.Count -eq $State.sections.Count) { return @{ Ok = $false; Text = '这个科目已经不存在了' } }
  $State.sections = $kept
  return @{ Ok = $true; Text = '已删除科目，打过的卡保留在统计里' }
}

function Do-RemoveItem {
  param($State, [string]$SectionId, [string]$ItemId)
  $section = Find-PetSection $State $SectionId
  if ($null -eq $section) { return @{ Ok = $false; Text = '这个科目已经不存在了' } }
  $kept = @($section.items | Where-Object { $_.id -ne $ItemId })
  if ($kept.Count -eq $section.items.Count) { return @{ Ok = $false; Text = '这条打卡已经不存在了' } }
  $section.items = $kept
  return @{ Ok = $true; Text = '已删除条目，打过的卡保留在统计里' }
}

function Invoke-PetSweep {
  param($State, [long]$Now = (Get-PetNow))
  foreach ($task in $State.tasks) {
    if ($task.status -eq 'active' -and $task.expiresAt -le $Now) { $task.status = 'expired' }
  }
  $cutoff = (Get-Date).Date.AddDays(-400).ToString('yyyy-MM-dd')
  foreach ($key in @($State.checkins.Keys)) {
    if ($key -lt $cutoff) { $State.checkins.Remove($key) }
  }
  # 评分留得比打卡久一点，年图表还能看到更早的分数
  if ($State.ContainsKey('scores') -and $null -ne $State.scores) {
    $scoreCutoff = (Get-Date).Date.AddDays(-800).ToString('yyyy-MM-dd')
    foreach ($key in @($State.scores.Keys)) {
      if ($key -lt $scoreCutoff) { $State.scores.Remove($key) }
    }
  }
}
