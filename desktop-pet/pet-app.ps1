# 打卡小猫 · 桌面悬浮窗
# 透明置顶的小黑猫：点它展开面板，按住拖动换位置，右键菜单可退出。
# 拖动时小猫会看方向、身体前倾、尾巴拖在后面；往上拖会变成被抱起来的姿势。
# 打卡成功会蹭头、摇尾巴。
# 数据在 %APPDATA%\CheckinPet\state.json（pet-core.ps1）。

param(
  [string]$StatePath = '',
  [switch]$SmokeTest,
  [switch]$SelfTest,
  [switch]$FlashProbe,
  [switch]$SceneProbe,
  [switch]$ReportProbe,
  [switch]$PanelProbe,
  [switch]$FaceProbe,
  [switch]$GazeProbe,
  [switch]$VoiceProbe,
  [switch]$DockProbe,
  [switch]$EntranceProbe,
  [switch]$EntranceNow,
  [switch]$PawProbe,
  [switch]$ChatProbe,
  [switch]$ChatLiveProbe,
  [switch]$ChatSettingsProbe,
  [string]$ProbeOut = '',
  [string]$SmokeMarker = '',
  [switch]$OpenPanelAtStart
)

$ErrorActionPreference = 'Stop'

# Normal launches are single-instance: clicking start-pet.vbs again must not
# stack another cat. Probe/self-test runs pass parameters and skip the guard.
if ($PSBoundParameters.Count -eq 0) {
  $script:PetSingleInstanceMutex = New-Object System.Threading.Mutex($false, 'Local\CheckinPetDesktopSingleton')
  if (-not $script:PetSingleInstanceMutex.WaitOne(0)) { exit 0 }
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

. (Join-Path $PSScriptRoot 'pet-core.ps1')

if ([string]::IsNullOrWhiteSpace($StatePath)) { $StatePath = Get-PetDataPath }
$script:StatePath = $StatePath
$script:CatWindowWidth = 180
$script:CatWindowHeight = 168
$script:ChatBarAreaHeight = 40
$script:PanelWindowWidth = 400
$script:PanelWindowHeight = 700
$script:State = Read-PetState -Path $script:StatePath
$script:Open = $false
$script:Flash = $null
$script:FlashToken = 0
$script:FlashTimer = $null
$script:SmokeTimer = $null
$script:SwayTimer = $null
$script:HeartTimer = $null
$script:Drag = $null
$script:FaceOverride = $null
$script:ClickTimer = $null
$script:TumbleTimer = $null
$script:SquashTimer = $null
$script:SceneTimer = $null
$script:SceneTimer2 = $null
$script:SceneKind = $null
$script:PendingDouble = $false
$script:DialogResult = $null
# 贴边探头
$script:Dock = ''
if ($script:State.ui.ContainsKey('dock')) { $script:Dock = [string]$script:State.ui.dock }
$script:DockX = 0.0
$script:DockY = 0.0
$script:PeekTimer = $null
$script:BubbleShift = $null
# 注视鼠标 / 转晕
$script:GazeTimer = $null
$script:GazeLast = $null
$script:DizzyTimer = $null
$script:DizzyRotate = $null
$script:DizzyCooldownUntil = 0

# ---------------------------------------------------------------- 静态界面

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="打卡小猫" Width="180" Height="168"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        ShowActivated="False" WindowStartupLocation="Manual"
        SnapsToDevicePixels="True" UseLayoutRounding="True"
        FontFamily="Microsoft YaHei UI, Segoe UI">
  <Window.Resources>
    <Style x:Key="GhostButton" TargetType="Button">
      <Setter Property="Background" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#DCE2EC"/>
      <Setter Property="Foreground" Value="#1B1B21"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="8,4"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="SnapsToDevicePixels" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border CornerRadius="8" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}"
                    Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="#EEF2F8"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
          <Setter Property="Opacity" Value="0.4"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="DarkButton" TargetType="Button">
      <Setter Property="Background" Value="#1B1B21"/>
      <Setter Property="BorderBrush" Value="#1B1B21"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Padding" Value="8,4"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border CornerRadius="8" Background="{TemplateBinding Background}"
                    BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}"
                    Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="#33333C"/>
        </Trigger>
        <Trigger Property="IsEnabled" Value="False">
          <Setter Property="Opacity" Value="0.4"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="TinyButton" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Foreground" Value="#6B7280"/>
      <Setter Property="Padding" Value="3,1"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border CornerRadius="5" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="#E8EDF5"/>
          <Setter Property="Foreground" Value="#1B1B21"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="IconButton" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="4"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="IconBg" CornerRadius="6" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="IconBg" Property="Background" Value="#E8EDF5"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="RowButton" TargetType="Button">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Padding" Value="4,3"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border CornerRadius="7" Background="{TemplateBinding Background}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
          <Setter Property="Background" Value="#EEF2F8"/>
        </Trigger>
      </Style.Triggers>
    </Style>
  </Window.Resources>

  <Grid x:Name="RootGrid" ClipToBounds="True">
    <Grid.RowDefinitions>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <Border x:Name="Panel" Grid.Row="0" Visibility="Collapsed" CornerRadius="16"
            Background="#F7F8FB" BorderBrush="#E1E5EC" BorderThickness="1"
            Margin="0,0,0,6" Padding="14,12,14,10">
      <Border.Effect>
        <DropShadowEffect BlurRadius="26" ShadowDepth="0" Opacity="0.32" Color="#000000"/>
      </Border.Effect>
      <Grid>
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="Auto"/>
          <RowDefinition Height="*"/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <Grid Grid.Row="0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel Grid.Column="0" Orientation="Vertical">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="NameText" Text="小黑" FontSize="16" FontWeight="Bold" Foreground="#1B1B21" VerticalAlignment="Center"/>
              <Border x:Name="LevelChip" Background="#EEF1F6" CornerRadius="8" Padding="6,1" Margin="7,0,0,0" VerticalAlignment="Center">
                <TextBlock x:Name="LevelText" Text="Lv.1" FontSize="10" Foreground="#6B7280"/>
              </Border>
              <Button x:Name="RenameButton" Style="{StaticResource TinyButton}" Content="改名" Margin="6,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
            <StackPanel Orientation="Horizontal" Margin="0,5,0,0">
              <Border x:Name="MoodChip" Background="#EEF1F6" CornerRadius="9" Padding="7,1">
                <TextBlock x:Name="MoodText" Text="安安静静" FontSize="10.5" Foreground="#6B7280"/>
              </Border>
            </StackPanel>
          </StackPanel>
          <StackPanel Grid.Column="1" Orientation="Vertical" HorizontalAlignment="Right" VerticalAlignment="Top">
            <TextBlock x:Name="PointsText" Text="0" FontSize="22" FontWeight="Bold" Foreground="#1B1B21" HorizontalAlignment="Right"/>
            <TextBlock Text="积分" FontSize="10" Foreground="#6B7280" HorizontalAlignment="Right"/>
          </StackPanel>
          <Button x:Name="CollapseButton" Grid.Column="2" Style="{StaticResource TinyButton}" Content="×" FontSize="16" Margin="8,-2,0,0" VerticalAlignment="Top"/>
        </Grid>

        <Grid Grid.Row="1" Margin="0,8,0,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="*"/>
          </Grid.ColumnDefinitions>
          <Border Grid.Column="0" Width="86" Height="86" CornerRadius="14" Background="#EDF0F6" BorderBrush="#DDE3EC" BorderThickness="1" Margin="0,0,10,0">
            <Viewbox Margin="6">
              <Canvas Width="120" Height="120">
                <Path Data="M 92,96 C 102,100 110,94 110,84" Stroke="#1B1B21" StrokeThickness="9" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 60,38 C 41,38 29,53 29,73 C 29,89 43,99 60,99 C 77,99 91,89 91,73 C 91,53 79,38 60,38 Z" Fill="#1B1B21"/>
                <Ellipse Canvas.Left="40" Canvas.Top="92" Width="16" Height="10" Fill="#262631"/>
                <Ellipse Canvas.Left="64" Canvas.Top="92" Width="16" Height="10" Fill="#262631"/>
                <Path Data="M 40,36 L 34,12 L 56,23 Z" Fill="#1B1B21"/>
                <Path Data="M 80,36 L 86,12 L 64,23 Z" Fill="#1B1B21"/>
                <Path Data="M 42,33 L 38.5,19 L 52,25.5 Z" Fill="#43303C"/>
                <Path Data="M 78,33 L 81.5,19 L 68,25.5 Z" Fill="#43303C"/>
                <Ellipse Canvas.Left="34" Canvas.Top="28" Width="52" Height="52" Fill="#1B1B21"/>
                <Path Data="M 36,45 Q 40,34 52,30" Stroke="#A9B1C4" StrokeThickness="2.2" Opacity="0.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 30,72 Q 31,58 42,50" Stroke="#A9B1C4" StrokeThickness="2.2" Opacity="0.34" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 39,33 L 35,16" Stroke="#A9B1C4" StrokeThickness="2" Opacity="0.36" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 81,33 L 85,16" Stroke="#A9B1C4" StrokeThickness="2" Opacity="0.36" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 50,33 Q 60,28 70,34" Stroke="#3A3A46" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Canvas x:Name="PanelEyesOpen">
                  <Ellipse Canvas.Left="42.6" Canvas.Top="44.6" Width="12.8" Height="14.8" Fill="#FFD64D"/>
                  <Ellipse Canvas.Left="64.6" Canvas.Top="44.6" Width="12.8" Height="14.8" Fill="#FFD64D"/>
                  <Ellipse Canvas.Left="46.8" Canvas.Top="46.2" Width="4.4" Height="11.6" Fill="#14141A"/>
                  <Ellipse Canvas.Left="68.8" Canvas.Top="46.2" Width="4.4" Height="11.6" Fill="#14141A"/>
                  <Ellipse Canvas.Left="45.5" Canvas.Top="47" Width="3.4" Height="3.4" Fill="#FFFDF2"/>
                  <Ellipse Canvas.Left="67.5" Canvas.Top="47" Width="3.4" Height="3.4" Fill="#FFFDF2"/>
                </Canvas>
                <Canvas x:Name="PanelEyesHappy" Visibility="Collapsed">
                  <Path Data="M 43,54 Q 49,47 55,54" Stroke="#FFD64D" StrokeThickness="3.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 65,54 Q 71,47 77,54" Stroke="#FFD64D" StrokeThickness="3.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                </Canvas>
                <Path Data="M 60,61 L 63.6,63.7 L 60,66.4 L 56.4,63.7 Z" Fill="#E58AA3"/>
                <Path Data="M 60,66.4 L 60,69.6 M 60,69.6 C 58.2,73 54,73 52.2,69.6 M 60,69.6 C 61.8,73 66,73 67.8,69.6" Stroke="#8F8F9E" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 46,62 L 22,56 M 46,66.5 L 21,67.5 M 74,62 L 98,56 M 74,66.5 L 99,67.5" Stroke="#7A7A8A" StrokeThickness="1.5" Opacity="0.75" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              </Canvas>
            </Viewbox>
          </Border>
          <StackPanel Grid.Column="1" VerticalAlignment="Center">
            <TextBlock x:Name="SayText" Text="今天也一起加油吧" FontSize="13" Foreground="#1B1B21" TextWrapping="Wrap"/>
            <TextBlock x:Name="CareNote" Text="" FontSize="10.5" Foreground="#6B7280" TextWrapping="Wrap" Margin="0,5,0,0"/>
          </StackPanel>
        </Grid>

        <UniformGrid Grid.Row="2" Rows="1" Columns="3" Margin="0,10,0,0">
          <Button x:Name="FeedButton" Style="{StaticResource GhostButton}" Content="喂食 5" Margin="0,0,4,0"/>
          <Button x:Name="WashButton" Style="{StaticResource GhostButton}" Content="洗漱 8" Margin="2,0,2,0"/>
          <Button x:Name="PlayButton" Style="{StaticResource GhostButton}" Content="玩耍 6" Margin="4,0,0,0"/>
        </UniformGrid>

        <StackPanel Grid.Row="3" Margin="0,10,0,0">
          <TextBlock x:Name="ProgressText" Text="今日 0/0" FontSize="11.5" Foreground="#6B7280"/>
          <ProgressBar x:Name="TodayBar" Height="4" Minimum="0" Maximum="100" Value="0" Margin="0,4,0,0"
                       Foreground="#1B1B21" Background="#E5E9F0" BorderThickness="0"/>
        </StackPanel>

        <ScrollViewer Grid.Row="4" x:Name="BodyHost" Margin="0,10,0,0" VerticalScrollBarVisibility="Auto"
                      HorizontalScrollBarVisibility="Disabled" Padding="0,0,4,0">
          <StackPanel x:Name="BodyPanel"/>
        </ScrollViewer>

        <Grid Grid.Row="5" Margin="0,8,0,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="*"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <TextBlock x:Name="FootText" Grid.Column="0" Text="" FontSize="10.5" Foreground="#6B7280" VerticalAlignment="Center"/>
          <Button x:Name="AddSectionButton" Grid.Column="1" Style="{StaticResource GhostButton}" Content="＋ 科目" FontSize="11" Margin="0,0,6,0"/>
          <Button x:Name="RecordsButton" Grid.Column="2" Style="{StaticResource GhostButton}" Content="记录" FontSize="11" Margin="0,0,6,0"/>
          <Button x:Name="RefreshButton" Grid.Column="3" Style="{StaticResource GhostButton}" Content="刷新" FontSize="11"/>
        </Grid>
      </Grid>
    </Border>

    <Grid x:Name="CatArea" Grid.Row="1" Width="180" Height="168" HorizontalAlignment="Right" VerticalAlignment="Bottom" Background="Transparent">
      <Grid.RowDefinitions>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>
      <Border x:Name="Bubble" Grid.Row="0" VerticalAlignment="Bottom" HorizontalAlignment="Right"
              Background="#F7F8FB" BorderBrush="#E1E5EC" BorderThickness="1" CornerRadius="12"
              Padding="9,6" MaxWidth="168" Margin="0,0,2,2">
        <Border.Effect>
          <DropShadowEffect BlurRadius="14" ShadowDepth="0" Opacity="0.24" Color="#000000"/>
        </Border.Effect>
        <TextBlock x:Name="BubbleText" Text="今天也一起加油吧" FontSize="11.5" Foreground="#1B1B21" TextWrapping="Wrap"/>
      </Border>
      <Grid Grid.Row="1" HorizontalAlignment="Right" VerticalAlignment="Bottom">
        <Viewbox x:Name="CatView" Width="96" Height="96" HorizontalAlignment="Right" Margin="0,0,6,0">
          <Viewbox.Effect>
            <DropShadowEffect x:Name="CatGlow" Color="#FFFFFF" BlurRadius="16" ShadowDepth="0" Opacity="0.55"/>
          </Viewbox.Effect>
          <Canvas Width="120" Height="120">
            <Ellipse Canvas.Left="31" Canvas.Top="105" Width="58" Height="9" Fill="#000000" Opacity="0.16"/>
            <Canvas x:Name="CatPose" Width="120" Height="120">
              <Canvas x:Name="SittingPose" Width="120" Height="120">
                <Canvas x:Name="CatTail" Width="120" Height="120">
                  <Path Data="M 92,96 C 102,100 110,94 110,84" Stroke="#1B1B21" StrokeThickness="9" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                </Canvas>
                <Canvas x:Name="CatBody" Width="120" Height="120">
                  <Path Data="M 60,38 C 41,38 29,53 29,73 C 29,89 43,99 60,99 C 77,99 91,89 91,73 C 91,53 79,38 60,38 Z" Fill="#1B1B21"/>
                  <Ellipse Canvas.Left="40" Canvas.Top="92" Width="16" Height="10" Fill="#262631"/>
                  <Ellipse Canvas.Left="64" Canvas.Top="92" Width="16" Height="10" Fill="#262631"/>
                </Canvas>
                <Canvas x:Name="CatHead" Width="120" Height="120">
                  <Canvas x:Name="CatEars" Width="120" Height="120">
                    <Path Data="M 40,36 L 34,12 L 56,23 Z" Fill="#1B1B21"/>
                    <Path Data="M 80,36 L 86,12 L 64,23 Z" Fill="#1B1B21"/>
                    <Path Data="M 42,33 L 38.5,19 L 52,25.5 Z" Fill="#43303C"/>
                    <Path Data="M 78,33 L 81.5,19 L 68,25.5 Z" Fill="#43303C"/>
                  </Canvas>
                  <Ellipse Canvas.Left="34" Canvas.Top="28" Width="52" Height="52" Fill="#1B1B21"/>
                  <Path Data="M 36,45 Q 40,34 52,30" Stroke="#A9B1C4" StrokeThickness="2.2" Opacity="0.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 39,33 L 35,16" Stroke="#A9B1C4" StrokeThickness="2" Opacity="0.36" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 81,33 L 85,16" Stroke="#A9B1C4" StrokeThickness="2" Opacity="0.36" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 50,33 Q 60,28 70,34" Stroke="#3A3A46" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Canvas x:Name="CatEyesOpen">
                    <Ellipse Canvas.Left="42.6" Canvas.Top="44.6" Width="12.8" Height="14.8" Fill="#FFD64D"/>
                    <Ellipse Canvas.Left="64.6" Canvas.Top="44.6" Width="12.8" Height="14.8" Fill="#FFD64D"/>
                    <Ellipse Canvas.Left="46.8" Canvas.Top="46.2" Width="4.4" Height="11.6" Fill="#14141A"/>
                    <Ellipse Canvas.Left="68.8" Canvas.Top="46.2" Width="4.4" Height="11.6" Fill="#14141A"/>
                    <Ellipse Canvas.Left="45.5" Canvas.Top="47" Width="3.4" Height="3.4" Fill="#FFFDF2"/>
                    <Ellipse Canvas.Left="67.5" Canvas.Top="47" Width="3.4" Height="3.4" Fill="#FFFDF2"/>
                  </Canvas>
                  <Canvas x:Name="CatEyesHappy" Visibility="Collapsed">
                    <Path Data="M 43,54 Q 49,47 55,54" Stroke="#FFD64D" StrokeThickness="3.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                    <Path Data="M 65,54 Q 71,47 77,54" Stroke="#FFD64D" StrokeThickness="3.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  </Canvas>
                  <Canvas x:Name="CatEyesDizzy" Visibility="Collapsed">
                    <Path Data="M 44,48 L 54,58 M 54,48 L 44,58" Stroke="#FFD64D" StrokeThickness="3.2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                    <Path Data="M 66,48 L 76,58 M 76,48 L 66,58" Stroke="#FFD64D" StrokeThickness="3.2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  </Canvas>
                  <Canvas x:Name="CatEyesSpin" Visibility="Collapsed">
                    <Path Data="M 49.5,52 L 49.56,52.13 L 49.59,52.28 L 49.58,52.45 L 49.52,52.63 L 49.4,52.79 L 49.24,52.94 L 49.03,53.05 L 48.79,53.11 L 48.52,53.11 L 48.25,53.04 L 47.98,52.9 L 47.74,52.69 L 47.54,52.42 L 47.41,52.1 L 47.35,51.74 L 47.37,51.35 L 47.49,50.97 L 47.69,50.61 L 47.99,50.29 L 48.36,50.03 L 48.8,49.86 L 49.28,49.79 L 49.78,49.83 L 50.28,49.99 L 50.74,50.26 L 51.14,50.64 L 51.46,51.11 L 51.67,51.66 L 51.76,52.26 L 51.71,52.88 L 51.52,53.49 L 51.19,54.06 L 50.73,54.55 L 50.16,54.94 L 49.51,55.2 L 48.79,55.31 L 48.05,55.26 L 47.33,55.05 L 46.65,54.67 L 46.06,54.14 L 45.59,53.47 L 45.28,52.71 L 45.13,51.88 L 45.18,51.02 L 45.41,50.17 L 45.84,49.38 L 46.44,48.7 L 47.19,48.15 L 48.05,47.77 L 49,47.58 L 49.98,47.61 L 50.95,47.86 L 51.85,48.32 L 52.64,48.98 L 53.28,49.82 L 53.73,50.78 L 53.96,51.84 L 53.95,52.95 L 53.7,54.03 L 53.21,55.06" Stroke="#FFD64D" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                    <Path Data="M 71.5,52 L 71.56,52.13 L 71.59,52.28 L 71.58,52.45 L 71.52,52.63 L 71.4,52.79 L 71.24,52.94 L 71.03,53.05 L 70.79,53.11 L 70.52,53.11 L 70.25,53.04 L 69.98,52.9 L 69.74,52.69 L 69.54,52.42 L 69.41,52.1 L 69.35,51.74 L 69.37,51.35 L 69.49,50.97 L 69.69,50.61 L 69.99,50.29 L 70.36,50.03 L 70.8,49.86 L 71.28,49.79 L 71.78,49.83 L 72.28,49.99 L 72.74,50.26 L 73.14,50.64 L 73.46,51.11 L 73.67,51.66 L 73.76,52.26 L 73.71,52.88 L 73.52,53.49 L 73.19,54.06 L 72.73,54.55 L 72.16,54.94 L 71.51,55.2 L 70.79,55.31 L 70.05,55.26 L 69.33,55.05 L 68.65,54.67 L 68.06,54.14 L 67.59,53.47 L 67.28,52.71 L 67.13,51.88 L 67.18,51.02 L 67.41,50.17 L 67.84,49.38 L 68.44,48.7 L 69.19,48.15 L 70.05,47.77 L 71,47.58 L 71.98,47.61 L 72.95,47.86 L 73.85,48.32 L 74.64,48.98 L 75.28,49.82 L 75.73,50.78 L 75.96,51.84 L 75.95,52.95 L 75.7,54.03 L 75.21,55.06" Stroke="#FFD64D" StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  </Canvas>
                  <Path Data="M 60,61 L 63.6,63.7 L 60,66.4 L 56.4,63.7 Z" Fill="#E58AA3"/>
                  <Path Data="M 60,66.4 L 60,69.6 M 60,69.6 C 58.2,73 54,73 52.2,69.6 M 60,69.6 C 61.8,73 66,73 67.8,69.6" Stroke="#8F8F9E" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 46,62 L 22,56 M 46,66.5 L 21,67.5 M 74,62 L 98,56 M 74,66.5 L 99,67.5" Stroke="#7A7A8A" StrokeThickness="1.5" Opacity="0.75" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                </Canvas>
                <Path Data="M 30,72 Q 31,58 42,50" Stroke="#A9B1C4" StrokeThickness="2.2" Opacity="0.34" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              </Canvas>

              <Canvas x:Name="HeldPose" Width="120" Height="120" Visibility="Collapsed">
                <Canvas x:Name="HeldTail" Width="120" Height="120">
                  <Path Data="M 80,92 C 92,98 94,110 89,118" Stroke="#1B1B21" StrokeThickness="8.5" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                </Canvas>
                <Canvas x:Name="HeldBody" Width="120" Height="120">
                  <Path Data="M 60,60 C 47,60 38,73 38,90 C 38,101 48,107 60,107 C 72,107 82,101 82,90 C 82,73 73,60 60,60 Z" Fill="#1B1B21"/>
                  <Path Data="M 46,86 C 45,96 45,105 46,111" Stroke="#1B1B21" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 74,86 C 75,96 75,105 74,111" Stroke="#1B1B21" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Ellipse Canvas.Left="40" Canvas.Top="108" Width="12" Height="7" Fill="#262631"/>
                  <Ellipse Canvas.Left="68" Canvas.Top="108" Width="12" Height="7" Fill="#262631"/>
                  <Path Data="M 36,88 C 35,96 35,102 36,107" Stroke="#262631" StrokeThickness="7" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 84,88 C 85,96 85,102 84,107" Stroke="#262631" StrokeThickness="7" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                </Canvas>
                <Canvas x:Name="HeldHead" Width="120" Height="120">
                  <Path Data="M 43,27 L 37,5 L 57,17 Z" Fill="#1B1B21"/>
                  <Path Data="M 77,27 L 83,5 L 63,17 Z" Fill="#1B1B21"/>
                  <Path Data="M 45,24 L 41.5,10 L 54,17 Z" Fill="#43303C"/>
                  <Path Data="M 75,24 L 78.5,10 L 66,17 Z" Fill="#43303C"/>
                  <Ellipse Canvas.Left="36" Canvas.Top="20" Width="48" Height="48" Fill="#1B1B21"/>
                  <Path Data="M 40,32 Q 44,23 54,20" Stroke="#A9B1C4" StrokeThickness="2.2" Opacity="0.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 42,24 L 39,9" Stroke="#A9B1C4" StrokeThickness="2" Opacity="0.36" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 78,24 L 81,9" Stroke="#A9B1C4" StrokeThickness="2" Opacity="0.36" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Ellipse Canvas.Left="42" Canvas.Top="34" Width="14" Height="15" Fill="#FFD64D"/>
                  <Ellipse Canvas.Left="64" Canvas.Top="34" Width="14" Height="15" Fill="#FFD64D"/>
                  <Ellipse Canvas.Left="47.5" Canvas.Top="40" Width="3" Height="5" Fill="#14141A"/>
                  <Ellipse Canvas.Left="69.5" Canvas.Top="40" Width="3" Height="5" Fill="#14141A"/>
                  <Ellipse Canvas.Left="45" Canvas.Top="36" Width="3.2" Height="3.2" Fill="#FFFDF2"/>
                  <Ellipse Canvas.Left="67" Canvas.Top="36" Width="3.2" Height="3.2" Fill="#FFFDF2"/>
                  <Path Data="M 60,48 L 63.2,50.4 L 60,52.8 L 56.8,50.4 Z" Fill="#E58AA3"/>
                  <Path Data="M 60,52.8 L 60,55.4 M 60,55.4 C 58.4,58.4 54.6,58.4 53,55.4 M 60,55.4 C 61.6,58.4 65.4,58.4 67,55.4" Stroke="#8F8F9E" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 47,49 L 25,44 M 47,53 L 24,54 M 73,49 L 95,44 M 73,53 L 96,54" Stroke="#7A7A8A" StrokeThickness="1.5" Opacity="0.75" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                  <Path Data="M 88,30 C 90,33 90,36 88,38 C 86,36 86,33 88,30 Z" Fill="#9CC7F0"/>
                </Canvas>
              </Canvas>
            </Canvas>
            <Canvas x:Name="PropsLayer" Width="120" Height="120">
              <Canvas x:Name="CatPropBowl" Visibility="Collapsed">
                <Ellipse Canvas.Left="4" Canvas.Top="111" Width="30" Height="5" Fill="#000000" Opacity="0.16"/>
                <Ellipse Canvas.Left="11" Canvas.Top="94" Width="6" Height="4" Fill="#C98A45"/>
                <Ellipse Canvas.Left="18" Canvas.Top="93" Width="7" Height="4.5" Fill="#B87A38"/>
                <Ellipse Canvas.Left="25" Canvas.Top="95" Width="5" Height="3.5" Fill="#D09A55"/>
                <Path Data="M 7,98 H 33 L 30.4,108.4 A 2.6,2.6 0 0 1 27.9,111.3 H 12.1 A 2.6,2.6 0 0 1 9.6,108.4 Z" Fill="#EFE5D4" Stroke="#CBBA9E" StrokeThickness="1.2"/>
                <Path Data="M 5.4,98 H 34.6" Stroke="#D6C4A8" StrokeThickness="1.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 10,104 H 30" Stroke="#DCCCB2" StrokeThickness="1" Opacity="0.9" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              </Canvas>
              <Canvas x:Name="CatPropStink" Visibility="Collapsed">
                <Path Data="M 8,26 Q 13,18 18,26 T 28,26" Stroke="#7CC46A" StrokeThickness="2.4" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Path Data="M 14,13 Q 18,7 22,13 T 30,13" Stroke="#7CC46A" StrokeThickness="2" Opacity="0.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Ellipse Canvas.Left="28" Canvas.Top="36" Width="4" Height="4" Fill="#8F8FA0"/>
                <Ellipse Canvas.Left="19" Canvas.Top="5" Width="3" Height="3" Fill="#8F8FA0"/>
              </Canvas>
              <Canvas x:Name="CatPropHeart" Visibility="Collapsed">
                <Path Data="M 88,28 C 88,24.6 92.8,23.4 94.6,26.4 C 96.4,23.4 101.2,24.6 101.2,28 C 101.2,31.8 94.6,36.2 94.6,36.2 C 94.6,36.2 88,31.8 88,28 Z" Fill="#F28AAC"/>
                <Path Data="M 56,16 C 56,14 58.8,13.3 59.9,15.1 C 61,13.3 63.8,14 63.8,16 C 63.8,18.2 59.9,20.8 59.9,20.8 C 59.9,20.8 56,18.2 56,16 Z" Fill="#F5A7BF" Opacity="0.85"/>
              </Canvas>
              <Canvas x:Name="CatPropDizzy" Visibility="Collapsed" Opacity="0">
                <Path Data="M 0,-7 C 1.6,-1.8 1.8,-1.6 7,0 C 1.8,1.6 1.6,1.8 0,7 C -1.6,1.8 -1.8,1.6 -7,0 C -1.8,-1.6 -1.6,-1.8 0,-7 Z" Fill="#FFD64D">
                  <Path.RenderTransform>
                    <TranslateTransform X="16" Y="17"/>
                  </Path.RenderTransform>
                </Path>
                <Path Data="M 0,-5.4 C 1.3,-1.4 1.4,-1.3 5.4,0 C 1.4,1.3 1.3,1.4 0,5.4 C -1.3,1.4 -1.4,1.3 -5.4,0 C -1.4,-1.3 -1.3,-1.4 0,-5.4 Z" Fill="#FFD64D" Opacity="0.85">
                  <Path.RenderTransform>
                    <TranslateTransform X="104" Y="19"/>
                  </Path.RenderTransform>
                </Path>
                <Path Data="M 0,-4.6 C 1.1,-1.2 1.2,-1.1 4.6,0 C 1.2,1.1 1.1,1.2 0,4.6 C -1.1,1.2 -1.2,1.1 -4.6,0 C -1.2,-1.1 -1.1,-1.2 0,-4.6 Z" Fill="#FFD64D" Opacity="0.7">
                  <Path.RenderTransform>
                    <TranslateTransform X="60" Y="2"/>
                  </Path.RenderTransform>
                </Path>
              </Canvas>
              <Canvas x:Name="ReactHearts" Visibility="Collapsed">
                <Path Data="M 84,30 C 84,26.6 88.8,25.4 90.6,28.4 C 92.4,25.4 97.2,26.6 97.2,30 C 97.2,33.8 90.6,38.2 90.6,38.2 C 90.6,38.2 84,33.8 84,30 Z" Fill="#F06A93"/>
                <Path Data="M 66,12 C 66,9.6 69.2,8.8 70.4,10.8 C 71.6,9 74.4,9.6 74.4,12 C 74.4,14.6 70.4,17.4 70.4,17.4 C 70.4,17.4 66,14.6 66,12 Z" Fill="#F5A7BF" Opacity="0.9"/>
                <Path Data="M 98,50 C 98,48.7 99.6,48.3 100.2,49.3 C 100.8,48.4 102.2,48.7 102.2,50 C 102.2,51.3 100.2,52.7 100.2,52.7 C 100.2,52.7 98,51.3 98,50 Z" Fill="#F5A7BF" Opacity="0.8"/>
              </Canvas>
            </Canvas>
            <Canvas x:Name="SceneLayer" Width="120" Height="120">
              <Canvas x:Name="SceneFeed" Width="120" Height="120" Visibility="Collapsed">
                <Path Data="M 40,104 H 80 L 76.5,114.5 A 4.5,4.5 0 0 1 72,118 H 48 A 4.5,4.5 0 0 1 43.5,114.5 Z" Fill="#E9EDF4" Stroke="#C2CCDB" StrokeThickness="1.4"/>
                <Path Data="M 42.5,104.5 H 77.5" Stroke="#B4C0D2" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
                <Ellipse Canvas.Left="49" Canvas.Top="99" Width="22" Height="7" Fill="#D9A05B"/>
                <Ellipse Canvas.Left="53" Canvas.Top="97.5" Width="6" Height="4" Fill="#C98A45"/>
                <Ellipse Canvas.Left="61" Canvas.Top="96.5" Width="7" Height="4" Fill="#C98A45"/>
                <Ellipse Canvas.Left="68" Canvas.Top="98" Width="5" Height="4" Fill="#C98A45"/>
              </Canvas>
              <Canvas x:Name="SceneWash" Width="120" Height="120" Visibility="Collapsed">
                <Path Data="M 60,1 L 60,6" Stroke="#9AA3B2" StrokeThickness="3" StrokeStartLineCap="Round"/>
                <Path Data="M 45,8 Q 60,1 75,8 Z" Fill="#D6DEEA" Stroke="#9AA3B2" StrokeThickness="1.2" StrokeLineJoin="Round"/>
                <Canvas x:Name="WashDrops" Width="120" Height="120">
                  <Path Data="M 50,11 L 50,17 M 57,11 L 57,17 M 64,11 L 64,17 M 71,11 L 71,17 M 53,19 L 53,25 M 60,19 L 60,25 M 67,19 L 67,25" Stroke="#7FB4E8" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Opacity="0.9"/>
                </Canvas>
                <Canvas x:Name="WashBubbles" Width="120" Height="120">
                  <Ellipse Canvas.Left="37" Canvas.Top="84" Width="11" Height="11" Fill="{x:Null}" Stroke="#BED9F4" StrokeThickness="1.6"/>
                  <Ellipse Canvas.Left="80" Canvas.Top="90" Width="9" Height="9" Fill="{x:Null}" Stroke="#BED9F4" StrokeThickness="1.4"/>
                  <Ellipse Canvas.Left="70" Canvas.Top="74" Width="7" Height="7" Fill="{x:Null}" Stroke="#BED9F4" StrokeThickness="1.3"/>
                  <Ellipse Canvas.Left="46" Canvas.Top="74" Width="6" Height="6" Fill="{x:Null}" Stroke="#BED9F4" StrokeThickness="1.2"/>
                </Canvas>
              </Canvas>
              <Canvas x:Name="ScenePlay" Width="120" Height="120" Visibility="Collapsed">
                <Canvas x:Name="PlayBall" Width="120" Height="120">
                  <Ellipse Canvas.Left="89" Canvas.Top="114" Width="14" Height="4" Fill="#000000" Opacity="0.14"/>
                  <Ellipse Canvas.Left="88" Canvas.Top="102" Width="13" Height="13" Fill="#F2A25C" Stroke="#D9822B" StrokeThickness="1.4"/>
                  <Path Data="M 90,107 Q 94.5,103 99,107" Stroke="#D9822B" StrokeThickness="1.2" Fill="{x:Null}"/>
                  <Path Data="M 94.5,103 L 94.5,114" Stroke="#D9822B" StrokeThickness="1.2" StrokeStartLineCap="Round"/>
                </Canvas>
              </Canvas>
            </Canvas>
          </Canvas>
        </Viewbox>
      </Grid>
      <Grid x:Name="ThinkingHint" Grid.Row="1" HorizontalAlignment="Left" VerticalAlignment="Top"
            Margin="4,4,0,0" Visibility="Collapsed" IsHitTestVisible="False">
        <Canvas Width="56" Height="32">
          <Ellipse Canvas.Left="14" Canvas.Top="2" Width="34" Height="22" Fill="#FFFFFF" Stroke="#DCE2EC" StrokeThickness="1"/>
          <Ellipse Canvas.Left="6" Canvas.Top="17" Width="12" Height="9" Fill="#FFFFFF" Stroke="#DCE2EC" StrokeThickness="1"/>
          <Ellipse Canvas.Left="2" Canvas.Top="23" Width="7" Height="5" Fill="#FFFFFF" Stroke="#DCE2EC" StrokeThickness="1"/>
          <Ellipse x:Name="ThinkDot1" Canvas.Left="21" Canvas.Top="10" Width="5" Height="5" Fill="#6B7280"/>
          <Ellipse x:Name="ThinkDot2" Canvas.Left="29" Canvas.Top="10" Width="5" Height="5" Fill="#6B7280"/>
          <Ellipse x:Name="ThinkDot3" Canvas.Left="37" Canvas.Top="10" Width="5" Height="5" Fill="#6B7280"/>
        </Canvas>
      </Grid>
      <TextBlock x:Name="MetaText" Grid.Row="2" Text="今日 0/0" FontSize="10.5" Foreground="#3B3F46"
                 HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,2,6,0"/>
    </Grid>

    <Border x:Name="ChatBar" Grid.Row="2" Height="36" Margin="0,4,0,0" CornerRadius="13"
            Background="#F7F8FB" BorderBrush="#E1E5EC" BorderThickness="1">
      <Border.Effect>
        <DropShadowEffect BlurRadius="14" ShadowDepth="0" Opacity="0.2" Color="#000000"/>
      </Border.Effect>
      <Grid Margin="9,0,4,0">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="*"/>
          <ColumnDefinition Width="Auto"/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Grid Grid.Column="0">
          <TextBlock x:Name="ChatPlaceholder" Text="和我说句话…" FontSize="11.5" Foreground="#9AA3B2"
                     VerticalAlignment="Center" IsHitTestVisible="False"/>
          <TextBox x:Name="ChatInput" FontSize="11.5" Foreground="#1B1B21" Background="Transparent"
                   BorderThickness="0" VerticalContentAlignment="Center" Padding="0" CaretBrush="#1B1B21"/>
        </Grid>
        <Button x:Name="ChatEyeButton" Grid.Column="1" Style="{StaticResource IconButton}" Width="24" Height="24"
                Margin="2,0,2,0" VerticalAlignment="Center" ToolTip="看屏幕">
          <Grid Width="15" Height="11">
            <Path x:Name="ChatEyePath" Data="M 1,5.5 C 4,1 11,1 14,5.5 C 11,10 4,10 1,5.5 Z"
                  Stroke="#6B7280" StrokeThickness="1.2" Fill="{x:Null}"/>
            <Ellipse x:Name="ChatEyePupil" Width="3.6" Height="3.6" Fill="#6B7280"
                     HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Grid>
        </Button>
        <Button x:Name="ChatSendButton" Grid.Column="2" Style="{StaticResource DarkButton}" Content="发送"
                FontSize="10.5" Padding="8,3" Height="24" VerticalAlignment="Center"/>
      </Grid>
    </Border>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader ([xml]$xaml)
$window = [System.Windows.Markup.XamlReader]::Load($reader)

function Get-Node([string]$Name) { return $window.FindName($Name) }
$Panel = Get-Node 'Panel'
$NameText = Get-Node 'NameText'
$LevelText = Get-Node 'LevelText'
$MoodChip = Get-Node 'MoodChip'
$MoodText = Get-Node 'MoodText'
$PointsText = Get-Node 'PointsText'
$RenameButton = Get-Node 'RenameButton'
$CollapseButton = Get-Node 'CollapseButton'
$SayText = Get-Node 'SayText'
$CareNote = Get-Node 'CareNote'
$FeedButton = Get-Node 'FeedButton'
$WashButton = Get-Node 'WashButton'
$PlayButton = Get-Node 'PlayButton'
$ProgressText = Get-Node 'ProgressText'
$TodayBar = Get-Node 'TodayBar'
$BodyPanel = Get-Node 'BodyPanel'
$FootText = Get-Node 'FootText'
$AddSectionButton = Get-Node 'AddSectionButton'
$RecordsButton = Get-Node 'RecordsButton'
$RefreshButton = Get-Node 'RefreshButton'
$CatArea = Get-Node 'CatArea'
$CatView = Get-Node 'CatView'
$Bubble = Get-Node 'Bubble'
$BubbleText = Get-Node 'BubbleText'
$MetaText = Get-Node 'MetaText'
$CatPose = Get-Node 'CatPose'
$SittingPose = Get-Node 'SittingPose'
$HeldPose = Get-Node 'HeldPose'
$CatBody = Get-Node 'CatBody'
$CatHead = Get-Node 'CatHead'
$CatEars = Get-Node 'CatEars'
$CatTail = Get-Node 'CatTail'
$HeldTail = Get-Node 'HeldTail'
$CatEyesOpen = Get-Node 'CatEyesOpen'
$CatEyesHappy = Get-Node 'CatEyesHappy'
$CatEyesDizzy = Get-Node 'CatEyesDizzy'
$CatEyesSpin = Get-Node 'CatEyesSpin'
$PanelEyesOpen = Get-Node 'PanelEyesOpen'
$PanelEyesHappy = Get-Node 'PanelEyesHappy'
$CatPropBowl = Get-Node 'CatPropBowl'
$CatPropStink = Get-Node 'CatPropStink'
$CatPropHeart = Get-Node 'CatPropHeart'
$CatPropDizzy = Get-Node 'CatPropDizzy'
$ReactHearts = Get-Node 'ReactHearts'
$SceneFeed = Get-Node 'SceneFeed'
$SceneWash = Get-Node 'SceneWash'
$ScenePlay = Get-Node 'ScenePlay'
$WashDrops = Get-Node 'WashDrops'
$WashBubbles = Get-Node 'WashBubbles'
$PlayBall = Get-Node 'PlayBall'
$BodyHost = Get-Node 'BodyHost'

# ---------------------------------------------------------------- 小猫动作

$script:CatScale = New-Object System.Windows.Media.ScaleTransform
$script:CatScale.CenterX = 60
$script:CatScale.CenterY = 99
$script:CatShift = New-Object System.Windows.Media.TranslateTransform
$script:CatLean = New-Object System.Windows.Media.RotateTransform
$script:CatLean.CenterX = 60
$script:CatLean.CenterY = 88
$group = New-Object System.Windows.Media.TransformGroup
$group.Children.Add($script:CatScale) | Out-Null
$group.Children.Add($script:CatLean) | Out-Null
$group.Children.Add($script:CatShift) | Out-Null
$CatPose.RenderTransform = $group

# 贴边探头：这组变换挂在 CatView 上，和拖动姿态、呼吸互不影响
$script:DockScale = New-Object System.Windows.Media.ScaleTransform
$script:DockScale.CenterX = 48
$script:DockScale.CenterY = 48
$script:DockRotate = New-Object System.Windows.Media.RotateTransform
$script:DockRotate.CenterX = 48
$script:DockRotate.CenterY = 48
$script:DockShift = New-Object System.Windows.Media.TranslateTransform
$dockGroup = New-Object System.Windows.Media.TransformGroup
$dockGroup.Children.Add($script:DockScale) | Out-Null
$dockGroup.Children.Add($script:DockRotate) | Out-Null
$dockGroup.Children.Add($script:DockShift) | Out-Null
$CatView.RenderTransform = $dockGroup

$script:HeadRotate = New-Object System.Windows.Media.RotateTransform
$script:HeadRotate.CenterX = 60
$script:HeadRotate.CenterY = 78
$script:HeadShift = New-Object System.Windows.Media.TranslateTransform
$headGroup = New-Object System.Windows.Media.TransformGroup
$headGroup.Children.Add($script:HeadShift) | Out-Null
$headGroup.Children.Add($script:HeadRotate) | Out-Null
$CatHead.RenderTransform = $headGroup

# 耳朵单独一个转轴：拖动时朝拖动方向甩
$script:EarRotate = New-Object System.Windows.Media.RotateTransform
$script:EarRotate.CenterX = 60
$script:EarRotate.CenterY = 34
$CatEars.RenderTransform = $script:EarRotate

$script:TailRotate = New-Object System.Windows.Media.RotateTransform
$script:TailRotate.CenterX = 92
$script:TailRotate.CenterY = 96
$CatTail.RenderTransform = $script:TailRotate

$script:HeldTailRotate = New-Object System.Windows.Media.RotateTransform
$script:HeldTailRotate.CenterX = 80
$script:HeldTailRotate.CenterY = 92
$HeldTail.RenderTransform = $script:HeldTailRotate

# 互动场景用的位移（洗澡水滴 / 泡泡 / 玩具球）
$script:WashDropShift = New-Object System.Windows.Media.TranslateTransform
$WashDrops.RenderTransform = $script:WashDropShift
$script:WashBubbleShift = New-Object System.Windows.Media.TranslateTransform
$WashBubbles.RenderTransform = $script:WashBubbleShift
$script:PlayBallShift = New-Object System.Windows.Media.TranslateTransform
$PlayBall.RenderTransform = $script:PlayBallShift

# 呼吸：让身体极缓慢地起伏
$script:BodyScale = New-Object System.Windows.Media.ScaleTransform
$script:BodyScale.CenterX = 60
$script:BodyScale.CenterY = 99
$CatBody.RenderTransform = $script:BodyScale
$breathY = New-Object System.Windows.Media.Animation.DoubleAnimation
$breathY.From = 1
$breathY.To = 1.016
$breathY.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(2600))
$breathY.AutoReverse = $true
$breathY.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
$breathEase = New-Object System.Windows.Media.Animation.CubicEase
$breathEase.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseInOut
$breathY.EasingFunction = $breathEase
$script:BodyScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $breathY)

$SittingPose.Visibility = 'Visible'
$SittingPose.Opacity = 1
$HeldPose.Visibility = 'Visible'
$HeldPose.Opacity = 0

$script:Pose = @{ lean = 0.0; shiftX = 0.0; shiftY = 0.0; tail = 0.0; head = 0.0; ears = 0.0; held = $false; gazeX = 0.0; gazeY = 0.0 }
$script:Pupils = @()
foreach ($eye in @($CatEyesOpen.Children[2], $CatEyesOpen.Children[3], $CatEyesOpen.Children[4], $CatEyesOpen.Children[5])) {
  if ($null -eq $eye) { continue }
  $script:Pupils += @{
    El = $eye
    X = [System.Windows.Controls.Canvas]::GetLeft($eye)
    Y = [System.Windows.Controls.Canvas]::GetTop($eye)
  }
}
# 面板里那只小一点的猫也一起看鼠标
$script:PanelPupils = @()
foreach ($eye in @($PanelEyesOpen.Children[2], $PanelEyesOpen.Children[3], $PanelEyesOpen.Children[4], $PanelEyesOpen.Children[5])) {
  if ($null -eq $eye) { continue }
  $script:PanelPupils += @{
    El = $eye
    X = [System.Windows.Controls.Canvas]::GetLeft($eye)
    Y = [System.Windows.Controls.Canvas]::GetTop($eye)
  }
}

$script:RotateAngleProperty = [System.Windows.Media.RotateTransform]::AngleProperty
$script:TranslateXProperty = [System.Windows.Media.TranslateTransform]::XProperty
$script:TranslateYProperty = [System.Windows.Media.TranslateTransform]::YProperty

function New-Ease {
  param([string]$Mode = 'EaseOut')
  $ease = New-Object System.Windows.Media.Animation.CubicEase
  $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::$Mode
  return $ease
}

function Step-Value {
  param([double]$Current, [double]$Target, [double]$Factor = 0.34)
  return $Current + ($Target - $Current) * $Factor
}

function Animate-Opacity {
  param($Element, [double]$To, [int]$Ms = 140)
  $anim = New-Object System.Windows.Media.Animation.DoubleAnimation
  $anim.From = [double]$Element.Opacity
  $anim.To = $To
  $anim.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($Ms))
  $anim.EasingFunction = (New-Ease 'EaseOut')
  $anim.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::HoldEnd
  $Element.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $anim)
}

function Set-ScaleBase {
  $script:CatScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $null)
  $script:CatScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $null)
  $script:CatScale.ScaleX = 1
  $script:CatScale.ScaleY = 1
}

function Animate-Scale {
  param([double]$FromX, [double]$ToX, [double]$FromY, [double]$ToY, [int]$Ms, [switch]$PingPong, [int]$Repeat = 1, [switch]$Hold)
  $fill = [System.Windows.Media.Animation.FillBehavior]::Stop
  if ($Hold) { $fill = [System.Windows.Media.Animation.FillBehavior]::HoldEnd }
  $sx = New-Object System.Windows.Media.Animation.DoubleAnimation
  $sx.From = $FromX
  $sx.To = $ToX
  $sx.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($Ms))
  $sx.AutoReverse = [bool]$PingPong
  if ($Repeat -gt 1) { $sx.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::new($Repeat) }
  $sx.EasingFunction = (New-Ease 'EaseOut')
  $sx.FillBehavior = $fill
  $sy = New-Object System.Windows.Media.Animation.DoubleAnimation
  $sy.From = $FromY
  $sy.To = $ToY
  $sy.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($Ms))
  $sy.AutoReverse = [bool]$PingPong
  if ($Repeat -gt 1) { $sy.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::new($Repeat) }
  $sy.EasingFunction = (New-Ease 'EaseOut')
  $sy.FillBehavior = $fill
  $script:CatScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $sx)
  $script:CatScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $sy)
}

function Update-Face {
  if ($script:FaceOverride -eq 'closed') {
    $CatEyesOpen.Visibility = 'Collapsed'
    $CatEyesHappy.Visibility = 'Visible'
    $CatEyesDizzy.Visibility = 'Collapsed'
    $CatEyesSpin.Visibility = 'Collapsed'
    return
  }
  if ($script:FaceOverride -eq 'dizzy') {
    $CatEyesOpen.Visibility = 'Collapsed'
    $CatEyesHappy.Visibility = 'Collapsed'
    $CatEyesDizzy.Visibility = 'Visible'
    $CatEyesSpin.Visibility = 'Collapsed'
    return
  }
  if ($script:FaceOverride -eq 'spin') {
    $CatEyesOpen.Visibility = 'Collapsed'
    $CatEyesHappy.Visibility = 'Collapsed'
    $CatEyesDizzy.Visibility = 'Collapsed'
    $CatEyesSpin.Visibility = 'Visible'
    return
  }
  $happy = (Get-PetCare $script:State (Get-PetNow)).mood -eq 'happy'
  $CatEyesOpen.Visibility = if ($happy) { 'Collapsed' } else { 'Visible' }
  $CatEyesHappy.Visibility = if ($happy) { 'Visible' } else { 'Collapsed' }
  $CatEyesDizzy.Visibility = 'Collapsed'
  $CatEyesSpin.Visibility = 'Collapsed'
}

function Apply-Gaze {
  param([double]$gx, [double]$gy)
  foreach ($pupil in $script:Pupils) {
    [System.Windows.Controls.Canvas]::SetLeft($pupil.El, $pupil.X + $gx)
    [System.Windows.Controls.Canvas]::SetTop($pupil.El, $pupil.Y + $gy)
  }
  foreach ($pupil in $script:PanelPupils) {
    [System.Windows.Controls.Canvas]::SetLeft($pupil.El, $pupil.X + $gx * 0.8)
    [System.Windows.Controls.Canvas]::SetTop($pupil.El, $pupil.Y + $gy * 0.8)
  }
}

function Animate-Rotate {
  param($Transform, [double]$From, [double]$To, [int]$Ms, [switch]$PingPong, [int]$Repeat = 1, [switch]$Hold)
  $anim = New-Object System.Windows.Media.Animation.DoubleAnimation
  $anim.From = $From
  $anim.To = $To
  $anim.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($Ms))
  $anim.EasingFunction = (New-Ease 'EaseInOut')
  if ($PingPong) { $anim.AutoReverse = $true }
  if ($Repeat -gt 1) { $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::new($Repeat) }
  if ($Hold) { $anim.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::HoldEnd }
  else { $anim.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop }
  $Transform.BeginAnimation($script:RotateAngleProperty, $anim)
}

function Animate-ShiftY {
  param([double]$From, [double]$To, [int]$Ms, [int]$Repeat = 1)
  $anim = New-Object System.Windows.Media.Animation.DoubleAnimation
  $anim.From = $From
  $anim.To = $To
  $anim.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($Ms))
  $anim.AutoReverse = $true
  if ($Repeat -gt 1) { $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::new($Repeat) }
  $anim.EasingFunction = (New-Ease 'EaseOut')
  $anim.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $anim)
}

function Stop-CatSway {
  if ($null -ne $script:SwayTimer) { $script:SwayTimer.Stop(); $script:SwayTimer = $null }
  $script:TailRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:TailRotate.Angle = 0
}

function Start-CatSway {
  Stop-CatSway
  $anim = New-Object System.Windows.Media.Animation.DoubleAnimation
  $anim.From = -4
  $anim.To = 5
  $anim.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(2400))
  $anim.AutoReverse = $true
  $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
  $anim.EasingFunction = (New-Ease 'EaseInOut')
  $script:TailRotate.BeginAnimation($script:RotateAngleProperty, $anim)
}

function Start-CatHappy {
  Stop-CatSway
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $null)
  $script:CatLean.Angle = 0
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.Y = 0
  Set-ScaleBase
  # 快摇尾巴：4 个来回
  Animate-Rotate $script:TailRotate -20 18 110 -PingPong -Repeat 4
  # 蹭头：脑袋左右蹭 3 个来回
  Animate-Rotate $script:HeadRotate -11 9 150 -PingPong -Repeat 3
  # 身体往前蹭一下
  $lean = New-Object System.Windows.Media.Animation.DoubleAnimation
  $lean.From = 0
  $lean.To = -8
  $lean.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(230))
  $lean.AutoReverse = $true
  $lean.EasingFunction = (New-Ease 'EaseInOut')
  $lean.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $lean)
  # 蹦一下 + 软软地压一下
  Animate-ShiftY 0 -7 160 -Repeat 1
  Animate-Scale 1 1.05 1 0.95 170 -PingPong -Repeat 1
  # 瞳孔回正，冒爱心
  $script:Pose.gazeX = 0
  $script:Pose.gazeY = 0
  Apply-Gaze 0 0
  $ReactHearts.Visibility = 'Visible'
  if ($null -ne $script:HeartTimer) { $script:HeartTimer.Stop() }
  $script:HeartTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:HeartTimer.Interval = [TimeSpan]::FromSeconds(1.6)
  $script:HeartTimer.Add_Tick({
    $script:HeartTimer.Stop()
    $ReactHearts.Visibility = 'Collapsed'
  })
  $script:HeartTimer.Start()
  if ($null -ne $script:SwayTimer) { $script:SwayTimer.Stop() }
  $script:SwayTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:SwayTimer.Interval = [TimeSpan]::FromSeconds(1.6)
  $script:SwayTimer.Add_Tick({
    $script:SwayTimer.Stop()
    Start-CatSway
  })
  $script:SwayTimer.Start()
}

function Set-CatDragPose {
  param([double]$dx, [double]$dy)
  # 换姿势用一点回差，避免在阈值附近来回闪
  $wantHeld = $script:Pose.held
  if ($script:Pose.held) { $wantHeld = $dy -lt -22 } else { $wantHeld = $dy -lt -34 }
  if ($wantHeld -ne $script:Pose.held) {
    $script:Pose.held = $wantHeld
    if ($wantHeld -and $null -ne $script:Drag) { $script:Drag.lifted = $true }
    if ($wantHeld) {
      Animate-Opacity $SittingPose 0 100
      Animate-Opacity $HeldPose 1 160
      Animate-Scale 1 0.98 1 1.04 160
    } else {
      Animate-Opacity $SittingPose 1 160
      Animate-Opacity $HeldPose 0 100
      Animate-Scale 1 1 1 1 160
    }
  }
  $targetLean = 0.0
  $targetShiftX = 0.0
  $targetShiftY = 0.0
  $targetTail = 0.0
  $targetEar = 0.0
  if ($script:Pose.held) {
    $targetLean = [math]::Max(-18, [math]::Min(18, $dx * 0.09))
    $targetShiftX = [math]::Max(-10, [math]::Min(10, -$dx * 0.08))
    $targetShiftY = [math]::Max(-5, [math]::Min(5, -$dy * 0.02))
    $targetTail = [math]::Max(-34, [math]::Min(34, $dx * 0.28))
  } else {
    # 左右倒得更明显
    $targetLean = [math]::Max(-32, [math]::Min(32, $dx * 0.16))
    $targetShiftX = [math]::Max(-16, [math]::Min(16, -$dx * 0.12))
    $targetShiftY = [math]::Max(-7, [math]::Min(7, -$dy * 0.08))
    # 尾巴朝拖动方向甩：往左拖尾巴往左、往右拖往右
    $targetTail = [math]::Max(-40, [math]::Min(40, $dx * 0.32))
    $targetEar = [math]::Max(-30, [math]::Min(30, $dx * 0.45))
  }
  # 平滑跟随（低通），鼠标的抖动不会直接传到姿态上
  $script:Pose.lean = Step-Value $script:Pose.lean $targetLean 0.34
  $script:Pose.shiftX = Step-Value $script:Pose.shiftX $targetShiftX 0.34
  $script:Pose.shiftY = Step-Value $script:Pose.shiftY $targetShiftY 0.30
  $script:Pose.tail = Step-Value $script:Pose.tail $targetTail 0.40
  $script:Pose.ears = Step-Value $script:Pose.ears $targetEar 0.42
  $script:CatLean.Angle = $script:Pose.lean
  $script:CatShift.X = $script:Pose.shiftX
  $script:CatShift.Y = $script:Pose.shiftY
  $script:EarRotate.Angle = $script:Pose.ears
  # 头保持相对平稳：身体倾斜时脑袋反向回一点，像猫在努力保持平衡
  $headTarget = 0.0
  if ($script:Pose.held) { $headTarget = $script:Pose.lean * 0.35 } else { $headTarget = -$script:Pose.lean * 0.55 }
  $script:Pose.head = Step-Value $script:Pose.head $headTarget 0.30
  $script:HeadRotate.Angle = $script:Pose.head
  if ($script:Pose.held) { $script:HeldTailRotate.Angle = $script:Pose.tail } else { $script:TailRotate.Angle = $script:Pose.tail }
  # 瞳孔朝拖动方向看
  $targetGazeX = [math]::Max(-2.4, [math]::Min(2.4, $dx * 0.02))
  $targetGazeY = [math]::Max(-1.5, [math]::Min(1.5, $dy * 0.012))
  $script:Pose.gazeX = Step-Value $script:Pose.gazeX $targetGazeX 0.34
  $script:Pose.gazeY = Step-Value $script:Pose.gazeY $targetGazeY 0.34
  Apply-Gaze $script:Pose.gazeX $script:Pose.gazeY
}

function Reset-CatPose {
  param([switch]$Land)
  $wasHeld = $script:Pose.held
  $script:Pose.held = $false
  $script:Pose.lean = 0
  $script:Pose.shiftX = 0
  $script:Pose.shiftY = 0
  $script:Pose.tail = 0
  $script:Pose.gazeX = 0
  $script:Pose.gazeY = 0
  $script:Pose.head = 0
  $script:Pose.ears = 0
  Apply-Gaze 0 0
  Animate-Opacity $SittingPose 1 170
  Animate-Opacity $HeldPose 0 120

  # 脑袋回正
  $headFrom = $script:HeadRotate.Angle
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $head = New-Object System.Windows.Media.Animation.DoubleAnimation
  $head.From = $headFrom
  $head.To = 0
  $head.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(280))
  $head.EasingFunction = (New-Ease 'EaseOut')
  $head.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $head)

  # 耳朵回正
  $earFrom = $script:EarRotate.Angle
  $script:EarRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:EarRotate.Angle = 0
  $ear = New-Object System.Windows.Media.Animation.DoubleAnimation
  $ear.From = $earFrom
  $ear.To = 0
  $ear.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(300))
  $ear.EasingFunction = (New-Ease 'EaseOut')
  $ear.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  $script:EarRotate.BeginAnimation($script:RotateAngleProperty, $ear)

  # 角度回到 0（带一点回弹）
  $leanFrom = $script:CatLean.Angle
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $null)
  $script:CatLean.Angle = 0
  $lean = New-Object System.Windows.Media.Animation.DoubleAnimation
  $lean.From = $leanFrom
  $lean.To = 0
  $lean.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(330))
  $back = New-Object System.Windows.Media.Animation.BackEase
  $back.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
  $back.Amplitude = 0.4
  $lean.EasingFunction = $back
  $lean.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $lean)

  # 位移回零
  $shiftXFrom = $script:CatShift.X
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:CatShift.X = 0
  $shiftX = New-Object System.Windows.Media.Animation.DoubleAnimation
  $shiftX.From = $shiftXFrom
  $shiftX.To = 0
  $shiftX.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(260))
  $shiftX.EasingFunction = (New-Ease 'EaseOut')
  $shiftX.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $shiftX)
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.Y = 0

  # 落地/放下时压一下再弹回来
  Set-ScaleBase
  if ($Land) { Animate-Scale 1.06 1 0.92 1 300 }
  elseif ($wasHeld) { Animate-Scale 1.04 1 0.95 1 260 }

  $script:TailRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:TailRotate.Angle = 0
  Start-CatSway
}

# 摔倒：被放下 / 往下甩出去时，倒在地上、眼睛变 ×，过一会儿再爬起来
function Start-CatTumble {
  param([double]$Direction = 1.0)
  if ($script:FaceOverride -eq 'spin') { Stop-CatDizzy }
  if ($Direction -eq 0) { $Direction = 1.0 }
  if ($null -ne $script:SwayTimer) { $script:SwayTimer.Stop(); $script:SwayTimer = $null }
  if ($null -ne $script:SquashTimer) { $script:SquashTimer.Stop() }
  $script:TailRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:TailRotate.Angle = 0
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.X = 0
  $script:CatShift.Y = 0
  Set-ScaleBase
  Animate-Opacity $SittingPose 1 140
  Animate-Opacity $HeldPose 0 100
  $script:FaceOverride = 'dizzy'
  Update-Face
  # 快速倒下
  $leanFrom = $script:CatLean.Angle
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $null)
  $script:CatLean.Angle = 0
  $fall = New-Object System.Windows.Media.Animation.DoubleAnimation
  $fall.From = $leanFrom
  $fall.To = 76 * $Direction
  $fall.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(180))
  $easeIn = New-Object System.Windows.Media.Animation.QuadraticEase
  $easeIn.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseIn
  $fall.EasingFunction = $easeIn
  $fall.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::HoldEnd
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $fall)
  Animate-Scale 1 1.16 1 0.88 200 -Hold
  if ($null -ne $script:TumbleTimer) { $script:TumbleTimer.Stop() }
  $script:TumbleTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:TumbleTimer.Interval = [TimeSpan]::FromMilliseconds(1100)
  $script:TumbleTimer.Add_Tick({
    $script:TumbleTimer.Stop()
    $script:FaceOverride = $null
    Update-Face
    # 爬起来（带回弹）
    $fallen = $script:CatLean.Angle
    $script:CatLean.BeginAnimation($script:RotateAngleProperty, $null)
    $script:CatLean.Angle = 0
    $rise = New-Object System.Windows.Media.Animation.DoubleAnimation
    $rise.From = $fallen
    $rise.To = 0
    $rise.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(430))
    $back = New-Object System.Windows.Media.Animation.BackEase
    $back.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    $back.Amplitude = 0.5
    $rise.EasingFunction = $back
    $rise.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
    $script:CatLean.BeginAnimation($script:RotateAngleProperty, $rise)
    Set-ScaleBase
    Animate-Scale 1 1.05 1 0.95 240 -PingPong -Repeat 1
    Start-CatSway
  })
  $script:TumbleTimer.Start()
}

# 双击：被压扁，然后 Q 弹回来
function Start-CatSquash {
  if ($null -ne $script:SquashTimer) { $script:SquashTimer.Stop() }
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  Set-ScaleBase
  Animate-Scale 1 1.42 1 0.48 70 -Hold
  Set-Flash '呜…别压我'
  $script:SquashTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:SquashTimer.Interval = [TimeSpan]::FromMilliseconds(160)
  $script:SquashTimer.Add_Tick({
    $script:SquashTimer.Stop()
    Set-ScaleBase
    $sx = New-Object System.Windows.Media.Animation.DoubleAnimation
    $sx.From = 1.4
    $sx.To = 1
    $sx.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(620))
    $sxEase = New-Object System.Windows.Media.Animation.ElasticEase
    $sxEase.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    $sxEase.Oscillations = 2
    $sxEase.Springiness = 6
    $sx.EasingFunction = $sxEase
    $sx.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
    $sy = New-Object System.Windows.Media.Animation.DoubleAnimation
    $sy.From = 0.5
    $sy.To = 1
    $sy.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(620))
    $syEase = New-Object System.Windows.Media.Animation.ElasticEase
    $syEase.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    $syEase.Oscillations = 2
    $syEase.Springiness = 6
    $sy.EasingFunction = $syEase
    $sy.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
    $script:CatScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $sx)
    $script:CatScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $sy)
  })
  $script:SquashTimer.Start()
}

# 点头：日记写好时轻轻点两下
function Start-CatNod {
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.Y = 0
  Animate-ShiftY 0 5 320 -Repeat 2
  Start-CatSway
}

# ---------------------------------------------------------------- 注视鼠标 / 转晕

# 瞳孔偏移：鼠标离得越近，眼睛看得越用力；最远也只偏 2.6 / 1.6
function Get-GazeOffset {
  param([double]$dx, [double]$dy, [double]$MaxX = 3.2, [double]$MaxY = 1.6, [double]$Range = 260)
  $length = [math]::Sqrt($dx * $dx + $dy * $dy)
  if ($length -lt 1.0) { return @{ x = 0.0; y = 0.0 } }
  $factor = [math]::Min(1.0, $length / $Range)
  return @{ x = ($dx / $length) * $MaxX * $factor; y = ($dy / $length) * $MaxY * $factor }
}

# 鼠标甩得太快：连续两次都快，或者一次快得离谱（阈值调高一点，别老是晕）
function Test-PetMouseFlick {
  param([double]$Speed, [double]$PreviousSpeed)
  if ($Speed -ge 6500) { return $true }
  return ($Speed -ge 3600 -and $PreviousSpeed -ge 2600)
}

function Get-PetCatCenter {
  $point = $CatView.TranslatePoint([System.Windows.Point]::new(48, 48), $null)
  return @{ x = $window.Left + $point.X; y = $window.Top + $point.Y }
}

# 每 ~70ms 看一次鼠标：瞳孔跟着转，甩太快就把自己转晕
function Update-Gaze {
  param([switch]$Force)
  $scaleX = 1.0
  $scaleY = 1.0
  $source = [System.Windows.PresentationSource]::FromVisual($window)
  if ($null -ne $source -and $null -ne $source.CompositionTarget) {
    $matrix = $source.CompositionTarget.TransformToDevice
    if ($matrix.M11 -gt 0) { $scaleX = $matrix.M11 }
    if ($matrix.M22 -gt 0) { $scaleY = $matrix.M22 }
  }
  $cursor = [System.Windows.Forms.Cursor]::Position
  $mouseX = $cursor.X / $scaleX
  $mouseY = $cursor.Y / $scaleY
  $now = Get-PetNow
  $speed = 0.0
  $previousSpeed = 0.0
  if ($null -ne $script:GazeLast) {
    $previousSpeed = [double]$script:GazeLast.speed
    $delta = $now - $script:GazeLast.at
    if ($delta -gt 0) {
      $moveX = $mouseX - $script:GazeLast.x
      $moveY = $mouseY - $script:GazeLast.y
      $speed = [math]::Sqrt($moveX * $moveX + $moveY * $moveY) / ($delta / 1000.0)
    }
  }
  $script:GazeLast = @{ x = $mouseX; y = $mouseY; at = $now; speed = $speed }
  # 拖动、洗澡、摔倒、正在晕的时候不抢表情
  if (-not $Force) {
    if ($null -ne $script:Drag) { return }
    if (-not [string]::IsNullOrWhiteSpace($script:FaceOverride)) { return }
  }
  $center = Get-PetCatCenter
  $offset = Get-GazeOffset ($mouseX - $center.x) ($mouseY - $center.y)
  # 倒挂在上面时，眼睛的朝向在屏幕上是反的
  if ($script:Dock -eq 'top') { $offset = @{ x = -$offset.x; y = -$offset.y } }
  $script:Pose.gazeX = Step-Value $script:Pose.gazeX $offset.x 0.35
  $script:Pose.gazeY = Step-Value $script:Pose.gazeY $offset.y 0.35
  Apply-Gaze $script:Pose.gazeX $script:Pose.gazeY
  if (-not $Force -and $now -gt $script:DizzyCooldownUntil -and (Test-PetMouseFlick $speed $previousSpeed)) {
    Start-CatDizzy
  }
}

# 转晕：眼睛变成蚊香、脑袋左右晃、头顶转两圈小星星
function Start-CatDizzy {
  param([switch]$Force)
  if (-not $Force) {
    if (-not [string]::IsNullOrWhiteSpace($script:FaceOverride)) { return }
    if ($null -ne $script:Drag) { return }
  }
  $script:DizzyCooldownUntil = (Get-PetNow) + 25000
  $script:FaceOverride = 'spin'
  Update-Face
  $CatPropDizzy.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
  $CatPropDizzy.Opacity = 0
  $CatPropDizzy.Visibility = 'Visible'
  Animate-Opacity $CatPropDizzy 1 140
  if ($null -eq $script:DizzyRotate) {
    $script:DizzyRotate = New-Object System.Windows.Media.RotateTransform
    $script:DizzyRotate.CenterX = 60
    $script:DizzyRotate.CenterY = 46
    $CatPropDizzy.RenderTransform = $script:DizzyRotate
  }
  $script:DizzyRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:DizzyRotate.Angle = 0
  $turn = New-KeyframeAnimation @((0.0, 0.0), (0.55, 190.0), (1.0, 360.0)) 1.5
  $script:DizzyRotate.BeginAnimation($script:RotateAngleProperty, $turn)
  # 脑袋左右晃（结束后自动回到 0）
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $wobble = New-KeyframeAnimation @((0.0, 0.0), (0.12, -10.0), (0.30, 9.0), (0.48, -8.0), (0.66, 7.0), (0.84, -4.0), (1.0, 0.0)) 1.5
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $wobble)
  if ($null -eq $script:Flash) {
    Set-Flash '诶…转慢点，我头晕'
  }
  if ($null -ne $script:DizzyTimer) { $script:DizzyTimer.Stop() }
  $script:DizzyTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:DizzyTimer.Interval = [TimeSpan]::FromMilliseconds(1650)
  $script:DizzyTimer.Add_Tick({
    $script:DizzyTimer.Stop()
    Stop-CatDizzy
  })
  $script:DizzyTimer.Start()
}

function Stop-CatDizzy {
  if ($null -ne $script:DizzyTimer) { $script:DizzyTimer.Stop(); $script:DizzyTimer = $null }
  if ($script:FaceOverride -ne 'spin') { return }
  $script:FaceOverride = $null
  Update-Face
  $CatPropDizzy.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
  $CatPropDizzy.Opacity = 1
  $CatPropDizzy.Visibility = 'Collapsed'
  if ($null -ne $script:DizzyRotate) {
    $script:DizzyRotate.BeginAnimation($script:RotateAngleProperty, $null)
    $script:DizzyRotate.Angle = 0
  }
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $script:Pose.gazeX = 0
  $script:Pose.gazeY = 0
  Apply-Gaze 0 0
}

# ---------------------------------------------------------------- 撒娇语音
# 不定时冒一句撒娇台词（气泡 + 系统中文语音朗读），朗读可以在右键菜单里关掉。

$script:VoiceQueue = $null
$script:VoiceStatus = $null
$script:VoiceWorker = $null
$script:VoiceHandle = $null
$script:VoiceReady = $false
$script:VoiceSource = 'none'
$script:VoicePack = ''
$script:VoicePacks = @()
$script:VoiceClips = @{}
$script:VoiceClipVoice = ''
$script:VoiceClipLabel = ''
$script:VoiceClipDir = Join-Path $PSScriptRoot 'voice'
$script:VoicePlayer = $null
$script:VoiceTimer = $null
$script:VoiceLastLine = ''
$script:CoquetteLines = @(
  '喵…摸摸头嘛',
  '抱一下下，就一下下',
  '你在忙什么呀，看看我嘛',
  '我乖乖的，给我顺顺毛好不好',
  '肚子有点饿了，想要小鱼干',
  '再陪我五分钟嘛，就五分钟',
  '我趴在你旁边，不许赶我走',
  '你都不理我…我先睡一会儿',
  '今天也最喜欢你了',
  '尾巴给你摸，只能摸一下',
  '打个滚给你看，开心一点嘛',
  '喵呜～夸夸我',
  '有点冷，想钻到你手心里',
  '我刚抓到了一只会动的光标',
  '盯着你看好久啦，回头看看我',
  '轻轻蹭你一下，不许嫌我烦'
)

# 配音：优先播 voice\ 下烘好的本地配音（Edge 朗读的神经网络音色，软很多，断网也能用，
# 由 tools\make-pet-voice.mjs 生成，换音色就是重跑一次那个脚本）；
# 台词不在配音包里（比如手改了台词）才退回系统实时合成的 Yaoyao / SAPI。
$script:VoicePitch = '+12%'
$script:VoiceRate = '-6%'

$script:VoiceWorkerScript = @'
param($Queue, $Status)
$ErrorActionPreference = 'Continue'
$pitch = $Status.pitch
$rate = $Status.rate
$head = '<speak version="1.0" xmlns="http://www.w3.org/2001/10/synthesis" xml:lang="zh-CN"><prosody pitch="' + $pitch + '" rate="' + $rate + '">'
$tail = '</prosody></speak>'
$cache = @{}
$player = $null
try { $player = New-Object System.Media.SoundPlayer } catch { }

# 首选 WinRT（软萌音色都在这个引擎里），SAPI 只做兜底
$winrtSynth = $null
$asTask = $null
try {
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  [void][Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
  $winrtSynth = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::new()
  $asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
  })[0]
  $voices = @([Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices)
  $pick = $null
  foreach ($want in @('Xiaoxiao', 'Xiaoyi', 'Yaoyao', 'Huihui')) {
    $pick = $voices | Where-Object { $_.DisplayName -like ('*' + $want + '*') } | Select-Object -First 1
    if ($null -ne $pick) { break }
  }
  if ($null -eq $pick) { $pick = $voices | Where-Object { $_.Language -like 'zh*' } | Select-Object -First 1 }
  if ($null -ne $pick) {
    $winrtSynth.Voice = $pick
    $Status.engine = 'winrt'
    $Status.voice = [string]$pick.DisplayName
  }
} catch { $winrtSynth = $null }

$sapiSynth = $null
if ($Status.engine -eq 'pending') {
  try {
    Add-Type -AssemblyName System.Speech
    $sapiSynth = New-Object System.Speech.Synthesis.SpeechSynthesizer
    $chosen = $null
    foreach ($voice in $sapiSynth.GetInstalledVoices()) {
      if (-not $voice.Enabled) { continue }
      if ($voice.VoiceInfo.Culture.Name -like 'zh*') { $chosen = $voice.VoiceInfo.Name; break }
    }
    if ($null -ne $chosen) { $sapiSynth.SelectVoice($chosen) }
    $sapiSynth.Volume = 85
    $Status.engine = 'sapi'
    $Status.voice = [string]$chosen
  } catch {
    $sapiSynth = $null
    $Status.engine = 'none'
  }
}
if ($Status.engine -eq 'none') { $Status.error = 'no-voice'; return }

while ($true) {
  $text = $Queue.Take()
  if ([string]::IsNullOrWhiteSpace($text)) { continue }
  $escaped = [System.Security.SecurityElement]::Escape($text)
  $wav = $cache[$text]
  if ($null -eq $wav -and $null -ne $winrtSynth) {
    try {
      $op = $winrtSynth.SynthesizeSsmlToStreamAsync($head + $escaped + $tail)
      $task = $asTask.MakeGenericMethod([Windows.Media.SpeechSynthesis.SpeechSynthesisStream]).Invoke($null, @($op))
      if ($task.Wait(8000)) {
        $net = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($task.Result)
        $buffer = New-Object System.IO.MemoryStream
        $net.CopyTo($buffer)
        $wav = $buffer.ToArray()
        $buffer.Dispose()
        $net.Dispose()
        $cache[$text] = $wav
      }
    } catch { $Status.error = $_.Exception.Message }
  }
  try {
    if ($null -ne $wav -and $null -ne $player) {
      $stream = New-Object System.IO.MemoryStream(, $wav)
      $player.Stream = $stream
      $player.PlaySync()
      $stream.Dispose()
    } elseif ($null -ne $sapiSynth) {
      $sapiSynth.SpeakSync($head + $escaped + $tail)
    } else {
      continue
    }
    $Status.spoken = [int]$Status.spoken + 1
    $Status.last = [string]$text
  } catch { $Status.error = $_.Exception.Message }
}
'@

# 扫 voice\<音色包>\manifest.json，列出所有可选的本地配音包
function Get-PetVoicePacks {
  $packs = New-Object System.Collections.ArrayList
  if ([string]::IsNullOrWhiteSpace($script:VoiceClipDir) -or -not (Test-Path -LiteralPath $script:VoiceClipDir)) { return @() }
  foreach ($dir in @(Get-ChildItem -LiteralPath $script:VoiceClipDir -Directory -ErrorAction SilentlyContinue)) {
    $manifestPath = Join-Path $dir.FullName 'manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) { continue }
    try {
      $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
      $files = @{}
      foreach ($prop in $manifest.files.PSObject.Properties) {
        $file = Join-Path $dir.FullName ([string]$prop.Value)
        if (Test-Path -LiteralPath $file) { $files[[string]$prop.Name] = $file }
      }
      if ($files.Count -eq 0) { continue }
      $label = [string]$manifest.label
      if ([string]::IsNullOrWhiteSpace($label)) { $label = $dir.Name }
      [void]$packs.Add([pscustomobject]@{
          id = $dir.Name
          label = $label
          voice = [string]$manifest.voice
          files = $files
        })
    } catch { }
  }
  # 排个顺眼的顺序：软软的排前面；没列到的按目录名排
  $preferred = @('xiaoyi', 'xiaoxiao', 'liaoning-xiaobei', 'shaanxi-xiaoni')
  return @($packs | Sort-Object -Property @{ Expression = { $rank = $preferred.IndexOf([string]$_.id); if ($rank -lt 0) { 99 } else { $rank } } }, @{ Expression = { [string]$_.id } })
}

# 把选中的音色包读进来；'system' 表示不用配音包，退回系统音色实时合成
function Initialize-PetVoiceClips {
  $packs = @(Get-PetVoicePacks)
  $script:VoicePacks = $packs
  $id = [string]$script:VoicePack
  if ([string]::IsNullOrWhiteSpace($id) -and $null -ne $script:State) { $id = [string]$script:State.settings.voicePack }
  if ($id -eq 'system') {
    $script:VoicePack = 'system'
    $script:VoiceClips = @{}
    $script:VoiceClipVoice = ''
    $script:VoiceClipLabel = '系统音色（实时合成）'
    return 0
  }
  if ($packs.Count -eq 0) {
    $script:VoicePack = ''
    $script:VoiceClips = @{}
    $script:VoiceClipVoice = ''
    $script:VoiceClipLabel = ''
    return 0
  }
  $pack = $packs | Where-Object { $_.id -eq $id } | Select-Object -First 1
  if ($null -eq $pack) { $pack = $packs[0] }
  $script:VoicePack = $pack.id
  $script:VoiceClips = $pack.files
  $script:VoiceClipVoice = $pack.voice
  $script:VoiceClipLabel = $pack.label
  return $pack.files.Count
}

# 换音色包：存进 settings.voicePack，立刻切过去并报一下新名字
function Set-PetVoicePack {
  param([string]$Pack)
  $script:VoicePack = [string]$Pack
  $script:State.settings.voicePack = [string]$Pack
  Save-PetState -State $script:State -Path $script:StatePath
  Stop-PetVoice
  $script:VoiceClips = @{}
  [void](Initialize-PetVoice)
  if ($script:VoiceSource -eq 'clip') { return $script:VoiceClipLabel }
  if ($script:VoiceSource -eq 'live') { return ('系统音色 ' + $script:VoiceStatus.voice) }
  return '这个音色用不了'
}

# 本地 mp3 直接播，几毫秒就出声，不占 UI 线程也不联网
function Play-PetVoiceClip {
  param([string]$Path)
  if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) { return $false }
  try {
    if ($null -eq $script:VoicePlayer) {
      $script:VoicePlayer = New-Object System.Windows.Media.MediaPlayer
      $script:VoicePlayer.Volume = 0.85
    }
    $script:VoicePlayer.Stop()
    $script:VoicePlayer.Open((New-Object System.Uri($Path)))
    $script:VoicePlayer.Play()
    return $true
  } catch {
    return $false
  }
}

# 有烘好的配音就直接算就绪；没有才起后台线程用系统音色实时合成（返回前最多等 5 秒）
function Initialize-PetVoice {
  if ($script:VoiceReady) { return $true }
  if ($null -ne $script:VoiceWorker) { return $false }
  if ((Initialize-PetVoiceClips) -gt 0) {
    $script:VoiceReady = $true
    $script:VoiceSource = 'clip'
    return $true
  }
  try {
    $script:VoiceQueue = New-Object 'System.Collections.Concurrent.BlockingCollection[string]'
    $script:VoiceStatus = [hashtable]::Synchronized(@{
        engine = 'pending'
        voice = ''
        error = ''
        spoken = 0
        last = ''
        pitch = $script:VoicePitch
        rate = $script:VoiceRate
      })
    $script:VoiceWorker = [powershell]::Create()
    [void]$script:VoiceWorker.AddScript($script:VoiceWorkerScript).AddArgument($script:VoiceQueue).AddArgument($script:VoiceStatus)
    $script:VoiceHandle = $script:VoiceWorker.BeginInvoke()
    $deadline = (Get-Date).AddSeconds(5)
    while ($script:VoiceStatus.engine -eq 'pending' -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 40 }
    $script:VoiceReady = ($script:VoiceStatus.engine -eq 'winrt' -or $script:VoiceStatus.engine -eq 'sapi')
    if ($script:VoiceReady) { $script:VoiceSource = 'live' } else { $script:VoiceSource = 'none' }
    return $script:VoiceReady
  } catch {
    Stop-PetVoice
    return $false
  }
}

function Stop-PetVoice {
  if ($null -ne $script:VoiceQueue) {
    try { $script:VoiceQueue.CompleteAdding() } catch { }
  }
  if ($null -ne $script:VoiceWorker) {
    try { $script:VoiceWorker.Stop() } catch { }
    try { $script:VoiceWorker.Dispose() } catch { }
  }
  if ($null -ne $script:VoicePlayer) {
    try { $script:VoicePlayer.Stop(); $script:VoicePlayer.Close() } catch { }
    $script:VoicePlayer = $null
  }
  $script:VoiceQueue = $null
  $script:VoiceWorker = $null
  $script:VoiceHandle = $null
  $script:VoiceReady = $false
  $script:VoiceSource = 'none'
}

function Invoke-PetVoice {
  param([string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return }
  # 烘好的配音优先，一句一个文件，放起来最稳
  if ($script:VoiceClips.ContainsKey($Text)) {
    if (Play-PetVoiceClip $script:VoiceClips[$Text]) { return }
  }
  if (-not $script:VoiceReady -or $null -eq $script:VoiceQueue) { return }
  try {
    # 上一句还没念完就别排队了，不然撒娇会叠在一起
    if ($script:VoiceQueue.Count -gt 0) { return }
    [void]$script:VoiceQueue.TryAdd($Text)
  } catch { }
}

function Get-PetCoquetteLine {
  $lines = @($script:CoquetteLines)
  if ($lines.Count -eq 0) { return '' }
  $line = $lines[(Get-Random -Minimum 0 -Maximum $lines.Count)]
  for ($attempt = 0; $attempt -lt 6 -and $line -eq $script:VoiceLastLine; $attempt += 1) {
    $line = $lines[(Get-Random -Minimum 0 -Maximum $lines.Count)]
  }
  $script:VoiceLastLine = $line
  return $line
}

# 撒娇的小动作：歪头、甩尾巴、轻轻蹦一下（不抢爱心/摔倒那些表情）
function Start-CatCoquette {
  if (-not [string]::IsNullOrWhiteSpace($script:FaceOverride)) { return }
  if ($null -ne $script:Drag) { return }
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  Animate-Rotate $script:HeadRotate -8 8 420 -PingPong -Repeat 2
  Animate-Rotate $script:TailRotate -13 13 300 -PingPong -Repeat 3
  Animate-ShiftY 0 -3 240 -Repeat 1
  Animate-Scale 1 1.04 1 0.97 240 -PingPong -Repeat 1
}

function Show-PetCoquette {
  param([switch]$Silent)
  if (-not [string]::IsNullOrWhiteSpace($script:FaceOverride)) { return $false }
  if ($null -ne $script:Drag) { return $false }
  $line = Get-PetCoquetteLine
  if ([string]::IsNullOrWhiteSpace($line)) { return $false }
  Set-Flash $line
  Start-CatCoquette
  if (-not $Silent -and $script:State.settings.voice) { Invoke-PetVoice $line }
  return $true
}

# 不定时：每次随机 8–22 分钟后再来一次
function Schedule-PetCoquette {
  param([int]$MinSeconds = 480, [int]$MaxSeconds = 1320)
  if ($null -ne $script:VoiceTimer) { $script:VoiceTimer.Stop(); $script:VoiceTimer = $null }
  $span = [math]::Max(1, $MaxSeconds - $MinSeconds)
  $seconds = $MinSeconds + (Get-Random -Minimum 0 -Maximum $span)
  $script:VoiceTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:VoiceTimer.Interval = [TimeSpan]::FromSeconds($seconds)
  $script:VoiceTimer.Add_Tick({
    $script:VoiceTimer.Stop()
    $hour = (Get-Date).Hour
    $quiet = ($hour -lt 8) -or ($hour -ge 23)
    # 正在说话/头顶还挂着别的提示时，这一轮就算了，别把话抢掉
    if (-not $quiet -and $null -eq $script:Flash) { [void](Show-PetCoquette) }
    Schedule-PetCoquette
  })
  $script:VoiceTimer.Start()
}

# 单击稍等一下再展开面板，好让双击能识别出来
function Start-ClickTimer {
  if ($null -ne $script:ClickTimer) { $script:ClickTimer.Stop() }
  $script:ClickTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:ClickTimer.Interval = [TimeSpan]::FromMilliseconds(240)
  $script:ClickTimer.Add_Tick({
    $script:ClickTimer.Stop()
    if ($null -ne $script:Drag -or $script:PendingDouble) { return }
    Set-PanelOpen (-not $script:Open)
  })
  $script:ClickTimer.Start()
}

# ---------------------------------------------------------------- 互动场景

function New-KeyframeAnimation {
  param([array]$Points, [double]$Seconds)
  $anim = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
  foreach ($point in $Points) {
    $frame = New-Object System.Windows.Media.Animation.EasingDoubleKeyFrame
    $frame.KeyTime = [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromSeconds([double]$point[0] * $Seconds))
    $frame.Value = [double]$point[1]
    $ease = New-Object System.Windows.Media.Animation.CubicEase
    $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseInOut
    $frame.EasingFunction = $ease
    [void]$anim.KeyFrames.Add($frame)
  }
  $anim.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
  return $anim
}

function Set-CatIdle {
  # 硬回到初始姿态：所有变换归零、清掉残留动画、收起场景道具
  foreach ($transform in @($script:CatLean, $script:HeadRotate, $script:EarRotate, $script:HeldTailRotate, $script:TailRotate)) {
    $transform.BeginAnimation($script:RotateAngleProperty, $null)
    $transform.Angle = 0
  }
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.X = 0
  $script:CatShift.Y = 0
  $script:HeadShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:HeadShift.Y = 0
  $script:WashDropShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:WashDropShift.Y = 0
  $script:WashBubbleShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:WashBubbleShift.Y = 0
  $script:PlayBallShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:PlayBallShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:PlayBallShift.X = 0
  $script:PlayBallShift.Y = 0
  Set-ScaleBase
  $SittingPose.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
  $HeldPose.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
  $SittingPose.Opacity = 1
  $HeldPose.Opacity = 0
  $script:Pose = @{ lean = 0.0; shiftX = 0.0; shiftY = 0.0; tail = 0.0; head = 0.0; ears = 0.0; held = $false; gazeX = 0.0; gazeY = 0.0 }
  $script:FaceOverride = $null
  Apply-Gaze 0 0
  Update-Face
  Start-CatSway
}

function Stop-CareScene {
  if ($null -ne $script:SceneTimer) { $script:SceneTimer.Stop(); $script:SceneTimer = $null }
  $script:SceneKind = $null
  foreach ($scene in @($SceneFeed, $SceneWash, $ScenePlay)) {
    if ($null -eq $scene) { continue }
    $scene.Visibility = 'Collapsed'
    $scene.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
    $scene.Opacity = 1
  }
  $script:WashDropShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:WashDropShift.Y = 0
  $script:WashBubbleShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:WashBubbleShift.Y = 0
  $script:PlayBallShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:PlayBallShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:PlayBallShift.X = 0
  $script:PlayBallShift.Y = 0
  $script:HeadShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:HeadShift.Y = 0
  $script:FaceOverride = $null
  Update-Face
  Update-Ui
}

function Start-CareScene {
  param([string]$Kind)
  Stop-CareScene
  Stop-CatSway
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $script:HeadShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:HeadShift.Y = 0
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $null)
  $script:CatLean.Angle = 0
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.X = 0
  $script:CatShift.Y = 0
  Set-ScaleBase
  $CatPropBowl.Visibility = 'Collapsed'
  $CatPropStink.Visibility = 'Collapsed'
  $script:SceneKind = $Kind
  switch ($Kind) {
    'feed' { Start-FeedScene }
    'wash' { Start-WashScene }
    'play' { Start-PlayScene }
  }
}

# 吃饭：端上饭盆，低头一口一口吃，尾巴开心地摆
function Start-FeedScene {
  $SceneFeed.Visibility = 'Visible'
  $SceneFeed.Opacity = 0
  Animate-Opacity $SceneFeed 1 180
  $head = New-KeyframeAnimation @((0.0, 0.0), (0.32, 11.0), (0.60, 6.0), (0.88, 11.0), (1.16, 6.0), (1.44, 11.0), (1.95, 0.0)) 2.1
  $script:HeadShift.BeginAnimation($script:TranslateYProperty, $head)
  $turn = New-KeyframeAnimation @((0.0, 0.0), (0.45, -3.0), (0.90, 3.0), (1.35, -3.0), (1.95, 0.0)) 2.1
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $turn)
  Animate-Scale 1 1.05 1 0.95 280 -Hold
  Animate-Rotate $script:TailRotate -16 16 170 -PingPong -Repeat 5
  $script:SceneTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:SceneTimer.Interval = [TimeSpan]::FromMilliseconds(2500)
  $script:SceneTimer.Add_Tick({
    $script:SceneTimer.Stop()
    Animate-Opacity $SceneFeed 0 220
    $script:SceneTimer2 = New-Object System.Windows.Threading.DispatcherTimer
    $script:SceneTimer2.Interval = [TimeSpan]::FromMilliseconds(280)
    $script:SceneTimer2.Add_Tick({
      $script:SceneTimer2.Stop()
      Stop-CareScene
      Set-CatIdle
    })
    $script:SceneTimer2.Start()
  })
  $script:SceneTimer.Start()
}

# 洗澡：花洒出水、泡沫飘、猫眯眼，最后甩两下身上的水
function Start-WashScene {
  $SceneWash.Visibility = 'Visible'
  $SceneWash.Opacity = 0
  Animate-Opacity $SceneWash 1 180
  $script:FaceOverride = 'closed'
  Update-Face
  $drop = New-Object System.Windows.Media.Animation.DoubleAnimation
  $drop.From = 0
  $drop.To = 20
  $drop.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(520))
  $drop.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
  $script:WashDropShift.BeginAnimation($script:TranslateYProperty, $drop)
  $bubble = New-Object System.Windows.Media.Animation.DoubleAnimation
  $bubble.From = 0
  $bubble.To = -9
  $bubble.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(2100))
  $bubble.AutoReverse = $true
  $bubble.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
  $bubble.EasingFunction = (New-Ease 'EaseInOut')
  $script:WashBubbleShift.BeginAnimation($script:TranslateYProperty, $bubble)
  Animate-Rotate $script:CatLean -3 3 620 -PingPong -Repeat 2
  $script:SceneTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:SceneTimer.Interval = [TimeSpan]::FromMilliseconds(1800)
  $script:SceneTimer.Add_Tick({
    $script:SceneTimer.Stop()
    # 关水
    $script:WashDropShift.BeginAnimation($script:TranslateYProperty, $null)
    $script:WashDropShift.Y = 0
    Animate-Opacity $SceneWash 0 300
    # 甩水
    Animate-Rotate $script:CatLean -9 9 90 -PingPong -Repeat 4
    $script:SceneTimer2 = New-Object System.Windows.Threading.DispatcherTimer
    $script:SceneTimer2.Interval = [TimeSpan]::FromMilliseconds(540)
    $script:SceneTimer2.Add_Tick({
      $script:SceneTimer2.Stop()
      Stop-CareScene
      Set-CatIdle
    })
    $script:SceneTimer2.Start()
  })
  $script:SceneTimer.Start()
}

# 玩耍：玩具球滚来滚去，猫跟着左右扑
function Start-PlayScene {
  $ScenePlay.Visibility = 'Visible'
  $ScenePlay.Opacity = 0
  Animate-Opacity $ScenePlay 1 160
  $ballX = New-KeyframeAnimation @((0.0, 0.0), (0.95, -74.0), (1.85, -8.0), (2.55, -46.0)) 2.8
  $script:PlayBallShift.BeginAnimation($script:TranslateXProperty, $ballX)
  $ballY = New-KeyframeAnimation @((0.0, 0.0), (0.35, -5.0), (0.70, 0.0), (1.15, -4.0), (1.55, 0.0), (2.10, -3.0), (2.50, 0.0)) 2.8
  $script:PlayBallShift.BeginAnimation($script:TranslateYProperty, $ballY)
  $catX = New-KeyframeAnimation @((0.0, 0.0), (0.50, -6.0), (0.95, -11.0), (1.40, 7.0), (1.95, 10.0), (2.50, 3.0), (2.80, 0.0)) 2.8
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $catX)
  $catLean = New-KeyframeAnimation @((0.0, 0.0), (0.50, -6.0), (0.95, -10.0), (1.40, 6.0), (1.95, 9.0), (2.50, 2.0), (2.80, 0.0)) 2.8
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $catLean)
  $catY = New-KeyframeAnimation @((0.0, 0.0), (0.80, -4.0), (1.05, 0.0), (1.80, -3.0), (2.05, 0.0)) 2.8
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $catY)
  Animate-Rotate $script:TailRotate -18 18 120 -PingPong -Repeat 6
  $script:SceneTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:SceneTimer.Interval = [TimeSpan]::FromMilliseconds(2900)
  $script:SceneTimer.Add_Tick({
    $script:SceneTimer.Stop()
    Animate-Opacity $ScenePlay 0 220
    $script:SceneTimer2 = New-Object System.Windows.Threading.DispatcherTimer
    $script:SceneTimer2.Interval = [TimeSpan]::FromMilliseconds(280)
    $script:SceneTimer2.Add_Tick({
      $script:SceneTimer2.Stop()
      Stop-CareScene
      Set-CatIdle
    })
    $script:SceneTimer2.Start()
  })
  $script:SceneTimer.Start()
}

# ---------------------------------------------------------------- 小工具

$script:BrushPrimary = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1B1B21')
$script:BrushMuted = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#6B7280')
$script:BrushFaint = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#9AA3B2')
$script:BrushCard = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
$script:BrushLine = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#E3E8F0')
$script:BrushAccent = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#1B1B21')
$script:BrushWarnBg = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FEF3C7')
$script:BrushWarnFg = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#92500B')

function New-TextBlock {
  param([string]$Text, [double]$Size = 12, $Brush = $script:BrushPrimary, [string]$Weight = 'Normal', [bool]$Wrap = $false)
  $tb = New-Object System.Windows.Controls.TextBlock
  $tb.Text = $Text
  $tb.FontSize = $Size
  $tb.Foreground = $Brush
  $tb.TextWrapping = if ($Wrap) { 'Wrap' } else { 'NoWrap' }
  if ($Weight -ne 'Normal') { $tb.FontWeight = [System.Windows.FontWeights]::$Weight }
  return $tb
}

function New-Card {
  $border = New-Object System.Windows.Controls.Border
  $border.CornerRadius = [System.Windows.CornerRadius]::new(10)
  $border.Background = $script:BrushCard
  $border.BorderBrush = $script:BrushLine
  $border.BorderThickness = [System.Windows.Thickness]::new(1)
  $border.Padding = [System.Windows.Thickness]::new(9, 7, 9, 7)
  $border.Margin = [System.Windows.Thickness]::new(0, 0, 0, 8)
  return $border
}

# 每日任务 + 自己写的周 / 月目标
function New-GoalCard {
  param([array]$Daily, [array]$Periods)
  $card = New-Card
  $panel = New-Object System.Windows.Controls.StackPanel
  $title = New-TextBlock -Text '打卡任务' -Size 12 -Weight 'Bold'
  $panel.Children.Add($title) | Out-Null

  foreach ($goal in @($Daily)) {
    $row = New-Object System.Windows.Controls.StackPanel
    $row.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
    $line = New-Object System.Windows.Controls.Grid
    $line.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    $line.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
    $line.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    $label = New-TextBlock -Text $goal.title -Size 11.5 -Brush $script:BrushPrimary
    [System.Windows.Controls.Grid]::SetColumn($label, 0)
    $line.Children.Add($label) | Out-Null
    $done = [math]::Min([int]$goal.done, [int]$goal.target)
    $text = "$done/$($goal.target)"
    $brush = $script:BrushMuted
    if ($goal.awarded) {
      $text = '已完成 +' + $goal.reward
      $brush = $script:BrushFaint
    } elseif ($goal.complete) {
      $text = '达标 +' + $goal.reward
    }
    $value = New-TextBlock -Text $text -Size 10.5 -Brush $brush
    [System.Windows.Controls.Grid]::SetColumn($value, 2)
    $line.Children.Add($value) | Out-Null
    $row.Children.Add($line) | Out-Null
    $bar = New-Object System.Windows.Controls.ProgressBar
    $bar.Height = 3
    $bar.Margin = [System.Windows.Thickness]::new(0, 3, 0, 0)
    $bar.Minimum = 0
    $bar.Maximum = $goal.target
    $bar.Value = $done
    $bar.Foreground = $script:BrushAccent
    $bar.Background = $script:BrushLine
    $bar.BorderThickness = [System.Windows.Thickness]::new(0)
    $row.Children.Add($bar) | Out-Null
    $panel.Children.Add($row) | Out-Null
  }

  foreach ($period in @($Periods)) {
    $head = New-Object System.Windows.Controls.StackPanel
    $head.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0)
    $headLine = New-Object System.Windows.Controls.Grid
    $headLine.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    $headLine.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
    $headTitle = New-TextBlock -Text $period.title -Size 11.5 -Weight 'SemiBold' -Brush $script:BrushPrimary
    [System.Windows.Controls.Grid]::SetColumn($headTitle, 0)
    $headLine.Children.Add($headTitle) | Out-Null
    $headHint = New-TextBlock -Text ($period.deadline + ' · 完成一个 +' + $period.reward) -Size 10 -Brush $script:BrushFaint
    $headHint.HorizontalAlignment = 'Right'
    [System.Windows.Controls.Grid]::SetColumn($headHint, 1)
    $headLine.Children.Add($headHint) | Out-Null
    $head.Children.Add($headLine) | Out-Null
    $panel.Children.Add($head) | Out-Null

    $items = @($period.items)
    if ($items.Count -eq 0) {
      $hint = New-TextBlock -Text '还没有目标，点下面添加一条' -Size 10.5 -Brush $script:BrushFaint
      $hint.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
      $panel.Children.Add($hint) | Out-Null
    }
    foreach ($item in $items) {
      $doneItem = [bool]$item.done
      $row = New-Object System.Windows.Controls.Grid
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
      $box = New-CheckBoxVisual -Checked $doneItem
      $box.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)
      [System.Windows.Controls.Grid]::SetColumn($box, 0)
      $row.Children.Add($box) | Out-Null
      $label = New-TextBlock -Text $item.title -Size 12 -Wrap $true
      $label.VerticalAlignment = 'Center'
      if ($doneItem) { $label.Foreground = $script:BrushMuted }
      [System.Windows.Controls.Grid]::SetColumn($label, 1)
      $row.Children.Add($label) | Out-Null
      $valueText = '+' + $period.reward
      if ($doneItem) { $valueText = '已完成' }
      $value = New-TextBlock -Text $valueText -Size 10.5 -Brush $(if ($doneItem) { $script:BrushFaint } else { $script:BrushMuted })
      $value.Margin = [System.Windows.Thickness]::new($(if ($doneItem) { 3 } else { 6 }), 0, 4, 0)
      $value.VerticalAlignment = 'Center'
      $valueBox = New-Object System.Windows.Controls.StackPanel
      $valueBox.Orientation = 'Horizontal'
      if ($doneItem) {
        $miniPaw = New-PawPrint -Size 15 -Color $script:PawRed -Opacity 0.9
        $miniPaw.VerticalAlignment = 'Center'
        $valueBox.Children.Add($miniPaw) | Out-Null
      }
      $valueBox.Children.Add($value) | Out-Null
      [System.Windows.Controls.Grid]::SetColumn($valueBox, 2)
      $row.Children.Add($valueBox) | Out-Null
      $removeButton = New-TinyButton -Tag "pgoal-remove|$($period.kind)|$($item.id)" -Text '删'
      [System.Windows.Controls.Grid]::SetColumn($removeButton, 3)
      $row.Children.Add($removeButton) | Out-Null
      $tag = if ($doneItem) { "pgoal-reopen|$($period.kind)|$($item.id)" } else { "pgoal-done|$($period.kind)|$($item.id)" }
      $panel.Children.Add((New-RowButton -Tag $tag -Content $row)) | Out-Null
    }
    $addLabel = if ($period.kind -eq 'weekly') { '＋ 添加本周目标' } else { '＋ 添加本月目标' }
    $panel.Children.Add((New-RowButton -Tag "pgoal-add|$($period.kind)" -Content (New-TextBlock -Text $addLabel -Size 10.5 -Brush $script:BrushMuted))) | Out-Null
  }
  $card.Child = $panel
  return $card
}

function New-CheckBoxVisual {
  param([bool]$Checked)
  $box = New-Object System.Windows.Controls.Border
  $box.Width = 18
  $box.Height = 18
  $box.CornerRadius = [System.Windows.CornerRadius]::new(5)
  $box.VerticalAlignment = 'Center'
  $box.BorderThickness = [System.Windows.Thickness]::new(1.4)
  if ($Checked) {
    $box.Background = $script:BrushAccent
    $box.BorderBrush = $script:BrushAccent
    $check = New-Object System.Windows.Controls.TextBlock
    $check.Text = '✓'
    $check.FontSize = 11
    $check.FontWeight = [System.Windows.FontWeights]::Bold
    $check.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#FFFFFF')
    $check.HorizontalAlignment = 'Center'
    $check.VerticalAlignment = 'Center'
    $box.Child = $check
  } else {
    $box.Background = [System.Windows.Media.Brushes]::Transparent
    $box.BorderBrush = $script:BrushFaint
  }
  return $box
}

function New-RowButton {
  param([string]$Tag, $Content)
  $button = New-Object System.Windows.Controls.Button
  $button.Style = $window.FindResource('RowButton')
  $button.Tag = $Tag
  $button.Content = $Content
  $button.HorizontalContentAlignment = 'Stretch'
  return $button
}

function New-TinyButton {
  param([string]$Tag, [string]$Text, [double]$Size = 11)
  $button = New-Object System.Windows.Controls.Button
  $button.Style = $window.FindResource('TinyButton')
  $button.Tag = $Tag
  $button.Content = $Text
  $button.FontSize = $Size
  return $button
}

# 记录窗口 / 图表 / 面板里的评分卡片（用到上面的界面小工具）
. (Join-Path $PSScriptRoot 'pet-report.ps1')
# 开机登场动画（用到 report 里的截图工具）
. (Join-Path $PSScriptRoot 'pet-entrance.ps1')
# 猫爪印（盖爪特效 + 记录里的批示卡片）
. (Join-Path $PSScriptRoot 'pet-stamp.ps1')
# 对话：输入栏、气泡回复、思考云、API、工具、看屏幕
. (Join-Path $PSScriptRoot 'pet-chat.ps1')

function Set-Flash {
  param([string]$Text)
  if ([string]::IsNullOrWhiteSpace($Text)) { return }
  $script:Flash = $Text
  $BubbleText.Text = $Text
  if ($null -ne $script:FlashTimer) { $script:FlashTimer.Stop() }
  $script:FlashTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:FlashTimer.Interval = [TimeSpan]::FromSeconds(6)
  $script:FlashTimer.Add_Tick({
    $script:FlashTimer.Stop()
    $script:Flash = $null
    Update-Ui
  })
  $script:FlashTimer.Start()
}

# 升级了就当场说一声；第一次运行只把当前等级记下来（返回 'init'），不补放庆祝
function Test-PetLevelUp {
  $state = $script:State
  if ($null -eq $state -or $null -eq $state.settings) { return $false }
  $level = Get-PetLevel $state
  $seen = [int]$state.settings.levelSeen
  if ($seen -eq 0) { $state.settings.levelSeen = $level; return 'init' }
  if ($level -le $seen) {
    if ($level -lt $seen) { $state.settings.levelSeen = $level }
    return $false
  }
  $state.settings.levelSeen = $level
  return $true
}

# 每天 20:30 之后，如果今天还一条没打，只提醒一次（右键菜单可关）
function Invoke-PetNudge {
  $state = $script:State
  if ($null -eq $state -or $null -eq $state.settings) { return }
  if (-not [bool]$state.settings.nudge) { return }
  $now = Get-PetNow
  $moment = [DateTimeOffset]::FromUnixTimeMilliseconds($now).LocalDateTime
  if ($moment.Hour -lt 20 -or $moment.Hour -ge 23) { return }
  if ($moment.Hour -eq 20 -and $moment.Minute -lt 30) { return }
  $todayKey = $moment.ToString('yyyy-MM-dd')
  if ([string]$state.settings.nudgeDay -eq $todayKey) { return }
  if ((Get-PetTodayRecordCount $state $now) -gt 0) { return }
  $progress = Get-PetTodayProgress $state $now
  if ($progress.total -le 0) { return }
  $state.settings.nudgeDay = $todayKey
  Save-PetState -State $state -Path $script:StatePath
  if ($progress.done -gt 0) {
    Set-Flash "今天还差 $($progress.total - $progress.done) 条，睡前补上也行"
  } else {
    Set-Flash '今天还一条没打，先勾一条，就一条'
  }
  Start-CatNod
}

# ---------------------------------------------------------------- 刷新

function Update-Ui {
  $state = $script:State
  $now = Get-PetNow
  $care = Get-PetCare $state $now
  $progress = Get-PetTodayProgress $state $now
  $activeTasks = @(Get-PetActiveTasks $state $now)
  $summary = Get-PetWeekSummary $state $now
  $todayKey = Get-PetDateKey $now
  $todayPoints = Get-PetDayPoints $state $todayKey

  $NameText.Text = $state.cat.name
  $LevelText.Text = 'Lv.' + (Get-PetLevel $state) + ' ' + (Get-PetLevelTitle $state)
  $PointsText.Text = [string]$state.cat.points
  $ProgressText.Text = "今日 $($progress.done)/$($progress.total)"
  $TodayBar.Value = if ($progress.total -gt 0) { [math]::Round(($progress.done / $progress.total) * 100) } else { 0 }
  $MetaText.Text = "今日 $($progress.done)/$($progress.total) · $($state.cat.points) 积分"

  if ($care.smelly) {
    $MoodText.Text = '臭烘烘'
    $MoodChip.Background = $script:BrushWarnBg
    $MoodText.Foreground = $script:BrushWarnFg
  } elseif ($care.hungry) {
    $MoodText.Text = '饥肠辘辘'
    $MoodChip.Background = $script:BrushWarnBg
    $MoodText.Foreground = $script:BrushWarnFg
  } else {
    $MoodText.Text = '安安静静'
    $MoodChip.Background = $script:BrushCard
    $MoodText.Foreground = $script:BrushMuted
  }

  $FeedButton.Content = "喂食 $($script:PetPoints.feed)"
  $WashButton.Content = "洗漱 $($script:PetPoints.wash)"
  $PlayButton.Content = "玩耍 $($script:PetPoints.play)"
  # 积分不够也能照顾：按钮不再变灰，照顾不该被打卡绑架
  $FeedButton.IsEnabled = $true
  $WashButton.IsEnabled = $true
  $PlayButton.IsEnabled = $true

  if ($state.cat.lastFedAt -gt 0) {
    $CareNote.Text = '上次喂食：' + (Format-PetDuration ($now - $state.cat.lastFedAt)) + '前'
  } else {
    $CareNote.Text = '还没有喂过它'
  }
  if ($state.cat.points -lt $script:PetPoints.wash) {
    $CareNote.Text = $CareNote.Text + ' · 积分不够也能照顾，先欠着'
  }

  $baseLine = Get-PetLine $state $care $now
  $SayText.Text = $baseLine
  if ($null -ne $script:ChatBubble) {
    $SayText.Text = $script:ChatBubble
    $BubbleText.Text = $script:ChatBubble
  } elseif ($null -ne $script:Flash) {
    $BubbleText.Text = $script:Flash
  } else {
    $BubbleText.Text = $baseLine
  }
  $FootText.Text = '连续打卡 ' + (Get-PetStreak $state $now) + " 天 · 今日 +$todayPoints"

  $happy = $care.mood -eq 'happy'
  $PanelEyesOpen.Visibility = if ($happy) { 'Collapsed' } else { 'Visible' }
  $PanelEyesHappy.Visibility = if ($happy) { 'Visible' } else { 'Collapsed' }
  Update-Face
  $CatPropBowl.Visibility = if ($care.mood -eq 'hungry') { 'Visible' } else { 'Collapsed' }
  $CatPropStink.Visibility = if ($care.mood -eq 'smelly') { 'Visible' } else { 'Collapsed' }
  $CatPropHeart.Visibility = if ($care.mood -eq 'happy') { 'Visible' } else { 'Collapsed' }

  $BodyPanel.Children.Clear()
  $today = if ($state.checkins.ContainsKey($todayKey)) { $state.checkins[$todayKey] } else { @{} }

  # 今日评分（实时算）+ 昨天的最终分
  $todayScore = Get-PetDayScore $state $todayKey
  $yesterdayKey = [DateTimeOffset]::FromUnixTimeMilliseconds($now).LocalDateTime.Date.AddDays(-1).ToString('yyyy-MM-dd')
  $yesterdayScore = $null
  if ($state.scores.ContainsKey($yesterdayKey)) { $yesterdayScore = $state.scores[$yesterdayKey] }
  $BodyPanel.Children.Add((New-ScoreCard -Score $todayScore -Yesterday $yesterdayScore)) | Out-Null
  $weekReport = Get-PetReport $state 'week' $now 0
  $BodyPanel.Children.Add((New-WeekSparkCard -Report $weekReport)) | Out-Null

  # 最新一篇日记（23 点后写好的今天日记，或昨天补写的）
  $diaryEntry = Get-PetLatestDiary $state
  if ($null -ne $diaryEntry) {
    $diaryCard = New-Card
    $diaryPanel = New-Object System.Windows.Controls.StackPanel
    $diaryTitle = New-TextBlock -Text '小黑的日记' -Size 12 -Weight 'Bold'
    $diaryPanel.Children.Add($diaryTitle) | Out-Null
    $diaryText = New-TextBlock -Text $diaryEntry.text -Size 11.5 -Brush $script:BrushMuted -Wrap $true
    $diaryText.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
    $diaryText.LineHeight = 17
    $diaryPanel.Children.Add($diaryText) | Out-Null
    $diaryCard.Child = $diaryPanel
    $BodyPanel.Children.Add($diaryCard) | Out-Null
  }

  # 每日任务 + 本周 / 本月目标
  $BodyPanel.Children.Add((New-GoalCard -Daily @(Get-PetPeriodGoals $state $now) -Periods @(
    (Get-PetPeriodGoalView $state 'weekly' $now),
    (Get-PetPeriodGoalView $state 'monthly' $now)
  ))) | Out-Null

  if (@($state.sections).Count -eq 0) {
    $empty = New-TextBlock -Text '还没有打卡科目。点下面的「＋ 科目」开始。' -Size 12 -Brush $script:BrushMuted -Wrap $true
    $empty.Margin = [System.Windows.Thickness]::new(2, 6, 2, 10)
    $BodyPanel.Children.Add($empty) | Out-Null
  }

  foreach ($section in @($state.sections)) {
    $card = New-Card
    $cardPanel = New-Object System.Windows.Controls.StackPanel

    $head = New-Object System.Windows.Controls.Grid
    $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
    $head.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
    $title = New-TextBlock -Text $section.title -Size 13 -Weight 'Bold'
    [System.Windows.Controls.Grid]::SetColumn($title, 0)
    $head.Children.Add($title) | Out-Null
    $count = 0
    foreach ($item in @($section.items)) { if ($today.ContainsKey($item.id)) { $count += 1 } }
    $countText = New-TextBlock -Text "$count/$(@($section.items).Count)" -Size 10.5 -Brush $script:BrushFaint
    $countText.Margin = [System.Windows.Thickness]::new(7, 0, 0, 0)
    [System.Windows.Controls.Grid]::SetColumn($countText, 1)
    $head.Children.Add($countText) | Out-Null
    $actions = New-Object System.Windows.Controls.StackPanel
    $actions.Orientation = 'Horizontal'
    $actions.HorizontalAlignment = 'Right'
    $actions.Children.Add((New-TinyButton -Tag "sec-add-item|$($section.id)" -Text '＋')) | Out-Null
    $actions.Children.Add((New-TinyButton -Tag "sec-rename|$($section.id)" -Text '改')) | Out-Null
    $actions.Children.Add((New-TinyButton -Tag "sec-remove|$($section.id)" -Text '删')) | Out-Null
    [System.Windows.Controls.Grid]::SetColumn($actions, 3)
    $head.Children.Add($actions) | Out-Null
    $cardPanel.Children.Add($head) | Out-Null

    if (@($section.items).Count -eq 0) {
      $hint = New-TextBlock -Text '这个科目还没有条目' -Size 11 -Brush $script:BrushFaint
      $hint.Margin = [System.Windows.Thickness]::new(0, 4, 0, 0)
      $cardPanel.Children.Add($hint) | Out-Null
    }

    foreach ($item in @($section.items)) {
      $checked = $today.ContainsKey($item.id)
      $label = New-TextBlock -Text $item.title -Size 12.5 -Brush $(if ($checked) { $script:BrushMuted } else { $script:BrushPrimary }) -Wrap $true
      $label.VerticalAlignment = 'Center'
      $row = New-Object System.Windows.Controls.Grid
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = '*' }))
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
      $row.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition -Property @{ Width = 'Auto' }))
      $box = New-CheckBoxVisual -Checked $checked
      $box.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0)
      [System.Windows.Controls.Grid]::SetColumn($box, 0)
      $row.Children.Add($box) | Out-Null
      [System.Windows.Controls.Grid]::SetColumn($label, 1)
      $row.Children.Add($label) | Out-Null
      if ($checked) {
        $plus = New-TextBlock -Text "+$($script:PetPoints.checkin)" -Size 10.5 -Brush $script:BrushMuted
        $plus.Margin = [System.Windows.Thickness]::new(6, 0, 4, 0)
        [System.Windows.Controls.Grid]::SetColumn($plus, 2)
        $row.Children.Add($plus) | Out-Null
      }
      $itemActions = New-Object System.Windows.Controls.StackPanel
      $itemActions.Orientation = 'Horizontal'
      $itemActions.Children.Add((New-TinyButton -Tag "item-rename|$($section.id)|$($item.id)" -Text '改')) | Out-Null
      $itemActions.Children.Add((New-TinyButton -Tag "item-remove|$($section.id)|$($item.id)" -Text '删')) | Out-Null
      [System.Windows.Controls.Grid]::SetColumn($itemActions, 3)
      $row.Children.Add($itemActions) | Out-Null
      $tag = if ($checked) { "undo|$($section.id)|$($item.id)" } else { "checkin|$($section.id)|$($item.id)" }
      $cardPanel.Children.Add((New-RowButton -Tag $tag -Content $row)) | Out-Null
    }

    $card.Child = $cardPanel
    $BodyPanel.Children.Add($card) | Out-Null
  }

  if ($activeTasks.Count -gt 0) {
    $label = New-TextBlock -Text '临时任务' -Size 11.5 -Brush $script:BrushMuted -Weight 'SemiBold'
    $label.Margin = [System.Windows.Thickness]::new(2, 2, 0, 4)
    $BodyPanel.Children.Add($label) | Out-Null
    foreach ($task in $activeTasks) {
      $card = New-Card
      $cardPanel = New-Object System.Windows.Controls.StackPanel
      $title = New-TextBlock -Text (Get-PetTaskTitle $task) -Size 12.5 -Wrap $true
      $cardPanel.Children.Add($title) | Out-Null
      $meta = New-TextBlock -Text ("剩余 " + (Format-PetDuration ($task.expiresAt - $now)) + " · 额外 +$($task.bonus) 积分") -Size 10.5 -Brush $script:BrushMuted
      $meta.Margin = [System.Windows.Thickness]::new(0, 3, 0, 6)
      $cardPanel.Children.Add($meta) | Out-Null
      $buttons = New-Object System.Windows.Controls.StackPanel
      $buttons.Orientation = 'Horizontal'
      $doneButton = New-Object System.Windows.Controls.Button
      $doneButton.Style = $window.FindResource('DarkButton')
      $doneButton.Content = '完成'
      $doneButton.FontSize = 11
      $doneButton.Padding = [System.Windows.Thickness]::new(12, 4, 12, 4)
      $doneButton.Tag = "task-done|$($task.id)"
      $doneButton.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
      $buttons.Children.Add($doneButton) | Out-Null
      $dropButton = New-Object System.Windows.Controls.Button
      $dropButton.Style = $window.FindResource('GhostButton')
      $dropButton.Content = '放弃'
      $dropButton.FontSize = 11
      $dropButton.Padding = [System.Windows.Thickness]::new(12, 4, 12, 4)
      $dropButton.Tag = "task-drop|$($task.id)"
      $buttons.Children.Add($dropButton) | Out-Null
      $cardPanel.Children.Add($buttons) | Out-Null
      $card.Child = $cardPanel
      $BodyPanel.Children.Add($card) | Out-Null
    }
  }

  $weekText = "本周：打卡 $($summary.total) 条 · 坚持 $($summary.activeDays) 天 · 完成任务 $($summary.tasksDone) 个 · +$($summary.points) 积分"
  $week = New-TextBlock -Text $weekText -Size 10.5 -Brush $script:BrushMuted -Wrap $true
  $week.Margin = [System.Windows.Thickness]::new(2, 2, 2, 6)
  $BodyPanel.Children.Add($week) | Out-Null
  $comment = '这周有点冷清，小猫有点想你。'
  if ($summary.total -ge 10) { $comment = '这一周很棒，小猫都胖了一点点。' }
  elseif ($summary.total -ge 3) { $comment = '还不错，明天要不要再多打一条？' }
  $commentText = New-TextBlock -Text $comment -Size 10.5 -Brush $script:BrushFaint -Wrap $true
  $commentText.Margin = [System.Windows.Thickness]::new(2, 0, 2, 4)
  $BodyPanel.Children.Add($commentText) | Out-Null
}

# ---------------------------------------------------------------- 窗口位置

# ---------------------------------------------------------------- 贴边探头
# 窗口贴着屏幕边放，小猫往屏幕外"挪"半个身子，由窗口边界裁掉露在外面的部分，
# 看起来就是从屏幕边上探头：下边缘往上探、上边缘倒挂掉出来、左右边缘侧头看。

function Get-DockPose {
  param([string]$Edge)
  switch ($Edge) {
    'bottom' { return @{ x = 0.0; y = 40.0; angle = 0.0 } }
    'top' { return @{ x = 0.0; y = -90.0; angle = 180.0 } }
    'left' { return @{ x = -120.0; y = 0.0; angle = 12.0 } }
    'right' { return @{ x = 48.0; y = 0.0; angle = -12.0 } }
  }
  return @{ x = 0.0; y = 0.0; angle = 0.0 }
}

function Set-DockTransform {
  param([double]$X, [double]$Y, [switch]$Instant, [switch]$Bounce)
  $script:DockShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:DockShift.BeginAnimation($script:TranslateYProperty, $null)
  if ($Instant) {
    $script:DockShift.X = $X
    $script:DockShift.Y = $Y
    $script:DockX = $X
    $script:DockY = $Y
    return
  }
  $fromX = $script:DockX
  $fromY = $script:DockY
  # 先写基线再动画：动画停下时正好停在目标位置
  $script:DockShift.X = $X
  $script:DockShift.Y = $Y
  $script:DockX = $X
  $script:DockY = $Y
  if ($Bounce) {
    $animX = New-KeyframeAnimation @((0.0, $fromX), (1.0, $X)) 0.6
    $animY = New-KeyframeAnimation @((0.0, $fromY), (0.62, $Y), (0.82, $Y - 9.0), (1.0, $Y)) 0.9
  } else {
    $animX = New-KeyframeAnimation @((0.0, $fromX), (1.0, $X)) 0.55
    $animY = New-KeyframeAnimation @((0.0, $fromY), (1.0, $Y)) 0.55
  }
  $script:DockShift.BeginAnimation($script:TranslateXProperty, $animX)
  $script:DockShift.BeginAnimation($script:TranslateYProperty, $animY)
}

function Apply-DockVisual {
  param([switch]$Instant, [switch]$Bounce)
  $pose = Get-DockPose $script:Dock
  $script:DockRotate.Angle = $pose.angle
  Set-DockTransform -X $pose.x -Y $pose.y -Instant:$Instant -Bounce:$Bounce
  if ($script:Dock -eq '') {
    $MetaText.Visibility = 'Visible'
    if ($null -ne $script:BubbleShift) { $script:BubbleShift.Y = 0 }
  } else {
    $MetaText.Visibility = 'Collapsed'
    if ($null -eq $script:BubbleShift) {
      $script:BubbleShift = New-Object System.Windows.Media.TranslateTransform
      $Bubble.RenderTransform = $script:BubbleShift
    }
    # 倒挂在上面时，气泡放到脑袋下面，不然会被窗口顶边切掉
    if ($script:Dock -eq 'top') { $script:BubbleShift.Y = 80 } else { $script:BubbleShift.Y = 0 }
  }
}

function Set-PetDock {
  param([string]$Edge, [switch]$Instant)
  if (@('top', 'bottom', 'left', 'right') -notcontains $Edge) { return }
  if ($script:Open) { return }
  Stop-PeekWave
  $script:Dock = $Edge
  $script:State.ui.dock = $Edge
  Update-WindowLayout
  $pose = Get-DockPose $Edge
  # 先藏到更外面一点，再滑进来——看起来才像"探出头"
  if (-not $Instant) {
    switch ($Edge) {
      'bottom' { Set-DockTransform -X 0 -Y ($pose.y + 28) -Instant }
      'top' { Set-DockTransform -X 0 -Y ($pose.y - 42) -Instant }
      'left' { Set-DockTransform -X ($pose.x - 36) -Y 0 -Instant }
      'right' { Set-DockTransform -X ($pose.x + 30) -Y 0 -Instant }
    }
  }
  Apply-DockVisual -Instant:$Instant -Bounce:($Edge -eq 'top' -and -not $Instant)
  Save-UiPosition
  Start-PeekWave
}

function Clear-PetDock {
  param([switch]$Instant, [switch]$NoSave, [switch]$NoLayout)
  if ($script:Dock -eq '') { return }
  Stop-PeekWave
  $script:Dock = ''
  $script:State.ui.dock = ''
  $script:DockRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:DockRotate.Angle = 0
  Set-DockTransform -X 0 -Y 0 -Instant:$Instant
  $MetaText.Visibility = 'Visible'
  if ($null -ne $script:BubbleShift) { $script:BubbleShift.Y = 0 }
  if (-not $NoSave) { Save-UiPosition }
  if (-not $NoLayout) { Update-WindowLayout }
}

# 松手后看窗口是不是贴着某条边，贴上了就探头
function Update-PetDockFromEdge {
  if ($script:Open) { return }
  $work = [System.Windows.SystemParameters]::WorkArea
  $left = $window.Left
  $top = $window.Top
  $gaps = @{
    left   = $left - $work.Left
    right  = $work.Right - ($left + $window.Width)
    top    = $top - $work.Top
    bottom = $work.Bottom - ($top + $window.Height)
  }
  $best = ''
  $bestGap = 16.0
  foreach ($edge in @('left', 'right', 'top', 'bottom')) {
    if ($gaps[$edge] -le $bestGap) { $best = $edge; $bestGap = $gaps[$edge] }
  }
  if ($best -ne '') { Set-PetDock $best }
  elseif ($script:Dock -ne '') { Clear-PetDock }
}

function Invoke-PeekWave {
  if ($script:Dock -eq '') { return }
  $pose = Get-DockPose $script:Dock
  $amount = 14.0
  $toX = $pose.x
  $toY = $pose.y
  if ($script:Dock -eq 'bottom') { $toY = $pose.y - $amount }
  elseif ($script:Dock -eq 'top') { $toY = $pose.y + $amount }
  elseif ($script:Dock -eq 'left') { $toX = $pose.x + $amount }
  else { $toX = $pose.x - $amount }
  $animX = New-KeyframeAnimation @((0.0, $pose.x), (0.42, $toX), (0.72, $toX), (1.0, $pose.x)) 2.6
  $animY = New-KeyframeAnimation @((0.0, $pose.y), (0.42, $toY), (0.72, $toY), (1.0, $pose.y)) 2.6
  $script:DockShift.BeginAnimation($script:TranslateXProperty, $animX)
  $script:DockShift.BeginAnimation($script:TranslateYProperty, $animY)
}

function Stop-PeekWave {
  if ($null -ne $script:PeekTimer) { $script:PeekTimer.Stop(); $script:PeekTimer = $null }
}

function Start-PeekWave {
  Stop-PeekWave
  if ($script:Dock -eq '') { return }
  $script:PeekTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:PeekTimer.Interval = [TimeSpan]::FromSeconds((Get-Random -Minimum 6 -Maximum 12))
  $script:PeekTimer.Add_Tick({
    $script:PeekTimer.Stop()
    if ($script:Dock -ne '') {
      Invoke-PeekWave
      Start-PeekWave
    }
  })
  $script:PeekTimer.Start()
}

function Update-WindowLayout {
  $work = [System.Windows.SystemParameters]::WorkArea
  $catW = $script:CatWindowWidth
  $catH = $script:CatWindowHeight
  $chatH = [double]$script:ChatBarAreaHeight
  $docked = ($script:Dock -ne '' -and -not $script:Open)
  if ($null -ne $script:ChatBar) {
    if ($docked) { $script:ChatBar.Visibility = 'Collapsed' } else { $script:ChatBar.Visibility = 'Visible' }
  }
  # 贴边探头时窗口就贴在边上，小猫靠自己的偏移藏在屏幕外；这时输入栏先收起来
  if ($docked) {
    $left = $window.Left
    $top = $window.Top
    if ($null -ne $script:State.ui.left) { $left = [double]$script:State.ui.left }
    if ($null -ne $script:State.ui.top) { $top = [double]$script:State.ui.top }
    switch ($script:Dock) {
      'left' { $left = $work.Left }
      'right' { $left = $work.Right - $catW }
      'top' { $top = $work.Top }
      'bottom' { $top = $work.Bottom - $catH }
    }
    $left = [math]::Max($work.Left, [math]::Min($left, $work.Right - $catW))
    $top = [math]::Max($work.Top, [math]::Min($top, $work.Bottom - $catH))
    $window.Width = $catW
    $window.Height = $catH
    $window.Left = $left
    $window.Top = $top
    return
  }
  # state.ui 记的是收起面板时小猫那一格（不含下方输入栏）的左上角
  $stateLeft = $work.Right - 20 - $catW
  $stateTop = $work.Bottom - 20 - $catH - $chatH
  if ($null -ne $script:State.ui.left -and $null -ne $script:State.ui.top) {
    $stateLeft = [double]$script:State.ui.left
    $stateTop = [double]$script:State.ui.top
  }
  if ($script:Open) {
    $width = [math]::Min($script:PanelWindowWidth, $work.Width - 24)
    $height = [math]::Min($script:PanelWindowHeight, $work.Height - 24)
    # 面板从猫的右下角往左上长，猫和输入栏留在原地
    $left = $stateLeft + $catW - $width
    $top = $stateTop + $catH + $chatH - $height
  } else {
    $width = $catW
    $height = $catH + $chatH
    $left = $stateLeft
    $top = $stateTop
  }
  $left = [math]::Max($work.Left, [math]::Min($left, $work.Right - $width - 4))
  $top = [math]::Max($work.Top, [math]::Min($top, $work.Bottom - $height - 4))
  $window.Width = $width
  $window.Height = $height
  $window.Left = $left
  $window.Top = $top
}

function Save-UiPosition {
  if ($script:Open) {
    $script:State.ui.left = [int]($window.Left + $window.Width - $script:CatWindowWidth)
    $script:State.ui.top = [int]($window.Top + $window.Height - $script:ChatBarAreaHeight - $script:CatWindowHeight)
  } else {
    $script:State.ui.left = [int]$window.Left
    $script:State.ui.top = [int]$window.Top
  }
  Save-PetState -State $script:State -Path $script:StatePath
}

function Set-PanelOpen {
  param([bool]$Open)
  if ($Open -and $script:Dock -ne '') { Clear-PetDock -Instant -NoSave }
  $script:Open = $Open
  if ($Open) {
    $Panel.Visibility = 'Visible'
  } else {
    $Panel.Visibility = 'Collapsed'
  }
  Update-WindowLayout
  if ($Open) { Update-Ui }
}

# ---------------------------------------------------------------- 输入对话框

function Show-PetInput {
  param([string]$Title, [string]$Default = '')
  $dialog = New-Object System.Windows.Window
  $dialog.Title = $Title
  $dialog.Width = 320
  $dialog.Height = 150
  $dialog.WindowStyle = 'ToolWindow'
  $dialog.ResizeMode = 'NoResize'
  $dialog.Topmost = $true
  $dialog.Owner = $window
  $dialog.WindowStartupLocation = 'CenterOwner'
  $dialog.Background = [System.Windows.Media.BrushConverter]::new().ConvertFromString('#F7F8FB')
  $dialog.FontFamily = $window.FontFamily
  $grid = New-Object System.Windows.Controls.Grid
  $grid.Margin = [System.Windows.Thickness]::new(14)
  $grid.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
  $grid.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = 'Auto' }))
  $grid.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition -Property @{ Height = '*' }))
  $label = New-TextBlock -Text $Title -Size 12 -Brush $script:BrushPrimary
  $label.Margin = [System.Windows.Thickness]::new(0, 0, 0, 6)
  [System.Windows.Controls.Grid]::SetRow($label, 0)
  $grid.Children.Add($label) | Out-Null
  $box = New-Object System.Windows.Controls.TextBox
  $box.Text = $Default
  $box.FontSize = 13
  $box.Padding = [System.Windows.Thickness]::new(6, 5, 6, 5)
  [System.Windows.Controls.Grid]::SetRow($box, 1)
  $grid.Children.Add($box) | Out-Null
  $buttons = New-Object System.Windows.Controls.StackPanel
  $buttons.Orientation = 'Horizontal'
  $buttons.HorizontalAlignment = 'Right'
  $buttons.VerticalAlignment = 'Bottom'
  $ok = New-Object System.Windows.Controls.Button
  $ok.Style = $window.FindResource('DarkButton')
  $ok.Content = '确定'
  $ok.MinWidth = 64
  $ok.Margin = [System.Windows.Thickness]::new(0, 0, 6, 0)
  $cancel = New-Object System.Windows.Controls.Button
  $cancel.Style = $window.FindResource('GhostButton')
  $cancel.Content = '取消'
  $cancel.MinWidth = 64
  $buttons.Children.Add($ok) | Out-Null
  $buttons.Children.Add($cancel) | Out-Null
  [System.Windows.Controls.Grid]::SetRow($buttons, 2)
  $grid.Children.Add($buttons) | Out-Null
  $dialog.Content = $grid
  $script:DialogResult = $null
  $ok.Add_Click({ $script:DialogResult = $box.Text; $dialog.Close() })
  $cancel.Add_Click({ $script:DialogResult = $null; $dialog.Close() })
  $box.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq 'Return') { $script:DialogResult = $box.Text; $dialog.Close() }
    elseif ($e.Key -eq 'Escape') { $script:DialogResult = $null; $dialog.Close() }
  })
  $box.Add_Loaded({ $box.Focus(); $box.SelectAll() | Out-Null })
  [void]$dialog.ShowDialog()
  return $script:DialogResult
}

# ---------------------------------------------------------------- 动作分发

function Invoke-Refresh {
  Save-PetState -State $script:State -Path $script:StatePath
  Update-Ui
}

function Invoke-TagAction {
  param([string]$Tag)
  if ([string]::IsNullOrWhiteSpace($Tag)) { return }
  $parts = $Tag -split '\|'
  $kind = $parts[0]
  $result = $null
  $celebrate = $false
  $pawEarned = $false
  switch ($kind) {
    'checkin' { $result = Do-CheckIn $script:State $parts[1] $parts[2]; $celebrate = $result.Ok }
    'undo' { $result = Do-UndoCheckIn $script:State $parts[1] $parts[2] }
    'task-done' { $result = Do-CompleteTask $script:State $parts[1]; $celebrate = $result.Ok }
    'task-drop' { $result = Do-DropTask $script:State $parts[1] }
    'sec-add-item' {
      $name = Show-PetInput -Title '新的打卡内容'
      if (-not [string]::IsNullOrWhiteSpace($name)) { $result = Do-AddItem $script:State $parts[1] $name }
    }
    'sec-rename' {
      $section = Find-PetSection $script:State $parts[1]
      if ($null -ne $section) {
        $name = Show-PetInput -Title '重命名科目' -Default $section.title
        if (-not [string]::IsNullOrWhiteSpace($name)) { $result = Do-RenameSection $script:State $parts[1] $name }
      }
    }
    'sec-remove' { $result = Do-RemoveSection $script:State $parts[1] }
    'item-rename' {
      $section = Find-PetSection $script:State $parts[1]
      $item = Find-PetItem $section $parts[2]
      if ($null -ne $item) {
        $name = Show-PetInput -Title '重命名条目' -Default $item.title
        if (-not [string]::IsNullOrWhiteSpace($name)) { $result = Do-RenameItem $script:State $parts[1] $parts[2] $name }
      }
    }
    'item-remove' { $result = Do-RemoveItem $script:State $parts[1] $parts[2] }
    'pgoal-add' {
      $kind = $parts[1]
      $dialogTitle = if ($kind -eq 'weekly') { '新的本周目标' } else { '新的本月目标' }
      $name = Show-PetInput -Title $dialogTitle
      if (-not [string]::IsNullOrWhiteSpace($name)) { $result = Add-PetPeriodGoalItem $script:State $kind $name }
    }
    'pgoal-done' {
      $result = Complete-PetPeriodGoalItem $script:State $parts[1] $parts[2]
      if ($result.Ok) {
        $celebrate = $true
        if ($parts[1] -eq 'weekly') { $pawEarned = $true }
      }
    }
    'pgoal-reopen' { $result = Reopen-PetPeriodGoalItem $script:State $parts[1] $parts[2] }
    'pgoal-remove' { $result = Remove-PetPeriodGoalItem $script:State $parts[1] $parts[2] }
    'records' { Show-RecordsWindow -Tab 'week'; return }
  }
  if ($null -ne $result) {
    $goalHits = @()
    if ($result.Ok -and $kind -eq 'checkin') {
      $goalHits = @(Update-PetGoals $script:State)
    }
    Invoke-Refresh
    $message = $result.Text
    if ($goalHits.Count -gt 0) {
      $gained = ($goalHits | ForEach-Object { $_.title + ' +' + $_.reward }) -join '，'
      $message = $message + ' · ' + $gained + ' 积分'
      $celebrate = $true
    }
    Set-Flash $message
    if ($celebrate) { Start-CatHappy }
    if ($pawEarned) {
      $pawCount = Get-PetWeekPawCount $script:State (Get-PetPeriodKey 'weekly' (Get-PetNow))
      Set-Flash ($message + ' · 收获 1 个猫爪印（本周 ' + $pawCount + ' 个）')
      [void](Start-PawStamp)
    }
  }
}

$BodyHost.AddHandler([System.Windows.Controls.Button]::ClickEvent, [System.Windows.RoutedEventHandler]{
  param($s, $e)
  $source = $e.OriginalSource
  while ($null -ne $source -and -not ($source -is [System.Windows.Controls.Button])) {
    if ($source -is [System.Windows.DependencyObject]) {
      $source = [System.Windows.Media.VisualTreeHelper]::GetParent($source)
    } else {
      $source = $null
    }
  }
  if ($null -ne $source) { Invoke-TagAction ([string]$source.Tag) }
})

# ---------------------------------------------------------------- 事件

Initialize-PetChat

$RenameButton.Add_Click({
  $name = Show-PetInput -Title "给小猫取名（$($script:PetPoints.name) 积分）" -Default $script:State.cat.name
  if ([string]::IsNullOrWhiteSpace($name)) { return }
  $result = Do-Rename $script:State $name
  Invoke-Refresh
  Set-Flash $result.Text
})

$CollapseButton.Add_Click({ Set-PanelOpen $false })
$RefreshButton.Add_Click({ Invoke-Refresh })
$RecordsButton.Add_Click({ Show-RecordsWindow -Tab 'week' })
$AddSectionButton.Add_Click({
  $name = Show-PetInput -Title '新的打卡科目'
  if ([string]::IsNullOrWhiteSpace($name)) { return }
  $result = Do-AddSection $script:State $name
  Invoke-Refresh
  Set-Flash $result.Text
})

$FeedButton.Add_Click({
  $r = Do-Care $script:State 'feed'
  Invoke-Refresh
  Set-Flash $r.Text
  if ($r.Ok) { Start-CareScene 'feed' }
})
$WashButton.Add_Click({
  $r = Do-Care $script:State 'wash'
  Invoke-Refresh
  Set-Flash $r.Text
  if ($r.Ok) { Start-CareScene 'wash' }
})
$PlayButton.Add_Click({
  $r = Do-Care $script:State 'play'
  Invoke-Refresh
  Set-Flash $r.Text
  if ($r.Ok) { Start-CareScene 'play' }
})

# 拖动：自己跟手移动窗口，边拖边做动作
$CatArea.Add_MouseLeftButtonDown({
  param($s, $e)
  if ($e.ChangedButton -ne 'Left') { return }
  # 双击：被压扁（同时取消待处理的单击展开）
  if ($e.ClickCount -ge 2) {
    $script:PendingDouble = $true
    if ($null -ne $script:ClickTimer) { $script:ClickTimer.Stop() }
    $script:Drag = $null
    [void]$CatArea.ReleaseMouseCapture()
    Start-CatSquash
    $e.Handled = $true
    return
  }
  # 从贴边状态被抓住时，先把小猫放回窗口里再拖
  if ($script:Dock -ne '') { Clear-PetDock -Instant -NoSave -NoLayout }
  $source = [System.Windows.PresentationSource]::FromVisual($window)
  $scaleX = 1.0
  $scaleY = 1.0
  if ($null -ne $source -and $null -ne $source.CompositionTarget) {
    $matrix = $source.CompositionTarget.TransformToDevice
    if ($matrix.M11 -gt 0) { $scaleX = $matrix.M11 }
    if ($matrix.M22 -gt 0) { $scaleY = $matrix.M22 }
  }
  $cursor = [System.Windows.Forms.Cursor]::Position
  $script:Drag = @{
    cursorX = $cursor.X
    cursorY = $cursor.Y
    left = $window.Left
    top = $window.Top
    scaleX = $scaleX
    scaleY = $scaleY
    moved = $false
    lifted = $false
    lastX = 0.0
    lastY = 0.0
  }
  Stop-CatSway
  Stop-CareScene
  $script:HeadRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeadRotate.Angle = 0
  $script:EarRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:EarRotate.Angle = 0
  $script:CatLean.BeginAnimation($script:RotateAngleProperty, $null)
  $script:CatShift.BeginAnimation($script:TranslateYProperty, $null)
  $script:CatShift.BeginAnimation($script:TranslateXProperty, $null)
  $script:CatShift.X = 0
  $script:CatShift.Y = 0
  Set-ScaleBase
  $SittingPose.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
  $HeldPose.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
  $SittingPose.Opacity = 1
  $HeldPose.Opacity = 0
  $script:HeldTailRotate.BeginAnimation($script:RotateAngleProperty, $null)
  $script:HeldTailRotate.Angle = 0
  $script:Pose = @{ lean = 0.0; shiftX = 0.0; shiftY = 0.0; tail = 0.0; head = 0.0; ears = 0.0; held = $false; gazeX = 0.0; gazeY = 0.0 }
  Apply-Gaze 0 0
  [void]$CatArea.CaptureMouse()
  $e.Handled = $true
})

$CatArea.Add_MouseMove({
  param($s, $e)
  if ($null -eq $script:Drag) { return }
  $cursor = [System.Windows.Forms.Cursor]::Position
  $dx = ($cursor.X - $script:Drag.cursorX) / $script:Drag.scaleX
  $dy = ($cursor.Y - $script:Drag.cursorY) / $script:Drag.scaleY
  if (-not $script:Drag.moved -and ([math]::Abs($dx) + [math]::Abs($dy)) -lt 4) { return }
  $script:Drag.moved = $true
  $work = [System.Windows.SystemParameters]::WorkArea
  $minLeft = $work.Left - $window.Width + 70
  $maxLeft = $work.Right - 70
  $minTop = $work.Top - 30
  $maxTop = $work.Bottom - 60
  $window.Left = [math]::Max($minLeft, [math]::Min($script:Drag.left + $dx, $maxLeft))
  $window.Top = [math]::Max($minTop, [math]::Min($script:Drag.top + $dy, $maxTop))
  $script:Drag.lastX = $dx
  $script:Drag.lastY = $dy
  Set-CatDragPose -dx $dx -dy $dy
  $e.Handled = $true
})

$CatArea.Add_MouseLeftButtonUp({
  param($s, $e)
  if ($script:PendingDouble) {
    $script:PendingDouble = $false
    $e.Handled = $true
    return
  }
  if ($null -eq $script:Drag) { return }
  $moved = $script:Drag.moved
  $releasedY = $script:Drag.lastY
  $releasedX = $script:Drag.lastX
  $lifted = [bool]$script:Drag.lifted
  $script:Drag = $null
  [void]$CatArea.ReleaseMouseCapture()
  if ($moved) {
    Save-UiPosition
    if (-not $script:Open -and $window.Height -lt ($script:CatWindowHeight + $script:ChatBarAreaHeight)) {
      # 从贴边状态拖出来时窗口还是矮的，松手后把输入栏放回来
      Update-WindowLayout
    }
    if (($lifted -and $script:Pose.held) -or $releasedY -gt 26) {
      # 被拎起来过 / 往下甩：摔倒
      $direction = 1.0
      if ($releasedX -lt 0) { $direction = -1.0 }
      Start-CatTumble $direction
    } else {
      Reset-CatPose -Land:($releasedY -lt -30)
      # 松手时贴着屏幕边就探头
      Update-PetDockFromEdge
    }
  } else {
    Start-ClickTimer
  }
  $e.Handled = $true
})

$CatArea.Add_LostMouseCapture({
  param($s, $e)
  if ($null -ne $script:Drag) {
    $script:Drag = $null
    Reset-CatPose
  }
})

$Bubble.Add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true })

# 右键菜单
$menu = New-Object System.Windows.Controls.ContextMenu
$menu.FontFamily = $window.FontFamily
$itemToggle = New-Object System.Windows.Controls.MenuItem
$itemToggle.Header = '展开/收起面板'
$itemToggle.Add_Click({ Set-PanelOpen (-not $script:Open) })
$itemTopmost = New-Object System.Windows.Controls.MenuItem
$itemTopmost.Header = '总在最前'
$itemTopmost.IsCheckable = $true
$itemTopmost.IsChecked = $true
$itemTopmost.Add_Click({ $window.Topmost = [bool]$itemTopmost.IsChecked })
$itemScore = New-Object System.Windows.Controls.MenuItem
$itemScore.Header = '给今天评分'
$itemScore.Add_Click({
  $score = Set-PetManualScore $script:State
  Save-PetState -State $script:State -Path $script:StatePath
  Update-Ui
  Set-Flash ("今天 $($score.score) 分 · $($score.mark) $($score.grade)")
  if ($score.score -ge 78) { Start-CatHappy } else { Start-CatNod }
  if (-not $script:Open) { Set-PanelOpen $true }
})
$itemNudge = New-Object System.Windows.Controls.MenuItem
$itemNudge.Header = '20:30 提醒打卡'
$itemNudge.IsCheckable = $true
$itemNudge.IsChecked = [bool]$script:State.settings.nudge
$itemNudge.Add_Click({
  $script:State.settings.nudge = [bool]$itemNudge.IsChecked
  Save-PetState -State $script:State -Path $script:StatePath
  if ([bool]$itemNudge.IsChecked) { Set-Flash '好，20:30 我来叫你' } else { Set-Flash '那我不吵你了' }
})
$itemRecords = New-Object System.Windows.Controls.MenuItem
$itemRecords.Header = '记录与分析…'
$itemRecords.Add_Click({ Show-RecordsWindow -Tab 'week' })
$itemCoquette = New-Object System.Windows.Controls.MenuItem
$itemCoquette.Header = '现在撒个娇'
$itemCoquette.Add_Click({
  [void](Initialize-PetVoice)
  if (-not (Show-PetCoquette)) { Set-Flash '现在不太想撒娇…' }
})
$itemVoice = New-Object System.Windows.Controls.MenuItem
$itemVoice.Header = '撒娇语音（朗读）'
$itemVoice.IsCheckable = $true
$itemVoice.IsChecked = [bool]$script:State.settings.voice
$itemVoice.Add_Click({
  $script:State.settings.voice = [bool]$itemVoice.IsChecked
  Save-PetState -State $script:State -Path $script:StatePath
  if ([bool]$itemVoice.IsChecked) {
    if (Initialize-PetVoice) { Set-Flash '好呀，我会小声撒个娇' } else { Set-Flash '这个声音用不了，我先只用气泡' }
  } else {
    Set-Flash '那我安静一点，只用小气泡'
  }
})
# 撒娇音色：voice\ 下每烘好一个包就多一项，再加一个系统音色兜底
$itemVoicePack = New-Object System.Windows.Controls.MenuItem
$itemVoicePack.Header = '撒娇音色'
function Update-PetVoicePackMenu {
  if ($null -eq $itemVoicePack) { return }
  $itemVoicePack.Items.Clear()
  $current = [string]$script:VoicePack
  foreach ($pack in @(Get-PetVoicePacks)) {
    $node = New-Object System.Windows.Controls.MenuItem
    $node.Header = [string]$pack.label
    $node.Tag = [string]$pack.id
    $node.IsCheckable = $true
    $node.IsChecked = ([string]$pack.id -eq $current)
    $node.Add_Click({
      param($sender, $eventArgs)
      $name = Set-PetVoicePack ([string]$sender.Tag)
      Set-Flash ('换成' + $name + '啦')
      Update-PetVoicePackMenu
    })
    $itemVoicePack.Items.Add($node) | Out-Null
  }
  if ($itemVoicePack.Items.Count -gt 0) {
    $itemVoicePack.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
  }
  $systemNode = New-Object System.Windows.Controls.MenuItem
  $systemNode.Header = '系统音色（实时合成）'
  $systemNode.Tag = 'system'
  $systemNode.IsCheckable = $true
  $systemNode.IsChecked = ($current -eq 'system')
  $systemNode.Add_Click({
    param($sender, $eventArgs)
    $name = Set-PetVoicePack 'system'
    Set-Flash ('换成' + $name + '啦')
    Update-PetVoicePackMenu
  })
  $itemVoicePack.Items.Add($systemNode) | Out-Null
}
$itemChat = New-Object System.Windows.Controls.MenuItem
$itemChat.Header = '对话'
$itemChatTalk = New-Object System.Windows.Controls.MenuItem
$itemChatTalk.Header = '和我说句话'
$itemChatTalk.Add_Click({
  if (-not $script:Open) { Set-PanelOpen $true }
  if ($null -ne $script:ChatInput) { [void]$script:ChatInput.Focus() }
  [void]$window.Activate()
})
$itemChatScreen = New-Object System.Windows.Controls.MenuItem
$itemChatScreen.Header = '看屏幕（下一句附截图）'
$itemChatScreen.IsCheckable = $true
$itemChatScreen.IsChecked = [bool]$script:PetChatSeeScreen
$itemChatScreen.Add_Click({ Set-PetChatSeeScreen ([bool]$itemChatScreen.IsChecked) })
$itemChatSettings = New-Object System.Windows.Controls.MenuItem
$itemChatSettings.Header = '对话设置…'
$itemChatSettings.Add_Click({ Show-PetChatSettings })
$itemChatForget = New-Object System.Windows.Controls.MenuItem
$itemChatForget.Header = '忘掉刚才的对话'
$itemChatForget.Add_Click({ Clear-PetChatHistory })
$itemChat.Items.Add($itemChatTalk) | Out-Null
$itemChat.Items.Add($itemChatScreen) | Out-Null
$itemChat.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$itemChat.Items.Add($itemChatSettings) | Out-Null
$itemChat.Items.Add($itemChatForget) | Out-Null
$script:PetChatMenuScreen = $itemChatScreen
$itemDock = New-Object System.Windows.Controls.MenuItem
$itemDock.Header = '贴边探头'
foreach ($dockPair in @(
  @('top', '上边缘（从上面掉出来）'),
  @('bottom', '下边缘（向上探头）'),
  @('left', '左边缘（向右探头）'),
  @('right', '右边缘（向左探头）')
)) {
  $dockItem = New-Object System.Windows.Controls.MenuItem
  $dockItem.Header = $dockPair[1]
  $dockItem.Tag = $dockPair[0]
  $dockItem.Add_Click({
    param($s, $e)
    if ($script:Open) { Set-PanelOpen $false }
    Set-PetDock ([string]$s.Tag)
  })
  $itemDock.Items.Add($dockItem) | Out-Null
}
$itemUndock = New-Object System.Windows.Controls.MenuItem
$itemUndock.Header = '回到屏幕里'
$itemUndock.Add_Click({ Clear-PetDock })
$itemEntrance = New-Object System.Windows.Controls.MenuItem
$itemEntrance.Header = '开场动画（播一次）'
$itemEntrance.Add_Click({
  if ($script:Dock -ne '') { Clear-PetDock }
  [void](Start-PetEntrance -Force)
})
$itemData = New-Object System.Windows.Controls.MenuItem
$itemData.Header = '打开数据文件'
$itemData.Add_Click({ Start-Process notepad.exe -ArgumentList ('"' + $script:StatePath + '"') })
$itemDiary = New-Object System.Windows.Controls.MenuItem
$itemDiary.Header = '写今天的日记'
$itemDiary.Add_Click({
  $key = (Get-Date).ToString('yyyy-MM-dd')
  if (-not $script:State.ContainsKey('diaries')) { $script:State.diaries = @{} }
  $script:State.diaries[$key] = New-PetDiary $script:State $key
  Save-PetState -State $script:State -Path $script:StatePath
  Update-Ui
  Set-Flash '日记写好了，点我看看'
  Start-CatNod
  if (-not $script:Open) { Set-PanelOpen $true }
})
$itemAutostart = New-Object System.Windows.Controls.MenuItem
$itemAutostart.Header = '开机自启'
$itemAutostart.Add_Click({
  try {
    $startup = [Environment]::GetFolderPath('Startup')
    $linkPath = Join-Path $startup '打卡小猫.lnk'
    if (Test-Path -LiteralPath $linkPath) {
      Remove-Item -LiteralPath $linkPath -Force
      Set-Flash '已取消开机自启'
    } else {
      $shell = New-Object -ComObject WScript.Shell
      $shortcut = $shell.CreateShortcut($linkPath)
      $shortcut.TargetPath = 'wscript.exe'
      $shortcut.Arguments = '"' + (Join-Path $PSScriptRoot 'start-pet.vbs') + '"'
      $shortcut.WorkingDirectory = $PSScriptRoot
      $shortcut.Description = '打卡小猫'
      $shortcut.Save()
      Set-Flash '已加入开机自启'
    }
  } catch {
    Set-Flash ('设置开机自启失败：' + $_.Exception.Message)
  }
})
$itemQuit = New-Object System.Windows.Controls.MenuItem
$itemQuit.Header = '退出'
$itemQuit.Add_Click({ $window.Close() })
$menu.Items.Add($itemToggle) | Out-Null
$menu.Items.Add($itemTopmost) | Out-Null
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($itemScore) | Out-Null
$menu.Items.Add($itemNudge) | Out-Null
$menu.Items.Add($itemRecords) | Out-Null
$menu.Items.Add($itemCoquette) | Out-Null
$menu.Items.Add($itemVoice) | Out-Null
$menu.Items.Add($itemVoicePack) | Out-Null
$menu.Add_Opened({ Update-PetVoicePackMenu })
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($itemChat) | Out-Null
$menu.Items.Add($itemDock) | Out-Null
$menu.Items.Add($itemUndock) | Out-Null
$menu.Items.Add($itemEntrance) | Out-Null
$menu.Items.Add($itemDiary) | Out-Null
$menu.Items.Add($itemData) | Out-Null
$menu.Items.Add($itemAutostart) | Out-Null
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($itemQuit) | Out-Null
$CatArea.ContextMenu = $menu

function Invoke-SelfTest {
  $results = New-Object System.Collections.ArrayList
  # 自检时不要真的盖全屏爪印
  $script:PawQuiet = $true
  $section = @($script:State.sections)[0]
  $item = @($section.items)[0]
  $before = $script:State.cat.points
  Invoke-TagAction "checkin|$($section.id)|$($item.id)"
  [void]$results.Add('checkin_points=' + ($script:State.cat.points - $before))
  [void]$results.Add('today_done=' + (Get-PetTodayProgress $script:State).done)
  $undoBefore = $script:State.cat.points
  Invoke-TagAction "undo|$($section.id)|$($item.id)"
  [void]$results.Add('undo_points=' + ($undoBefore - $script:State.cat.points))
  Invoke-TagAction "checkin|$($section.id)|$($item.id)"
  # 周期任务：再补两条打卡凑满每日任务（3 条）
  Do-AddItem $script:State $section.id '自测条目 A' | Out-Null
  Do-AddItem $script:State $section.id '自测条目 B' | Out-Null
  $goalItems = @($section.items)
  Invoke-TagAction ("checkin|$($section.id)|$($goalItems[$goalItems.Count - 2].id)")
  Invoke-TagAction ("checkin|$($section.id)|$($goalItems[$goalItems.Count - 1].id)")
  $dailyGoalKey = 'daily:' + (Get-PetDateKey (Get-PetNow))
  [void]$results.Add('goal_rows=' + @(Get-PetPeriodGoals $script:State).Count)
  [void]$results.Add('daily_goal=' + $script:State.goals.ContainsKey($dailyGoalKey))
  [void]$results.Add('goal_awarded=' + (@($script:State.log | Where-Object { $_.kind -eq 'goal-daily' }).Count -ge 1))
  # 周目标：自己写一条并完成
  Add-PetPeriodGoalItem $script:State 'weekly' '自测周目标' | Out-Null
  Invoke-Refresh
  $weeklyItems = @(Get-PetPeriodGoalItems $script:State 'weekly')
  if ($weeklyItems.Count -gt 0) {
    $weeklyBefore = $script:State.cat.points
    Invoke-TagAction ("pgoal-done|weekly|$($weeklyItems[0].id)")
    [void]$results.Add('pgoal_reward=' + ($script:State.cat.points - $weeklyBefore))
  } else {
    [void]$results.Add('pgoal_missing')
  }
  [void]$results.Add('pgoal_views=' + @((Get-PetPeriodGoalView $script:State 'weekly'), (Get-PetPeriodGoalView $script:State 'monthly')).Count)
  $pawWeekKey = Get-PetPeriodKey 'weekly' (Get-PetNow)
  [void]$results.Add('paw_count=' + (Get-PetWeekPawCount $script:State $pawWeekKey))
  [void]$results.Add('paw_card=' + ($null -ne (New-PawStampCard -Paws 2)))
  [void]$results.Add('paw_quiet=' + ($script:PawQuiet -eq $true -and (Start-PawStamp) -eq $false))
  $tasks = @(Get-PetActiveTasks $script:State)
  if ($tasks.Count -gt 0) {
    $bonusBefore = $script:State.cat.points
    Invoke-TagAction ('task-done|' + $tasks[0].id)
    [void]$results.Add('task_bonus=' + ($script:State.cat.points - $bonusBefore))
  } else {
    [void]$results.Add('task_missing')
  }
  $todayScore = Get-PetDayScore $script:State (Get-PetDateKey)
  [void]$results.Add('score_today=' + $todayScore.score)
  [void]$results.Add('score_mark=' + $todayScore.mark)
  $reportWeek = Get-PetReport $script:State 'week'
  $reportMonth = Get-PetReport $script:State 'month'
  $reportYear = Get-PetReport $script:State 'year'
  [void]$results.Add('report_week_buckets=' + @($reportWeek.buckets).Count)
  [void]$results.Add('report_month_buckets=' + @($reportMonth.buckets).Count)
  [void]$results.Add('report_year_buckets=' + @($reportYear.buckets).Count)
  $reportWeekPrev = Get-PetReport $script:State 'week' (Get-PetNow) -1
  [void]$results.Add('report_week_prev=' + $reportWeekPrev.title)
  $manual = Set-PetManualScore $script:State
  [void]$results.Add('score_manual=' + $manual.score)
  [void]$results.Add('score_stored=' + $script:State.scores.ContainsKey((Get-PetDateKey)))
  # 撒娇语音
  $script:FaceOverride = $null
  Update-Face
  [void]$results.Add('voice_lines=' + @($script:CoquetteLines).Count)
  [void]$results.Add('voice_tts=' + (Initialize-PetVoice))
  [void]$results.Add('voice_source=' + $script:VoiceSource)
  [void]$results.Add('voice_pack=' + $script:VoicePack)
  [void]$results.Add('voice_pack_label=' + $script:VoiceClipLabel)
  [void]$results.Add('voice_packs=' + @($script:VoicePacks).Count)
  [void]$results.Add('voice_clips=' + $script:VoiceClips.Count)
  [void]$results.Add('voice_clip_voice=' + $script:VoiceClipVoice)
  if ($script:VoiceClips.Count -gt 0) {
    $firstClip = @($script:VoiceClips.Values)[0]
    [void]$results.Add('voice_clip_play=' + (Play-PetVoiceClip $firstClip))
  }
  # 切一下音色包再切回来，确认菜单里的选择真的会换配音、也会存进存档
  if (@($script:VoicePacks).Count -gt 1) {
    $originalPack = $script:VoicePack
    $otherPack = @($script:VoicePacks | Where-Object { $_.id -ne $originalPack })[0]
    $switched = Set-PetVoicePack ([string]$otherPack.id)
    [void]$results.Add('voice_switch=' + ($script:VoicePack -eq [string]$otherPack.id -and $script:VoiceClips.Count -gt 0))
    [void]$results.Add('voice_switch_label=' + $switched)
    [void](Set-PetVoicePack $originalPack)
    [void]$results.Add('voice_switch_back=' + ($script:VoicePack -eq $originalPack))
  }
  try {
    Update-PetVoicePackMenu
    [void]$results.Add('voice_menu=' + $itemVoicePack.Items.Count)
  } catch {
    [void]$results.Add('voice_menu=error ' + $_.Exception.Message)
  }
  if ($null -ne $script:VoiceStatus) {
    [void]$results.Add('voice_engine=' + [string]$script:VoiceStatus.engine)
    [void]$results.Add('voice_voice=' + [string]$script:VoiceStatus.voice)
  }
  [void]$results.Add('voice_pick=' + ((Get-PetCoquetteLine).Length -gt 0))
  [void]$results.Add('voice_show=' + (Show-PetCoquette -Silent))
  [void]$results.Add('voice_setting=' + [bool]$script:State.settings.voice)
  Schedule-PetCoquette -MinSeconds 5 -MaxSeconds 6
  $voiceSeconds = 0
  if ($null -ne $script:VoiceTimer) { $voiceSeconds = [int]$script:VoiceTimer.Interval.TotalSeconds }
  [void]$results.Add('voice_timer=' + ($voiceSeconds -ge 5 -and $voiceSeconds -le 6))
  # 注视鼠标 + 转晕
  $gazeRight = Get-GazeOffset 320 0
  $gazeUp = Get-GazeOffset 0 -320
  $gazeNear = Get-GazeOffset 52 0
  [void]$results.Add('gaze_right=' + [math]::Round($gazeRight.x, 2))
  [void]$results.Add('gaze_up=' + [math]::Round($gazeUp.y, 2))
  [void]$results.Add('gaze_near=' + [math]::Round($gazeNear.x, 2))
  [void]$results.Add('flick_fast=' + (Test-PetMouseFlick 4200 3000))
  [void]$results.Add('flick_spike=' + (Test-PetMouseFlick 7000 0))
  [void]$results.Add('flick_slow=' + (Test-PetMouseFlick 2400 2000))
  Start-CatDizzy -Force
  [void]$results.Add('dizzy_face=' + $script:FaceOverride)
  [void]$results.Add('dizzy_eyes=' + $CatEyesSpin.Visibility)
  [void]$results.Add('dizzy_stars=' + $CatPropDizzy.Visibility)
  [void]$results.Add('dizzy_cooldown=' + ($script:DizzyCooldownUntil -gt (Get-PetNow)))
  # 贴边探头
  $workArea = [System.Windows.SystemParameters]::WorkArea
  Set-PetDock 'bottom' -Instant
  [void]$results.Add('dock_bottom_pos=' + ([math]::Abs($window.Top - ($workArea.Bottom - $script:CatWindowHeight)) -lt 2))
  [void]$results.Add('dock_bottom_shift=' + [math]::Round($script:DockShift.Y, 1))
  Set-PetDock 'top' -Instant
  [void]$results.Add('dock_top_angle=' + $script:DockRotate.Angle)
  Set-PetDock 'left' -Instant
  [void]$results.Add('dock_left_pos=' + ([math]::Abs($window.Left - $workArea.Left) -lt 2))
  Clear-PetDock -Instant
  [void]$results.Add('dock_clear=' + ($script:Dock -eq '' -and [math]::Abs($script:DockShift.X) -lt 0.1 -and [string]$MetaText.Visibility -eq 'Visible'))
  # 模拟松手时贴在左边：应当自动探头
  $window.Left = $workArea.Left
  $window.Top = $workArea.Top + 200
  Update-PetDockFromEdge
  [void]$results.Add('dock_auto=' + ($script:Dock -eq 'left'))
  Clear-PetDock -Instant
  $feedBefore = $script:State.cat.points
  $feed = Do-Care $script:State 'feed'
  Invoke-Refresh
  Set-Flash $feed.Text
  Start-CatHappy
  [void]$results.Add('feed_cost=' + ($feedBefore - $script:State.cat.points))
  for ($step = 0; $step -lt 10; $step += 1) { Set-CatDragPose -dx -80 -dy 0 }
  [void]$results.Add('drag_left_lean=' + [math]::Round($script:CatLean.Angle, 1))
  [void]$results.Add('drag_left_tail=' + [math]::Round($script:TailRotate.Angle, 1))
  [void]$results.Add('drag_left_ears=' + [math]::Round($script:EarRotate.Angle, 1))
  for ($step = 0; $step -lt 10; $step += 1) { Set-CatDragPose -dx 80 -dy 0 }
  [void]$results.Add('drag_right_lean=' + [math]::Round($script:CatLean.Angle, 1))
  [void]$results.Add('drag_right_tail=' + [math]::Round($script:TailRotate.Angle, 1))
  [void]$results.Add('drag_right_ears=' + [math]::Round($script:EarRotate.Angle, 1))
  Set-CatDragPose -dx 0 -dy -60
  Start-CatTumble 1
  Start-CatTumble -1
  Start-CatSquash
  Start-CatNod
  Start-CareScene 'feed'
  Start-CareScene 'wash'
  Start-CareScene 'play'
  Stop-CareScene
  $diaryNow = [DateTimeOffset]::new((Get-Date).Date.AddHours(23).AddMinutes(30)).ToUnixTimeMilliseconds()
  $diaryResult = Update-PetDiary $script:State -Now $diaryNow
  [void]$results.Add('diary_notify=' + $diaryResult.Notify)
  [void]$results.Add('diary_has_today=' + $script:State.diaries.ContainsKey((Get-Date).ToString('yyyy-MM-dd')))
  $SittingPose.Visibility = 'Visible'
  $HeldPose.Visibility = 'Collapsed'
  Reset-CatPose
  Set-PanelOpen $true
  Update-Ui
  [void]$results.Add('props=' + $ReactHearts.Visibility)
  [void]$results.Add('chat_bar=' + [math]::Round([double]$script:ChatBar.ActualHeight, 1))
  [void]$results.Add('chat_input_w=' + [math]::Round([double]$script:ChatInput.ActualWidth, 1))
  [void]$results.Add('chat_win=' + $window.Height)
  [void]$results.Add('chat_reply_len=' + (Limit-PetChatReply ('喵' * 100)).Length)
  [void]$results.Add('chat_intent=' + (Test-PetChatScreenIntent '看看我的屏幕上是什么'))
  [void]$results.Add('chat_tools=' + @(Get-PetChatToolDefs).Count)
  [void]$results.Add('chat_key=' + [bool](Get-PetChatKey $script:PetChatConfig).Key)
  if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
    Set-Content -LiteralPath $SmokeMarker -Value ($results -join "`n") -Encoding UTF8
  }
  $window.Close()
}

# ---------------------------------------------------------------- 启动

$window.Add_Loaded({
  # 开机登场：从黑洞里掉出来，在草地上滚两圈
  if ($EntranceProbe) {
    [void](Start-PetEntrance -Force -ProbeTimes @(0.20, 0.62, 0.90, 1.06, 1.55, 2.90) -ProbeOut $ProbeOut -ProbeMarker $SmokeMarker)
  } elseif ($EntranceNow) {
    [void](Start-PetEntrance -Force)
  } else {
    [void](Start-PetEntrance)
  }
  $window.Add_Closed({ Stop-PetEntrance; Stop-PawStamp; Stop-PetChat; Stop-PetVoice })
  Set-PanelOpen $false
  if ($PawProbe) {
    [void](Start-PawStamp -ProbeTimes @(0.06, 0.16, 0.45, 1.10) -ProbeOut $ProbeOut -ProbeMarker $SmokeMarker)
  }
  if ($OpenPanelAtStart) { Set-PanelOpen $true }
  Apply-DockVisual -Instant
  if ($script:Dock -ne '') { Start-PeekWave }
  $startupScores = Update-PetScores $script:State
  if ($startupScores.Changed) { Save-PetState -State $script:State -Path $script:StatePath }
  # 补发漏掉的周期任务奖励（比如上次退出前刚好达标）
  if (@(Update-PetGoals $script:State).Count -gt 0) { Save-PetState -State $script:State -Path $script:StatePath }
  # 跨周 / 跨月：清单自动重开
  if (Sync-PetPeriodGoals $script:State) { Save-PetState -State $script:State -Path $script:StatePath }
  Update-Ui
  if (Test-PetLevelUp) { Save-PetState -State $script:State -Path $script:StatePath }
  $startupDiary = Update-PetDiary $script:State
  if ($startupDiary.Changed) { Save-PetState -State $script:State -Path $script:StatePath }
  if ($startupScores.Notify) {
    Set-Flash ("昨天 $($startupScores.Score.score) 分 · $($startupScores.Score.mark) $($startupScores.Score.grade)")
    Start-CatNod
  }
  if ($startupDiary.Notify) {
    Set-Flash '日记写好了，点我看看'
    Start-CatNod
  }
  Start-CatSway
  # 眼睛一直跟着鼠标
  $script:GazeTimer = New-Object System.Windows.Threading.DispatcherTimer
  $script:GazeTimer.Interval = [TimeSpan]::FromMilliseconds(70)
  $script:GazeTimer.Add_Tick({ Update-Gaze })
  $script:GazeTimer.Start()
  # 撒娇：启动后 3–7 分钟第一次，之后 8–22 分钟不定时一次
  if ([bool]$script:State.settings.voice) { [void](Initialize-PetVoice) }
  Schedule-PetCoquette -MinSeconds 180 -MaxSeconds 420
  $tick = New-Object System.Windows.Threading.DispatcherTimer
  $tick.Interval = [TimeSpan]::FromSeconds(60)
  $tick.Add_Tick({
    $diary = Update-PetDiary $script:State
    $scores = Update-PetScores $script:State
    $goalHits = @(Update-PetGoals $script:State)
    $periodChanged = Sync-PetPeriodGoals $script:State
    Invoke-PetSweep $script:State
    if ($diary.Changed -or $scores.Changed -or $goalHits.Count -gt 0 -or $periodChanged) { Save-PetState -State $script:State -Path $script:StatePath }
    Update-Ui
    Invoke-PetNudge
    $levelUp = Test-PetLevelUp
    if ($levelUp) { Save-PetState -State $script:State -Path $script:StatePath }
    if ($levelUp -eq $true) {
      $level = Get-PetLevel $script:State
      Set-Flash ("升到 Lv.$level 了，我学会了「" + (Get-PetLevelTitle $script:State) + '」')
      Start-CatHappy
    }
    if ($goalHits.Count -gt 0) {
      Set-Flash (($goalHits | ForEach-Object { $_.title + '完成 +' + $_.reward + ' 积分' }) -join '，')
      Start-CatHappy
    }
    if ($scores.Notify) {
      Set-Flash ("昨天 $($scores.Score.score) 分 · $($scores.Score.mark) $($scores.Score.grade)")
      Start-CatNod
    }
    if ($diary.Notify) {
      Set-Flash '日记写好了，点我看看'
      Start-CatNod
    }
  })
  $tick.Start()
  if ($SmokeTest) {
    $script:SmokeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:SmokeTimer.Interval = [TimeSpan]::FromSeconds(1.2)
    $script:SmokeTimer.Add_Tick({
      $script:SmokeTimer.Stop()
      if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
        Set-Content -LiteralPath $SmokeMarker -Value 'SMOKE OK' -Encoding UTF8
      }
      $window.Close()
    })
    $script:SmokeTimer.Start()
  }
  if ($SelfTest) {
    $script:SmokeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:SmokeTimer.Interval = [TimeSpan]::FromSeconds(0.8)
    $script:SmokeTimer.Add_Tick({
      $script:SmokeTimer.Stop()
      Invoke-SelfTest
    })
    $script:SmokeTimer.Start()
  }
  if ($SceneProbe) {
    # 依次跑完三个互动场景，验证两段定时器都能正常收尾
    $script:ProbeFeed = New-Object System.Windows.Threading.DispatcherTimer
    $script:ProbeFeed.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:ProbeFeed.Add_Tick({
      $script:ProbeFeed.Stop()
      Start-CareScene 'feed'
    })
    $script:ProbeFeed.Start()
    $script:ProbeWash = New-Object System.Windows.Threading.DispatcherTimer
    $script:ProbeWash.Interval = [TimeSpan]::FromMilliseconds(3800)
    $script:ProbeWash.Add_Tick({
      $script:ProbeWash.Stop()
      Start-CareScene 'wash'
    })
    $script:ProbeWash.Start()
    $script:ProbePlay = New-Object System.Windows.Threading.DispatcherTimer
    $script:ProbePlay.Interval = [TimeSpan]::FromMilliseconds(7200)
    $script:ProbePlay.Add_Tick({
      $script:ProbePlay.Stop()
      Start-CareScene 'play'
    })
    $script:ProbePlay.Start()
    $script:ProbeEnd = New-Object System.Windows.Threading.DispatcherTimer
    $script:ProbeEnd.Interval = [TimeSpan]::FromMilliseconds(11800)
    $script:ProbeEnd.Add_Tick({
      $script:ProbeEnd.Stop()
      $visible = 0
      foreach ($scene in @($SceneFeed, $SceneWash, $ScenePlay)) {
        if ($scene.Visibility -eq 'Visible') { $visible += 1 }
      }
      if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
        $pose = 'lean=' + $script:CatLean.Angle + ' sx=' + $script:CatShift.X + ' sy=' + $script:CatShift.Y +
          ' scale=' + $script:CatScale.ScaleX + 'x' + $script:CatScale.ScaleY +
          ' head=' + $script:HeadShift.Y + ' tail=' + $script:TailRotate.Angle
        Set-Content -LiteralPath $SmokeMarker -Value ('scene_clear=' + ($null -eq $script:SceneKind) + ' visible=' + $visible + ' ' + $pose) -Encoding UTF8
      }
      $window.Close()
    })
    $script:ProbeEnd.Start()
  }

  if ($FlashProbe) {
    # 验证“6 秒后气泡自动消失”的定时器真的能跑完（局部变量被闭包引用会在这里暴露）
    $script:FlashProbeStart = New-Object System.Windows.Threading.DispatcherTimer
    $script:FlashProbeStart.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:FlashProbeStart.Add_Tick({
      $script:FlashProbeStart.Stop()
      Set-Flash 'probe'
    })
    $script:FlashProbeStart.Start()
    $script:FlashProbeEnd = New-Object System.Windows.Threading.DispatcherTimer
    $script:FlashProbeEnd.Interval = [TimeSpan]::FromSeconds(8)
    $script:FlashProbeEnd.Add_Tick({
      $script:FlashProbeEnd.Stop()
      if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
        Set-Content -LiteralPath $SmokeMarker -Value ('flash_cleared=' + ($null -eq $script:Flash)) -Encoding UTF8
      }
      $window.Close()
    })
    $script:FlashProbeEnd.Start()
  }

  if ($ReportProbe) {
    # 打开记录窗口，依次截下周 / 月 / 年三张图，然后关掉整个进程
    Start-ReportProbe -Marker $SmokeMarker -OutDir $ProbeOut -CloseApp
  }

  if ($PanelProbe) {
    # 展开面板，把面板截成一张图，用来检查评分卡片和本周迷你图
    $script:PanelProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:PanelProbeTimer.Interval = [TimeSpan]::FromMilliseconds(900)
    $script:PanelProbeTimer.Add_Tick({
      $script:PanelProbeTimer.Stop()
      $result = 'panel=skipped'
      try {
        Set-PanelOpen $true
        Update-Ui
        $Panel.UpdateLayout()
        $dir = $env:TEMP
        if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $dir = $ProbeOut }
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $result = 'panel=' + (Save-VisualPng -Element $Panel -Path (Join-Path $dir 'panel.png'))
      } catch {
        $result = 'panel=error ' + $_.Exception.Message
      }
      if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
        Set-Content -LiteralPath $SmokeMarker -Value $result -Encoding UTF8
      }
      $window.Close()
    })
    $script:PanelProbeTimer.Start()
  }

  if ($FaceProbe) {
    # 依次截下「平时 / 看鼠标 / 转晕」三种状态的小猫，用来检查表情
    $script:FaceProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:FaceProbeTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:FaceProbeTimer.Add_Tick({
      $script:FaceProbeTimer.Stop()
      $script:FaceProbeResult = 'face=skipped'
      $dir = $env:TEMP
      if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $dir = $ProbeOut }
      $script:FaceProbeDir = $dir
      try {
        Set-PanelOpen $false
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $script:Pose.gazeX = 0
        $script:Pose.gazeY = 0
        Apply-Gaze 0 0
        $window.UpdateLayout()
        $normal = Save-VisualPng -Element $CatView -Path (Join-Path $dir 'cat-normal.png') -Backdrop '#F7F8FB' -Scale 3
        Apply-Gaze 2.6 1.4
        $window.UpdateLayout()
        $gaze = Save-VisualPng -Element $CatView -Path (Join-Path $dir 'cat-gaze.png') -Backdrop '#F7F8FB' -Scale 3
        Apply-Gaze 0 0
        Start-CatDizzy -Force
        $script:FaceProbeResult = 'face=' + $normal + '/' + $gaze
      } catch {
        $script:FaceProbeResult = 'face=error ' + $_.Exception.Message
      }
      $script:FaceProbeTimer2 = New-Object System.Windows.Threading.DispatcherTimer
      $script:FaceProbeTimer2.Interval = [TimeSpan]::FromMilliseconds(380)
      $script:FaceProbeTimer2.Add_Tick({
        $script:FaceProbeTimer2.Stop()
        $final = $script:FaceProbeResult
        try {
          $window.UpdateLayout()
          $final = $final + ' dizzy=' + (Save-VisualPng -Element $CatView -Path (Join-Path $script:FaceProbeDir 'cat-dizzy.png') -Backdrop '#F7F8FB' -Scale 3)
        } catch {
          $final = $final + ' dizzy=error ' + $_.Exception.Message
        }
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value $final -Encoding UTF8
        }
        $window.Close()
      })
      $script:FaceProbeTimer2.Start()
    })
    $script:FaceProbeTimer.Start()
  }

  if ($GazeProbe) {
    # 记录几秒里眼睛的实际偏移，用来验证「跟着鼠标转」这条链路
    $script:GazeProbeLog = New-Object System.Collections.ArrayList
    $script:GazeProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:GazeProbeTimer.Interval = [TimeSpan]::FromMilliseconds(150)
    $script:GazeProbeTimer.Add_Tick({
      $line = 'gaze x=' + [math]::Round($script:Pose.gazeX, 2) + ' y=' + [math]::Round($script:Pose.gazeY, 2)
      [void]$script:GazeProbeLog.Add($line)
      if ($script:GazeProbeLog.Count -ge 26) {
        $script:GazeProbeTimer.Stop()
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value ($script:GazeProbeLog -join "`n") -Encoding UTF8
        }
        $window.Close()
      }
    })
    $script:GazeProbeTimer.Start()
  }

  if ($VoiceProbe) {
    # 撒个娇并截图，看看气泡和歪头的样子
    $script:VoiceProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:VoiceProbeTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:VoiceProbeTimer.Add_Tick({
      $script:VoiceProbeTimer.Stop()
      $script:FaceOverride = $null
      Update-Face
      [void](Show-PetCoquette -Silent)
      $script:VoiceProbeShot = New-Object System.Windows.Threading.DispatcherTimer
      $script:VoiceProbeShot.Interval = [TimeSpan]::FromMilliseconds(450)
      $script:VoiceProbeShot.Add_Tick({
        $script:VoiceProbeShot.Stop()
        $result = 'voice=skipped'
        try {
          $dir = $env:TEMP
          if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $dir = $ProbeOut }
          if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
          $window.UpdateLayout()
          $result = 'voice=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $dir 'coquette.png') -Backdrop '#F7F8FB' -Scale 2)
        } catch {
          $result = 'voice=error ' + $_.Exception.Message
        }
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value $result -Encoding UTF8
        }
        $window.Close()
      })
      $script:VoiceProbeShot.Start()
    })
    $script:VoiceProbeTimer.Start()
  }

  if ($DockProbe) {
    # 依次贴四条边，各截一张图，检查探头方向和裁切位置
    $script:DockProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:DockProbeTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:DockProbeTimer.Add_Tick({
      $script:DockProbeTimer.Stop()
      $results = New-Object System.Collections.ArrayList
      $dir = $env:TEMP
      if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $dir = $ProbeOut }
      try {
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        foreach ($edge in @('bottom', 'top', 'left', 'right')) {
          Set-PetDock $edge -Instant
          $window.UpdateLayout()
          [void]$results.Add($edge + '=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $dir ("dock-$edge.png")) -Backdrop '#F7F8FB' -Scale 2))
        }
        Clear-PetDock -Instant
      } catch {
        [void]$results.Add('error=' + $_.Exception.Message)
      }
      if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
        Set-Content -LiteralPath $SmokeMarker -Value ($results -join "`n") -Encoding UTF8
      }
      $window.Close()
    })
    $script:DockProbeTimer.Start()
  }

  if ($ChatProbe) {
    # 不联网：展示输入栏、思考云和气泡回复，截几张图检查排版
    $script:ChatProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ChatProbeTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:ChatProbeTimer.Add_Tick({
      $script:ChatProbeTimer.Stop()
      $script:ChatProbeDir = $env:TEMP
      if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $script:ChatProbeDir = $ProbeOut }
      if (-not (Test-Path -LiteralPath $script:ChatProbeDir)) { New-Item -ItemType Directory -Path $script:ChatProbeDir -Force | Out-Null }
      $script:ChatProbeMetrics = New-Object System.Collections.ArrayList
      try {
        Set-PanelOpen $false
        $script:ChatInput.Text = '帮我打开微信'
        Update-PetChatPlaceholder
        Start-PetChatThinking
        $window.UpdateLayout()
        [void]$script:ChatProbeMetrics.Add('window_closed=' + $window.Height)
        [void]$script:ChatProbeMetrics.Add('chat_bar_h=' + [math]::Round([double]$script:ChatBar.ActualHeight, 1))
        [void]$script:ChatProbeMetrics.Add('chat_visible=' + $script:ChatBar.Visibility)
        [void]$script:ChatProbeMetrics.Add('think_cloud=' + $script:ChatThinkingHint.Visibility)
        [void]$script:ChatProbeMetrics.Add('thinking=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatProbeDir 'chat-thinking.png') -Backdrop '#F7F8FB' -Scale 2))
        $script:ChatProbeShot = New-Object System.Windows.Threading.DispatcherTimer
        $script:ChatProbeShot.Interval = [TimeSpan]::FromMilliseconds(650)
        $script:ChatProbeShot.Add_Tick({
          $script:ChatProbeShot.Stop()
          try {
            [void]$script:ChatProbeMetrics.Add('bubble_thinking_h=' + [math]::Round([double]$Bubble.ActualHeight, 1))
            Stop-PetChatThinking
            Set-PetChatBubble '好呀，我帮你打开微信喵～' 30
            $window.UpdateLayout()
            [void]$script:ChatProbeMetrics.Add('bubble_reply_h=' + [math]::Round([double]$Bubble.ActualHeight, 1))
            [void]$script:ChatProbeMetrics.Add('reply=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatProbeDir 'chat-reply.png') -Backdrop '#F7F8FB' -Scale 2))
            $script:ChatProbeLongReply = Limit-PetChatReply ('喵' * 80)
            Set-PetChatBubble $script:ChatProbeLongReply 30
            $window.UpdateLayout()
            [void]$script:ChatProbeMetrics.Add('bubble_long_h=' + [math]::Round([double]$Bubble.ActualHeight, 1))
            [void]$script:ChatProbeMetrics.Add('long=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatProbeDir 'chat-long.png') -Backdrop '#F7F8FB' -Scale 2))
            Set-PetChatBubble '好呀，我帮你打开微信喵～' 30
            Set-PetChatSeeScreen $true -NoSave
            $window.UpdateLayout()
            [void]$script:ChatProbeMetrics.Add('eye=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatProbeDir 'chat-eye.png') -Backdrop '#F7F8FB' -Scale 2))
            Set-PetChatSeeScreen $false -NoSave
            Set-PanelOpen $true
            Update-Ui
            $window.UpdateLayout()
            [void]$script:ChatProbeMetrics.Add('window_open=' + $window.Height)
            [void]$script:ChatProbeMetrics.Add('panel=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatProbeDir 'chat-panel.png') -Backdrop '#F7F8FB' -Scale 2))
          } catch {
            [void]$script:ChatProbeMetrics.Add('shot_error=' + $_.Exception.Message)
          }
          if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
            Set-Content -LiteralPath $SmokeMarker -Value ($script:ChatProbeMetrics -join "`n") -Encoding UTF8
          }
          $window.Close()
        })
        $script:ChatProbeShot.Start()
      } catch {
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value ('chat_probe_error=' + $_.Exception.Message) -Encoding UTF8
        }
        $window.Close()
      }
    })
    $script:ChatProbeTimer.Start()
  }

  if ($ChatLiveProbe) {
    # 真联网：先问一句普通问题，再打开“看屏幕”问一句，验证整条链路
    $script:ChatLivePhase = 0
    $script:ChatLiveDir = $env:TEMP
    $script:ChatLiveReplies = New-Object System.Collections.ArrayList
    $script:ChatLiveDeadline = [DateTime]::UtcNow.AddSeconds(60)
    $script:ChatLiveTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ChatLiveTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:ChatLiveTimer.Add_Tick({
      try {
      $now = [DateTime]::UtcNow
      if ($now -gt $script:ChatLiveDeadline) {
        $script:ChatLiveTimer.Stop()
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value ('live=timeout phase=' + $script:ChatLivePhase + "`n" + ($script:ChatLiveReplies -join "`n")) -Encoding UTF8
        }
        $window.Close()
        return
      }
      if ($script:ChatLivePhase -eq 0) {
        $script:ChatLivePhase = 1
        $script:ChatLiveDir = $env:TEMP
        if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $script:ChatLiveDir = $ProbeOut }
        if (-not (Test-Path -LiteralPath $script:ChatLiveDir)) { New-Item -ItemType Directory -Path $script:ChatLiveDir -Force | Out-Null }
        $script:PetChatHistoryPathDefault = Join-Path $script:ChatLiveDir 'chat-history.json'
        $script:PetChatHistory = @()
        $keyInfo = Get-PetChatKey $script:PetChatConfig
        if ([string]::IsNullOrWhiteSpace([string]$keyInfo.Key)) {
          if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
            Set-Content -LiteralPath $SmokeMarker -Value 'live=no-key' -Encoding UTF8
          }
          $window.Close()
          return
        }
        Set-PanelOpen $false
        Set-PetChatSeeScreen $false -NoSave
        $script:PetChatLastReply = ''
        $script:PetChatLastError = ''
        $script:ChatInput.Text = '用一句话夸夸我'
        Start-PetChatSend
        return
      }
      if ($script:PetChatBusy) { return }
      if (-not [string]::IsNullOrWhiteSpace($script:PetChatLastError)) {
        $script:ChatLiveTimer.Stop()
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value ('live=error ' + $script:PetChatLastError) -Encoding UTF8
        }
        $window.Close()
        return
      }
      if ([string]::IsNullOrWhiteSpace($script:PetChatLastReply)) { return }
      $reply = [string]$script:PetChatLastReply
      if ($script:ChatLivePhase -eq 1) {
        [void]$script:ChatLiveReplies.Add('text=' + $reply)
        try {
          $window.UpdateLayout()
          [void]$script:ChatLiveReplies.Add('text_shot=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatLiveDir 'chat-live-text.png') -Backdrop '#F7F8FB' -Scale 2))
        } catch { [void]$script:ChatLiveReplies.Add('text_shot=error') }
        $script:ChatLivePhase = 2
        $script:PetChatLastReply = ''
        $script:PetChatLastError = ''
        $script:ChatLiveDeadline = $now.AddSeconds(60)
        Set-PetChatSeeScreen $true -NoSave
        $script:ChatInput.Text = '看看我的屏幕，用一句话说说屏幕上是啥'
        Start-PetChatSend
        return
      }
      if ($script:ChatLivePhase -eq 2) {
        [void]$script:ChatLiveReplies.Add('screen=' + $reply)
        try {
          $window.UpdateLayout()
          [void]$script:ChatLiveReplies.Add('screen_shot=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatLiveDir 'chat-live-screen.png') -Backdrop '#F7F8FB' -Scale 2))
        } catch { [void]$script:ChatLiveReplies.Add('screen_shot=error') }
        Set-PetChatSeeScreen $false -NoSave
        try {
          # 造一个假的桌面快捷方式，验证“打开软件”的工具链，不去碰真实的程序
          $script:ChatToolMarkerFile = Join-Path $script:ChatLiveDir 'tool-marker.txt'
          $vbsPath = Join-Path $script:ChatLiveDir 'pet-tool-test.vbs'
          $vbsText = 'CreateObject("Scripting.FileSystemObject").CreateTextFile("' + $script:ChatToolMarkerFile + '", True).WriteLine "opened"'
          Set-Content -LiteralPath $vbsPath -Value $vbsText -Encoding ASCII
          $lnkPath = Join-Path $script:ChatLiveDir 'PetChatToolProbe.lnk'
          $shell = New-Object -ComObject WScript.Shell
          $shortcut = $shell.CreateShortcut($lnkPath)
          $shortcut.TargetPath = 'wscript.exe'
          $shortcut.Arguments = '"' + $vbsPath + '"'
          $shortcut.Save()
          $script:PetChatAppIndex = @(@{ Name = 'PetChatToolProbe'; Key = 'petchattoolprobe'; Kind = 'shortcut'; Path = $lnkPath; Source = '探针' })
          $script:ChatLivePhase = 3
          $script:PetChatLastReply = ''
          $script:PetChatLastError = ''
          $script:ChatLiveDeadline = $now.AddSeconds(60)
          $script:ChatInput.Text = '帮我打开 PetChatToolProbe'
          Start-PetChatSend
        } catch {
          [void]$script:ChatLiveReplies.Add('tool_setup_error=' + $_.Exception.Message)
          $script:ChatLiveTimer.Stop()
          if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
            Set-Content -LiteralPath $SmokeMarker -Value ($script:ChatLiveReplies -join "`n") -Encoding UTF8
          }
          $window.Close()
        }
        return
      }
      if ($script:ChatLivePhase -eq 3) {
        [void]$script:ChatLiveReplies.Add('tool_reply=' + $reply)
        Start-Sleep -Milliseconds 400
        [void]$script:ChatLiveReplies.Add('tool_opened=' + (Test-Path -LiteralPath $script:ChatToolMarkerFile))
        try {
          $window.UpdateLayout()
          [void]$script:ChatLiveReplies.Add('tool_shot=' + (Save-VisualPng -Element $window.Content -Path (Join-Path $script:ChatLiveDir 'chat-live-tool.png') -Backdrop '#F7F8FB' -Scale 2))
        } catch { [void]$script:ChatLiveReplies.Add('tool_shot=error') }
        $script:ChatLiveTimer.Stop()
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value ($script:ChatLiveReplies -join "`n") -Encoding UTF8
        }
        $window.Close()
      }
      } catch {
        if (Test-Path -LiteralPath $script:ChatLiveDir) {
          $safeError = $_.Exception.ToString()
          if (Get-Command Protect-PetChatSecret -ErrorAction SilentlyContinue) { $safeError = Protect-PetChatSecret $safeError }
          Add-Content -LiteralPath (Join-Path $script:ChatLiveDir 'live.log') -Value ('tick_error=' + $safeError) -Encoding UTF8
        }
        if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
          Set-Content -LiteralPath $SmokeMarker -Value ('live_tick_error=' + $_.Exception.Message) -Encoding UTF8
        }
        $window.Close()
      }
    })
    $script:ChatLiveTimer.Start()
  }

  if ($ChatSettingsProbe) {
    # 打开一次设置窗口，截个图再关掉，检查字段和按钮的排版
    $script:ChatSettingsProbeDir = $env:TEMP
    if (-not [string]::IsNullOrWhiteSpace($ProbeOut)) { $script:ChatSettingsProbeDir = $ProbeOut }
    if (-not (Test-Path -LiteralPath $script:ChatSettingsProbeDir)) { New-Item -ItemType Directory -Path $script:ChatSettingsProbeDir -Force | Out-Null }
    $script:ChatSettingsProbeTries = 0
    $script:ChatSettingsProbeResult = 'settings=not-run'
    $script:ChatSettingsProbeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:ChatSettingsProbeTimer.Interval = [TimeSpan]::FromMilliseconds(700)
    $script:ChatSettingsProbeTimer.Add_Tick({
      $script:ChatSettingsProbeTries += 1
      $dialog = $script:PetChatSettingsDialog
      if ($null -eq $dialog) {
        if ($script:ChatSettingsProbeTries -ge 10) {
          $script:ChatSettingsProbeTimer.Stop()
          if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
            Set-Content -LiteralPath $SmokeMarker -Value 'settings=no-dialog' -Encoding UTF8
          }
          $window.Close()
        }
        return
      }
      $script:ChatSettingsProbeTimer.Stop()
      $result = 'settings=error'
      try {
        $dialog.UpdateLayout()
        $shot = Save-VisualPng -Element $dialog.Content -Path (Join-Path $script:ChatSettingsProbeDir 'chat-settings.png') -Backdrop '#F7F8FB' -Scale 2
        $result = 'settings=' + $shot + ' w=' + [math]::Round([double]$dialog.Width, 1) + ' h=' + [math]::Round([double]$dialog.ActualHeight, 1)
      } catch {
        $result = 'settings=error ' + $_.Exception.Message
      }
      $script:ChatSettingsProbeResult = $result
      # 点一下“保存”，顺便验证设置窗口里的字段和保存逻辑
      if ($null -ne $script:PetChatSettingsSaveButton) {
        try {
          $clickArgs = New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Button]::ClickEvent)
          $script:PetChatSettingsSaveButton.RaiseEvent($clickArgs)
        } catch {
          $script:ChatSettingsProbeResult = $script:ChatSettingsProbeResult + ' save_error=' + $_.Exception.Message
        }
      }
      $script:ChatSettingsProbeFallback = New-Object System.Windows.Threading.DispatcherTimer
      $script:ChatSettingsProbeFallback.Interval = [TimeSpan]::FromMilliseconds(900)
      $script:ChatSettingsProbeFallback.Add_Tick({
        $script:ChatSettingsProbeFallback.Stop()
        if ($null -ne $script:PetChatSettingsDialog) { $script:PetChatSettingsDialog.Close() }
      })
      $script:ChatSettingsProbeFallback.Start()
    })
    $script:ChatSettingsProbeTimer.Start()
    try {
      Show-PetChatSettings
    } catch {
      $script:ChatSettingsProbeResult = 'settings_error=' + $_.Exception.Message
    }
    if ($null -ne $script:PetChatSettingsDialog) { $script:PetChatSettingsDialog.Close() }
    $chatJsonPath = Join-Path (Join-Path $env:APPDATA 'CheckinPet') 'chat.json'
    if (-not [string]::IsNullOrWhiteSpace($SmokeMarker)) {
      Set-Content -LiteralPath $SmokeMarker -Value ($script:ChatSettingsProbeResult + ' saved=' + (Test-Path -LiteralPath $chatJsonPath)) -Encoding UTF8
    }
    $window.Close()
  }
})

$window.Dispatcher.Add_UnhandledException({
  param($s, $e)
  try {
    $dir = Split-Path -Parent $script:StatePath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $safeError = $e.Exception.ToString()
    if (Get-Command Protect-PetChatSecret -ErrorAction SilentlyContinue) { $safeError = Protect-PetChatSecret $safeError }
    Add-Content -LiteralPath (Join-Path $dir 'error.log') -Value ("[" + (Get-Date -Format 's') + "] " + $safeError) -Encoding UTF8
  } catch { }
  $e.Handled = $true
})

Update-WindowLayout
try {
  [void]$window.ShowDialog()
} catch {
  $dir = Split-Path -Parent $script:StatePath
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $safeError = $_.Exception.ToString()
  if (Get-Command Protect-PetChatSecret -ErrorAction SilentlyContinue) { $safeError = Protect-PetChatSecret $safeError }
  Add-Content -LiteralPath (Join-Path $dir 'error.log') -Value ("[" + (Get-Date -Format 's') + "] " + $safeError) -Encoding UTF8
  Write-Error $_
  exit 1
}
exit 0
