# TOPPING DX1 II 锁屏待机 / 解锁唤醒

> 版本 v1.1
> 环境：Windows 10/11 + 自带 PowerShell 5.1，无第三方依赖，无需管理员权限

## 0. 功能

- **电脑锁屏 → DX1 II 进入待机**
- **电脑解锁 → DX1 II 唤醒**
- 触发源只有这一个：锁屏状态变化。没有定时器、不检测播放状态、不监听声音。
- 安装脚本只做两件事：登记一条当前用户的自启项、启动监听程序。**它不向设备发送任何命令，也不修改任何设备设置、音频/驱动设置或电源设置。**

---

## 1. 为什么必须由系统事件驱动，而不是靠设备自带的"自动待机"

### 1.1 手册的定义

《DX1 II 使用说明 V1.2》第 14 页 5.1 节：

> 设备可根据输入信号状态自动开机或进入待机……**是否进入自动待机，取决于前端设备是否停止输出数字信号**。电脑暂停播放时通常仍会输出信号，因此不会触发待机；电脑关机或进入待机后，设备可随之自动待机，并在信号恢复后自动开机。

即判定条件是"数字输入上还有没有有效信号"，`A01 / A05 / A10` 只是超时时间。

### 1.2 电脑"暂停播放"在 USB 上仍然是"有信号"

UAC 音频流是**等时传输**：端点一旦开流，主机每毫秒都要发一个数据包；播放器暂停时只是把包里的**采样值填 0（静音）**，包、包长、时钟照发。对 DAC 来说这是持续有效的数字信号，不是"信号消失"。

接收端认为"没信号"只有三种情况：

1. 主机把接口切到 **alternate setting 0**（程序真正关掉了音频流）；
2. 主机让设备进入 **USB Suspend**；
3. 主机关机 / 拔线。

现实中第 1 条几乎不会发生：播放器、浏览器、通话软件、系统音效混音器，以及驱动的 ASIO 通道都会长期持有端点。因此在这类电脑上，**只要机器开着，USB 上就一直有"有效信号"**，靠信号电平判定的 A01 永远不会到期。

### 1.3 结论

放弃"让设备自己判断"，改由操作系统事件显式命令设备切换状态。锁屏/解锁是确定性事件，与音频流状态无关，也不受驱动、播放器行为影响。

---

## 2. 总体方案

```
┌──────────────────────────── Windows 侧 ────────────────────────────┐
│                                                                    │
│  [1] 锁屏检测        [2] 状态机（唯一触发源）      [3] 命令下发      │
│  wtslock.cs    →     dx1lock.ps1（1000 ms 轮询）→   dx1lib.ps1       │
│  WTSQuerySession     flags 变化才动作              ↓               │
│  Information         LOCK   → Set-Dx1Standby    hidlib.cs           │
│  (WTSSessionInfoEx)  UNLOCK → Set-Dx1Wake       WriteFile 17 字节   │
│                                                      ↓              │
└──────────────────────────────────────────────────────┼──────────────┘
                                                       ↓
                                        USB HID 接口 MI_04（控制通道）
                                                       ↓
                                          DX1 II  待机 / 唤醒
```

- **边沿触发**：只在锁屏状态翻转时发一次命令，不是每次轮询都发。
- **不依赖驱动**：直接走 HID 控制接口，免驱模式下（MI_04 存在即可）也能工作。
- **不改设备配置**：只发两条运行态命令（待机 / 唤醒），不写任何设置项。

---

## 3. 锁屏检测原理

### 3.1 接口

`wtslock.cs` 调用 WTS API 读取当前会话的锁屏标志：

```c
// WTSSessionInfoEx = 25, WTS_CURRENT_SESSION = -1
WTSQuerySessionInformationW(WTS_CURRENT_SESSION, WTSSessionInfoEx, out buf, out bytes);
// 返回 WTSINFOEX_LEVEL1_W：
//   偏移 0 : DWORD Level（=1）
//   x64: SessionId@8   SessionState@12   SessionFlags@16
//   x86: SessionId@4   SessionState@8    SessionFlags@12
// 读完必须 WTSFreeMemory(buf)
```

### 3.2 极性（必须按这个语义判断）

```c
#define WTS_SESSIONSTATE_LOCK    0
#define WTS_SESSIONSTATE_UNLOCK  1
```

**未锁屏 = 1，锁屏 = 0**，即 `IsLocked = (SessionFlags == 0)`。

未锁屏时缓冲区开头（共 232 字节）：

```
01000000 00000000 01000000 00000000 01000000 ...
Level=1  SessionId=1  SessionState=0  SessionFlags=1  WinStationName='Console'
```

连续 15 秒、每 500 ms 采样，未锁屏恒为 `flags=1`，无抖动，可以安全做边沿检测。

### 3.3 轮询周期

默认 **1000 ms**：锁屏到动作的延迟上限 1 秒，可用 `-PollMs 400` 缩短到 0.4 秒。一次 API 调用加一次整数比较，开销可忽略。不用事件/服务，避免权限与注册问题（普通用户即可运行）。

---

## 4. 设备控制协议原理

设备没有文档化本地 API，官方网页面板 <https://home.toppingaudio.com/> 通过 **WebHID** 直接向设备发命令。下列协议由该站点的打包脚本还原，脚本用 C# + Win32 HID API 原样实现。

### 4.1 目标接口

| 项 | 值 |
| --- | --- |
| 设备 | `USB\VID_152A&PID_8750`（TOPPING DX1 II） |
| 控制接口 | **MI_04**（HID，IN=17 字节 / OUT=17 字节） |
| 设备路径 | `\\?\hid#vid_152a&pid_8750&rev_0319&mi_04#...#{4d1e55b2-f16f-11cf-88cb-001111000030}` |
| 另一接口 | MI_05 = consumer control（音量键等），与本功能无关 |

### 4.2 帧格式（17 字节）

```
偏移  0     1     2     3      4      5       6-7         8-11          12-13   14  15  16
    00    22    33   proto  total  cur   cmd(hi,lo)   data(31..0)       crc    66  77  00
```

| 字段 | 说明 |
| --- | --- |
| `00` | HID report ID |
| `22 33` | 同步头（固定） |
| `proto` | 协议版本，实测 `0x20` |
| `total / cur` | 分帧总数 / 当前帧号，单帧命令为 `01 01` |
| `cmd` | 16 位命令码，大端 |
| `data` | 32 位参数，大端 |
| `crc` | 16 位 CRC，**可填 `00 00`，设备接受并自行重算** |
| `66 77 00` | 帧尾（固定） |

CRC 规格：多项式 `0xA001`（反射 CRC-16/MODBUS），初值 `0xFFFF`，覆盖 `proto..data` 共 9 字节，低字节在前。脚本直接留 0，无需实现。

### 4.3 用到的命令码

| 命令 | 码值 | data | 含义 |
| --- | --- | --- | --- |
| `dx1State` | `0x7100` = 28928 | `2` | **进入待机** |
| `dx1State` | `0x7100` = 28928 | `1` | **回到工作 / 唤醒** |
| `dx1AutoStandby` | `0x7900` = 30976 | `0` | 打开设备自动待机 |
| `dx1AutoStandby` | `0x7900` = 30976 | `1` | 关闭设备自动待机 |
| `heartbeat` | `0x111A` = 4378 | `1` | 网页面板保活，脚本忽略 |
| `upload` | `0x1106` = 4358 | `readNack=0x10` | 触发设备回吐 78 帧状态转储（PEQ 等参数，未解析） |

本方案只用 `dx1State` 两个值，**从不发送 `dx1AutoStandby`**，即不改变设备自动待机配置。

### 4.4 实际下发字节

```
待机 : 00 22 33 20 01 01 71 00 00 00 00 02 00 00 66 77 00
唤醒 : 00 22 33 20 01 01 71 00 00 00 00 01 00 00 66 77 00
```

设备会把收到的帧回显到 IN 端点并补上正确 CRC。回显只表示总线写成功，不是 ACK。

### 4.5 实现要点（`hidlib.cs` 已处理）

1. `HidP_GetCaps` 成功返回 NTSTATUS `0x00110000`（`HIDP_STATUS_SUCCESS`），不是 0。
2. 本机 `HidD_SetOutputReport` 恒返回 `False`，必须用 `CreateFile` + `WriteFile` 写 17 字节原始报告。
3. 写用普通句柄；读回显必须用 `FILE_FLAG_OVERLAPPED` 打开，否则 `ReadFile` 阻塞。
4. 设备切换状态瞬间会短暂重新枚举 USB，紧随其后的写可能失败（`ERROR_NO_SUCH_DEVICE`），`Send-Dx1Cmd` 内置最多 8 次重试，每次重新枚举路径、间隔 400 ms。

---

## 5. 文件清单

```
dx1/out/
├─ 说明.md          本文档
├─ install.cmd      安装入口（推荐：双击或 cmd 里执行）
├─ install.ps1      安装实现：写自启项 + 启动监听（不碰设备）
├─ uninstall.cmd    卸载入口
├─ uninstall.ps1    卸载实现：结束监听 + 删自启项
└─ scripts/
   ├─ dx1lock.ps1   主程序：锁屏状态机（唯一触发源）
   ├─ wtslock.cs    锁屏检测（WTS API 封装）
   ├─ dx1lib.ps1    命令封装：帧构造 + 重试 + 待机/唤醒
   ├─ hidlib.cs     HID 底层：枚举 / 打开 / 读写 report
   ├─ dx1lock.vbs   无窗口启动器（自启项调用）
   ├─ dx1lock.cmd   命令行启动器（前台调试）
   ├─ dx1ctl.ps1    手动控制 / 诊断工具
   └─ dx1ctl.cmd    手动控制入口
```

| 文件 | 大小 | 职责 |
| --- | --- | --- |
| `scripts/dx1lock.ps1` | 2.4 KB | 每 1000 ms 读一次锁屏状态，翻转时调 `Set-Dx1Standby` / `Set-Dx1Wake`；单实例互斥体；写日志；启动时若已锁屏立即待机 |
| `scripts/wtslock.cs` | 1.6 KB | `WtsState.RawFlags()` / `WtsState.IsLocked()`（= `flags==0`） |
| `scripts/dx1lib.ps1` | 1.8 KB | `New-Dx1Payload` / `Send-Dx1Cmd`（8 次重试）/ `Set-Dx1Standby` / `Set-Dx1Wake` / `Set-Dx1AutoStandby`（后者本方案不调用） |
| `scripts/hidlib.cs` | 9.8 KB | `HidDev.FindPaths/Open/Close/Info/WriteSync/Listen`，P/Invoke hid.dll、setupapi、kernel32 |
| `scripts/dx1lock.vbs` | 0.3 KB | `WScript.Shell.Run` 以窗口 0 隐藏启动 `dx1lock.ps1` |
| `scripts/dx1lock.cmd` | 0.3 KB | 命令行启动（前台可见日志） |
| `scripts/dx1ctl.ps1` | 4.0 KB | `-Action standby/wake/auto-on/auto-off/listen/raw/info`，可解析设备回包 |
| `scripts/dx1ctl.cmd` | 0.2 KB | 上述脚本的命令行入口 |

所有脚本用 `$PSScriptRoot` / `%~dp0` 定位同目录伙伴文件，整个目录可以整体搬到别处（搬动后重新运行一次安装即可更新自启路径）。

---

## 6. 安装

### 6.1 一键安装

在 `out` 目录双击 **`install.cmd`**，或在 cmd / PowerShell 中执行：

```cmd
cd /d D:\Desktop\DSH-Workspace\dx1\out
install.cmd
```

输出示例：

```
[1/2] autostart registered: wscript.exe "D:\Desktop\DSH-Workspace\dx1\out\scripts\dx1lock.vbs"
[2/2] watcher running, pid=23108

Done. Lock the screen to test (standby), unlock to wake.
```

安装脚本做的事，只有两件：

1. 在当前用户的 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` 下写一条 `DX1 Lock Standby`，实现登录自启；
2. 立即后台启动监听程序。

它**不会**：向设备发任何命令、改设备菜单设置、改音频/驱动/电源设置、改系统执行策略、创建计划任务、要求管理员权限。

### 6.3 确认已生效

```powershell
# 自启项
reg query "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v "DX1 Lock Standby"

# 进程（应只有 1 个）
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { \$_.CommandLine -like '*dx1lock.ps1*' } | Select-Object ProcessId,CreationDate"

# 日志（每次启动/锁屏/解锁都会追加一行）
type D:\Desktop\DSH-Workspace\dx1\out\scripts\dx1lock.log
```

然后按 `Win+L` 锁屏 → 设备应立即待机；解锁 → 设备应立即唤醒。

### 6.4 卸载

在 `out` 目录执行 **`uninstall.cmd`**（或 `powershell -NoProfile -ExecutionPolicy Bypass -File .\uninstall.ps1`）：

- 结束监听进程；
- 删除 `DX1 Lock Standby` 自启项。

卸载不影响设备当前状态；如设备处于待机，可执行 `scripts/dx1ctl.cmd wake` 让它恢复。

## 7. 日常使用

| 操作 | 命令（在 `out` 目录下） |
| --- | --- |
| 手动待机 | `scripts/dx1ctl.cmd standby` |
| 手动唤醒 | `scripts/dx1ctl.cmd wake` |
| 关闭设备自动待机 | `scripts/dx1ctl.cmd auto-off` |
| 打开设备自动待机 | `scripts/dx1ctl.cmd auto-on` |
| 看设备回包（诊断） | `scripts/dx1ctl.cmd listen -Seconds 10` |
| 发任意命令 | `scripts/dx1ctl.cmd raw -Cmd 0x7100 -Data 2` |
| 查看接口信息 | `scripts/dx1ctl.cmd info` |
| 前台调试（只记日志不动作） | `scripts/dx1lock.cmd -DryRun -RunSeconds 20` |

`dx1lock.ps1` 参数：`-Log <路径>`（默认脚本同目录 `dx1lock.log`）、`-PollMs <毫秒>`（默认 1000）、`-DryRun`、`-RunSeconds <秒>`。

---

## 8. 限制与注意事项

1. **只认"锁屏"**。屏保只关屏不锁定时不触发；关机/睡眠时未发待机命令（设备会随 USB 断连自行断电）。
2. **单实例**：`Local\DX1LockStandby` 互斥体防重复启动；进程异常退出不会自动重启（普通权限做不了"失败重启"计划任务；可把 `dx1lock.vbs` 快捷方式放进"启动"文件夹兜底）。
3. **锁屏到动作 ≤ 1 秒**（默认轮询间隔），期间设备仍在出声；想更快可用 `-PollMs 400` 启动。
4. **设备菜单 5.1 的自动待机建议保持 AOF（关闭）**，否则锁屏待机后设备可能又按自己的计时逻辑动作，行为不直观。本方案不会替你去改它，需要时用 `scripts/dx1ctl.cmd auto-off` 或设备菜单设置。
5. 设备切换状态时会瞬时重新枚举 USB，期间音频软件可能提示"设备断开"，属正常。
6. 与 TOPPING 驱动面板的 Streaming 设置（`Always On` / `On when Needed`）互不影响，无需改动。
