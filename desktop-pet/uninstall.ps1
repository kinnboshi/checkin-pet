# 打卡小猫 · 卸载脚本
# 只做三件事：取消开机自启、可选清除本机数据、提示你删除程序文件夹。
# 不会自动删除程序文件，也不会静默删数据。

[CmdletBinding()]
param(
  [string]$StartupDir = ([Environment]::GetFolderPath('Startup')),
  [string]$DataDir = (Join-Path $env:APPDATA 'CheckinPet'),
  [string]$MutexName = 'Local\CheckinPetDesktopSingleton',
  [switch]$RemoveData,
  [switch]$NoPrompt,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Write-Step {
  param([string]$Text)
  Write-Host ('  - ' + $Text)
}

Write-Host ''
Write-Host '打卡小猫 · 卸载'
Write-Host '================'

# 1) 桌宠还在运行就先别动数据，避免退出时又写回去
$running = $false
try {
  $mutex = [System.Threading.Mutex]::OpenExisting($MutexName)
  $mutex.Dispose()
  $running = $true
} catch [System.Threading.WaitHandleCannotBeOpenedException] {
  $running = $false
} catch {
  $running = $true
}
if ($running) {
  if (-not $DryRun) {
    Write-Host ''
    Write-Host '桌宠还在运行。请先右键小猫 →「退出」，然后再运行这个脚本。' -ForegroundColor Yellow
    Write-Host '（没有删除任何东西。）'
    exit 1
  }
  Write-Step '桌宠正在运行；dry-run 只预览，不会改动数据'
}

# 2) 开机自启
$link = Join-Path $StartupDir '打卡小猫.lnk'
if (Test-Path -LiteralPath $link) {
  if ($DryRun) {
    Write-Step ('[dry-run] 会删除开机自启：' + $link)
  } else {
    Remove-Item -LiteralPath $link -Force
    Write-Step ('已取消开机自启：' + $link)
  }
} else {
  Write-Step '没有找到开机自启快捷方式（可能已经关了）'
}

# 3) 数据目录
if (Test-Path -LiteralPath $DataDir) {
  $bytes = (Get-ChildItem -LiteralPath $DataDir -Recurse -File -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
  if ($null -eq $bytes) { $bytes = 0 }
  Write-Host ''
  Write-Host ('数据目录：' + $DataDir + '（约 ' + [math]::Round($bytes / 1KB, 0) + ' KB）')
  Write-Host '里面是打卡记录、日记、对话历史，以及明文保存的 API Key。'

  if (-not $RemoveData -and -not $NoPrompt) {
    $answer = Read-Host '要连数据一起删除吗？输入 y 确认（直接回车 = 保留）'
    if ($answer -match '^(?i)y') { $RemoveData = $true }
  }

  if ($RemoveData) {
    if ($DryRun) {
      Write-Step '[dry-run] 会把数据目录移到回收站'
    } else {
      try {
        Add-Type -AssemblyName Microsoft.VisualBasic
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory(
          $DataDir,
          [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
          [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin
        )
        Write-Step '数据已移到回收站（需要的话可以还原）'
      } catch {
        $suffix = '.deleted-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
        Rename-Item -LiteralPath $DataDir -NewName ((Split-Path -Leaf $DataDir) + $suffix)
        Write-Step ('没能移到回收站，已改名保留：' + $DataDir + $suffix)
      }
    }
  } else {
    Write-Step ('数据保留在：' + $DataDir)
  }
} else {
  Write-Step '没有找到数据目录，可能已经删过了'
}

Write-Host ''
Write-Host '程序文件没有自动删除。现在可以手动删除整个项目文件夹（包括 desktop-pet 和 tools）。'
if ($DryRun) { Write-Host '（这是 dry-run，没有做任何实际修改。）' }
Write-Host ''
