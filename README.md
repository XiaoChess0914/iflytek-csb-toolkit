# iflytek-csb-toolkit — 科大讯飞「畅言课堂管家」屏幕监控解除 / 本地公告条

针对科大讯飞一体机 / 学校机房电脑上的「畅言课堂管家」（CSB Client / CSB_Client）的 Windows 本地工具合集，插 U 盘即用、不依赖安装：

- **CSB 屏幕监控开关**：一键关闭 / 恢复「定时截屏 + VNC 实时看屏 + 日志包上传」，带备份与可逆还原。
- **本地公告条**：在屏幕顶部 / 中间 / 底部显示滚动公告（半透明背景 + 纯白文字，纯本机叠加层）。
- **启动菜单**：双击用数字选择以上功能。

> 本项目只用于学习、研究以及管理**你自己有权管理的设备**。学校统一管控的终端请先确认学校规定：关闭监控可能触发管理端告警、影响课堂功能，后果自负。

![公告条预览](公告条/preview.png)

## 快速开始

环境：Windows 10 / 11，自带 PowerShell 5.1。无需安装任何依赖。

1. 把整个 `iflytek-csb-toolkit` 文件夹拷到 U 盘、桌面或任意目录（所有路径都是相对的）。
2. 双击 `启动菜单.cmd`，按数字选择功能。
3. 也可以直接运行对应目录里的 `.cmd` / `.ps1`。

## 模块一：CSB 屏幕监控开关

目录：`CSB屏幕监控\`

双击 `CSB屏幕监控开关.cmd`，脚本会先问一句：

```
  Y = 关闭屏幕监控（全锁死：停截屏 + 停 VNC + 锁死本机）
  N = 全部开启（恢复所有功能）
  是否关闭？(Y/N)
```

没有管理员权限时会自动弹 UAC 提权。

**Y（关闭）做了什么**

| 步骤 | 效果 |
| --- | --- |
| 备份 `config\CoreServiceConfig.ini` 到 `state\CoreServiceConfig.ini.orig` | 只备份一次，保留最干净的原件 |
| `[mqtt] screenShotSwitch` 改为 0 | 停掉定时截屏上传（主链路） |
| 停止并禁用服务 `csbtvnserver`（启动类型 → Disabled） | 停掉 VNC 实时看屏 |
| 结束 `CSB_TvnServer.exe`、`AssistVStream.exe` 进程 | 立即断开已建立的看屏 / 推流 |
| 配置文件加只读属性 + ACL 拒绝 Everyone 写入 | 防止客户端把开关静默改回 1 |
| `screenshot` 目录 ACL 拒绝 Everyone 写入 | 截图落不了盘，也就传不上去 |
| `AssistVStream.exe`、`CSB_TvnServer.exe` ACL 拒绝执行 | 就算被拉起也跑不起来 |
| `CSB_QITools.exe` ACL 拒绝执行 | 停掉每日自检里的「日志包上传」 |
| 删除 `log\*.zip`，并给 `D:\UsrReportLog` 加拒绝写入 | 已打包的日志包清空，之后也生成不了新的 |
| 重启 `CSB_CoreService.exe` | 让新配置立即生效 |

**N（开启）做了什么**

按 `state\journal.json` 逆序回滚：清所有 ACL 拒绝项 → 去只读 → 从备份还原原始 ini → 确保 `screenShotSwitch=1` → 服务启动类型恢复 → 重启 `CSB_CoreService.exe`。被删掉的 `log\*.zip` 不会恢复，客户端下次自检会重新生成。

**命令行参数**

```powershell
.\CSB-ScreenControl.ps1                      # 交互询问 Y/N
.\CSB-ScreenControl.ps1 -Mode Disable        # 直接关闭
.\CSB-ScreenControl.ps1 -Mode Enable         # 直接恢复
.\CSB-ScreenControl.ps1 -Mode Disable -DryRun # 只预览，不改任何东西（不需要管理员）
.\CSB-ScreenControl.ps1 -InstallDir "D:\CSB_Client"  # 客户端装在别处时
```

**必须知道的限制**

1. 只改本机。服务端随时可能通过 MQTT 重新下发 `screenShotSwitch=1`；只读 + ACL 只挡客户端自己改，管理员权限仍可覆盖。
2. 关闭后屏幕广播 / 协助也会失效（`AssistVStream.exe` 被拒绝执行），上课可能受影响。
3. 可能触发管理端告警：心跳里带设备状态，掉线 / 异常老师那边可能看得见。
4. 学校重装或升级客户端后配置会被覆盖，需要重跑一次。
5. 日志在 `state\log.txt`，出问题时先看它。
6. 脚本是 UTF-8 **带 BOM**，别用记事本另存为 ANSI；`.cmd` 是 GBK，Windows 下可正常显示中文。

更详细的说明见 [CSB屏幕监控/README.md](CSB屏幕监控/README.md)。

## 模块二：本地公告条

目录：`公告条\`

> 公告条是**本机桌面叠加层**（TopMost 无边框窗口），只在本机屏幕显示，**不接入、不修改学校的公告 / 告示栏系统**，也不走网络。

| 入口 | 作用 |
| --- | --- |
| `本地公告.cmd` | 双击后输入文字，立刻显示 |
| `自定义公告.cmd` | 读取同目录 `公告文字.txt`（记事本改完保存即可） |
| `学校样式公告.cmd` | 顶部半透明背景 + 纯白滚动文字，停留时长按文字长度自动算 |

- 背景半透明、文字 100% 不透明（两层窗口 + `TransparencyKey` 实现）。
- 文字纯白、微软雅黑加粗，从右往左滚动（187.5 px/s）。
- `-Auto` 按文字长度计算停留时间，保证整段至少完整滚过一遍。
- 按 `Esc` 可提前关闭。

**命令行示例**

```powershell
.\LocalNotice.ps1 -Text "这是一条公告" -Auto -Position bottom
.\LocalNotice.ps1 -TextFile "公告文字.txt" -Auto -Position top
.\LocalNotice.ps1 -Preset school -Auto
.\LocalNotice.ps1 -Text "固定 30 秒" -Seconds 30 -BgAlpha 0.4 -Position center
.\LocalNotice.ps1 -Text "不滚动" -NoScroll -Position top -DryRun
```

**可用参数**

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `-Text` | 本机测试文字 | 直接指定公告文字 |
| `-TextFile` | — | 从文件读取（支持 UTF-8 / UTF-8 BOM / GBK，多行合并） |
| `-Seconds` | 8 | 停留秒数 |
| `-Auto` | 关 | 按文字长度自动计算停留时间 |
| `-Position` | center | `center` / `bottom` / `top` |
| `-NoScroll` | 关 | 不滚动，居中显示 |
| `-Color` / `-Size` | `#FFFFFF` / 34 | 文字颜色 / 字号 |
| `-BgColor` / `-BgAlpha` | `#203040` / 0.7 | 背景色 / 背景透明度 |
| `-Preset` | none | `school` = 顶部 + 32 号字 + 白色滚动 |
| `-DryRun` | 关 | 只输出文字宽度与预计秒数，不显示窗口 |

## 在另一台设备上部署

`CSB屏幕监控\CSB-新设备部署提示词.txt` 是一份给另一台 Windows 电脑上的 AI 助手（DSH）用的整段提示词：粘贴后它会写出脚本、校验语法、提权执行并自检。手动部署的话直接拷贝整个文件夹即可。

部署后自检应满足：`csbtvnserver` = Stopped/Disabled、`screenShotSwitch = 0`、两个采集进程不在、`screenshot` 目录没有新增 png、5900-5909 无监听。

## 目录结构

```
iflytek-csb-toolkit/
├─ 启动菜单.cmd                     双击打开菜单
├─ 使用说明.txt                     原始使用说明
├─ CSB屏幕监控/
│  ├─ CSB屏幕监控开关.cmd            入口（双击运行）
│  ├─ CSB-ScreenControl.ps1         核心脚本：Y 关闭 / N 恢复
│  ├─ CSB-新设备部署提示词.txt        给新设备上的 AI 助手用的整段提示词
│  └─ README.md                     屏幕监控模块详细说明
├─ 公告条/
│  ├─ 本地公告.cmd / 自定义公告.cmd / 学校样式公告.cmd
│  ├─ LocalNotice.ps1               公告条核心脚本
│  ├─ 公告文字.txt                   自定义公告的文字文件
│  └─ preview.png                   效果预览
├─ README.md
└─ LICENSE.txt
```

首次运行屏幕监控脚本后会生成 `CSB屏幕监控\state\`（`log.txt`、`journal.json`、原始配置备份），**不要删**，还原时要用。

## 常见问题（FAQ）

**Q：科大讯飞一体机的屏幕控制 / 畅言课堂管家屏幕监控怎么解除？**

A：在目标电脑上用管理员身份运行 `CSB屏幕监控\CSB屏幕监控开关.cmd`，输入 `Y` 即可关闭并锁死：定时截屏（`screenShotSwitch=0`）、VNC 实时看屏（服务 `csbtvnserver`、`CSB_TvnServer.exe`、`AssistVStream.exe`）和日志包上传（`CSB_QITools.exe`）。输入 `N` 按备份还原。详见[模块一](#模块一csb-屏幕监控开关)与 [CSB屏幕监控/README.md](CSB屏幕监控/README.md)。

**Q：怎么关闭畅言课堂管家的实时看屏 / 定时截屏 / 日志上传？**

A：同上，三个功能由同一个脚本一起开关，也可以只 `-DryRun` 预览不改动。`5900-5909` 端口、`screenshot` 目录、`D:\UsrReportLog` 都会随之处理。

**Q：学校电脑上的电子公告栏 / 告示栏可以自己显示文字吗？**

A：`公告条\` 里的脚本用本机置顶窗口显示滚动公告（文字纯白、背景半透明、按 `Esc` 关闭）。它只是本机屏幕叠加层，**不接入、不修改学校的公告通道**。

**Q：为什么在搜索引擎里搜不到这个项目？**

A：GitHub 仓库只按名称、简介、Topics 和 README 建立索引，新仓库被 Bing / Google 收录通常要几天到几周。直接搜仓库名 `iflytek-csb-toolkit` 或「畅言课堂管家 屏幕监控」即可在 GitHub 内找到（搜索时加 `in:readme` 或 `in:description` 更准）。

## 关键词

中文：科大讯飞、讯飞、一体机、畅言课堂管家、屏幕监控、实时看屏、定时截屏、VNC、日志包上传、解除、关闭、恢复、公告条、电子公告栏、滚动公告、学校电脑。

English: iFlytek, Changyan, CSB Client, CSB_Client, classroom manager, screen monitor, disable, uninstall, notice bar, Windows, PowerShell.

## 免责声明

- 本项目按「现状」提供，不附带任何明示或暗示的担保。
- 请仅在你自己拥有或已获授权管理的设备上使用。在受管终端上关闭监控可能违反学校 / 单位的规定，并可能触发管理端告警；由此产生的一切后果由使用者自行承担。
- 本项目与科大讯飞股份有限公司及「畅言课堂管家」无任何关联，涉及的商标与软件名称归其各自权利人所有。

## License

[MIT](LICENSE.txt)

---

**English**: A small Windows toolkit for iFlytek "Changyan Classroom Manager" (CSB_Client): a reversible PowerShell switch that disables screenshot upload / VNC screen-view / log-upload services on a machine you administer, plus a local screen-overlay notice bar. For authorized administration and educational use only; use at your own risk.
