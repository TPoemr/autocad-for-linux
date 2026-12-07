# 00 · 环境与安装介质

本文记录本机的实测环境、Neutron 部署布局、以及 AutoCAD 2025 安装介质的结构。
所有数字都是实测值，不是估计值。

---

## 1. 硬件与系统

| 项 | 值 | 备注 |
|---|---|---|
| 发行版 | Arch Linux（rolling） | |
| 内核 | `7.3.6-arch1-2` | ntsync 在此版本上以 misc 设备注册，见 §6 |
| 桌面 | GNOME 51.2 | **Wayland** 会话 |
| 独显 | NVIDIA GTX 1650 Mobile (Max-Q) | TU117M |
| 集显 | AMD Radeon Vega (Cezanne) | RADV RENOIR 26.3.1，AutoCAD 实际走它 |
| freetype2 | 2.15.0-1 | 缺失时安装器会报 `cannot find the FreeType font library` |

**为什么必须是 Wayland**：Neutron 的运行时带了 `winewayland` 补丁，
在 X11 会话下 Wayland 特有的 gate 不生效，窗口合成与 swapchain 行为也不同。

**为什么集显也能跑**：AutoCAD 的 2D 绘图走 GDI/DirectWrite，不依赖 3D；
DXVK 主要接管起始页的 WebView2 合成链（而那条链本来就是坏的，见 troubleshooting §6）。

---

## 2. Neutron 组件版本

```
neutron CLI    1.0.0-beta.44
neutron-wine   11.10-240        (TkG ntsync 构建)
Mud Hut        0.3.13 build 0bbda35 (2026-11-29 09:06)
Collider       unknown
```

> `neutron --version` 里 `neutron-wine not installed` 是因为本机把 XDG 目录
> 指到了外部盘（`XDG_DATA_HOME` 不在默认位置）。设好 `env.sh` 后即可正常识别。

**锁定运行时版本**很重要：prefix 里带一个「版本戳」（`<prefix>/.update-timestamp`），
运行时版本一变 Neutron 认为 prefix 需要迁移，会跑 `wineboot -u`。
这也是**不能用系统 wine 启动**的根本原因 —— 它带的是另一个戳，混用会报：

```
version mismatch 988/950      # 988 = 系统 wine 11.23, 950 = neutron-wine 11.10
```

---

## 3. 部署布局

本机根分区只剩几 GB，所以 Neutron 的运行时、prefix、缓存全部放在工作区分区的 NTFS 盘上：

```
/run/media/ZY/<disk>/winer/
├── Neutron-main/           # CLI 源码
├── neutron-deploy/         # 实际部署
│   ├── env.sh              # 环境变量（NEUTRON_ROOT / XDG_* / LD_LIBRARY_PATH）
│   ├── neutron             # CLI
│   ├── lib32root/          # 本地解包的 32 位库（无 root 方案）
│   ├── prefixes/
│   │   ├── autocad2025/    # ★ AutoCAD 2025 prefix，12 GB
│   │   ├── photoshop/
│   │   └── premiere/
│   ├── xdg/data/neutron/
│   │   ├── runtimes/neutron-wine-11.10-240/
│   │   ├── microsoft/      # WebView2 / Mono / Gecko
│   │   ├── mudhut-tools/
│   │   └── collider/
│   └── logs/
├── neutron-src/
├── scripts/                # 修复脚本
└── neutron-arch-premiere/  # 本项目的文档来源
```

`env.sh` 的核心内容：

```bash
export NEUTRON_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 32 位图形/字体库：本地副本，不污染系统
export NEUTRON_LIB32_ROOT="$NEUTRON_ROOT/lib32root"
export LD_LIBRARY_PATH="$NEUTRON_ROOT/lib32root/usr/lib32${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# 运行时、缓存、配置全部落在工作区分区
export XDG_DATA_HOME="$NEUTRON_ROOT/xdg/data"
export XDG_CACHE_HOME="$NEUTRON_ROOT/xdg/cache"
export XDG_CONFIG_HOME="$NEUTRON_ROOT/xdg/config"

export PATH="$NEUTRON_ROOT:$NEUTRON_ROOT/xdg/data/neutron/bin:$PATH"
```

> 这三个 `XDG_*` 变量**必须在安装前就设好**，并且以后每次启动都要一致，
> 否则 CLI 找不到已装的运行时。

---

## 4. AutoCAD 2025 安装介质

### 4.1 介质结构

Autodesk 官方**离线安装包**（ODIS，Autodesk One Installer 的离线形态）：

```
AutoCAD_2025_简体中文/
└── Setup/                          # 2.9 GB 总量
    ├── Setup.exe                   # 16 MB，ODIS 入口
    ├── Setup.exe.config
    ├── setup.xml                   # bundle 定义
    ├── UPI2_BOM.xml
    ├── upi_list.json
    ├── ODIS/                       # 安装器本体
    │   ├── AdODIS-installer.exe
    │   ├── odis.bs.win/            # 安装器 .NET 组件
    │   ├── CER/                    # 崩溃上报组件（多语言）
    │   ├── odis.bom.xml
    │   └── packages.txt
    ├── x64/                        # 各子包
    │   ├── acad/                   # ← acad.adix 在这里
    │   ├── acadshared/
    │   ├── acadprivate/
    │   ├── acadprivate/  aceaoe/   # ACA & MEP 2025 Object Enabler
    │   ├── AdpSdk/  AdskIdentityManager/
    │   ├── AGS/  appmanager/  blockreplace/
    │   ├── CER/  dwggraph/  featuredapps/
    │   ├── HIVE/  savetowebandmobile/  spatialreference/
    │   ├── webfileopen/
    │   └── zh-CN/
    ├── x86/
    ├── 3rdParty/
    ├── Content/
    ├── SetupRes/
    │   ├── feature.json
    │   ├── locale/%setuplang%/setup.xml
    │   ├── icons/acad.svg
    │   └── branding/acad.png
    └── manifest/
```

### 4.2 bundle 元信息（`setup.xml`）

```xml
<DisplayName>Autodesk AutoCAD 2025 - 简体中文 (Simplified Chinese)</DisplayName>
<PLC>ACD</PLC>
<Release>2025</Release>
<BuildNumber>25.0.58.0</BuildNumber>
<UPI2>{7B66591E-A260-34D2-B2AD-8FDC4EA76CE8}</UPI2>
```

同文件里还声明了平台要求：

```xml
<Platform name="Windows" architecture="x64" minVersion="10.0.17763" useNTVersion="true"/>
```

对应到 wine，prefix 的 Windows 版本要设为 win10（见安装脚本第 2 步）。

### 4.3 `acad.adix` 其实是 ZIP

官方介质里 `Setup/x64/acad/acad.adix` 名义上是 Autodesk 的压缩格式，
实际是标准 ZIP，可以直接解出原始 `acad.exe`：

```bash
python3 - <<'PY'
import zipfile
z = zipfile.ZipFile('Setup/x64/acad/acad.adix')
name = 'VFS/ProgramFilesX64/Autodesk/AutoCAD%202025/acad.exe'
open('/tmp/acad.exe.official','wb').write(z.read(name))
PY
```

用途见 [troubleshooting.md](troubleshooting.md)「坑八」：
排障时若 `acad.exe` 已被替换成破解件，先还原官方件再做任何判断。

---

## 5. 安装产物清单

安装完成后的实测结果：

| 路径 | 内容 |
|---|---|
| `drive_c/Program Files/Autodesk/AutoCAD 2025/` | **2.1 GB**，`acad.exe` / `accore.dll` / `acdb25.dll` / **125 个 `.arx`** / `Drv/` 六个 Heidi 驱动 |
| `drive_c/Program Files (x86)/Common Files/Autodesk Shared/AdskLicensing/` | 许可服务 |
| `drive_c/ProgramData/Autodesk/AdskLicensingService/` | 许可数据（`.data` / `.sds`） |
| prefix 总体积 | **12 GB** |

安装器实际装进去的包（从日志尾部提取）：

```
Autodesk AutoCAD 2025 - 简体中文 (Simplified Chinese)
Autodesk AutoCAD Shared 2025 - 简体中文 (Simplified Chinese)
Autodesk Licensing Service - 14.0.0.10160 - Win - Update
Autodesk Material Library Base Resolution Image Library 4
Autodesk Genuine Service
Microsoft ASP.NET Core Runtime 8.0.0 (x64)
Geospatial Coordinate Systems
ACA & MEP 2025 Object Enabler
AutoCAD Activity Insights
Autodesk Featured Apps / App Manager / BlockIndexer / Save to Web and Mobile
ADP Desktop SDK / Interoperability Engine Manager
```

### 许可

- 许可服务端口：`127.0.0.1:36677`
- 自检：`curl -I http://127.0.0.1:36677/ui/v1/lgs.html` → 200
- 登录页需要用**系统浏览器**打开（原因见 troubleshooting §6「坑四」）

---

## 6. `ntsync` 需要持久化

内核 7.3.6 把 ntsync 注册成 misc 设备后，devtmpfs **不会自动建节点**，
udev 规则只改权限不建节点。所以重启后 `/dev/ntsync` 会消失。

```ini
# /etc/tmpfiles.d/ntsync.conf
c /dev/ntsync 0666 root root - 10:262
```

`systemd-tmpfiles-setup` 会在开机时创建它。

> 注意区分两件事：
> - **`/dev/ntsync` 节点不存在** → 真问题，需要上面的 tmpfiles 规则；
> - **排查工具看不到 `/dev/ntsync`** → 那是工具沙箱的 `/dev` 被隔离了，不是宿主问题。
>   本次因这个混淆误判过一次（详见 troubleshooting §5.2）。

---

## 7. 磁盘占用汇总

| 项 | 大小 |
|---|---|
| Neutron 运行时 + XDG | ~2 GB |
| AutoCAD 2025 prefix | 12 GB |
| 安装介质 | 2.9 GB |
| 32 位库（本地解包） | ~1.5 GB |
| **合计** | **约 19 GB** |

加上 AutoCAD 运行时自己的缓存与临时文件，**建议准备 25 GB 以上**。

---

下一步 → [README](../README.md) · 排障见 [troubleshooting.md](troubleshooting.md)
