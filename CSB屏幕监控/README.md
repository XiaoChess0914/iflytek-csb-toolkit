# 畅言课堂管家（CSB Client）屏幕监控 —— 一键开关

> 安装目录：`C:\Program Files (x86)\CSB_Client`（畅言课堂管家 / 科大讯飞，后端 jk.changyan.com）

## 用法

双击 `CSB-ScreenControl.ps1`（或右键「使用 PowerShell 运行」），脚本会先问一句：

```
  Y = 关闭屏幕监控（全锁死：停截屏 + 停 VNC + 锁死本机）
  N = 全部开启（恢复所有功能）
  是否关闭？(Y/N)
```

- 输入 **Y** → 关闭并锁死
- 输入 **N** → 恢复全部功能
- 没有管理员权限时会自动弹 UAC 提权，在弹出的窗口里继续执行

脚本可以重复运行：再次选 Y 会自动先清掉上一次的只读与 ACL，再重新加锁。

也可以跳过询问：

```powershell
.\CSB-ScreenControl.ps1 -Mode Disable          # 等于输入 Y
.\CSB-ScreenControl.ps1 -Mode Enable           # 等于输入 N
.\CSB-ScreenControl.ps1 -Mode Disable -DryRun  # 只预览，不改任何东西（不需要管理员）
```

## Y（关闭）具体做了什么

| 步骤 | 效果 |
| --- | --- |
| 备份 `config\CoreServiceConfig.ini` 到 `state\CoreServiceConfig.ini.orig` | 只备份一次，保留最干净的原件 |
| `[mqtt] screenShotSwitch` 改为 0 | 停掉定时截屏上传（主链路） |
| 停止并禁用服务 `csbtvnserver`（启动类型 → Disabled） | 停掉 VNC 实时看屏 |
| 结束 `CSB_TvnServer.exe`、`AssistVStream.exe` 进程 | 立即断开已建立的看屏/推流 |
| 配置文件加只读属性 + ACL 拒绝 Everyone 写入（只拒写，文件仍可正常读取） | 防止客户端把开关静默改回 1 |
| `screenshot` 目录 ACL 拒绝 Everyone 写入 | 截图落不了盘，也就传不上去 |
| `AssistVStream.exe`、`CSB_TvnServer.exe` ACL 拒绝执行 | 就算被拉起也跑不起来 |
| `CSB_QITools.exe` ACL 拒绝执行 | 停掉每日自检里的「日志包上传」（`D:\UsrReportLog\UsrReportLog.zip` 含客户端运行日志，上传后平台可下载） |
| 删除 `log\*.zip`，并给 `D:\UsrReportLog` 加拒绝写入 | 已打包的日志包清空，之后也生成不了新的 |
| 重启 `CSB_CoreService.exe` | 让新配置立即生效 |

## N（开启）具体做了什么

按 `state\journal.json` 逆序回滚：清所有 ACL 拒绝项（含 `CSB_QITools.exe` 与 `D:\UsrReportLog`）→ 去只读 → 从备份还原原始 ini → 确保 `screenShotSwitch=1` → 服务启动类型恢复为原本的 Manual → 重启 `CSB_CoreService.exe`。
被删掉的 `log\*.zip` 不会恢复，客户端下次自检时会重新生成。
没有 journal 也能用：按默认值还原（开关置 1、服务 Manual）。

## 必须知道的限制

1. **只改本机**。服务端随时可能通过 MQTT 重新下发 `screenShotSwitch=1`；只读 + ACL 只挡客户端自己改，管理员权限仍可覆盖。
2. **Y 会废掉屏幕广播/协助**（`AssistVStream.exe` 被拒绝执行），上课可能受影响。
3. **可能触发管理端告警**：心跳里带设备状态，掉线/异常老师那边可能看得见。
4. 学校/单位统一配发的设备，这类改动属于绕过管理策略——自己确认有没有这个权限，后果自负。
5. 需要 PowerShell 5.1（Win10 自带）。脚本是 UTF-8 **带 BOM**，别用记事本另存为 ANSI，否则中文乱码。
6. 日志在 `state\log.txt`，出问题时先看它。
7. 关掉 `CSB_QITools.exe` 后，课堂管家界面里的「设备体检」和平台侧的体检报告都会停；平台「下载日志」拿不到新日志包。

## 文件

```
CSB_ScreenControl\
├─ CSB-ScreenControl.ps1   唯一入口：Y 关闭 / N 开启
├─ README.md               本文件
└─ state\                  首次运行后生成：log.txt、journal.json、CoreServiceConfig.ini.orig
```

## 在别的电脑上部署

- `CSB-新设备部署提示词.txt`（桌面也有一份）：把整份内容粘给新电脑上的 DSH，它会自己写出 `CSB-ScreenControl.ps1`、校验、管理员执行并自检。
- 运行结果应满足：csbtvnserver = Stopped/Disabled、screenShotSwitch = 0、两个采集进程不在、screenshot 目录没有新增 png、5900-5909 无监听。
- 恢复：`-Mode Enable`；演练：`-DryRun`。
