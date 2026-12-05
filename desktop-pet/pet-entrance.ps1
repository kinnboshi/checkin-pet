# 打卡小猫 · 开机登场动画
# 电脑启动后（uptime 很短的第一次启动）：天上开一个黑洞，小猫从里面掉出来，
# 落到草地上滚两圈，再坐好；动画用一块全屏透明层演，演完淡出，露出真正的桌宠。
# 由 pet-app.ps1 调用；右键菜单「开场动画」可以手动重播。

$script:EntranceRunning = $false
$script:EntranceOverlay = $null
$script:EntranceTimer = $null
$script:EntranceWatch = $null
$script:EntranceParts = $null
$script:EntranceTimeline = @{}
$script:EntranceProbeMode = $false
$script:EntranceProbeTimes = @()
$script:EntranceProbeOut = ''
$script:EntranceProbeMarker = ''
$script:EntranceProbeResults = $null
$script:EntranceProbeDone = @()

# ---------------------------------------------------------------- 素材

function New-EntranceGrass {
  param([double]$Width = 340, [double]$Height = 140, [double]$Ground = 92, [switch]$Front)
  $canvas = New-Object System.Windows.Controls.Canvas
  $canvas.Width = $Width
  $canvas.Height = $Height
  $random = New-Object System.Random($(if ($Front) { 53 } else { 29 }))
  $colors = @('#5E8F4F', '#6FA25C')
  if ($Front) { $colors = @('#8FC776', '#A6D98A') }
  if (-not $Front) {
    $mound = New-Object System.Windows.Shapes.Ellipse
    $mound.Width = $Width - 70
    $mound.Height = 26
    $mound.Fill = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6FA25C')
    $mound.Opacity = 0.42
    [System.Windows.Controls.Canvas]::SetLeft($mound, 35)
    [System.Windows.Controls.Canvas]::SetTop($mound, ($Ground - 13))
    $canvas.Children.Add($mound) | Out-Null
  }
  $count = 46
  $maxHeight = 58
  if ($Front) { $count = 14; $maxHeight = 40 }
  for ($index = 0; $index -lt $count; $index += 1) {
    $x = 10 + $random.NextDouble() * ($Width - 20)
    $bladeHeight = 16 + $random.NextDouble() * $maxHeight
    $lean = ($random.NextDouble() - 0.5) * 16
    $geometry = New-Object System.Windows.Media.StreamGeometry
    $context = $geometry.Open()
    try {
      $context.BeginFigure((New-Object System.Windows.Point($x, $Ground)), $false, $false)
      $context.QuadraticBezierTo(
        (New-Object System.Windows.Point(($x + $lean * 0.25), ($Ground - $bladeHeight * 0.6))),
        (New-Object System.Windows.Point(($x + $lean), ($Ground - $bladeHeight))),
        $true,
        $false)
    } finally {
      $context.Close()
    }
    $geometry.Freeze()
    $blade = New-Object System.Windows.Shapes.Path
    $blade.Data = $geometry
    $blade.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFromString($colors[$index % $colors.Count])
    $blade.StrokeThickness = 1.4 + $random.NextDouble() * 1.2
    $blade.StrokeStartLineCap = 'Round'
    $blade.StrokeEndLineCap = 'Round'
    $blade.Opacity = 0.6 + $random.NextDouble() * 0.4
    $canvas.Children.Add($blade) | Out-Null
  }
  return $canvas
}

function New-EntranceHole {
  param([double]$Size = 128)
  $canvas = New-Object System.Windows.Controls.Canvas
  $canvas.Width = $Size
  $canvas.Height = $Size
  $core = New-Object System.Windows.Shapes.Ellipse
  $core.Width = $Size
  $core.Height = $Size
  $brush = New-Object System.Windows.Media.RadialGradientBrush
  $brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.Color]::FromArgb(255, 0, 0, 0), 0.0)))
  $brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.Color]::FromArgb(255, 6, 6, 12), 0.55)))
  $brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.Color]::FromArgb(255, 27, 27, 33), 0.80)))
  $brush.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.Color]::FromArgb(0, 0, 0, 0), 1.0)))
  $core.Fill = $brush
  $canvas.Children.Add($core) | Out-Null
  $rim = New-Object System.Windows.Shapes.Ellipse
  $rim.Width = $Size - 6
  $rim.Height = $Size - 6
  [System.Windows.Controls.Canvas]::SetLeft($rim, 3)
  [System.Windows.Controls.Canvas]::SetTop($rim, 3)
  $rim.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#3A3A46')
  $rim.StrokeThickness = 1.6
  $rim.Opacity = 0.85
  $canvas.Children.Add($rim) | Out-Null
  $swirl = New-Object System.Windows.Shapes.Ellipse
  $swirl.Width = $Size * 0.56
  $swirl.Height = $Size * 0.56
  [System.Windows.Controls.Canvas]::SetLeft($swirl, $Size * 0.22)
  [System.Windows.Controls.Canvas]::SetTop($swirl, $Size * 0.22)
  $dash = New-Object System.Windows.Media.DoubleCollection
  [void]$dash.Add(3.0)
  [void]$dash.Add(5.0)
  $swirl.StrokeDashArray = $dash
  $swirl.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFD64D')
  $swirl.StrokeThickness = 1.4
  $swirl.Opacity = 0.4
  $canvas.Children.Add($swirl) | Out-Null
  return $canvas
}

# 把窗口里那只猫抓成位图，动画里用
function Get-PetEntranceCat {
  try {
    $bitmap = New-Object System.Windows.Media.Imaging.RenderTargetBitmap(192, 192, 192, 192, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($CatView)
    $bitmap.Freeze()
    return $bitmap
  } catch {
    return $null
  }
}

# ---------------------------------------------------------------- 时间线

# 开机多久了（分钟）。PowerShell 5.1 是 .NET Framework，没有 TickCount64，用系统开机时间算。
function Get-PetBootTime {
  try {
    return (Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -ErrorAction Stop).LastBootUpTime
  } catch {
    return $null
  }
}

function Get-PetBootStamp {
  $boot = Get-PetBootTime
  if ($null -eq $boot) { return '' }
  return ([datetime]$boot).ToString('yyyy-MM-dd HH:mm:ss')
}

function Get-PetUptimeMinutes {
  $boot = Get-PetBootTime
  if ($null -ne $boot) { return ((Get-Date) - [datetime]$boot).TotalMinutes }
  return ([Environment]::TickCount / 60000.0)
}

function Test-PetEntranceDue {
  param([long]$Now = (Get-PetNow))
  try {
    if ($script:Dock -ne '') { return $false }
    # 同一次开机里只演一次（手动重开桌宠不会再演）
    $stamp = Get-PetBootStamp
    if (-not [string]::IsNullOrWhiteSpace($stamp) -and $script:State.ui.entranceBoot -eq $stamp) { return $false }
    return ((Get-PetUptimeMinutes) -lt 25.0)
  } catch {
    return $false
  }
}

function Get-EntranceFrame {
  param([double]$T)
  $timeline = $script:EntranceTimeline
  $baseX = [double]$timeline.catX
  $standY = [double]$timeline.standY
  $holeY = [double]$timeline.holeY
  $frame = @{
    catX           = $baseX
    catY           = $standY
    rotation       = 0.0
    scaleX         = 1.0
    scaleY         = 1.0
    catOpacity     = 1.0
    holeScale      = 1.0
    holeOpacity    = 1.0
    overlayOpacity = 1.0
    done           = $false
  }
  if ($T -lt 0.35) {
    # 黑洞撑开
    $frame.holeScale = Get-EntranceEaseOutBack ($T / 0.35)
    $frame.catOpacity = 0.0
  } elseif ($T -lt 1.00) {
    # 从洞里掉出来：先慢慢探出，再加速下落
    $p = ($T - 0.35) / 0.65
    $ease = $p * $p
    $frame.catY = $holeY + ($standY - $holeY) * $ease
    $frame.rotation = 25.0 * $p
    $frame.catOpacity = [math]::Min(1.0, $p * 6.0)
  } elseif ($T -lt 1.12) {
    # 落地压扁
    $p = ($T - 1.00) / 0.12
    $q = if ($p -lt 0.5) { $p * 2.0 } else { (1.0 - $p) * 2.0 }
    $frame.rotation = 25.0
    $frame.scaleX = 1.0 + 0.30 * $q
    $frame.scaleY = 1.0 - 0.34 * $q
  } elseif ($T -lt 1.92) {
    # 往右滚两圈
    $p = ($T - 1.12) / 0.80
    $ease = Get-EntranceEaseOut $p
    $frame.catX = $baseX + 92.0 * $ease
    $frame.rotation = 25.0 + 720.0 * $ease
  } elseif ($T -lt 2.32) {
    # 再滚回来
    $p = ($T - 1.92) / 0.40
    $ease = Get-EntranceEaseOut $p
    $frame.catX = $baseX + 92.0 - 92.0 * $ease
    $frame.rotation = 745.0 + 335.0 * $ease
  } elseif ($T -lt 2.72) {
    # 爬起来
    $p = ($T - 2.32) / 0.40
    $frame.rotation = 1080.0
    $frame.catY = $standY - 16.0 * [math]::Sin($p * [math]::PI)
  } elseif ($T -lt 3.15) {
    # 坐好，轻轻喘口气
    $frame.rotation = 1080.0
    $frame.scaleY = 1.0 + 0.015 * [math]::Sin(($T - 2.72) * 6.0)
  } elseif ($T -lt 3.55) {
    $frame.rotation = 1080.0
    $frame.overlayOpacity = [math]::Max(0.0, 1.0 - ($T - 3.15) / 0.40)
  } else {
    $frame.rotation = 1080.0
    $frame.overlayOpacity = 0.0
    $frame.done = $true
  }
  if ($T -ge 1.00) { $frame.holeOpacity = [math]::Max(0.0, 1.0 - ($T - 1.00) / 0.45) }
  return $frame
}

function Get-EntranceEaseOut {
  param([double]$T)
  return 1.0 - [math]::Pow(1.0 - $T, 3.0)
}

function Get-EntranceEaseOutBack {
  param([double]$T)
  $c1 = 1.70158
  $c3 = $c1 + 1.0
  return 1.0 + $c3 * [math]::Pow($T - 1.0, 3.0) + $c1 * [math]::Pow($T - 1.0, 2.0)
}

function Apply-EntranceFrame {
  param($Frame)
  $parts = $script:EntranceParts
  if ($null -eq $parts) { return }
  [System.Windows.Controls.Canvas]::SetLeft($parts.cat, ($Frame.catX - 48.0))
  [System.Windows.Controls.Canvas]::SetTop($parts.cat, ($Frame.catY - 48.0))
  $parts.catScale.ScaleX = $Frame.scaleX
  $parts.catScale.ScaleY = $Frame.scaleY
  $parts.catRotate.Angle = $Frame.rotation
  $parts.cat.Opacity = $Frame.catOpacity
  $parts.holeScale.ScaleX = [math]::Max(0.01, $Frame.holeScale)
  $parts.holeScale.ScaleY = [math]::Max(0.01, $Frame.holeScale)
  $parts.hole.Opacity = $Frame.holeOpacity
  $parts.overlay.Opacity = $Frame.overlayOpacity
}

# ---------------------------------------------------------------- 播放

function Start-PetEntrance {
  param(
    [switch]$Force,
    [double[]]$ProbeTimes = @(),
    [string]$ProbeOut = '',
    [string]$ProbeMarker = ''
  )
  if ($script:EntranceRunning) { return $false }
  if ($script:Dock -ne '') { return $false }
  $probeMode = @($ProbeTimes).Count -gt 0
  if (-not $Force -and -not $probeMode -and -not (Test-PetEntranceDue)) { return $false }
  $cat = Get-PetEntranceCat
  if ($null -eq $cat) { return $false }
  $work = [System.Windows.SystemParameters]::WorkArea
  $catX = $window.Left + 126.0
  $groundRaw = $window.Top + 154.0
  $catX = [math]::Max($work.Left + 180.0, [math]::Min($catX, $work.Right - 180.0))
  $groundY = [math]::Max($work.Top + 220.0, [math]::Min($groundRaw, $work.Bottom - 24.0))
  $holeY = [math]::Max($work.Top + 100.0, $groundY - 430.0)
  $script:EntranceTimeline = @{ catX = $catX; standY = ($groundY - 48.0); holeY = $holeY; groundY = $groundY }

  $overlay = New-Object System.Windows.Window
  $overlay.WindowStyle = 'None'
  $overlay.AllowsTransparency = $true
  $overlay.Background = [System.Windows.Media.Brushes]::Transparent
  $overlay.Topmost = $true
  $overlay.ShowInTaskbar = $false
  $overlay.ShowActivated = $false
  $overlay.ResizeMode = 'NoResize'
  $overlay.WindowStartupLocation = 'Manual'
  $overlay.Left = $work.Left
  $overlay.Top = $work.Top
  $overlay.Width = $work.Width
  $overlay.Height = $work.Height
  $overlay.IsHitTestVisible = $false

  $scene = New-Object System.Windows.Controls.Canvas
  $scene.Width = $work.Width
  $scene.Height = $work.Height
  $scene.Background = $null
  $overlay.Content = $scene

  $hole = New-EntranceHole
  $hole.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.5)
  $holeScale = New-Object System.Windows.Media.ScaleTransform
  $hole.RenderTransform = $holeScale
  [System.Windows.Controls.Canvas]::SetLeft($hole, ($catX - 64.0))
  [System.Windows.Controls.Canvas]::SetTop($hole, ($holeY - 64.0))
  $scene.Children.Add($hole) | Out-Null

  $grassBack = New-EntranceGrass
  [System.Windows.Controls.Canvas]::SetLeft($grassBack, ($catX - 170.0))
  [System.Windows.Controls.Canvas]::SetTop($grassBack, ($groundY - 92.0))
  $scene.Children.Add($grassBack) | Out-Null

  $catImage = New-Object System.Windows.Controls.Image
  $catImage.Source = $cat
  $catImage.Width = 96
  $catImage.Height = 96
  [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($catImage, [System.Windows.Media.BitmapScalingMode]::HighQuality)
  $catScale = New-Object System.Windows.Media.ScaleTransform
  $catScale.CenterX = 48
  $catScale.CenterY = 48
  $catRotate = New-Object System.Windows.Media.RotateTransform
  $catRotate.CenterX = 48
  $catRotate.CenterY = 48
  $catGroup = New-Object System.Windows.Media.TransformGroup
  $catGroup.Children.Add($catScale) | Out-Null
  $catGroup.Children.Add($catRotate) | Out-Null
  $catImage.RenderTransform = $catGroup
  [System.Windows.Controls.Canvas]::SetLeft($catImage, ($catX - 48.0))
  [System.Windows.Controls.Canvas]::SetTop($catImage, ($groundY - 48.0))
  $scene.Children.Add($catImage) | Out-Null

  $grassFront = New-EntranceGrass -Front
  [System.Windows.Controls.Canvas]::SetLeft($grassFront, ($catX - 170.0))
  [System.Windows.Controls.Canvas]::SetTop($grassFront, ($groundY - 92.0))
  $scene.Children.Add($grassFront) | Out-Null

  $script:EntranceParts = @{
    overlay   = $overlay
    scene     = $scene
    hole      = $hole
    holeScale = $holeScale
    cat       = $catImage
    catScale  = $catScale
    catRotate = $catRotate
    grassBack = $grassBack
    grassFront = $grassFront
  }
  $script:EntranceOverlay = $overlay
  $script:EntranceProbeMode = $probeMode
  $script:EntranceProbeTimes = @($ProbeTimes)
  $script:EntranceProbeDone = @()
  $script:EntranceProbeOut = $ProbeOut
  $script:EntranceProbeMarker = $ProbeMarker
  $script:EntranceProbeResults = New-Object System.Collections.ArrayList

  $script:State.ui.entranceAt = Get-PetNow
  $script:State.ui.entranceBoot = Get-PetBootStamp
  Save-PetState -State $script:State -Path $script:StatePath
  $window.Opacity = 0
  $overlay.Show()
  Set-WindowClickThrough $overlay
  $script:EntranceRunning = $true
  # 计时从第一帧真正画出来开始，避免主窗口初始化把开头几秒吃掉
  $script:EntranceWatch = $null
  $script:EntranceTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:EntranceTimer.Interval = [TimeSpan]::FromMilliseconds(16)
  $script:EntranceTimer.Add_Tick({
    if (-not $script:EntranceRunning) { return }
    if ($null -eq $script:EntranceWatch) { $script:EntranceWatch = [System.Diagnostics.Stopwatch]::StartNew() }
    try {
      $t = $script:EntranceWatch.Elapsed.TotalSeconds
      $frame = Get-EntranceFrame $t
      Apply-EntranceFrame $frame
      # 探针：在指定时间点截图
      if ($script:EntranceProbeMode) {
        for ($index = 0; $index -lt $script:EntranceProbeTimes.Count; $index += 1) {
          if ($script:EntranceProbeDone -contains $index) { continue }
          if ($t -lt [double]$script:EntranceProbeTimes[$index]) { continue }
          $script:EntranceProbeDone += $index
          try {
            $dir = $env:TEMP
            if (-not [string]::IsNullOrWhiteSpace($script:EntranceProbeOut)) { $dir = $script:EntranceProbeOut }
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $shot = Save-VisualPng -Element $script:EntranceParts.scene -Path (Join-Path $dir ("entrance-$index.png")) -Backdrop '#20242B'
            [void]$script:EntranceProbeResults.Add("t$index=" + $shot)
          } catch {
            [void]$script:EntranceProbeResults.Add("t$index=error " + $_.Exception.Message)
          }
        }
      }
      if ($frame.done) { Complete-PetEntrance }
    } catch {
      # 动画出错也要把遮罩收掉，别把桌面挡住
      Stop-PetEntrance
      $window.Opacity = 1
    }
  })
  $script:EntranceTimer.Start()
  return $true
}

function Complete-PetEntrance {
  if ($null -ne $script:EntranceTimer) { $script:EntranceTimer.Stop(); $script:EntranceTimer = $null }
  if ($null -ne $script:EntranceOverlay) {
    try { $script:EntranceOverlay.Close() } catch { }
    $script:EntranceOverlay = $null
  }
  $script:EntranceParts = $null
  $script:EntranceRunning = $false
  if ($null -ne $script:EntranceWatch) { $script:EntranceWatch.Stop(); $script:EntranceWatch = $null }
  $wasProbe = $script:EntranceProbeMode
  $script:EntranceProbeMode = $false
  if ($wasProbe) {
    if (-not [string]::IsNullOrWhiteSpace($script:EntranceProbeMarker)) {
      Set-Content -LiteralPath $script:EntranceProbeMarker -Value ($script:EntranceProbeResults -join "`n") -Encoding UTF8
    }
    $window.Close()
    return
  }
  $window.Opacity = 1
  Set-Flash '我从黑洞里掉出来了…还好有草地'
  Start-CatNod
}

function Stop-PetEntrance {
  if ($null -ne $script:EntranceTimer) { $script:EntranceTimer.Stop(); $script:EntranceTimer = $null }
  if ($null -ne $script:EntranceOverlay) {
    try { $script:EntranceOverlay.Close() } catch { }
    $script:EntranceOverlay = $null
  }
  $script:EntranceParts = $null
  $script:EntranceRunning = $false
  $script:EntranceProbeMode = $false
}
