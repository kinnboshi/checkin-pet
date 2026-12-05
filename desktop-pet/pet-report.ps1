# 打卡小猫 · 记录与图表
# 周 / 月 / 年三种评分视图，以及面板里的「今日评分」卡片和本周迷你图。
# 分数怎么算在 pet-core.ps1（Get-PetReport / Get-PetDayScore），这里只负责画。
# 由 pet-app.ps1 在定义完界面小工具之后 dot-source 进来。

$script:BrushBarHigh = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1B1B21')
$script:BrushBarMid = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#4B5260')
$script:BrushBarOk = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#8A93A3')
$script:BrushBarLow = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#C2C9D6')
$script:BrushBarEmpty = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#DCE2EC')
$script:BrushGrid = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#EDF0F5')
$script:BrushGridText = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#B4BBC7')
$script:BrushToday = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFD64D')
$script:BrushChip = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#EEF1F6')
$script:BrushPanelBg = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F7F8FB')
$script:BrushWhite = [System.Windows.Media.Brushes]::White

$script:ReportWindow = $null
$script:ReportTab = 'week'
$script:ReportShift = @{ week = 0; month = 0; year = 0 }
$script:ReportContentHost = $null
$script:ReportTabs = @{}
$script:ReportProbeTimer = $null
$script:ReportProbeOut = ''
$script:ReportProbeMarker = ''
$script:ReportProbeResults = $null
$script:ReportProbeCloseApp = $false

function Get-ScoreBarBrush {
  param([int]$Score)
  if ($Score -ge 78) { return $script:BrushBarHigh }
  if ($Score -ge 62) { return $script:BrushBarMid }
  if ($Score -ge 45) { return $script:BrushBarOk }
  if ($Score -ge 1) { return $script:BrushBarLow }
  return $script:BrushBarEmpty
}

# 小圆点/色块 + 文字的一行说明（图表图例、分布用）
function New-LegendItem {
  param([string]$Text, $Brush)
  $panel = New-Object System.Windows.Controls.StackPanel
  $panel.Orientation = 'Horizontal'
  $panel.Margin = [System.Windows.Thickness]::new(0, 0, 10, 0)
  $dot = New-Object System.Windows.Shapes.Ellipse
  $dot.Width = 6
  $dot.Height = 6
  $dot.Fill = $Brush
  $dot.Margin = [System.Windows.Thickness]::new(0, 0, 4, 0)
  $dot.VerticalAlignment = 'Center'
  $panel.Children.Add($dot) | Out-Null
  $label = New-TextBlock -Text $Text -Size 9.5 -Brush $script:BrushGridText
  $label.VerticalAlignment = 'Center'
  $panel.Children.Add($label) | Out-Null
  return $panel
}

function New-GradeChip {
  param([string]$Mark, [string]$Name, [bool]$Inline = $true)
  $border = New-Object System.Windows.Controls.Border
  $border.CornerRadius = [System.Windows.CornerRadius]::new(7)
  $border.Padding = [System.Windows.Thickness]::new(7, 1, 7, 1)
  $border.Background = $script:BrushChip
  $border.VerticalAlignment = 'Center'
  $border.HorizontalAlignment = 'Left'
  $text = $Mark
  if (-not [string]::IsNullOrWhiteSpace($Name)) { $text = $Mark + ' ' + $Name }
  $label = New-TextBlock -Text $text -Size 10.5 -Brush $script:BrushPrimary
  $border.Child = $label
  return $border
}

# 一条分数：柱子高度按 0–100 算；没来过的日子画一个空心小点，和“打了卡但 0 分”区分开
function New-ScoreBar {
  param([int]$Score, [double]$Width, [double]$PlotHeight, [bool]$Today, [bool]$Idle = $false)
  $holder = New-Object System.Windows.Controls.Canvas
  $holder.Width = $Width
  $holder.Height = $PlotHeight
  $base = 0.0
  $barWidth = [math]::Max(4.0, [math]::Min(26.0, $Width * 0.62))
  if ($Idle) {
    $dot = New-Object System.Windows.Shapes.Ellipse
    $dot.Width = 5
    $dot.Height = 5
    $dot.Stroke = $script:BrushGridText
    $dot.StrokeThickness = 1
    [System.Windows.Controls.Canvas]::SetLeft($dot, ($Width - 5) / 2)
    [System.Windows.Controls.Canvas]::SetTop($dot, $PlotHeight - 5)
    $holder.Children.Add($dot) | Out-Null
    if ($Today) {
      $marker = New-Object System.Windows.Controls.Border
      $marker.Width = $barWidth
      $marker.Height = 2
      $marker.CornerRadius = [System.Windows.CornerRadius]::new(1)
      $marker.Background = $script:BrushToday
      [System.Windows.Controls.Canvas]::SetLeft($marker, ($Width - $barWidth) / 2)
      [System.Windows.Controls.Canvas]::SetTop($marker, $PlotHeight - 2)
      $holder.Children.Add($marker) | Out-Null
    }
    return $holder
  }
  $barHeight = 3.0
  if ($Score -gt 0) { $barHeight = [math]::Max(3.0, $PlotHeight * $Score / 100.0) }
  $bar = New-Object System.Windows.Controls.Border
  $bar.Width = $barWidth
  $bar.Height = $barHeight
  $bar.CornerRadius = [System.Windows.CornerRadius]::new(3)
  $bar.Background = Get-ScoreBarBrush $Score
  [System.Windows.Controls.Canvas]::SetLeft($bar, ($Width - $barWidth) / 2)
  [System.Windows.Controls.Canvas]::SetTop($bar, $PlotHeight - $barHeight)
  $holder.Children.Add($bar) | Out-Null
  if ($Today) {
    $marker = New-Object System.Windows.Controls.Border
    $marker.Width = $barWidth
    $marker.Height = 3
    $marker.CornerRadius = [System.Windows.CornerRadius]::new(2)
    $marker.Background = $script:BrushToday
    [System.Windows.Controls.Canvas]::SetLeft($marker, ($Width - $barWidth) / 2)
    [System.Windows.Controls.Canvas]::SetTop($marker, $PlotHeight - 3)
    $holder.Children.Add($marker) | Out-Null
  }
  return $holder
}

# 主图表：周（7 根）/ 月（每天一根）/ 年（12 个月平均）
function New-ReportChart {
  param($Report, [double]$Width = 360, [double]$Height = 150)
  $canvas = New-Object System.Windows.Controls.Canvas
  $canvas.Width = $Width
  $canvas.Height = $Height
  $gutter = 26
  $labelHeight = 18
  $plotTop = 10
  $plotHeight = $Height - $plotTop - $labelHeight
  if ($plotHeight -lt 40) { $plotHeight = 40 }
  $plotWidth = $Width - $gutter - 6
  $kind = [string]$Report.kind
  $buckets = @($Report.buckets)
  $count = $buckets.Count

  # 横向参考线 0 / 50 / 100
  foreach ($level in @(0, 50, 100)) {
    $y = $plotTop + $plotHeight * (1 - $level / 100.0)
    if ($level -gt 0) {
      $line = New-Object System.Windows.Shapes.Line
      $line.X1 = $gutter
      $line.X2 = $gutter + $plotWidth
      $line.Y1 = $y
      $line.Y2 = $y
      $line.Stroke = $script:BrushGrid
      $line.StrokeThickness = 1
      $dash = New-Object System.Windows.Media.DoubleCollection
      [void]$dash.Add(2.0)
      [void]$dash.Add(3.0)
      $line.StrokeDashArray = $dash
      $canvas.Children.Add($line) | Out-Null
    }
    $tick = New-TextBlock -Text ([string]$level) -Size 8 -Brush $script:BrushGridText
    $tick.Width = $gutter - 6
    $tick.TextAlignment = 'Right'
    [System.Windows.Controls.Canvas]::SetLeft($tick, 0)
    [System.Windows.Controls.Canvas]::SetTop($tick, $y - 6)
    $canvas.Children.Add($tick) | Out-Null
  }

  if ($count -le 0) { return $canvas }

  # 平均线
  if ([int]$Report.stats.scoredDays -gt 0) {
    $avg = [int]$Report.stats.avg
    $avgY = $plotTop + $plotHeight * (1 - $avg / 100.0)
    $avgLine = New-Object System.Windows.Shapes.Line
    $avgLine.X1 = $gutter
    $avgLine.X2 = $gutter + $plotWidth
    $avgLine.Y1 = $avgY
    $avgLine.Y2 = $avgY
    $avgLine.Stroke = $script:BrushBarOk
    $avgLine.StrokeThickness = 1
    $avgDash = New-Object System.Windows.Media.DoubleCollection
    [void]$avgDash.Add(4.0)
    [void]$avgDash.Add(3.0)
    $avgLine.StrokeDashArray = $avgDash
    $canvas.Children.Add($avgLine) | Out-Null
    $avgText = New-TextBlock -Text ("平均 " + $avg) -Size 8 -Brush $script:BrushBarOk
    [System.Windows.Controls.Canvas]::SetLeft($avgText, ($gutter + $plotWidth - 42))
    [System.Windows.Controls.Canvas]::SetTop($avgText, ($avgY - 11))
    $canvas.Children.Add($avgText) | Out-Null
  }

  $slot = $plotWidth / $count
  $labelSize = 8.5
  if ($kind -eq 'week') { $labelSize = 10 }
  for ($index = 0; $index -lt $count; $index += 1) {
    $bucket = $buckets[$index]
    $score = [int]$bucket.score
    $left = $gutter + $slot * $index
    $bar = New-ScoreBar -Score $score -Width $slot -PlotHeight $plotHeight -Today ([bool]$bucket.today) -Idle ([bool]$bucket.idle)
    [System.Windows.Controls.Canvas]::SetLeft($bar, $left)
    [System.Windows.Controls.Canvas]::SetTop($bar, $plotTop)
    $bar.ToolTip = [string]$bucket.tooltip
    $canvas.Children.Add($bar) | Out-Null

    # 周视图把分数写在柱子上方，方便直接读数
    if ($kind -eq 'week' -and $score -ge 0 -and -not [bool]$bucket.idle) {
      $barHeight = [math]::Max(3.0, $plotHeight * $score / 100.0)
      $scoreText = New-TextBlock -Text ([string]$score) -Size 8.5 -Brush $script:BrushBarOk
      $scoreText.Width = $slot
      $scoreText.TextAlignment = 'Center'
      $top = $plotTop + $plotHeight - $barHeight - 12
      if ($top -lt 0) { $top = 0 }
      [System.Windows.Controls.Canvas]::SetLeft($scoreText, $left)
      [System.Windows.Controls.Canvas]::SetTop($scoreText, $top)
      $canvas.Children.Add($scoreText) | Out-Null
    }

    $labelText = [string]$bucket.label
    $showLabel = $true
    if ($kind -eq 'month') {
      $dayNumber = 0
      if ([int]::TryParse($labelText, [ref]$dayNumber)) {
        $showLabel = (($dayNumber % 5) -eq 0) -or [bool]$bucket.today
      }
    }
    if ($showLabel) {
      $label = New-TextBlock -Text $labelText -Size $labelSize -Brush $script:BrushGridText
      if ([bool]$bucket.today) {
        $label.Foreground = $script:BrushPrimary
        $label.FontWeight = [System.Windows.FontWeights]::SemiBold
      }
      $label.Width = $slot
      $label.TextAlignment = 'Center'
      [System.Windows.Controls.Canvas]::SetLeft($label, $left)
      [System.Windows.Controls.Canvas]::SetTop($label, $plotTop + $plotHeight + 2)
      $canvas.Children.Add($label) | Out-Null
    }
  }
  return $canvas
}

# 面板里的本周迷你图：7 根小柱子 + 周几
function New-WeekSparkCard {
  param($Report)
  $card = New-Card
  $panel = New-Object System.Windows.Controls.StackPanel

  $head = New-Object System.Windows.Controls.Grid
  $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $title = New-TextBlock -Text '本周分数' -Size 12 -Weight 'Bold'
  [System.Windows.Controls.Grid]::SetColumn($title, 0)
  $head.Children.Add($title) | Out-Null
  $meta = '还没有记录'
  if ([int]$Report.stats.scoredDays -gt 0) {
    $meta = '平均 ' + $Report.stats.avg + ' 分'
    if ($null -ne $Report.stats.best) {
      $meta = $meta + ' · 最好 ' + $Report.stats.best.score + ' 分'
    }
  }
  $metaText = New-TextBlock -Text $meta -Size 10 -Brush $script:BrushMuted
  $metaText.VerticalAlignment = 'Center'
  [System.Windows.Controls.Grid]::SetColumn($metaText, 1)
  $head.Children.Add($metaText) | Out-Null
  $panel.Children.Add($head) | Out-Null

  $canvas = New-Object System.Windows.Controls.Canvas
  $width = 336.0
  $canvas.Width = $width
  $canvas.Height = 44
  $buckets = @($Report.buckets)
  $count = 1
  if ($buckets.Count -gt 0) { $count = $buckets.Count }
  $slot = $width / $count
  $barArea = 30.0
  for ($index = 0; $index -lt $buckets.Count; $index += 1) {
    $bucket = $buckets[$index]
    $score = [int]$bucket.score
    $left = $slot * $index
    $bar = New-ScoreBar -Score $score -Width $slot -PlotHeight $barArea -Today ([bool]$bucket.today) -Idle ([bool]$bucket.idle)
    [System.Windows.Controls.Canvas]::SetLeft($bar, $left)
    [System.Windows.Controls.Canvas]::SetTop($bar, 0)
    $bar.ToolTip = [string]$bucket.tooltip
    $canvas.Children.Add($bar) | Out-Null
    $label = New-TextBlock -Text ([string]$bucket.label) -Size 8.5 -Brush $script:BrushGridText
    if ([bool]$bucket.today) {
      $label.Foreground = $script:BrushPrimary
      $label.FontWeight = [System.Windows.FontWeights]::SemiBold
    }
    $label.Width = $slot
    $label.TextAlignment = 'Center'
    [System.Windows.Controls.Canvas]::SetLeft($label, $left)
    [System.Windows.Controls.Canvas]::SetTop($label, 31)
    $canvas.Children.Add($label) | Out-Null
  }
  $canvas.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
  $panel.Children.Add($canvas) | Out-Null

  $card.Child = $panel
  return $card
}

# 面板顶部的「今日评分」卡片
function New-ScoreCard {
  param($Score, $Yesterday)
  $card = New-Card
  $panel = New-Object System.Windows.Controls.StackPanel

  $head = New-Object System.Windows.Controls.Grid
  $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $label = New-TextBlock -Text '今日评分' -Size 11 -Brush $script:BrushMuted
  $label.VerticalAlignment = 'Center'
  [System.Windows.Controls.Grid]::SetColumn($label, 0)
  $head.Children.Add($label) | Out-Null
  $number = New-Object System.Windows.Controls.StackPanel
  $number.Orientation = 'Horizontal'
  $number.HorizontalAlignment = 'Right'
  $value = New-TextBlock -Text ([string]$Score.score) -Size 24 -Weight 'Bold' -Brush $script:BrushPrimary
  $unit = New-TextBlock -Text '分' -Size 10 -Brush $script:BrushMuted
  $unit.VerticalAlignment = 'Bottom'
  $unit.Margin = [System.Windows.Thickness]::new(2, 0, 0, 4)
  $number.Children.Add($value) | Out-Null
  $number.Children.Add($unit) | Out-Null
  [System.Windows.Controls.Grid]::SetColumn($number, 1)
  $head.Children.Add($number) | Out-Null
  $panel.Children.Add($head) | Out-Null

  $chipRow = New-Object System.Windows.Controls.StackPanel
  $chipRow.Orientation = 'Horizontal'
  $chipRow.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
  $chipRow.Children.Add((New-GradeChip -Mark $Score.mark -Name $Score.grade)) | Out-Null
  $breakdown = New-Object System.Collections.ArrayList
  foreach ($part in @($Score.parts)) { [void]$breakdown.Add("$($part.label) $($part.got)") }
  $partsText = New-TextBlock -Text ($breakdown -join ' · ') -Size 10 -Brush $script:BrushMuted -Wrap $true
  $partsText.Margin = [System.Windows.Thickness]::new(7, 0, 0, 0)
  $partsText.VerticalAlignment = 'Center'
  $chipRow.Children.Add($partsText) | Out-Null
  $panel.Children.Add($chipRow) | Out-Null

  $comment = New-TextBlock -Text $Score.comment -Size 11 -Brush $script:BrushMuted -Wrap $true
  $comment.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
  $panel.Children.Add($comment) | Out-Null

  $foot = New-Object System.Windows.Controls.Grid
  $foot.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $foot.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $foot.Margin = [System.Windows.Thickness]::new(0, 5, 0, 0)
  $yesterdayText = ''
  if ($null -ne $Yesterday) {
    $yesterdayIdle = ($Yesterday -is [System.Collections.IDictionary] -and $Yesterday.Contains('idle') -and [bool]$Yesterday['idle'])
    if ($yesterdayIdle) {
      $yesterdayText = '昨天没来'
    } else {
      $yesterdayGrade = Get-PetGrade ([int]$Yesterday.score)
      $yesterdayText = '昨天 ' + $Yesterday.score + ' 分 · ' + $yesterdayGrade.mark + ' ' + $yesterdayGrade.name
    }
  }
  $yLabel = New-TextBlock -Text $yesterdayText -Size 10 -Brush $script:BrushFaint
  $yLabel.VerticalAlignment = 'Center'
  [System.Windows.Controls.Grid]::SetColumn($yLabel, 0)
  $foot.Children.Add($yLabel) | Out-Null
  $link = New-TinyButton -Tag 'records' -Text '看记录 ›'
  [System.Windows.Controls.Grid]::SetColumn($link, 1)
  $foot.Children.Add($link) | Out-Null
  $panel.Children.Add($foot) | Out-Null

  $card.Child = $panel
  return $card
}

# ---------------------------------------------------------------- 记录窗口

function New-ReportTabButton {
  param([string]$Tab, [string]$Text)
  $button = New-Object System.Windows.Controls.Button
  $styleName = 'GhostButton'
  if ($script:ReportTab -eq $Tab) { $styleName = 'DarkButton' }
  $button.Style = $window.FindResource($styleName)
  $button.Content = $Text
  $button.Tag = 'tab|' + $Tab
  $button.FontSize = 12
  $button.Height = 30
  $button.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
  $button.Add_Click({
    param($s, $e)
    $parts = ([string]$s.Tag) -split '\|'
    Set-ReportPeriod -Tab $parts[1] -Shift 0
  })
  return $button
}

function Build-ReportBody {
  if ($null -eq $script:ReportContentHost) { return }
  $tab = $script:ReportTab
  foreach ($key in @('week', 'month', 'year')) {
    if (-not $script:ReportTabs.ContainsKey($key)) { continue }
    $button = $script:ReportTabs[$key]
    if ($key -eq $tab) { $button.Style = $window.FindResource('DarkButton') }
    else { $button.Style = $window.FindResource('GhostButton') }
  }

  $report = Get-PetReport $script:State $tab (Get-PetNow) ([int]$script:ReportShift[$tab])
  $script:ReportShift[$tab] = $report.shift
  $hostPanel = $script:ReportContentHost
  $hostPanel.Children.Clear()

  # 期间切换
  $periodCard = New-Card
  $periodGrid = New-Object System.Windows.Controls.Grid
  $periodGrid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $periodGrid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $periodGrid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $prev = New-Object System.Windows.Controls.Button
  $prev.Style = $window.FindResource('GhostButton')
  $prev.Content = '‹'
  $prev.FontSize = 14
  $prev.Width = 28
  $prev.Height = 26
  $prev.Tag = 'nav|prev'
  $prev.IsEnabled = [bool]$report.canPrev
  $prev.Add_Click({ param($s, $e) Set-ReportPeriod -Tab $script:ReportTab -Shift ([int]$script:ReportShift[$script:ReportTab] - 1) })
  [System.Windows.Controls.Grid]::SetColumn($prev, 0)
  $periodGrid.Children.Add($prev) | Out-Null
  $center = New-Object System.Windows.Controls.StackPanel
  $center.HorizontalAlignment = 'Center'
  $title = New-TextBlock -Text ([string]$report.title) -Size 15 -Weight 'Bold' -Brush $script:BrushPrimary
  $title.HorizontalAlignment = 'Center'
  $center.Children.Add($title) | Out-Null
  $subtitle = New-TextBlock -Text ("$($report.subtitle) · 来了 $($report.stats.activeDays)/$($report.stats.totalDays) 天") -Size 10 -Brush $script:BrushMuted
  $subtitle.HorizontalAlignment = 'Center'
  $subtitle.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0)
  $center.Children.Add($subtitle) | Out-Null
  [System.Windows.Controls.Grid]::SetColumn($center, 1)
  $periodGrid.Children.Add($center) | Out-Null
  $next = New-Object System.Windows.Controls.Button
  $next.Style = $window.FindResource('GhostButton')
  $next.Content = '›'
  $next.FontSize = 14
  $next.Width = 28
  $next.Height = 26
  $next.Tag = 'nav|next'
  $next.IsEnabled = [bool]$report.canNext
  $next.Add_Click({ param($s, $e) Set-ReportPeriod -Tab $script:ReportTab -Shift ([int]$script:ReportShift[$script:ReportTab] + 1) })
  [System.Windows.Controls.Grid]::SetColumn($next, 2)
  $periodGrid.Children.Add($next) | Out-Null
  $periodCard.Child = $periodGrid
  $hostPanel.Children.Add($periodCard) | Out-Null

  # 这一周完成过周目标就盖个「朕已阅」的爪印批示
  if ($tab -eq 'week') {
    $weekKey = ''
    if ($report.start -is [datetime]) { $weekKey = ([datetime]$report.start).ToString('yyyy-MM-dd') }
    $pawCount = Get-PetWeekPawCount $script:State $weekKey
    if ($pawCount -gt 0) {
      $hostPanel.Children.Add((New-PawStampCard -Paws $pawCount)) | Out-Null
    }
  }

  # 总览：平均分 + 四个数字
  $summaryCard = New-Card
  $summaryGrid = New-Object System.Windows.Controls.Grid
  $summaryGrid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $summaryGrid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $left = New-Object System.Windows.Controls.StackPanel
  $avgRow = New-Object System.Windows.Controls.StackPanel
  $avgRow.Orientation = 'Horizontal'
  $avgValue = New-TextBlock -Text ([string]$report.stats.avgLabel) -Size 38 -Weight 'Bold' -Brush $script:BrushPrimary
  $avgRow.Children.Add($avgValue) | Out-Null
  $avgUnit = New-TextBlock -Text '分' -Size 11 -Brush $script:BrushMuted
  $avgUnit.VerticalAlignment = 'Bottom'
  $avgUnit.Margin = [System.Windows.Thickness]::new(3, 0, 0, 8)
  $avgRow.Children.Add($avgUnit) | Out-Null
  $left.Children.Add($avgRow) | Out-Null
  $avgLabel = New-TextBlock -Text '平均分' -Size 10 -Brush $script:BrushMuted
  $avgLabel.Margin = [System.Windows.Thickness]::new(0, -2, 0, 4)
  $left.Children.Add($avgLabel) | Out-Null
  $grade = Get-PetGrade ([double]$report.stats.avg)
  if ([int]$report.stats.scoredDays -gt 0) {
    $left.Children.Add((New-GradeChip -Mark $grade.mark -Name $grade.name)) | Out-Null
  } else {
    $noneChip = New-GradeChip -Mark '—' -Name '还没有记录'
    $left.Children.Add($noneChip) | Out-Null
  }
  [System.Windows.Controls.Grid]::SetColumn($left, 0)
  $summaryGrid.Children.Add($left) | Out-Null

  $statsGrid = New-Object System.Windows.Controls.Grid
  $statsGrid.Width = 168
  for ($column = 0; $column -lt 2; $column += 1) {
    $statsGrid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  }
  $statsGrid.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
  $statsGrid.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
  $statValues = @(
    @{ value = [string]$report.stats.checkins; label = '打卡条数' },
    @{ value = [string]$report.stats.activeDays; label = '坚持天数' },
    @{ value = [string]$report.stats.tasks; label = '完成任务' },
    @{ value = $(if ($report.stats.points -gt 0) { '+' + $report.stats.points } else { '0' }); label = '赚到积分' }
  )
  $statIndex = 0
  foreach ($stat in $statValues) {
    $cell = New-Object System.Windows.Controls.StackPanel
    $cell.Margin = [System.Windows.Thickness]::new(0, 0, 4, 6)
    $cellValue = New-TextBlock -Text $stat.value -Size 16 -Weight 'Bold' -Brush $script:BrushPrimary
    $cell.Children.Add($cellValue) | Out-Null
    $cellLabel = New-TextBlock -Text $stat.label -Size 9.5 -Brush $script:BrushMuted
    $cell.Children.Add($cellLabel) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($cell, ($statIndex % 2))
    [System.Windows.Controls.Grid]::SetRow($cell, [math]::Floor($statIndex / 2))
    $statsGrid.Children.Add($cell) | Out-Null
    $statIndex += 1
  }
  [System.Windows.Controls.Grid]::SetColumn($statsGrid, 1)
  $summaryGrid.Children.Add($statsGrid) | Out-Null
  $summaryCard.Child = $summaryGrid
  $hostPanel.Children.Add($summaryCard) | Out-Null

  $comment = New-TextBlock -Text ([string]$report.comment) -Size 11 -Brush $script:BrushMuted -Wrap $true
  $comment.Margin = [System.Windows.Thickness]::new(2, -2, 2, 10)
  $hostPanel.Children.Add($comment) | Out-Null

  if ([int]$report.stats.idleDays -gt 0) {
    $attendance = New-TextBlock -Text ("这段时间来了 " + $report.stats.activeDays + " 天，缺勤 " + $report.stats.idleDays + " 天（灰点是没来的日子）。") -Size 10.5 -Brush $script:BrushMuted -Wrap $true
    $attendance.Margin = [System.Windows.Thickness]::new(2, -8, 2, 10)
    $hostPanel.Children.Add($attendance) | Out-Null
  }

  # 图表
  $chartCard = New-Card
  $chartPanel = New-Object System.Windows.Controls.StackPanel
  $chartHead = New-Object System.Windows.Controls.Grid
  $chartHead.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $chartHead.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $chartTitleText = '每日分数'
  if ($tab -eq 'year') { $chartTitleText = '每月平均分' }
  $chartTitle = New-TextBlock -Text $chartTitleText -Size 12 -Weight 'Bold'
  [System.Windows.Controls.Grid]::SetColumn($chartTitle, 0)
  $chartHead.Children.Add($chartTitle) | Out-Null
  $legend = New-Object System.Windows.Controls.StackPanel
  $legend.Orientation = 'Horizontal'
  $legend.Children.Add((New-LegendItem -Text '今天' -Brush $script:BrushToday)) | Out-Null
  [System.Windows.Controls.Grid]::SetColumn($legend, 1)
  $chartHead.Children.Add($legend) | Out-Null
  $chartPanel.Children.Add($chartHead) | Out-Null
  $chart = New-ReportChart -Report $report -Width 360 -Height 150
  $chartBox = New-Object System.Windows.Controls.Viewbox
  $chartBox.Stretch = 'Uniform'
  $chartBox.HorizontalAlignment = 'Left'
  $chartBox.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
  $chartBox.Child = $chart
  $chartPanel.Children.Add($chartBox) | Out-Null
  $chartCard.Child = $chartPanel
  $hostPanel.Children.Add($chartCard) | Out-Null

  # 分数分布 + 最好 / 最低
  $distCard = New-Card
  $distPanel = New-Object System.Windows.Controls.StackPanel
  $distTitle = New-TextBlock -Text '分数分布' -Size 11.5 -Weight 'SemiBold'
  $distPanel.Children.Add($distTitle) | Out-Null
  $chips = New-Object System.Windows.Controls.WrapPanel
  $chips.Margin = [System.Windows.Thickness]::new(0, 5, 0, 0)
  foreach ($mark in @('S', 'A', 'B', 'C', 'D', 'E', 'F')) {
    $count = 0
    if ($report.stats.marks.ContainsKey($mark)) { $count = [int]$report.stats.marks[$mark] }
    $chipBorder = New-Object System.Windows.Controls.Border
    $chipBorder.CornerRadius = [System.Windows.CornerRadius]::new(6)
    $chipBorder.Padding = [System.Windows.Thickness]::new(6, 2, 6, 2)
    $chipBorder.Margin = [System.Windows.Thickness]::new(0, 0, 4, 4)
    $chipBorder.Background = $script:BrushChip
    if ($count -gt 0) { $chipBorder.Background = $script:BrushBarHigh }
    $chipText = New-TextBlock -Text ("$mark " + $count) -Size 9.5 -Brush $script:BrushMuted
    if ($count -gt 0) { $chipText.Foreground = $script:BrushWhite }
    $chipBorder.Child = $chipText
    $chips.Children.Add($chipBorder) | Out-Null
  }
  $distPanel.Children.Add($chips) | Out-Null
  $bestText = '这段时间还没有记录。'
  if ($null -ne $report.stats.best) {
    $bestText = '最好的一天 ' + $report.stats.best.label + ' · ' + $report.stats.best.score + ' 分'
    if ($null -ne $report.stats.worst -and $report.stats.worst.key -ne $report.stats.best.key) {
      $bestText = $bestText + '　最低 ' + $report.stats.worst.label + ' · ' + $report.stats.worst.score + ' 分'
    }
  }
  $bestLabel = New-TextBlock -Text $bestText -Size 10 -Brush $script:BrushMuted -Wrap $true
  $bestLabel.Margin = [System.Windows.Thickness]::new(0, 2, 0, 0)
  $distPanel.Children.Add($bestLabel) | Out-Null
  $distCard.Child = $distPanel
  $hostPanel.Children.Add($distCard) | Out-Null

  $hint = New-TextBlock -Text '每天 0 点，小猫会给过去的一天打分；当天分数会随打卡实时变化。' -Size 9.5 -Brush $script:BrushFaint -Wrap $true
  $hint.Margin = [System.Windows.Thickness]::new(2, 0, 2, 8)
  $hostPanel.Children.Add($hint) | Out-Null
}

function Set-ReportPeriod {
  param([string]$Tab, [int]$Shift = 0)
  if ($null -eq $script:ReportWindow) { return }
  if (@('week', 'month', 'year') -notcontains $Tab) { return }
  $script:ReportTab = $Tab
  $script:ReportShift[$Tab] = $Shift
  Build-ReportBody
}

function Show-RecordsWindow {
  param([string]$Tab = 'week')
  if (@('week', 'month', 'year') -notcontains $Tab) { $Tab = 'week' }
  if ($null -ne $script:ReportWindow) {
    $script:ReportTab = $Tab
    Build-ReportBody
    $script:ReportWindow.Activate() | Out-Null
    return
  }
  $script:ReportTab = $Tab
  $reportWindow = New-Object System.Windows.Window
  $reportWindow.Title = '小黑的分析 · 周 / 月 / 年'
  $reportWindow.Width = 440
  $reportWindow.Height = 660
  $reportWindow.MinWidth = 400
  $reportWindow.MinHeight = 480
  $reportWindow.ResizeMode = 'CanResize'
  $reportWindow.WindowStartupLocation = 'CenterScreen'
  $reportWindow.Background = $script:BrushPanelBg
  $reportWindow.FontFamily = $window.FontFamily
  $reportWindow.Topmost = $window.Topmost
  $reportWindow.ShowInTaskbar = $false
  $reportWindow.Owner = $window
  $reportWindow.Add_PreviewKeyDown({
    param($s, $e)
    if ($e.Key -eq 'Escape') { $s.Close() }
  })
  $reportWindow.Add_Closed({ $script:ReportWindow = $null })

  $root = New-Object System.Windows.Controls.Grid
  $root.Margin = [System.Windows.Thickness]::new(12, 10, 12, 10)
  $root.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
  $root.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = '*' }))
  $root.Background = $script:BrushPanelBg

  $tabs = New-Object System.Windows.Controls.Primitives.UniformGrid
  $tabs.Rows = 1
  $tabs.Columns = 3
  $tabs.Margin = [System.Windows.Thickness]::new(0, 0, 0, 10)
  $script:ReportTabs = @{}
  foreach ($pair in @(@('week', '周记录'), @('month', '月记录'), @('year', '年记录'))) {
    $button = New-ReportTabButton -Tab $pair[0] -Text $pair[1]
    $script:ReportTabs[$pair[0]] = $button
    $tabs.Children.Add($button) | Out-Null
  }
  [System.Windows.Controls.Grid]::SetRow($tabs, 0)
  $root.Children.Add($tabs) | Out-Null

  $scroll = New-Object System.Windows.Controls.ScrollViewer
  $scroll.VerticalScrollBarVisibility = 'Auto'
  $scroll.HorizontalScrollBarVisibility = 'Disabled'
  $scroll.Margin = [System.Windows.Thickness]::new(0, 0, -6, 0)
  $body = New-Object System.Windows.Controls.StackPanel
  $body.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
  $scroll.Content = $body
  [System.Windows.Controls.Grid]::SetRow($scroll, 1)
  $root.Children.Add($scroll) | Out-Null

  $script:ReportContentHost = $body
  $reportWindow.Content = $root
  $script:ReportWindow = $reportWindow
  $reportWindow.Show()
  Build-ReportBody
}

function Close-RecordsWindow {
  if ($null -ne $script:ReportWindow) {
    $script:ReportWindow.Close()
    $script:ReportWindow = $null
  }
}

# ---------------------------------------------------------------- 截图探针
# 用来在没有真人操作时验证三个标签页都能正常渲染（见 pet-app.ps1 -ReportProbe）。

function Save-VisualPng {
  param($Element, [string]$Path, [string]$Backdrop = '', [int]$Scale = 1)
  if ($Scale -lt 1) { $Scale = 1 }
  $width = [int][math]::Ceiling($Element.ActualWidth)
  $height = [int][math]::Ceiling($Element.ActualHeight)
  if ($width -le 0 -or $height -le 0) { return 'no-size' }
  $pixelWidth = $width * $Scale
  $pixelHeight = $height * $Scale
  $bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($pixelWidth, $pixelHeight, (96.0 * $Scale), (96.0 * $Scale), [System.Windows.Media.PixelFormats]::Pbgra32)
  $bitmap.Render($Element)
  $source = $bitmap
  if (-not [string]::IsNullOrWhiteSpace($Backdrop)) {
    $brush = [System.Windows.Media.BrushConverter]::new().ConvertFromString($Backdrop)
    $rect = New-Object System.Windows.Rect(0, 0, $pixelWidth, $pixelHeight)
    $visual = New-Object System.Windows.Media.DrawingVisual
    $context = $visual.RenderOpen()
    try {
      $context.DrawRectangle($brush, $null, $rect)
      $context.DrawImage($bitmap, $rect)
    } finally {
      $context.Close()
    }
    $composed = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($pixelWidth, $pixelHeight, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
    $composed.Render($visual)
    $source = $composed
  }
  $encoder = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
  $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($source))
  $stream = [System.IO.File]::Create($Path)
  try { $encoder.Save($stream) } finally { $stream.Close() }
  return 'ok'
}

function Save-ReportPng {
  param([string]$Name)
  try {
    $dir = $env:TEMP
    if (-not [string]::IsNullOrWhiteSpace($script:ReportProbeOut)) { $dir = $script:ReportProbeOut }
    return Save-VisualPng -Element $script:ReportWindow.Content -Path (Join-Path $dir ($Name + '.png'))
  } catch {
    return ('error ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptName + ':' + $_.InvocationInfo.ScriptLineNumber)
  }
}

function Start-ReportProbe {
  param([string]$Marker = '', [string]$OutDir = '', [switch]$CloseApp)
  $script:ReportProbeMarker = $Marker
  $script:ReportProbeOut = $OutDir
  $script:ReportProbeResults = New-Object System.Collections.ArrayList
  $script:ReportProbeCloseApp = [bool]$CloseApp
  if (-not [string]::IsNullOrWhiteSpace($OutDir) -and -not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
  }
  Show-RecordsWindow -Tab 'week'
  $script:ReportProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:ReportProbeTimer.Interval = [TimeSpan]::FromMilliseconds(700)
  $script:ReportProbeTimer.Add_Tick({
    $script:ReportProbeTimer.Stop()
    try {
      $script:ReportWindow.UpdateLayout()
      [void]$script:ReportProbeResults.Add('week=' + (Save-ReportPng 'report-week'))
      Set-ReportPeriod -Tab 'month' -Shift 0
      $script:ReportWindow.UpdateLayout()
      [void]$script:ReportProbeResults.Add('month=' + (Save-ReportPng 'report-month'))
      Set-ReportPeriod -Tab 'year' -Shift 0
      $script:ReportWindow.UpdateLayout()
      [void]$script:ReportProbeResults.Add('year=' + (Save-ReportPng 'report-year'))
      Set-ReportPeriod -Tab 'week' -Shift -1
      $script:ReportWindow.UpdateLayout()
      [void]$script:ReportProbeResults.Add('week-prev=' + (Save-ReportPng 'report-week-prev'))
      Set-ReportPeriod -Tab 'week' -Shift 0
    } catch {
      [void]$script:ReportProbeResults.Add('error=' + $_.Exception.Message)
    } finally {
      if (-not [string]::IsNullOrWhiteSpace($script:ReportProbeMarker)) {
        Set-Content -LiteralPath $script:ReportProbeMarker -Value ($script:ReportProbeResults -join "`n") -Encoding UTF8
      }
      Close-RecordsWindow
      if ($script:ReportProbeCloseApp) { $window.Close() }
    }
  })
  $script:ReportProbeTimer.Start()
}
