# 打卡小猫 · 猫爪印
# 完成一个「本周目标」会当场盖一个大的猫爪印（红墨 + 冲击波），
# 同时在记录窗口的周记录里留下一枚「朕已阅 / 做得不错」的卡通红字批示。

$script:PawRed = '#D93636'
$script:PawDeep = '#B02A2A'
$script:PawSoft = '#F3C7C7'
$script:PawRunning = $false
$script:PawOverlay = $null
$script:PawTimer = $null
$script:PawWatch = $null
$script:PawParts = $null
$script:PawQuiet = $false
$script:PawProbeMode = $false
$script:PawProbeTimes = @()
$script:PawProbeDone = @()
$script:PawProbeOut = ''
$script:PawProbeMarker = ''
$script:PawProbeResults = $null

function New-PawBrush {
  param([string]$Color)
  return [System.Windows.Media.BrushConverter]::new().ConvertFromString($Color)
}

# 全屏特效层只负责画，不要挡住鼠标（WS_EX_TRANSPARENT）
if (-not ('PetNative.WindowStyles' -as [type])) {
  Add-Type -Namespace PetNative -Name WindowStyles -MemberDefinition @'
[DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hWnd, int nIndex);
[DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
'@ -ErrorAction SilentlyContinue
}

function Set-WindowClickThrough {
  param($Window)
  try {
    if (-not ('PetNative.WindowStyles' -as [type])) { return }
    $helper = New-Object System.Windows.Interop.WindowInteropHelper($Window)
    $handle = $helper.Handle
    if ($handle -eq [IntPtr]::Zero) { return }
    $style = [PetNative.WindowStyles]::GetWindowLong($handle, -20)
    [void][PetNative.WindowStyles]::SetWindowLong($handle, -20, ($style -bor 0x20))
  } catch { }
}

# 一只肉乎乎的猫爪印，返回 Viewbox，可以在任何尺寸下用
function New-PawPrint {
  param([double]$Size = 100, [string]$Color = '#D93636', [double]$Opacity = 0.95)
  $canvas = New-Object System.Windows.Controls.Canvas
  $canvas.Width = 100
  $canvas.Height = 100
  $brush = New-PawBrush $Color
  $pad = New-Object System.Windows.Shapes.Ellipse
  $pad.Width = 44
  $pad.Height = 35
  [System.Windows.Controls.Canvas]::SetLeft($pad, 28)
  [System.Windows.Controls.Canvas]::SetTop($pad, 54)
  $pad.Fill = $brush
  $canvas.Children.Add($pad) | Out-Null
  $toes = @(
    @{ x = 16; y = 30; w = 15; h = 18; a = -24 },
    @{ x = 34; y = 18; w = 15; h = 19; a = -9 },
    @{ x = 53; y = 18; w = 15; h = 19; a = 9 },
    @{ x = 71; y = 30; w = 15; h = 18; a = 24 }
  )
  foreach ($toe in $toes) {
    $el = New-Object System.Windows.Shapes.Ellipse
    $el.Width = $toe.w
    $el.Height = $toe.h
    $el.Fill = $brush
    $el.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.5)
    $rot = New-Object System.Windows.Media.RotateTransform
    $rot.Angle = $toe.a
    $el.RenderTransform = $rot
    [System.Windows.Controls.Canvas]::SetLeft($el, $toe.x)
    [System.Windows.Controls.Canvas]::SetTop($el, $toe.y)
    $canvas.Children.Add($el) | Out-Null
  }
  $viewbox = New-Object System.Windows.Controls.Viewbox
  $viewbox.Width = $Size
  $viewbox.Height = $Size
  $viewbox.Child = $canvas
  $viewbox.Opacity = $Opacity
  return $viewbox
}

# 卡通字：红字 + 深红细边 + 浅红投影，小字号下也清楚
function New-CartoonText {
  param(
    [string]$Text,
    [double]$Size = 24,
    [string]$Fill = '#D93636',
    [string]$Outline = '#8E1F1F',
    [double]$OutlineThickness = 1.2,
    [switch]$Shadow
  )
  $typeface = New-Object System.Windows.Media.Typeface('Microsoft YaHei UI, Microsoft YaHei')
  $formatted = New-Object System.Windows.Media.FormattedText(
    $Text,
    [System.Globalization.CultureInfo]::GetCultureInfo('zh-CN'),
    [System.Windows.FlowDirection]::LeftToRight,
    $typeface,
    $Size,
    [System.Windows.Media.Brushes]::Black,
    1.0)
  $geometry = $formatted.BuildGeometry((New-Object System.Windows.Point(0, 0)))
  $canvas = New-Object System.Windows.Controls.Canvas
  $canvas.Width = [math]::Ceiling($formatted.Width) + 6
  $canvas.Height = [math]::Ceiling($formatted.Height) + 6
  if ($Shadow) {
    $shadowPath = New-Object System.Windows.Shapes.Path
    $shadowPath.Data = $geometry
    $shadowPath.Fill = New-PawBrush '#F2CACA'
    $shadowPath.RenderTransform = New-Object System.Windows.Media.TranslateTransform(1.5, 1.5)
    $canvas.Children.Add($shadowPath) | Out-Null
  }
  $path = New-Object System.Windows.Shapes.Path
  $path.Data = $geometry
  $path.Fill = New-PawBrush $Fill
  if ($OutlineThickness -gt 0 -and -not [string]::IsNullOrWhiteSpace($Outline)) {
    $path.Stroke = New-PawBrush $Outline
    $path.StrokeThickness = $OutlineThickness
    $path.StrokeLineJoin = 'Round'
  }
  [System.Windows.Controls.Canvas]::SetLeft($path, 2)
  [System.Windows.Controls.Canvas]::SetTop($path, 2)
  $canvas.Children.Add($path) | Out-Null
  return $canvas
}

# 记录窗口里那张「批示」卡片
function New-PawStampCard {
  param([int]$Paws = 1)
  $card = New-Card
  $card.Background = New-PawBrush '#FFF8F8'
  $card.BorderBrush = $script:PawSoft
  $grid = New-Object System.Windows.Controls.Grid
  $grid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
  $grid.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
  $grid.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.5)
  $tilt = New-Object System.Windows.Media.RotateTransform
  $tilt.Angle = -5
  $grid.RenderTransform = $tilt

  $paw = New-PawPrint -Size 66 -Color $script:PawRed -Opacity 0.92
  $paw.VerticalAlignment = 'Center'
  $paw.Margin = [System.Windows.Thickness]::new(2, 0, 12, 0)
  [System.Windows.Controls.Grid]::SetColumn($paw, 0)
  $grid.Children.Add($paw) | Out-Null

  $text = New-Object System.Windows.Controls.StackPanel
  $text.VerticalAlignment = 'Center'
  $title = New-CartoonText -Text '朕已阅' -Size 27 -Fill $script:PawRed -Shadow
  $title.Margin = [System.Windows.Thickness]::new(0, 0, 0, 1)
  $text.Children.Add($title) | Out-Null
  $sub = New-CartoonText -Text '做得不错' -Size 16 -Fill '#E05454' -Outline '#C03A3A' -OutlineThickness 0.9
  $sub.Margin = [System.Windows.Thickness]::new(0, 0, 0, 3)
  $text.Children.Add($sub) | Out-Null
  $count = New-TextBlock -Text ("本周收获 " + $Paws + " 个猫爪印") -Size 10.5 -Brush (New-PawBrush $script:PawDeep)
  $text.Children.Add($count) | Out-Null
  [System.Windows.Controls.Grid]::SetColumn($text, 1)
  $grid.Children.Add($text) | Out-Null

  $card.Child = $grid
  return $card
}

# ---------------------------------------------------------------- 桌面上的盖爪特效

function Get-PawFrame {
  param([double]$T)
  $frame = @{
    scale          = 1.0
    scaleX         = 1.0
    scaleY         = 1.0
    rotation       = -14.0
    opacity        = 0.95
    ring           = 0.0
    ringOpacity    = 0.0
    overlayOpacity = 1.0
    done           = $false
  }
  if ($T -lt 0.10) {
    # 从很高砸下来
    $p = $T / 0.10
    $frame.scale = 3.2 - 2.2 * $p
    $frame.rotation = -34.0 + 20.0 * $p
    $frame.opacity = [math]::Min(0.95, $p * 3.0)
  } elseif ($T -lt 0.30) {
    # 落地压一下 + 冲击波
    $p = ($T - 0.10) / 0.20
    $frame.rotation = -14.0
    $frame.ring = 40.0 + 140.0 * (1.0 - [math]::Pow(1.0 - $p, 2.0))
    $frame.ringOpacity = 0.55 * (1.0 - $p)
    if ($p -lt 0.45) {
      $q = $p / 0.45
      $frame.scaleX = 1.0 + 0.10 * $q
      $frame.scaleY = 1.0 - 0.10 * $q
    }
  } elseif ($T -lt 1.00) {
    $frame.rotation = -14.0
  } elseif ($T -lt 1.40) {
    $p = ($T - 1.00) / 0.40
    $frame.rotation = -14.0
    $frame.opacity = 0.95 * (1.0 - $p)
    $frame.overlayOpacity = 1.0 - $p
  } else {
    $frame.done = $true
    $frame.overlayOpacity = 0.0
  }
  return $frame
}

function Apply-PawFrame {
  param($Frame, [double]$T)
  $parts = $script:PawParts
  if ($null -eq $parts) { return }
  $parts.scale.ScaleX = $Frame.scale * $Frame.scaleX
  $parts.scale.ScaleY = $Frame.scale * $Frame.scaleY
  $parts.rotate.Angle = $Frame.rotation
  $parts.paw.Opacity = $Frame.opacity
  $parts.overlay.Opacity = $Frame.overlayOpacity
  $parts.ring.Width = $Frame.ring
  $parts.ring.Height = $Frame.ring
  [System.Windows.Controls.Canvas]::SetLeft($parts.ring, ($parts.centerX - $Frame.ring / 2.0))
  [System.Windows.Controls.Canvas]::SetTop($parts.ring, ($parts.centerY - $Frame.ring / 2.0))
  $parts.ring.Opacity = $Frame.ringOpacity
  # 甩出去的红墨点
  $spread = [math]::Max(0.0, [math]::Min(1.0, ($T - 0.10) / 0.50))
  $ease = 1.0 - [math]::Pow(1.0 - $spread, 2.0)
  foreach ($ink in $parts.inks) {
    $distance = $ink.base + $ink.spread * $ease
    $x = $parts.centerX + [math]::Cos($ink.angle) * $distance
    $y = $parts.centerY + [math]::Sin($ink.angle) * $distance
    [System.Windows.Controls.Canvas]::SetLeft($ink.el, ($x - $ink.el.Width / 2.0))
    [System.Windows.Controls.Canvas]::SetTop($ink.el, ($y - $ink.el.Height / 2.0))
    $ink.el.Opacity = [math]::Max(0.0, 0.9 * (1.0 - $spread))
  }
}

function Start-PawStamp {
  param([double[]]$ProbeTimes = @(), [string]$ProbeOut = '', [string]$ProbeMarker = '')
  if ($script:PawQuiet -and @($ProbeTimes).Count -eq 0) { return $false }
  if ($script:PawRunning) { return $false }
  $probeMode = @($ProbeTimes).Count -gt 0
  $work = [System.Windows.SystemParameters]::WorkArea
  $centerX = $window.Left + 126.0
  $centerY = $window.Top + 104.0
  $centerX = [math]::Max($work.Left + 150.0, [math]::Min($centerX, $work.Right - 150.0))
  $centerY = [math]::Max($work.Top + 150.0, [math]::Min($centerY, $work.Bottom - 150.0))
  $pawSize = 300.0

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
  $overlay.Content = $scene

  $ring = New-Object System.Windows.Shapes.Ellipse
  $ring.Stroke = New-PawBrush $script:PawRed
  $ring.StrokeThickness = 3
  $ring.Opacity = 0
  $scene.Children.Add($ring) | Out-Null

  $paw = New-PawPrint -Size $pawSize -Color $script:PawRed -Opacity 0.95
  $paw.RenderTransformOrigin = New-Object System.Windows.Point(0.5, 0.5)
  $scale = New-Object System.Windows.Media.ScaleTransform
  $rotate = New-Object System.Windows.Media.RotateTransform
  $group = New-Object System.Windows.Media.TransformGroup
  $group.Children.Add($scale) | Out-Null
  $group.Children.Add($rotate) | Out-Null
  $paw.RenderTransform = $group
  [System.Windows.Controls.Canvas]::SetLeft($paw, ($centerX - $pawSize / 2.0))
  [System.Windows.Controls.Canvas]::SetTop($paw, ($centerY - $pawSize / 2.0))
  $scene.Children.Add($paw) | Out-Null

  $random = New-Object System.Random(23)
  $inks = New-Object System.Collections.ArrayList
  for ($index = 0; $index -lt 9; $index += 1) {
    $dot = New-Object System.Windows.Shapes.Ellipse
    $size = 4.0 + $random.NextDouble() * 4.0
    $dot.Width = $size
    $dot.Height = $size
    $dot.Fill = New-PawBrush $script:PawRed
    $dot.Opacity = 0
    $scene.Children.Add($dot) | Out-Null
    [void]$inks.Add(@{
      el     = $dot
      angle  = ($random.NextDouble() * 2.0 * [math]::PI)
      base   = 26.0 + $random.NextDouble() * 18.0
      spread = 60.0 + $random.NextDouble() * 90.0
    })
  }

  $script:PawParts = @{
    overlay   = $overlay
    scene     = $scene
    paw       = $paw
    scale     = $scale
    rotate    = $rotate
    ring      = $ring
    inks      = @($inks.ToArray())
    centerX   = $centerX
    centerY   = $centerY
  }
  $script:PawOverlay = $overlay
  $script:PawProbeMode = $probeMode
  $script:PawProbeTimes = @($ProbeTimes)
  $script:PawProbeDone = @()
  $script:PawProbeOut = $ProbeOut
  $script:PawProbeMarker = $ProbeMarker
  $script:PawProbeResults = New-Object System.Collections.ArrayList
  $script:PawRunning = $true
  $script:PawWatch = $null

  $overlay.Show()
  Set-WindowClickThrough $overlay
  $script:PawTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:PawTimer.Interval = [TimeSpan]::FromMilliseconds(16)
  $script:PawTimer.Add_Tick({
    if (-not $script:PawRunning) { return }
    if ($null -eq $script:PawWatch) { $script:PawWatch = [System.Diagnostics.Stopwatch]::StartNew() }
    try {
      $t = $script:PawWatch.Elapsed.TotalSeconds
      $frame = Get-PawFrame $t
      Apply-PawFrame $frame $t
      if ($script:PawProbeMode) {
        for ($index = 0; $index -lt $script:PawProbeTimes.Count; $index += 1) {
          if ($script:PawProbeDone -contains $index) { continue }
          if ($t -lt [double]$script:PawProbeTimes[$index]) { continue }
          $script:PawProbeDone += $index
          try {
            $dir = $env:TEMP
            if (-not [string]::IsNullOrWhiteSpace($script:PawProbeOut)) { $dir = $script:PawProbeOut }
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $shot = Save-VisualPng -Element $script:PawParts.scene -Path (Join-Path $dir ("paw-$index.png")) -Backdrop '#EDEFF3'
            [void]$script:PawProbeResults.Add("t$index=" + $shot)
          } catch {
            [void]$script:PawProbeResults.Add("t$index=error " + $_.Exception.Message)
          }
        }
      }
      if ($frame.done) { Complete-PawStamp }
    } catch {
      Stop-PawStamp
    }
  })
  $script:PawTimer.Start()
  return $true
}

function Complete-PawStamp {
  if ($null -ne $script:PawTimer) { $script:PawTimer.Stop(); $script:PawTimer = $null }
  if ($null -ne $script:PawOverlay) {
    try { $script:PawOverlay.Close() } catch { }
    $script:PawOverlay = $null
  }
  $script:PawParts = $null
  $script:PawRunning = $false
  if ($null -ne $script:PawWatch) { $script:PawWatch.Stop(); $script:PawWatch = $null }
  if ($script:PawProbeMode) {
    $script:PawProbeMode = $false
    if (-not [string]::IsNullOrWhiteSpace($script:PawProbeMarker)) {
      Set-Content -LiteralPath $script:PawProbeMarker -Value ($script:PawProbeResults -join "`n") -Encoding UTF8
    }
    $window.Close()
  }
}

function Stop-PawStamp {
  if ($null -ne $script:PawTimer) { $script:PawTimer.Stop(); $script:PawTimer = $null }
  if ($null -ne $script:PawOverlay) {
    try { $script:PawOverlay.Close() } catch { }
    $script:PawOverlay = $null
  }
  $script:PawParts = $null
  $script:PawRunning = $false
  $script:PawProbeMode = $false
  if ($null -ne $script:PawWatch) { $script:PawWatch.Stop(); $script:PawWatch = $null }
}
