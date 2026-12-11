# AutoCAD 2026 on Linux（经 Neutron / wine）

> 本文记录 **AutoCAD 2026 简体中文版（ODIS 25.1.60.0）** 在 Arch Linux + Neutron 上的实测过程。
> 环境、命令、报错、内存数字都来自本机日志；未验证的部分会明确写「未验证」。
> 与 2025 的差异、CER 跳过、DDA 下载卡死、WebView2 认证与内存占用是本文重点。

---

## 目录

- [1. 结论与状态](#1-结论与状态)
- [2. 与 2025 的关键差异](#2-与-2025-的关键差异)
- [3. 实测环境](#3-实测环境)
- [4. 安装介质结构](#4-安装介质结构)
- [5. 安装流程](#5-安装流程)
  - [5.1 建 prefix 并 provision](#51-建-prefix-并-provision)
  - [5.2 跳过 CER Service（错误 1627）](#52-跳过-cer-service错误-1627)
  - [5.3 安装：别让 ODIS 自己去下载 DDA](#53-安装别让-odis-自己去下载-dda)
  - [5.4 校验安装结果](#54-校验安装结果)
- [6. 启动与程序注册](#6-启动与程序注册)
- [7. 内存实测与上限设计](#7-内存实测与上限设计)
- [8. 许可与认证](#8-许可与认证)
- [9. GPU 与性能](#9-gpu-与性能)
- [10. 已知问题与未验证项](#10-已知问题与未验证项)
- [11. 排障速查](#11-排障速查)
- [12. 卸载与清理](#12-卸载与清理)
- [13. 命令速查](#13-命令速查)

---

## 1. 结论与状态

| 项 | 状态 | 说明 |
|---|---|---|
| 安装 | ✅ | Autodesk 官方 ODIS 离线介质，25.1.60.0，简体中文 |
| 启动 | ✅ | 可直接带 `.dwg` 启动，窗口/Ribbon/命令行/绘图区正常 |
| 界面中文 | ✅ | 起始页、Ribbon、对话框均为简体中文 |
| 文件对话框 / 对话框字体 | ✅ | `NEUTRON_ROLE_GATE=0`；Wayland 下对话框不再被无角色 surface 扣住，字体随之正常（2026-12-11 实测） |
| 许可服务 | ✅ | AdskLicensing 15.1.0.12339 在 prefix 内运行；HTTP 服务在 `127.0.0.1:37757` |
| 账号登录 | ⚠️ | 认证页由 WebView2 承载；宿主浏览器能打开页面，但 `clic://` 回调只有内嵌 WebView2 能接 |
| 图形加速 | ✅ | DXVK 选中 NVIDIA GTX 1650；D3D/DirectComposition 走独显 |
| 起始页 | ⚠️ | 起始页本身就是 WebView2，内存占用很大；建议带图纸启动 |
| 打印/云功能 | ❌ | 未验证 |
| 3D 压力测试 | ❌ | 未做 |
| prefix 体积 | 9.8 GB | 安装在 ext4，`~/.local/share/neutron/prefixes/autocad2026` |
| 安装介质 | 3.2 GB | `CAD2026 V60/Setup` |

**一句话**：2026 能装、能启动、能开图；真正的坑不是安装器本身，而是
CER 服务导致 ODIS 整体回滚、DDA 下载卡死、以及起始页/认证页的 WebView2 内存与 `clic://` 回调。

---

## 2. 与 2025 的关键差异

| 项 | AutoCAD 2025 | AutoCAD 2026 |
|---|---|---|
| ODIS Build | 25.0.58.0 | **25.1.60.0** |
| 许可服务端口 | 36677（2025） | **37757（2026，动态；从服务日志读取）** |
| 认证页 | IE/Gecko 白框，常见 | **WebView2 页面，`clic://` 回调** |
| 起始页 | WebView2，常黑屏 | WebView2，能显示但内存占用高 |
| CER 服务 | 未成为阻断项 | **`Autodesk CER Service` 安装失败 1627，导致整体回滚** |
| 安装入口 | ODIS 离线参数 | `Setup.exe --silent` 或临时 DDA Installer |
| 启动方式 | 自写 wine 启动器 | `neutron programs launch` 注册为程序 |
| 建议内存上限 | 未记录 | 6G 会杀、8G 可活但起始页易卡 |

---

## 3. 实测环境

| 项 | 值 |
|---|---|
| 发行版 | Arch Linux（rolling） |
| 内核 | `7.3.7-arch1-1` |
| 桌面 | GNOME，**Wayland** |
| GPU | AMD Radeon (Cezanne / RADV RENOIR) + **NVIDIA GTX 1650 Mobile 4GB** |
| 内存 | 13 GiB（另有 6.7 GiB swap） |
| Neutron CLI | `1.0.0-beta.45` |
| neutron-wine | `11.10-240`（TkG Staging NTsync） |
| Mud Hut | `0.3.13` |
| Collider | `0.1.20` |
| prefix | ext4，约 9.8 GB |
| 介质 | 3.2 GB |

前置要求与 2025 相同：x86_64、glibc ≥ 2.39、Wayland、Neutron 运行时、至少 25 GB 磁盘余量。

> **不要混用系统 wine。** prefix 带运行时版本戳；混用会报 `version mismatch`，
> 并可能触发 `wineboot -u`，把 Neutron 的 patched natives 还原掉。

---

## 4. 安装介质结构

2026 的官方离线介质仍是 ODIS bundle：

```
CAD2026 V60/
└── Setup/
    ├── Setup.exe                 # 17.9 MB，.NET/ODIS 引导器
    ├── setup.xml                 # bundle：BuildNumber 25.1.60.0
    ├── UPI2_BOM.xml
    ├── upi_list.json
    ├── ODIS/
    │   ├── AdODIS-installer.exe  # ODIS 本体
    │   ├── DownloadManager.exe
    │   └── 7za.exe
    ├── x64/
    │   ├── acadprivate/pkg.acadprivate.xml   # ★ CER 依赖在这里
    │   ├── CER/pkg.cer.xml / cer.msi
    │   ├── acad/ acadshared/ zh-CN/ ...
    ├── x86/
    ├── 3rdParty/
    ├── Content/
    ├── SetupRes/
    └── manifest/                 # app.acad.zh-CN.xml 等
```

`setup.xml` 关键字段：

```xml
<DisplayName>Autodesk AutoCAD 2026 - 简体中文 (Simplified Chinese)</DisplayName>
<PLC>ACD</PLC>
<Release>2026</Release>
<BuildNumber>25.1.60.0</BuildNumber>
```

---

## 5. 安装流程

### 5.1 建 prefix 并 provision

`neutron prefix provision` **只改造已存在的 prefix**，不负责创建空目录。所以顺序是：

```bash
PREFIX="$HOME/.local/share/neutron/prefixes/autocad2026"
RT="$NEUTRON_ROOT/xdg/data/neutron/runtimes/neutron-wine-11.10-240/bin"

WINEPREFIX="$PREFIX" WINEARCH=win64 "$RT/wine" wineboot -i
neutron prefix provision "$PREFIX"
```

本机实测：

- `wineboot -i` 约 1 秒完成，生成 `drive_c`
- `provision` 约 73 秒，装 VC++ 2022 x86/x64、UCRT、D3D/DXGI natives、NVIDIA DLL、字体、WebView2 154.0.4258.62、Mono/Gecko、DXVK 配置
- 这一步**不要**手工再叠 UCRT/DLL 脚本，Neutron 已经处理；重复写 override 会和 provision 打架

安装完成后 prefix 约 9.8 GB（其中 AutoCAD 本体约 5 GB，其余是运行时组件/缓存）。

### 5.2 跳过 CER Service（错误 1627）

首次安装会在 `Autodesk CER Service` 处失败，`Install.log`：

```
Failed to install Package (... name: Autodesk CER Service )
Error Code: 1627  Exit Status: 2
```

CER 是 Autodesk 的错误上报服务，不影响 AutoCAD 本体；但在 Wine 下安装服务时
`StartServices` 失败，ODIS 会**整体回滚**，于是 AutoCAD 装完又被卸载。

处理方式：复制一份介质到可写工作目录，删掉 `acadprivate` 清单里的 CER 依赖。

```bash
WORK="$HOME/.cache/autocad2026-media"       # 建议 ASCII 路径
cp -a "/path/to/CAD2026 V60/Setup/." "$WORK/"

python3 - "$WORK/x64/acadprivate/pkg.acadprivate.xml" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines(True)
open(p, "w", encoding="utf-8").writelines(
    ln for ln in lines if "pkg.cer.xml" not in ln
)
print("removed CER dependency")
PY
```

被删的行形如：

```xml
<Package installAs="core" name="Autodesk CER Service" external="true"
         path="x64/CER/pkg.cer.xml" upi2="{6215A5C8-...}" .../>
```

`x64/CER/` 目录可以保留；只是不再被引用。

> 这是本机实测有效的绕过，不是 Autodesk 官方支持的做法。
> 如果重装/升级后 `pkg.acadprivate.xml` 被覆盖，需要重新删一次。

### 5.3 安装：别让 ODIS 自己去下载 DDA

有两种路径，本机最终跑通的是**临时 DDA Installer**。

#### 路径 A：`Setup.exe --silent`（自动引导）

```bash
cd "$WORK"
WINEPREFIX="$PREFIX" "$RT/wine" ./Setup.exe --silent
```

它会：

1. 从 `Setup/ODIS` 启动 `DownloadManager`，下载 `pkg.odis.tar`
2. 解出 `AdODIS-installer.exe`，安装 ODIS
3. 把临时 DDA `Installer.exe` 解到
   `C:\users\<user>\AppData\Local\Temp\odis_download_dest\<随机>/Installer.exe`
4. 用 `setup.xml` 进入安装

本机首次（CER 未跳过）就是在这之后安装、又整体回滚。**本机没有把路径 A 完整跑到结束**
（外层进程长时间不退），最终成功的是路径 B；如果路径 A 停住，按路径 B 接手。
`Setup.exe` 外层可能长时间不退出，**不要因为它不返回就杀掉所有子进程**，要等 DDA 子进程结束。

#### 路径 B：直接调用临时 DDA Installer（本机实际成功路径）

如果 `Setup.exe` 的外层进程被超时工具杀掉，或你想明确控制参数，可以找到临时 DDA：

```bash
find "$PREFIX/drive_c/users" -path '*odis_download_dest*' -name Installer.exe -print
```

然后按下面参数运行（路径按实际替换）：

```bash
DDA="C:\\users\\<user>\\AppData\\Local\\Temp\\odis_download_dest\\<随机>\\Installer.exe"
WINEPREFIX="$PREFIX" "$RT/wine" "$DDA" \
  --silent --install_mode install \
  --manifest        "Z:\\path\\to\\work\\setup.xml" \
  --manifest_xsd    "Z:\\path\\to\\work\\SetupRes\\manifest.xsd" \
  --url_root        https://dds.autodesk.com \
  --install_type    StandAloneInstall \
  --install_source  "Z:\\path\\to\\work" \
  --offline_mode --trigger_point local --installer_version 2.26.0.515
```

本机成功时 ODIS 日志尾部：

```
INSTALL_COMPLETE errorCode: "0"
No of products installed on the machine: 2
```

**不要**直接调用 `C:\Program Files\Autodesk\AdODIS\V1\Installer.exe -i install ...`：
本机实测它会再去下载 `DDA-Core`（`DownloadManager`，网络速度 0），一直停在 `Preparing...`。

### 5.4 校验安装结果

```bash
PREFIX="$HOME/.local/share/neutron/prefixes/autocad2026"
ls "$PREFIX/drive_c/Program Files/Autodesk/AutoCAD 2026/acad.exe"
find "$PREFIX/drive_c/Program Files/Autodesk/AutoCAD 2026" -iname '*.arx' | wc -l
ls "$PREFIX/drive_c/Program Files (x86)/Common Files/Autodesk Shared/AdskLicensing"
```

本机结果：

- `acad.exe` 5.7 MB
- 目录 47 项，前缀 9.8 GB
- `AdskLicensing` 15.1.0.12339

---

## 6. 启动与程序注册

2026 不再需要像 2025 那样手写 `wine explorer /desktop=...` 启动器；
Neutron 的 Wayland 驱动已经能给出完整标题栏（最小化/最大化/关闭正常）。

推荐把 AutoCAD 注册成 **Neutron 程序**，这样启动时会自动带上：

- 程序级 DXVK 配置（WebView2 的 composition）
- `ucrtbase=b`、`opencl=b` 等程序 override
- Wayland `app_id`
- 显示缩放

注册文件：`<prefix>/neutron-programs.json`

```json
{
  "programs": [
    {
      "id": "autocad-2026",
      "name": "AutoCAD 2026",
      "exe": "C:\\Program Files\\Autodesk\\AutoCAD 2026\\acad.exe",
      "args": "",
      "workdir": "C:\\Program Files\\Autodesk\\AutoCAD 2026",
      "icon": "C:\\Program Files\\Autodesk\\AutoCAD 2026\\acad.exe",
      "icon_index": 0,
      "description": "Autodesk AutoCAD 2026",
      "shortcut": "C:\\users\\<user>\\AppData\\Roaming\\Microsoft\\Windows\\Start Menu\\Programs\\Autodesk\\...\\*.lnk"
    }
  ]
}
```

启动：

```bash
neutron programs launch --prefix "$PREFIX" --log "AutoCAD 2026"
```

### 起始页 vs 直接开图

- 不带图纸启动：进入 **Start 页**（WebView2），内存占用最大
- 带 `.dwg` 启动：直接进入绘图区，WebView2 进程明显减少

```bash
neutron programs launch --prefix "$PREFIX" --log "AutoCAD 2026" "$HOME/Documents/Drawing1.dwg"
```

Windows 路径转换由 `neutron programs launch` 完成，本机日志确认：

```
acad.exe ... Z:\home\<user>\文档\Drawing1.dwg
```

### Wayland 对话框字体与文件对话框

2026 在 Wayland 下有两个看似无关、实则同根的问题：

- 文件对话框不出现（命令行提示代替了对话框）
- 对话框字体错乱 / 缺字

根因都是 `NEUTRON_ROLE_GATE=1`（默认）会把**还没有拿到 xdg role** 的对话框
surface 扣住，对话框永远不成为真正的顶层窗口。启动时设：

```bash
export NEUTRON_ROLE_GATE=0
neutron programs launch --prefix "$PREFIX" --log "AutoCAD 2026"
```

对话框就会正常出现，字体也随之恢复（实测 2026-12-11）。本仓库的
`launch-autocad2026.sh` 已默认导出该值，可用 `NEUTRON_ROLE_GATE=1` 覆盖。

另外，`FileDialog` 必须在两处 HKCU 都为 `1`，否则 AutoCAD 仍走命令行提示：

```text
HKCU\Software\Autodesk\AutoCAD\R25.1\ACAD-9101:804\FixedProfile\General Configuration
HKCU\Software\AppDataLow\Software\Autodesk\AutoCAD\R25.1\CoreUser\<CoreUserID>\FixedProfile\General Configuration
```

`<CoreUserID>` 是本机生成的 GUID；用 `grep -a 'FileDialog' user.reg` 定位即可。

> 这只修“对话框/界面字体”。图形区 SHX 大字体（`scbig.shx`）仍是另一条链路，见 §10。

### `.desktop` 与 app_id

Neutron 生成的菜单项在
`$NEUTRON_ROOT/xdg/data/applications/neutron-program-autocad-2026-autocad2026.desktop`；
如果部署在自定义 root/外挂盘，桌面会话读不到这个目录，需要复制到家目录并保持：

- `Icon=neutron-program-autocad-2026-autocad2026`
- `StartupWMClass=neutron-program-autocad-2026-autocad2026`
- `NEUTRON_WAYLAND_APP_ID=neutron-program-autocad-2026-autocad2026`

三者必须一致，否则任务栏图标分裂或空白。

---

## 7. 内存实测与上限设计

2026 的内存问题比 2025 明显，因为**起始页本身就是 WebView2**，加上许可代理自己的 WebView2。

### 7.1 实测数字

| 场景 | app 组 RSS 峰值 | 系统已用峰值 | 最低可用 |
|---|---|---|---|
| 不限制，起始页 | **约 9.5 GiB** | 约 12 GiB | **1.8 GiB** |
| 不限制，直接开图 | 约 6.7 GiB | 约 10 GiB | 约 3.5 GiB |
| 6G 硬上限 | 6.0 GiB 时 **cgroup OOM** | — | — |
| 8G 硬上限 | 6.9 GiB 平台 | — | — |

> RSS 会重复计算共享页；上表用于比较相对大小，不是唯一物理内存。

### 7.2 WebView2 的构成（一次实测）

| 进程 | RSS |
|---|---|
| WebView2 renderer ×3 | 1.71 GiB |
| WebView2 GPU ×2 | 1.58 GiB |
| acad.exe | 1.56 GiB |
| WebView2 utility ×4 | 1.23 GiB |
| WebView2 browser main ×2 | 0.98 GiB |
| Autodesk 许可/服务 | 约 0.8 GiB |

**结论**：AutoCAD 本体约 1.5 GiB，WebView2 才是大头。
起始页/许可页关掉后，进程数会从约 10 个降到 3 个。

### 7.3 上限设计

- **6G 硬上限会杀 AutoCAD**：本机 `memory.events` 出现 `oom_kill 2`，窗口消失
- **8G 硬上限可活**：峰值约 6.9G，但起始页在 7.4G 时已经卡得点不动
- 推荐：
  - 用 6G `MemoryHigh` + 8G `MemoryMax`（软限/硬限）
  - 或直接不限制，但**不要同时开微信/浏览器**；需要至少 3–4 GiB 可用
  - 想省内存就带图纸启动，避免起始页

### 7.4 `--disable-gpu` 不要用

本机实测：`WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--disable-gpu` 确实生效，
WebView2 从约 10 个进程降到 4 个、GPU 进程消失；但：

- 内存只从 7.4G 降到 6.7G，节省有限
- 起始页中间直接变成**黑块**，WebView2 渲染坏掉

所以不要把它作为默认配置。

### 7.5 DXVK HUD 不显示

`DXVK_HUD=fps,memory` 能进入 `acad.exe` 环境，但 Neutron 的
`neutron-comp-present` 合成路径使用 without Vulkan surface 的 swapchain，
DXVK HUD overlay 不绘制。要看负载，用 `nvidia-smi dmon` / `nvtop`。

---

## 8. 许可与认证

### 8.1 服务与端口

2026 的 AdskLicensingService 日志：

```
AdskLicensingService started
HTTP server nunning on 127.0.0.1:37757
request license url: http://127.0.0.1:37757/ui/v1/lgs.html?brandingVersion=2&featureId=ACD&featureVer=2026.0.0.F&locale=zh_CN&sdk=...
```

- 端口是 **37757**（2026 本机实测；不是 2025 的 36677）
- 端口可能随会话变化，正确做法是从
  `<prefix>/drive_c/ProgramData/Autodesk/AdskLicensingService/Log/AdskLicensingService.log`
  里读最后一行 `HTTP server nunning on 127.0.0.1:<port>`
- 宿主机直接 `curl` 该 URL 返回 200

### 8.2 宿主浏览器只解决了“打开页面”

浏览器打开认证页后：

1. 页面正常显示“使用您的 Autodesk ID 登录”“输入序列号”“使用网络许可”
2. 点“使用 Autodesk ID 登录”后，页面跳 **`clic://` 自定义协议**
3. Linux 浏览器没有 Windows 侧的 handler，只能弹“无可用应用”
4. 点取消，认证流程就断了

`clic://` 是交给 **Windows 宿主 WebView2** 的，不是普通网页回调。
所以**宿主浏览器不能完成 2026 的认证**；它只适合查看页面。

### 8.3 正确做法

在 AutoCAD 内完成认证：

- 窗口右上角 **“登录”**
- 或“产品许可激活”对话框里的 **“激活(A)”**

内嵌 WebView2 自己能接 `clic://`，认证才能闭环。
本仓库的 `launch-autocad2026.sh --signin` 只是把本地认证页交给系统浏览器查看，
**不承诺完成登录**；脚本帮助里也写明了这一点。

### 8.4 授权边界

本仓库不包含、也不使用任何激活绕过工具（UNPP、破解补丁、注册机等）。
AutoCAD 2026 必须使用你自己的 Autodesk 账号/许可激活。

---

## 9. GPU 与性能

本机是 AMD Cezanne 核显 + NVIDIA GTX 1650 Mobile 的混合显卡。

日志证据：

```
info:  Found device: AMD Radeon Graphics (RADV RENOIR)
info:  Found device: NVIDIA GeForce GTX 1650 (NVIDIA 620.85.2)
info:  NVIDIA GeForce GTX 1650:
info:    Heap 0: 4.0 GiB (DEVICE_LOCAL)
err:   dcomp:own_bridge_device ... on adapter L"NVIDIA GeForce GTX 1650"
```

结论：

- DXVK/DirectComposition **用的是独显**
- 空闲时 `nvidia-smi`：acad.exe 47 MiB + WebView2 305 MiB，共 363 MiB / 4096 MiB
- GPU 利用率空闲 0%；显存远未满

“卡卡的”更可能是：

1. 内存/交换压力（尤其起始页 + 微信/浏览器）
2. 混合显卡：NVIDIA 渲染、AMD 输出，Wayland 多一次拷贝
3. Wine + DXVK 的固定开销
4. 首次命令触发着色器/布局重算

建议保持 3–4 GiB 以上可用内存，并尽量带图纸启动。

---

## 10. 已知问题与未验证项

| 项 | 状态 | 说明 |
|---|---|---|
| 账号登录 | ⚠️ | 宿主浏览器受 `clic://` 限制；需内嵌 WebView2 |
| 打印/出图 | ❌ | 未验证 |
| 云功能/账号同步 | ❌ | 未验证 |
| 3D 压力测试 | ❌ | 未验证 |
| 图形区中文 SHX | ❌ | 2026 实测仍会 `?`；`fix-cad-bigfont.sh` 已在 2026 上验证文件层，但表格文字仍缺字形 |
| ViewCube 黑块 | ✅ | 自定义 Heidi 驱动加载失败导致 AutoCAD 禁用硬件加速；见下方修复 |
| 长时间稳定性 | ⚠️ | 目前只做了启动/开图/内存采样 |
| X11 | ❌ | 未验证；Neutron 主要面向 Wayland |
| 起始页 | ⚠️ | 可用但重；建议直接开图 |

### ViewCube 黑块 / 硬件加速被禁用

**症状**

- 右上角 ViewCube 区域是黑块，但**点击仍能切换视图**
- 右下角提示：「已禁用硬件加速 — 图形调节器检测到问题并已禁用硬件加速」
- 有时同时弹「Heidi 模块加载错误 - `...\Drv\\acaddm17.hdi`」

**根因**

HKCU 的 `3DGS Configuration` 里存着：

```text
CustomHeidiDriver     = acaddm17.hdi
CustomHeidiDriverPath = C:\Program Files\Autodesk\AutoCAD 2026\Drv\
```

路径自带结尾 `\`，AutoCAD 再拼一个 `\`，得到 `Drv\\acaddm17.hdi`。Wine 在这条路径下
把依赖搜索目录算错，`heidi17.dll`、`Effects11.dll`、`OGS*.dll`、`AcPal.dll` 全部
not found。AutoCAD 因此记录 `FailureStatus=1` / `ProblemState=5` 并**禁用硬件加速**；
ViewCube 是硬件渲染的子表面，于是只剩黑底。

**修复**

先完全退出 AutoCAD，再运行：

```bash
./scripts/fix-cad-viewcube-accel.sh ~/.local/share/neutron/prefixes/autocad2026
```

脚本会备份 `user.reg` / `system.reg`，然后删除：

- 三处 `CustomHeidiDriver` / `CustomHeidiDriverPath`
- `FailureStatus` / `ProblemState`
- `3DGS Configuration\Certification` 子树（让 AutoCAD 重新认证）

重启后：不再弹 Heidi 错误、ViewCube 正常显示、硬件加速保持开启（2026-12-12 实测）。

> 这只是去掉“自定义 Heidi 驱动”这个可选设置；如果需要它，先从备份恢复注册表。
> 若只修路径（去掉结尾 `\`）而不清认证/失败状态，AutoCAD 仍会走降级路径，黑块不消失。

---

## 11. 排障速查

| 症状 | 根因 | 处置 |
|---|---|---|
| 安装到 CER 后整体回滚，`Error Code 1627` | CER 服务在 Wine 下装服务失败 | 删 `acadprivate` 的 `pkg.cer.xml` 依赖 |
| `Installer.exe` 停在 `Preparing...`，`DownloadManager` 速度为 0 | 已安装的 ODIS 在下载 DDA-Core | 改用临时 DDA Installer，或让 `Setup.exe` 的 DDA 子进程跑完 |
| 起始页中间黑块 | WebView2/DirectComposition 问题 | 直接带 `.dwg` 启动；不要用 `--disable-gpu` |
| 文件对话框不出现 / 对话框字体错乱 | `NEUTRON_ROLE_GATE=1` 扣住无 xdg role 的对话框 surface | 启动时 `export NEUTRON_ROLE_GATE=0`；两处 `FixedProfile` 的 `FileDialog=1` |
| 认证页点登录弹“无可用应用” | `clic://` 没有 Linux handler | 用 AutoCAD 内嵌 WebView2 登录 |
| 许可服务 36677 连不上 | 2026 端口不是 36677 | 从日志读实际端口（本机 37757） |
| 6G 后 CAD 被杀 | cgroup 硬上限 | 改 6G high / 8G max，或不限制并保证内存 |
| `version mismatch` | 混用系统 wine | 只用 Neutron runtime 的 wine |
| 修改注册表后无效 | wineserver 退出覆盖磁盘 | 先 `wineserver -k` 再改 |

---

## 12. 卸载与清理

```bash
PREFIX="$HOME/.local/share/neutron/prefixes/autocad2026"

# 1) 关闭该 prefix 的全部进程
neutron teardown --prefix "$PREFIX" --force

# 2) 删除 prefix（程序 + 注册表 + 用户数据）
rm -rf "$PREFIX"

# 3) 删除家目录里的菜单项/图标（如果做过手工复制）
rm -f "$HOME/.local/share/applications/neutron-program-autocad-2026-autocad2026.desktop"
rm -f "$HOME/.local/share/icons/hicolor/256x256/apps/neutron-program-autocad-2026-autocad2026.png"
update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true

# 4) 清理工作介质副本（可选，约 3.2G）
rm -rf "$HOME/.cache/autocad2026-media"
```

> 不要把 `wineboot -u` 当回滚手段：在 Neutron prefix 上它会还原 patched natives。

---

## 13. 命令速查

```bash
# 安装（脚本）
scripts/install-autocad2026.sh \
  --prefix "$HOME/.local/share/neutron/prefixes/autocad2026" \
  --media  "/path/to/CAD2026 V60/Setup"

# 启动（默认直接开 Drawing1，避免起始页）
scripts/launch-autocad2026.sh

# 打开指定图纸
scripts/launch-autocad2026.sh "$HOME/Documents/你的图纸.dwg"

# 自检
scripts/launch-autocad2026.sh --check

# 打开本地认证页（只能查看；完成登录请用 AutoCAD 内嵌 WebView2）
scripts/launch-autocad2026.sh --signin

# 需要内存上限时
AUTOCAD2026_LIMIT=1 scripts/launch-autocad2026.sh
```
