# 打卡小猫桌面版 · 数据层无界面测试
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path -Parent $PSCommandPath) '..\desktop-pet\pet-core.ps1')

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

$dir = Join-Path $env:TEMP ('pet-core-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $dir -Force | Out-Null
$statePath = Join-Path $dir 'state.json'

# ---------------------------------------------------------------- 初始状态
$state = Read-PetState -Path (Join-Path $dir 'missing.json')
Equal '新状态为 0 积分' $state.cat.points 0
Equal '新状态有一个示例科目' @($state.sections).Count 1
Equal '示例科目有一个条目' @($state.sections[0].items).Count 1
Equal '默认名字' $state.cat.name '小黑'

# ---------------------------------------------------------------- 打卡
$sectionId = $state.sections[0].id
$itemId = $state.sections[0].items[0].id
$result = Do-CheckIn $state $sectionId $itemId
Check '打卡成功' $result.Ok $result.Text
Equal '打卡 +10' $state.cat.points 10
Equal '今日完成 1 条' (Get-PetTodayProgress $state).done 1
Equal '今日总条数 1' (Get-PetTodayProgress $state).total 1
Equal '发布了一个临时任务' @(Get-PetActiveTasks $state).Count 1
Check '打卡记录绑定任务' ([bool]($state.checkins[(Get-PetDateKey)].Values[0].taskId)) ''

$again = Do-CheckIn $state $sectionId $itemId
Equal '重复打卡被拒绝' $again.Ok $false
Equal '重复打卡不加分' $state.cat.points 10

# ---------------------------------------------------------------- 临时任务
$task = @(Get-PetActiveTasks $state)[0]
$done = Do-CompleteTask $state $task.id
Check '完成任务成功' $done.Ok $done.Text
Equal '完成任务 +15' $state.cat.points 25
Equal '任务标记完成' ($state.tasks | Where-Object { $_.id -eq $task.id }).status 'done'
Equal '重复完成被拒绝' (Do-CompleteTask $state $task.id).Ok $false

$state.tasks += @{ id = 'task-old'; template = 'note'; item = 'x'; bonus = 15; createdAt = 1; expiresAt = 2; completedAt = 0; status = 'active' }
Equal '过期任务被拒绝' (Do-CompleteTask $state 'task-old').Ok $false
Equal '过期任务标记 expired' ($state.tasks | Where-Object { $_.id -eq 'task-old' }).status 'expired'

# ---------------------------------------------------------------- 撤销
$undoState = Read-PetState -Path (Join-Path $dir 'undo.json')
$undoSection = $undoState.sections[0]
$undoItem = $undoSection.items[0]
Do-CheckIn $undoState $undoSection.id $undoItem.id | Out-Null
$undo = Do-UndoCheckIn $undoState $undoSection.id $undoItem.id
Check '撤销成功' $undo.Ok $undo.Text
Equal '撤销后积分归零' $undoState.cat.points 0
Equal '撤销后没有今日记录' $undoState.checkins.ContainsKey((Get-PetDateKey)) $false
Equal '撤销后任务被放弃' @(Get-PetActiveTasks $undoState).Count 0

$spentState = Read-PetState -Path (Join-Path $dir 'spent.json')
Do-CheckIn $spentState $spentState.sections[0].id $spentState.sections[0].items[0].id | Out-Null
Do-Care $spentState 'wash' | Out-Null
$refused = Do-UndoCheckIn $spentState $spentState.sections[0].id $spentState.sections[0].items[0].id
Equal '积分花掉后不能撤销' $refused.Ok $false

# ---------------------------------------------------------------- 照顾
$careState = Read-PetState -Path (Join-Path $dir 'care.json')
$careState.cat.points = 100
Equal '喂食成功' (Do-Care $careState 'feed').Ok $true
Equal '喂食 -5' $careState.cat.points 95
$washResult = Do-Care $careState 'wash'
Equal '洗漱成功' $washResult.Ok $true
Equal '洗漱 -8' $careState.cat.points 87
$playResult = Do-Care $careState 'play'
Equal '玩耍成功' $playResult.Ok $true
Equal '玩耍 -6' $careState.cat.points 81
Check '喂食记录时间' ($careState.cat.lastFedAt -gt 0) ''
$now = Get-PetNow
Equal '刚喂过不饿' (Get-PetCare $careState $now).hungry $false
$careState.cat.lastFedAt = $now - 25 * 3600000
Equal '25 小时没喂会饿' (Get-PetCare $careState $now).hungry $true
Equal '饿的优先级高于开心' (Get-PetCare $careState $now).mood 'hungry'
$careState.cat.lastWashedAt = $now - 8 * 86400000
Equal '8 天没洗会臭' (Get-PetCare $careState $now).smelly $true
Equal '臭的优先级最高' (Get-PetCare $careState $now).mood 'smelly'

$poorState = Read-PetState -Path (Join-Path $dir 'poor.json')
Equal '没积分也能喂（先欠着）' (Do-Care $poorState 'feed').Ok $true
Equal '赊账后积分还是 0' $poorState.cat.points 0
Check '赊账时说明欠着' ((Do-Care $poorState 'play').Text -like '*欠着*') ''
Equal '没积分也能洗澡' (Do-Care $poorState 'wash').Ok $true

# ---------------------------------------------------------------- 断签回归
$comebackState = Read-PetState -Path (Join-Path $dir 'comeback.json')
$oldKey = (Get-Date).Date.AddDays(-3).ToString('yyyy-MM-dd')
$comebackState.checkins[$oldKey] = @{ 'old' = @{ at = Get-PetNow; title = '三天前'; section = '学习'; taskId = '' } }
$comebackBefore = $comebackState.cat.points
$comebackResult = Do-CheckIn $comebackState $comebackState.sections[0].id $comebackState.sections[0].items[0].id
Check '断签回来能打卡' $comebackResult.Ok $comebackResult.Text
Equal '断签后第一条 +10 +15' ($comebackState.cat.points - $comebackBefore) 25
Check '回归奖励写在提示里' ($comebackResult.Text -like '*回来就好*') $comebackResult.Text
$secondBefore = $comebackState.cat.points
Do-AddItem $comebackState $comebackState.sections[0].id '第二条' | Out-Null
Do-CheckIn $comebackState $comebackState.sections[0].id $comebackState.sections[0].items[1].id | Out-Null
Equal '同一天第二条不再给回归奖励' ($comebackState.cat.points - $secondBefore) 10
Equal '打卡后断签天数归零' (Get-PetGapDays $comebackState) 0
# 撤销今天所有打卡再重打，不能重复领回归奖励
Do-UndoCheckIn $comebackState $comebackState.sections[0].id $comebackState.sections[0].items[1].id | Out-Null
Do-UndoCheckIn $comebackState $comebackState.sections[0].id $comebackState.sections[0].items[0].id | Out-Null
$replayBefore = $comebackState.cat.points
Do-CheckIn $comebackState $comebackState.sections[0].id $comebackState.sections[0].items[0].id | Out-Null
Equal '撤销后重打不再给回归奖励' ($comebackState.cat.points - $replayBefore) 10

# ---------------------------------------------------------------- 等级称号
$levelState = Read-PetState -Path (Join-Path $dir 'level.json')
Equal '一级是刚认识' (Get-PetLevelTitle $levelState) '刚认识'
$levelState.cat.totalEarned = 100
Equal '二级会蹭头' (Get-PetLevelTitle $levelState) '会蹭头'
$levelState.cat.totalEarned = 800
Equal '八级是老伙计' (Get-PetLevelTitle $levelState) '老伙计'

# ---------------------------------------------------------------- 取名
$nameState = Read-PetState -Path (Join-Path $dir 'name.json')
$nameState.cat.points = 29
Equal '积分不足不能改名' (Do-Rename $nameState '汤圆').Ok $false
$nameState.cat.points = 30
$renamed = Do-Rename $nameState '汤圆'
Check '改名成功' $renamed.Ok $renamed.Text
Equal '改名扣 30' $nameState.cat.points 0
Equal '名字已更新' $nameState.cat.name '汤圆'
Equal '同名不能改' (Do-Rename $nameState '汤圆').Ok $false
Equal '空名不能改' (Do-Rename $nameState '   ').Ok $false

# ---------------------------------------------------------------- 增删改
$editState = Read-PetState -Path (Join-Path $dir 'edit.json')
Check '添加科目' (Do-AddSection $editState '运动').Ok ''
Equal '科目数 +1' @($editState.sections).Count 2
$newSection = @($editState.sections)[1]
Check '添加条目' (Do-AddItem $editState $newSection.id '拉伸 5 分钟').Ok ''
Equal '条目数 +1' @((Find-PetSection $editState $newSection.id).items).Count 1
Check '重命名科目' (Do-RenameSection $editState $newSection.id '健身').Ok ''
Equal '科目名已改' (Find-PetSection $editState $newSection.id).title '健身'
$newItem = @((Find-PetSection $editState $newSection.id).items)[0]
Check '重命名条目' (Do-RenameItem $editState $newSection.id $newItem.id '拉伸 10 分钟').Ok ''
Equal '条目名已改' (Find-PetItem (Find-PetSection $editState $newSection.id) $newItem.id).title '拉伸 10 分钟'
Check '删除条目' (Do-RemoveItem $editState $newSection.id $newItem.id).Ok ''
Equal '条目已删' @((Find-PetSection $editState $newSection.id).items).Count 0
Check '删除科目' (Do-RemoveSection $editState $newSection.id).Ok ''
Equal '科目已删' @($editState.sections).Count 1
Equal '删除不存在的科目被拒绝' (Do-RemoveSection $editState 'nope').Ok $false

# ---------------------------------------------------------------- 连续天数与周汇总
$streakState = Read-PetState -Path (Join-Path $dir 'streak.json')
$today = (Get-Date).Date
for ($offset = 0; $offset -lt 3; $offset += 1) {
  $key = $today.AddDays(-$offset).ToString('yyyy-MM-dd')
  $streakState.checkins[$key] = @{ 'x' = @{ at = Get-PetNow; title = 'x'; section = '学习'; taskId = '' } }
}
Equal '连续 3 天' (Get-PetStreak $streakState) 3

$weekState = Read-PetState -Path (Join-Path $dir 'week.json')
$weekState.checkins = @{}
$monday = Get-PetWeekStart
$weekState.checkins[$monday.ToString('yyyy-MM-dd')] = @{
  'a' = @{ at = Get-PetNow; title = 'a'; section = '学习'; taskId = '' }
  'b' = @{ at = Get-PetNow; title = 'b'; section = '学习'; taskId = '' }
}
$weekState.checkins[$monday.AddDays(2).ToString('yyyy-MM-dd')] = @{ 'c' = @{ at = Get-PetNow; title = 'c'; section = '运动'; taskId = '' } }
$weekState.log = @(
  @{ at = Get-PetNow; kind = 'checkin'; points = 10 },
  @{ at = Get-PetNow; kind = 'checkin'; points = 10 },
  @{ at = Get-PetNow; kind = 'task'; points = 15 }
)
$weekState.tasks = @(@{ id = 't1'; template = 'note'; item = 'a'; bonus = 15; createdAt = Get-PetNow; expiresAt = Get-PetNow; completedAt = Get-PetNow; status = 'done' })
$summary = Get-PetWeekSummary $weekState
Equal '本周打卡 3 条' $summary.total 3
Equal '本周活跃 2 天' $summary.activeDays 2
Equal '本周完成任务 1 个' $summary.tasksDone 1
Equal '本周积分 35' $summary.points 35
Equal '最多一天 2 条' $summary.bestCount 2
Equal '按科目分组' $summary.bySection.Count 2

# ---------------------------------------------------------------- 日记
$diaryState = Read-PetState -Path (Join-Path $dir 'diary.json')
$todayKey = (Get-Date).ToString('yyyy-MM-dd')
Do-CheckIn $diaryState $diaryState.sections[0].id $diaryState.sections[0].items[0].id | Out-Null
$diaryTask = @(Get-PetActiveTasks $diaryState)[0]
Do-CompleteTask $diaryState $diaryTask.id | Out-Null
$diaryState.cat.points = 50
Do-Care $diaryState 'feed' | Out-Null
$diary = New-PetDiary $diaryState $todayKey
Check '日记有日期和名字' ($diary.text -like "*小黑*") $diary.text
Check '日记有打卡条目' ($diary.text -like '*阅读 20 分钟*') $diary.text
Check '日记有临时任务' ($diary.text -like '*完成临时任务 1 个*') $diary.text
Check '日记有被照顾记录' ($diary.text -like '*喂食 1 次*') $diary.text
Check '日记有心情' ($diary.text -like '*心情：*') $diary.text

$emptyDiary = New-PetDiary (Read-PetState -Path (Join-Path $dir 'empty.json')) '2026-01-01' -Final
Check '没活动的日记' ($emptyDiary.text -like '*今天没有打卡*') $emptyDiary.text
Check '没活动的日记有心情' ($emptyDiary.text -like '*无聊*') $emptyDiary.text
Check '没活动的日记给最小一步' ($emptyDiary.text -like '*明天先勾一条*') $emptyDiary.text

$partialDiaryState = Read-PetState -Path (Join-Path $dir 'partialdiary.json')
Do-AddItem $partialDiaryState $partialDiaryState.sections[0].id '第二条' | Out-Null
Do-CheckIn $partialDiaryState $partialDiaryState.sections[0].id $partialDiaryState.sections[0].items[0].id | Out-Null
$partialDiary = New-PetDiary $partialDiaryState (Get-Date).ToString('yyyy-MM-dd')
Check '日记写还差几条' ($partialDiary.text -like '*还差 1 条*') $partialDiary.text
Check '日记点名明天先勾哪条' ($partialDiary.text -like '*明天先把「第二条」勾掉*') $partialDiary.text

$noon = [DateTimeOffset]::new((Get-Date).Date.AddHours(12)).ToUnixTimeMilliseconds()
$at2330 = [DateTimeOffset]::new((Get-Date).Date.AddHours(23).AddMinutes(30)).ToUnixTimeMilliseconds()
$at2340 = [DateTimeOffset]::new((Get-Date).Date.AddHours(23).AddMinutes(40)).ToUnixTimeMilliseconds()
$d1 = Update-PetDiary $diaryState -Now $noon
Equal '白天不写今天的日记' $d1.Notify $false
Equal '白天没有今天的日记' $diaryState.diaries.ContainsKey($todayKey) $false
$d2 = Update-PetDiary $diaryState -Now $at2330
Equal '23 点后写日记并提示' $d2.Notify $true
Check '日记已存进状态' $diaryState.diaries.ContainsKey($todayKey) ''
$d3 = Update-PetDiary $diaryState -Now $at2340
Equal '内容没变不重复提示' $d3.Notify $false
$d3b = Update-PetDiary $diaryState -Now $at2340
Equal '重复调用不改状态' $d3b.Changed $false

Do-AddSection $diaryState '晚上' | Out-Null
Do-AddItem $diaryState $diaryState.sections[1].id '夜跑 10 分钟' | Out-Null
Do-CheckIn $diaryState $diaryState.sections[1].id $diaryState.sections[1].items[0].id | Out-Null
$d4 = Update-PetDiary $diaryState -Now $at2340
Equal '23 点后新增打卡会更新日记' $d4.Notify $true
Check '新打卡写进日记' ($diaryState.diaries[$todayKey].text -like '*夜跑 10 分钟*') ''

$backState = Read-PetState -Path (Join-Path $dir 'backfill.json')
$yKey = (Get-Date).Date.AddDays(-1).ToString('yyyy-MM-dd')
$backState.checkins[$yKey] = @{ 'x' = @{ at = Get-PetNow; title = '昨天的卡'; section = '学习'; taskId = '' } }
$d5 = Update-PetDiary $backState -Now $noon
Equal '补写昨天漏掉的日记' $backState.diaries.ContainsKey($yKey) $true
Check '昨天日记有内容' ($backState.diaries[$yKey].text -like '*昨天的卡*') ''
Equal '最新日记取最近的' (Get-PetLatestDiary $backState).key $yKey

# ---------------------------------------------------------------- 每日评分
Equal '满分 100 是 S' (Get-PetGrade 100).mark 'S'
Equal '90 分是 S' (Get-PetGrade 90).mark 'S'
Equal '89 分是 A' (Get-PetGrade 89).mark 'A'
Equal '78 分是 A' (Get-PetGrade 78).mark 'A'
Equal '77 分是 B' (Get-PetGrade 77).mark 'B'
Equal '62 分是 B' (Get-PetGrade 62).mark 'B'
Equal '61 分是 C' (Get-PetGrade 61).mark 'C'
Equal '45 分是 C' (Get-PetGrade 45).mark 'C'
Equal '44 分是 D' (Get-PetGrade 44).mark 'D'
Equal '25 分是 D' (Get-PetGrade 25).mark 'D'
Equal '24 分是 E' (Get-PetGrade 24).mark 'E'
Equal '0 分是 F' (Get-PetGrade 0).mark 'F'

$emptyScore = Get-PetDayScore (Read-PetState -Path (Join-Path $dir 'emptyscore.json')) '2026-01-01'
Equal '没活动的日子不是 active' $emptyScore.active $false
Equal '没活动的日子 0 分' $emptyScore.score 0

# 一天里：4 条全打卡 + 2 个临时任务 + 三种照顾 + 连续 1 天
$scoreState = Read-PetState -Path (Join-Path $dir 'score.json')
$scoreState.sections = @(
  @{ id = 's1'; title = '学习'; items = @(@{ id = 'i1'; title = 'A'; }, @{ id = 'i2'; title = 'B' }, @{ id = 'i3'; title = 'C' }) },
  @{ id = 's2'; title = '运动'; items = @(@{ id = 'i4'; title = 'D' }) }
)
$scoreDay = (Get-Date).Date.AddDays(-1)
$scoreKey = $scoreDay.ToString('yyyy-MM-dd')
$scoreState.checkins = @{}
$scoreState.log = @()
$scoreState.tasks = @()
$dayRecords = @{}
for ($index = 1; $index -le 4; $index += 1) {
  $at = [DateTimeOffset]::new($scoreDay.AddHours(9 + $index)).ToUnixTimeMilliseconds()
  $dayRecords["i$index"] = @{ at = $at; title = "条目$index"; section = '学习'; taskId = '' }
  $scoreState.log += @{ at = $at; kind = 'checkin'; points = 10 }
}
$scoreState.checkins[$scoreKey] = $dayRecords
$scoreState.tasks = @(
  @{ id = 'st1'; template = 'note'; item = 'A'; bonus = 15; createdAt = 1; expiresAt = 2; completedAt = [DateTimeOffset]::new($scoreDay.AddHours(10)).ToUnixTimeMilliseconds(); status = 'done' },
  @{ id = 'st2'; template = 'share'; item = 'B'; bonus = 15; createdAt = 1; expiresAt = 2; completedAt = [DateTimeOffset]::new($scoreDay.AddHours(11)).ToUnixTimeMilliseconds(); status = 'done' }
)
foreach ($kind in @('feed', 'wash', 'play')) {
  $scoreState.log += @{ at = [DateTimeOffset]::new($scoreDay.AddHours(20)).ToUnixTimeMilliseconds(); kind = $kind; points = -5 }
}
$fullScore = Get-PetDayScore $scoreState $scoreKey
Equal '满分的一天 91 分' $fullScore.score 91
Equal '满分的一天是 S' $fullScore.mark 'S'
Equal '评分记录打卡数' $fullScore.checkins 4
Equal '评分记录完成任务' $fullScore.tasks 2
Equal '评分记录完成度' $fullScore.done 4
Equal '评分是 active' $fullScore.active $true

$partialState = Read-PetState -Path (Join-Path $dir 'partial.json')
$partialState.sections = $scoreState.sections
$partialDay = (Get-Date).Date.AddDays(-2)
$partialKey = $partialDay.ToString('yyyy-MM-dd')
$partialState.checkins = @{ $partialKey = @{ i1 = @{ at = [DateTimeOffset]::new($partialDay.AddHours(10)).ToUnixTimeMilliseconds(); title = 'A'; section = '学习'; taskId = '' } } }
$partialState.log = @(
  @{ at = [DateTimeOffset]::new($partialDay.AddHours(10)).ToUnixTimeMilliseconds(); kind = 'checkin'; points = 10 },
  @{ at = [DateTimeOffset]::new($partialDay.AddHours(20)).ToUnixTimeMilliseconds(); kind = 'feed'; points = -5 }
)
$partialScore = Get-PetDayScore $partialState $partialKey
Equal '只打一条卡 20 分' $partialScore.score 20
Equal '只打一条卡是 E' $partialScore.mark 'E'

# 自动结算：昨天有活动但没有最终分
$autoState = Read-PetState -Path (Join-Path $dir 'auto.json')
$autoState.sections = $scoreState.sections
$autoState.checkins = @{ $scoreKey = $dayRecords }
$autoState.log = $scoreState.log
$autoState.tasks = $scoreState.tasks
$autoState.scores = @{}
$afterMidnight = [DateTimeOffset]::new((Get-Date).Date.AddMinutes(5)).ToUnixTimeMilliseconds()
$auto = Update-PetScores $autoState -Now $afterMidnight
Equal '结算昨天会提示' $auto.Notify $true
Equal '结算昨天写进 state' $autoState.scores.ContainsKey($scoreKey) $true
Equal '结算的是最终分' $autoState.scores[$scoreKey].final $true
Equal '结算分和实时算一致' $autoState.scores[$scoreKey].score 91
$autoAgain = Update-PetScores $autoState -Now $afterMidnight
Equal '已结算过不重复写' $autoAgain.Changed $false
Equal '已结算过不重复提示' $autoAgain.Notify $false

$autoState.scores[$scoreKey].score = 51
$autoState.scores[$scoreKey].final = $true
$keptState = Update-PetScores $autoState -Now $afterMidnight
Equal '最终分不会被重算覆盖' $autoState.scores[$scoreKey].score 51
Equal '最终分没变就不算改动' $keptState.Changed $false

# 缺勤日：也要留 0 分，别让空缺从图表和平均分里消失
$idleState = Read-PetState -Path (Join-Path $dir 'idle.json')
$idleToday = (Get-Date).Date
$idleState.cat.createdAt = [DateTimeOffset]::new($idleToday.AddDays(-4)).ToUnixTimeMilliseconds()
$idleState.checkins = @{}
$idleState.log = @()
$idleNow = [DateTimeOffset]::new($idleToday.AddMinutes(5)).ToUnixTimeMilliseconds()
$idleAuto = Update-PetScores $idleState -Now $idleNow
Equal '缺勤日不凌晨播报' $idleAuto.Notify $false
$idleKey = $idleToday.AddDays(-1).ToString('yyyy-MM-dd')
Equal '缺勤日写成 0 分' $idleState.scores[$idleKey].score 0
Equal '缺勤日带 idle 标记' ([bool]$idleState.scores[$idleKey].idle) $true
Check '领养前的日子不算缺勤' (-not $idleState.scores.ContainsKey($idleToday.AddDays(-5).ToString('yyyy-MM-dd'))) ''
$idleView = Get-PetDayScoreView $idleState (New-PetDailyIndex $idleState) $idleKey
Equal '缺勤日不算 active' $idleView.active $false
Equal '缺勤日仍是 idle' $idleView.idle $true
$idleReport = Get-PetReport $idleState 'week'
Check '周报统计缺勤天数' ([int]$idleReport.stats.idleDays -ge 1) ('idle=' + $idleReport.stats.idleDays)
Equal '缺勤日拉低平均分' $idleReport.stats.avg 0
Save-PetState $idleState -Path $statePath
$idleReload = Read-PetState -Path $statePath
Equal '缺勤标记能存住' ([bool]$idleReload.scores[$idleKey].idle) $true
Equal '缺勤分读回来还是 0' $idleReload.scores[$idleKey].score 0
Equal '缺勤日读回来不算 active' (Get-PetDayScoreView $idleReload (New-PetDailyIndex $idleReload) $idleKey).active $false

$manualState = Read-PetState -Path (Join-Path $dir 'manual.json')
$manualState.sections = $scoreState.sections
$manualState.checkins = @{ $scoreKey = $dayRecords }
$manualState.log = $scoreState.log
$manualState.scores = @{}
$manualToday = Set-PetManualScore $manualState
$manualKey = (Get-PetDateKey)
Equal '手动评分写今天' $manualState.scores.ContainsKey($manualKey) $true
Equal '手动评分不是最终分' $manualState.scores[$manualKey].final $false
$manualNextDay = [DateTimeOffset]::new((Get-Date).Date.AddDays(1).AddMinutes(5)).ToUnixTimeMilliseconds()
$manualSettled = Update-PetScores $manualState -Now $manualNextDay -Lookback 2
Equal '手动分第二天被最终分覆盖' $manualState.scores[$manualKey].final $true
Equal '手动分被覆盖时也算改动' $manualSettled.Changed $true

# ---------------------------------------------------------------- 周 / 月 / 年报表
$reportState = Read-PetState -Path (Join-Path $dir 'report.json')
$reportState.sections = $scoreState.sections
$reportState.checkins = @{}
$reportState.log = @()
$reportState.tasks = @()
$reportState.scores = @{}
$reportToday = (Get-Date).Date
for ($offset = 0; $offset -le 9; $offset += 1) {
  $day = $reportToday.AddDays(-$offset)
  if ($offset -eq 4) { continue }
  $key = $day.ToString('yyyy-MM-dd')
  $records = @{}
  $count = 1 + ($offset % 4)
  for ($index = 1; $index -le $count; $index += 1) {
    $at = [DateTimeOffset]::new($day.AddHours(9 + $index)).ToUnixTimeMilliseconds()
    $records["i$index"] = @{ at = $at; title = "条目$index"; section = '学习'; taskId = '' }
    $reportState.log += @{ at = $at; kind = 'checkin'; points = 10 }
  }
  $reportState.checkins[$key] = $records
  $reportState.scores[$key] = @{ score = (10 * $count); mark = 'C'; checkins = $count; tasks = 0; care = 0; points = (10 * $count); at = 1; final = $true }
}
$reportTodayKey = $reportToday.ToString('yyyy-MM-dd')
$weekReport = Get-PetReport $reportState 'week'
Equal '周报表 7 根柱子' @($weekReport.buckets).Count 7
Equal '周报表标题是日期区间' ($weekReport.title -match '^\d+/\d+ – \d+/\d+$') $true
$todayBucket = @($weekReport.buckets | Where-Object { $_.today })
Equal '周报表标出今天' $todayBucket.Count 1
Equal '周报表今天分数用存档分' $todayBucket[0].score 10
$scoredBuckets = @($weekReport.buckets | Where-Object { $_.score -ge 0 })
Equal '周报表统计打卡天数' $weekReport.stats.activeDays $scoredBuckets.Count
$prevWeek = Get-PetReport $reportState 'week' (Get-PetNow) -1
Equal '可以翻到上周' $prevWeek.canNext $true
Equal '上周不是本周' ($prevWeek.title -ne $weekReport.title) $true
Equal '当前周不能往后翻' $weekReport.canNext $false

$monthReport = Get-PetReport $reportState 'month'
Equal '月报表按当月天数' @($monthReport.buckets).Count ([DateTime]::DaysInMonth($reportToday.Year, $reportToday.Month))
$monthExpected = 0
foreach ($key in @($reportState.checkins.Keys)) {
  if ($key -like ($reportToday.ToString('yyyy-MM') + '-*')) { $monthExpected += $reportState.checkins[$key].Count }
}
Equal '月报表统计打卡条数' $monthReport.stats.checkins $monthExpected
$yearReport = Get-PetReport $reportState 'year'
Equal '年报表 12 个月' @($yearReport.buckets).Count 12
$currentMonthBucket = @($yearReport.buckets | Where-Object { $_.today })
Equal '年报表标出本月' $currentMonthBucket.Count 1
Equal '年报表按月平均' ($currentMonthBucket[0].score -gt 0) $true
$markTotal = 0
foreach ($markKey in @('S', 'A', 'B', 'C', 'D', 'E', 'F')) { $markTotal += [int]$yearReport.stats.marks[$markKey] }
Equal '年报表分布合计等于有分的天数' $markTotal $yearReport.stats.scoredDays
Equal '未知类型回退到周' (Get-PetReport $reportState 'quarter').kind 'week'

# 月份边界：上个月最后一天也能出现在月报表里
$monthEdge = Get-PetReport $reportState 'month' (Get-PetNow) -1
Equal '上个月报表不是空的' (@($monthEdge.buckets).Count -ge 28) $true

# ---------------------------------------------------------------- 每日任务
$goalState = Read-PetState -Path (Join-Path $dir 'goal.json')
$goalList = @(Get-PetPeriodGoals $goalState)
Equal '只有每日任务一档' $goalList.Count 1
Equal '每日目标 3 条' $goalList[0].target 3
$goalSection = $goalState.sections[0]
Do-AddItem $goalState $goalSection.id 'A' | Out-Null
Do-AddItem $goalState $goalSection.id 'B' | Out-Null
foreach ($goalItem in @($goalSection.items)) { Do-CheckIn $goalState $goalSection.id $goalItem.id | Out-Null }
$goalHits = @(Update-PetGoals $goalState)
Equal '每日任务达标发一次' $goalHits.Count 1
Equal '每日任务奖励 20' $goalHits[0].reward 20
$pointsAfterGoal = $goalState.cat.points
Equal '同周期不重复发' @(Update-PetGoals $goalState).Count 0
Equal '积分不再增加' $goalState.cat.points $pointsAfterGoal
$dailyKey = 'daily:' + (Get-Date).ToString('yyyy-MM-dd')
Equal '达标记录已存' $goalState.goals.ContainsKey($dailyKey) $true

$goalDiary = New-PetDiary $goalState (Get-Date).ToString('yyyy-MM-dd')
Check '日记提到完成的任务' ($goalDiary.text -like '*每日任务*') $goalDiary.text

# ---------------------------------------------------------------- 自己写的周 / 月目标
$pgState = Read-PetState -Path (Join-Path $dir 'pgoal.json')
Equal '默认周目标为空' @(Get-PetPeriodGoalItems $pgState 'weekly').Count 0
$addWeekly = Add-PetPeriodGoalItem $pgState 'weekly' '读完一本书'
Check '添加周目标' $addWeekly.Ok $addWeekly.Text
Equal '周目标 1 条' @(Get-PetPeriodGoalItems $pgState 'weekly').Count 1
$weeklyItem = @(Get-PetPeriodGoalItems $pgState 'weekly')[0]
Equal '周目标内容是自己写的' $weeklyItem.title '读完一本书'
$pointsBefore = $pgState.cat.points
$doneWeekly = Complete-PetPeriodGoalItem $pgState 'weekly' $weeklyItem.id
Check '完成周目标' $doneWeekly.Ok $doneWeekly.Text
Equal '周目标奖励 40' ($pgState.cat.points - $pointsBefore) 40
Equal '不能重复完成' (Complete-PetPeriodGoalItem $pgState 'weekly' $weeklyItem.id).Ok $false
$reopen = Reopen-PetPeriodGoalItem $pgState 'weekly' $weeklyItem.id
Check '可以撤销完成' $reopen.Ok $reopen.Text
Equal '撤销后回到原来的积分' $pgState.cat.points $pointsBefore
Complete-PetPeriodGoalItem $pgState 'weekly' $weeklyItem.id | Out-Null
$removeBefore = $pgState.cat.points
Remove-PetPeriodGoalItem $pgState 'weekly' $weeklyItem.id | Out-Null
Equal '删除已完成目标会收回奖励' ($removeBefore - $pgState.cat.points) 40
Equal '清单已清空' @(Get-PetPeriodGoalItems $pgState 'weekly').Count 0

$addMonthly = Add-PetPeriodGoalItem $pgState 'monthly' '看完两门课'
Check '添加月目标' $addMonthly.Ok $addMonthly.Text
$monthlyItem = @(Get-PetPeriodGoalItems $pgState 'monthly')[0]
$monthPointsBefore = $pgState.cat.points
Complete-PetPeriodGoalItem $pgState 'monthly' $monthlyItem.id | Out-Null
Equal '月目标奖励 100' ($pgState.cat.points - $monthPointsBefore) 100
Equal '空目标被拒绝' (Add-PetPeriodGoalItem $pgState 'weekly' '   ').Ok $false

Equal '周目标截止在周日' ((Get-PetPeriodGoalDeadline 'weekly').DayOfWeek) 'Sunday'
$weekKey = Get-PetPeriodKey 'weekly'
$monthKey = Get-PetPeriodKey 'monthly'
Equal '周目标周期键是周一' $pgState.periodGoals['weekly'].periodKey $weekKey
Equal '月目标周期键是当月' $pgState.periodGoals['monthly'].periodKey $monthKey
$pgState.periodGoals['weekly'].periodKey = '2000-01-03'
Check '跨周会重置清单' (Sync-PetPeriodGoals $pgState) ''
Equal '重置后清单为空' @(Get-PetPeriodGoalItems $pgState 'weekly').Count 0
Equal '重置后周期键更新' $pgState.periodGoals['weekly'].periodKey $weekKey
$view = Get-PetPeriodGoalView $pgState 'weekly'
Check '周目标视图有截止提示' ($view.deadline -like '*周日*') $view.deadline
Equal '周目标视图带奖励' $view.reward 40

# ---------------------------------------------------------------- 持久化
$saveState = Read-PetState -Path (Join-Path $dir 'save.json')
Do-CheckIn $saveState $saveState.sections[0].id $saveState.sections[0].items[0].id | Out-Null
$saveState.ui.left = 123
$saveState.ui.top = 456
$saveState.diaries['2026-01-02'] = @{ text = '旧日记'; at = 1; count = 0; points = 0 }
$saveState.goals['daily:2026-01-02'] = @{ at = 1; reward = 20 }
$saveState.periodGoals['weekly'] = @{ periodKey = '2026-01-05'; items = @(@{ id = 'pg1'; title = '周目标'; done = $true; doneAt = 1 }) }
Save-PetState $saveState -Path $statePath
$reloaded = Read-PetState -Path $statePath
Equal '存档后积分还在' $reloaded.cat.points 10
Equal '存档后打卡还在' (Get-PetTodayRecordCount $reloaded) 1
Equal '存档后位置还在' $reloaded.ui.left 123
Equal '存档后任务还在' @($reloaded.tasks).Count 1
Equal '存档后日记还在' ($reloaded.diaries.ContainsKey('2026-01-02')) $true
Equal '存档后任务记录还在' ($reloaded.goals.ContainsKey('daily:2026-01-02')) $true
Equal '存档后周目标还在' (@($reloaded.periodGoals['weekly'].items).Count) 1
Equal '默认开启撒娇语音' $reloaded.settings.voice $true
Equal '默认没选音色（用第一个配音包）' $reloaded.settings.voicePack ''
Equal '默认开启 20:30 提醒' $reloaded.settings.nudge $true
$saveState.settings.nudge = $false
$saveState.settings.levelSeen = 3
Save-PetState $saveState -Path $statePath
$reloadedSettings = Read-PetState -Path $statePath
Equal '提醒开关能存住' $reloadedSettings.settings.nudge $false
Equal '等级记忆能存住' $reloadedSettings.settings.levelSeen 3
$saveState.settings.voicePack = 'xiaoxiao'
Save-PetState $saveState -Path $statePath
Equal '选的音色能存住' (Read-PetState -Path $statePath).settings.voicePack 'xiaoxiao'
$saveState.settings.voicePack = '..\evil'
Save-PetState $saveState -Path $statePath
Equal '非法音色名被忽略' (Read-PetState -Path $statePath).settings.voicePack ''
$saveState.settings.voicePack = ''
$saveState.settings.voice = $false
Save-PetState $saveState -Path $statePath
$reloadedMuted = Read-PetState -Path $statePath
Equal '撒娇语音开关能存住' $reloadedMuted.settings.voice $false
Equal '默认不贴边' $reloadedMuted.ui.dock ''
$saveState.ui.dock = 'left'
Save-PetState $saveState -Path $statePath
Equal '贴边状态能存住' (Read-PetState -Path $statePath).ui.dock 'left'
$saveState.ui.dock = 'diagonal'
Save-PetState $saveState -Path $statePath
Equal '非法贴边值被忽略' (Read-PetState -Path $statePath).ui.dock ''
Equal '默认没有演过开场动画' (Read-PetState -Path $statePath).ui.entranceAt 0
$saveState.ui.entranceAt = 1794900000000
Save-PetState $saveState -Path $statePath
Equal '开场动画时间能存住' (Read-PetState -Path $statePath).ui.entranceAt 1794900000000
Equal '默认没有记录开机标记' (Read-PetState -Path $statePath).ui.entranceBoot ''
$saveState.ui.entranceBoot = '2026-11-17 08:58:48'
Save-PetState $saveState -Path $statePath
Equal '开机标记能存住' (Read-PetState -Path $statePath).ui.entranceBoot '2026-11-17 08:58:48'
Check '存档是合法 JSON' ($null -ne ((Get-Content $statePath -Raw) | ConvertFrom-Json)) ''

# ---------------------------------------------------------------- 猫爪印
$pawState = Read-PetState -Path (Join-Path $dir 'paw.json')
$pawNow = [DateTimeOffset]::new((Get-Date).Date.AddHours(10)).ToUnixTimeMilliseconds()
$weekKey = Get-PetPeriodKey 'weekly' $pawNow
Add-PetPeriodGoalItem $pawState 'weekly' '读完一本书' $pawNow | Out-Null
Add-PetPeriodGoalItem $pawState 'weekly' '跑三次步' $pawNow | Out-Null
$pawItems = @(Get-PetPeriodGoalItems $pawState 'weekly')
Equal '还没有爪印' (Get-PetWeekPawCount $pawState $weekKey) 0
Complete-PetPeriodGoalItem $pawState 'weekly' $pawItems[0].id $pawNow | Out-Null
Equal '完成一个周目标 1 个爪印' (Get-PetWeekPawCount $pawState $weekKey) 1
Complete-PetPeriodGoalItem $pawState 'weekly' $pawItems[1].id $pawNow | Out-Null
Equal '完成两个周目标 2 个爪印' (Get-PetWeekPawCount $pawState $weekKey) 2
Save-PetState $pawState -Path $statePath
$pawReload = Read-PetState -Path $statePath
Equal '爪印能存住' (Get-PetWeekPawCount $pawReload $weekKey) 2
Equal '别的周没有爪印' (Get-PetWeekPawCount $pawReload '2026-01-05') 0
Reopen-PetPeriodGoalItem $pawState 'weekly' $pawItems[0].id $pawNow | Out-Null
Equal '撤销后爪印变少' (Get-PetWeekPawCount $pawState $weekKey) 1
Remove-PetPeriodGoalItem $pawState 'weekly' $pawItems[1].id $pawNow | Out-Null
Equal '删掉已完成目标后爪印收回' (Get-PetWeekPawCount $pawState $weekKey) 0
Equal '没有爪印时不占存档' $pawState.paws.ContainsKey($weekKey) $false

Set-Content -LiteralPath (Join-Path $dir 'broken.json') -Value '{ not json' -Encoding UTF8
$recovered = Read-PetState -Path (Join-Path $dir 'broken.json')
Equal '损坏存档回退到新状态' $recovered.cat.points 0
Check '损坏存档有备份' (@(Get-ChildItem -Path $dir -Filter 'broken.json.broken-*').Count -ge 1) ''

Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
Write-Output '---'
Write-Output ("{0} checks, {1} failed" -f $script:checks, $script:failures)
if ($script:failures -gt 0) { exit 1 }
exit 0
