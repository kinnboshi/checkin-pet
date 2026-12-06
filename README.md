# 打卡小猫 · Checkin Pet

> 一只盖在所有窗口最上面的小黑猫：你把今天的事勾掉，它记分、写日记、偶尔撒个娇；
> 断签几天回来，它先说「回来就好」。
>
> A tiny always-on-top desk cat for Windows that makes checking in on your goals a little less lonely.

![面板](docs/panel.png)

## 关于这个项目

- **产品设计 / 需求拆解 / 验收与迭代**：杨金婷（西安外国语大学 日语专业，2027 届）
- **编码实现**：借助 AI 编程工具完成；我负责定义需求、排优先级、逐项验收和推动修复
- 这是一个**求职作品集项目**，不是商业产品。做它是因为我自己备考时打卡总断，想要一只有反馈、不唠叨的猫

> 欢迎提 Issue 交流；如果你也在用，告诉我哪条功能最有用。

## 它是什么

打卡小猫是一个 **Windows 桌面宠物 + 习惯打卡工具**。没有账号、没有云同步、不弹通知轰炸：
双击 `desktop-pet\start-pet.vbs`，一只猫出现在屏幕角落；点它展开面板，勾掉今天的条目，
它会在 23:00 写一篇带数字的日记，在 20:30 轻轻提醒你一次，剩下的时间自己玩、自己撒娇。

它不试图「管理」你。积分不够也能摸猫，断签回来有欢迎礼，没来的日子会被如实记下来——
但不影响你明天重新开始。

## 功能

- **打卡清单**：按科目分组，勾一条 +10 积分；条目、科目都可以在面板里增删改。
- **目标**：每日任务（3 条 +20）；自己写的周目标（+40）和月目标（+100），跨周/跨月自动换新。
- **每日评分**：打卡 40 + 完成度 20 + 临时任务 20 + 照顾 10 + 连续 10。
  没来的日子记 0 分并画成灰点，周/月平均分不再只统计「你来过的日子」。
- **断签回归**：隔 2 天以上回来，当天第一条额外 +15；猫会说「你 N 天没来了…先勾一条」。
- **20:30 提醒**：只在今天一条没打时提醒一次，右键可关。
- **照顾**：喂食 / 洗漱 / 玩耍，积分不够也能照顾，只是记一笔「先欠着」。
- **等级**：每 100 分升一级，每级给一个称号（会蹭头、会翻肚皮、会踩奶……），升级时猫会当场说一句。
- **日记**：23:00 按当天数据写——差几条、连续几天、明天先勾哪条，而不是每天同一句模板。
- **桌宠**：拖拽、摔倒、贴边探头、眼神跟随、转晕、开机黑洞登场、完成周目标盖猫爪印。
- **撒娇配音**：三个预生成的本地音色包（Xiaoyi / Xiaoxiao / Xiaobei），离线播放，不联网。
- **对话**：接任意 OpenAI 兼容接口。它知道今天的进度、连续天数、周/月目标和最近一篇日记，
  可以直接说「英语单词打完了」「这周想读完一本书」，它会调用工具替你打卡、查进度、加目标。
  可选「看屏幕」，把当下一帧截图随问题发给模型。

## 截图

| | |
|---|---|
| ![面板](docs/panel.png) | ![对话](docs/chat.png) |
| 面板：今日评分、本周分数、目标和日记 | 对话：它知道今天还差什么 |
| ![周记录](docs/report-week.png) | ![撒娇](docs/coquette.png) |
| 记录：灰点是没来的日子，平均分含缺勤 | 撒娇：歪头、甩尾巴、小声念一句 |

更多界面见 [`docs/`](docs/)。

## 运行环境

- Windows 10 / 11
- Windows PowerShell 5.1（系统自带，不需要安装 .NET SDK）
- 可选：Node.js ≥ 18，仅在重新生成配音包时需要
- 可选：OpenAI 兼容接口的 API Key，仅对话功能需要

## 快速开始

1. 下载本仓库（`Code → Download ZIP`）或 `git clone`。
2. 双击 `desktop-pet\start-pet.vbs`，小猫出现在屏幕右下角。
3. 右键小猫 →「开机自启」，让它下次自己出现。
4. 想聊天：右键 →「对话」→「对话设置…」，填接口地址、模型和 Key。

首次启动会在 `%APPDATA%\CheckinPet\` 下创建 `state.json`。**删掉它等于重新领养**；
想备份就备份这个文件。

详细用法（每个动作、动画、菜单、数据字段）见 **[docs/USAGE.md](docs/USAGE.md)**。

## 对话与 API

默认接 DeepSeek（`https://api.deepseek.com` + `deepseek-flash`），也可以填任何 OpenAI 兼容接口：

- `https://api.openai.com/v1`
- `https://dashscope.aliyuncs.com/compatible-mode/v1`
- `http://127.0.0.1:11434/v1`（Ollama / LM Studio，可不填 Key）

Key 的取用顺序：`chat.json` 里的 `apiKey` → 环境变量（默认 `DEEPSEEK_API_KEY`）→ 本机 DSH
（DeepSeek Harness，如果你装了）登录的 DeepSeek Key，**只发给 `*.deepseek.com`**。
自定义接口请自己填 Key，或把 `apiKeyEnv` 改成别的变量名。

看屏幕需要支持图片输入的模型；截图只随这一句话发出去，不落盘。

![对话设置](docs/chat-settings.png)

## 数据与安全

所有数据都在本机 `%APPDATA%\CheckinPet\`：

| 文件 | 内容 |
|---|---|
| `state.json` | 打卡、积分、目标、评分、日记（纯文本 JSON） |
| `chat.json` | 接口地址、模型、**明文 API Key**、截图设置 |
| `chat-history.json` | 最近 12 条对话 |
| `error.log` | 报错日志（写入时会把 `sk-…`、`Bearer …` 打码） |

需要注意的几点：

- Key 是**明文**存在本机，没有加密；建议用单独的、有额度限制的 Key。
- 开启「看屏幕」时，**整屏截图**会发给所配置的接口；密码管理器、网银这类界面不要开着让它看。
- 对话的工具能打开软件/网址/文件、控制播放，也能改打卡数据；它没有删除、安装、关机这类工具。
  屏幕内容可能影响模型判断，不要在开着敏感窗口时使用工具类指令。
- 不要把 `chat.json`、`state.json`、`error.log` 直接发给别人或贴进 issue。

完整的威胁模型、已知取舍和漏洞报告方式见 **[SECURITY.md](SECURITY.md)**。

## 卸载

1. 右键小猫 →「退出」。
2. 运行 `desktop-pet\uninstall.ps1`：
   - 双击 `desktop-pet\uninstall.cmd`，或在 PowerShell 里：

     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File desktop-pet\uninstall.ps1
     ```

   - 它会取消开机自启，并询问要不要连数据一起删（**默认保留**；选择删除时数据会移入回收站，可以还原）。
3. 删除整个项目文件夹。

数据都在 `%APPDATA%\CheckinPet`：打卡记录、日记、对话历史，以及明文保存的 API Key。
不想留就选删除；只想清 Key 也可以只删 `chat.json`。

## 开发与测试

```powershell
# 数据层（无界面）：219 项断言
powershell -NoProfile -File tools\pet-core-test.ps1

# 对话模块（无界面）：提示词、工具、配置、打码
powershell -NoProfile -File tools\pet-chat-test.ps1

# 配音兜底链路
powershell -NoProfile -File tools\pet-voice-check.ps1

# 桌宠自检（会短暂弹出窗口，约 2 秒后自动关闭）
powershell -NoProfile -STA -File desktop-pet\pet-app.ps1 -SelfTest -SmokeMarker "$env:TEMP\pet-selftest.txt"
```

界面截图也可以由程序自己生成（不联网）：

```powershell
powershell -NoProfile -STA -File desktop-pet\pet-app.ps1 -PanelProbe -ProbeOut "$env:TEMP\pet-shots"
powershell -NoProfile -STA -File desktop-pet\pet-app.ps1 -ReportProbe -ProbeOut "$env:TEMP\pet-shots"
```

## 目录结构

```text
desktop-pet/
  pet-core.ps1      数据与规则（打卡、积分、评分、目标、日记），无界面，可单测
  pet-app.ps1       透明置顶窗口、面板、动画、菜单
  pet-chat.ps1      对话输入栏、气泡、API、工具、看屏幕
  pet-report.ps1    记录窗口与周/月/年图表
  pet-entrance.ps1  开机登场动画
  pet-stamp.ps1     猫爪印与周记录批条
  start-pet.vbs     无控制台启动
  uninstall.ps1     卸载：取消开机自启 + 可选清数据（进回收站）
  uninstall.cmd     双击运行卸载脚本
  voice/            预生成的撒娇配音（每个音色一个目录）
tools/
  pet-core-test.ps1  数据层测试
  pet-chat-test.ps1  对话模块测试
  pet-voice-check.ps1 配音兜底测试
  make-pet-voice.mjs  重新烘配音（需要 Node.js）
docs/
  USAGE.md           详细使用手册
  *.png              界面截图（由探针生成，非真实用户数据）
```

## 已知限制

- 仅 Windows；数据不加密、不跨设备同步。
- 提醒是气泡，桌宠没在运行就收不到；没有系统 Toast / 托盘通知。
- 对话只有最近 12 条上下文，回复限 44 字；聊天回复不会朗读（只有撒娇台词有配音）。
- 看屏幕是单帧截图，连续动作看不到。

## 许可

代码以 [MIT](LICENSE) 发布。撒娇配音由 Microsoft Edge 的神经网络音色预生成，
重新分发前请自行确认适用于你的场景；也可以用 `tools/make-pet-voice.mjs` 换成别的音色。
