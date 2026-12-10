# AutoCAD 2025 / 2026 on Linux（经 Neutron / wine）

在 **Arch Linux** 上用 [Neutron](https://github.com/Nico-LaFoucate/neutron) 提供的打补丁版 wine
运行 **AutoCAD 2025 与 2026 简体中文版**的完整记录：安装过程、踩过的坑、以及可复现的修复脚本。

> 本仓库只记录**我自己在自己机器上验证过的**流程与结论。
> 所有命令、报错、判据都来自本机实测日志（`docs/` 目录里的排障记录）。
> 未验证的部分会明确标注「未验证」，不写成「已修好」。

---

## AutoCAD 2026（新增）

完整记录、命令、日志与内存实测见 **[docs/autocad-2026.md](docs/autocad-2026.md)**。

| 项 | 状态 | 说明 |
|---|---|---|
| 安装 | ✅ | ODIS 25.1.60.0，简体中文；需跳过 CER Service（MSI 1627 回滚） |
| 启动 | ✅ | `neutron programs launch`，带 `.dwg` 启动稳定 |
| 许可服务 | ✅ | AdskLicensing 15.1.0.12339，HTTP 在 `127.0.0.1:37757` |
| 账号登录 | ⚠️ | 认证页的登录按钮走 `clic://`，宿主浏览器接不了；用 AutoCAD 内嵌 WebView2 |
| 起始页 | ⚠️ | WebView2，内存占用大；建议带图纸启动 |
| GPU | ✅ | DXVK 选中 NVIDIA GTX 1650；空闲约 363 MiB 显存 |
| 打印/云/3D | ❌ | 未验证 |

```bash
# 安装
./scripts/install-autocad2026.sh \
  --prefix "$HOME/.local/share/neutron/prefixes/autocad2026" \
  --media  "/path/to/CAD2026 V60/Setup"

# 启动（默认开 Drawing1，避开起始页）
./scripts/launch-autocad2026.sh

# 自检 / 认证页 / 可选内存上限
./scripts/launch-autocad2026.sh --check
./scripts/launch-autocad2026.sh --signin
AUTOCAD2026_LIMIT=1 ./scripts/launch-autocad2026.sh
```

2026 最重要的一条：**不要用宿主浏览器完成认证**。页面能打开，但
“使用 Autodesk ID 登录”会调 `clic://`，只有 AutoCAD 的内嵌 WebView2 能接。
`--signin` 只负责查看页面，不承诺完成登录。

---

## 目录

- [AutoCAD 2026（新增）](#autocad-2026新增)
- [效果与现状](#效果与现状)
- [环境](#环境)
- [快速开始](#快速开始)
- [安装流程详解](#安装流程详解)
  - [1. 装 Neutron](#1-装-neutron)
  - [2. 建 AutoCAD 专用 prefix](#2-建-autocad-专用-prefix)
  - [3. 离线安装 AutoCAD 2025](#3-离线安装-autocad-2025)
  - [4. 字体修复](#4-字体修复)
  - [5. 启动](#5-启动)
- [踩坑清单](#踩坑清单)
- [脚本说明](#脚本说明)
- [排障方法论](#排障方法论)
- [已知未解决](#已知未解决)
- [延伸文档](#延伸文档)
- [免责声明](#免责声明)

---

## 效果与现状

| 项 | 状态 | 说明 |
|---|---|---|
| 安装 | ✅ | Autodesk 官方离线介质（ODIS，25.0.58.0），简体中文 bundle 安装完成 |
| 启动 | ✅ | 窗口完整，Ribbon / 命令行 / 绘图区正常，可开图可画 |
| 界面中文 | ✅ | 标题栏、Ribbon、菜单、属性面板全部正常 |
| 许可 | ✅ | AdskLicensing 14.0.0.10160 在 prefix 内运行；离线许可服务在 `127.0.0.1:36677` |
| 图形区中文 | ⚠️ | **部分**汉字显示为 `?`（同一行里有的字正常、有的变问号），详见[已知未解决](#已知未解决) |
| 3D / 硬件加速 | ⚠️ | 走 DXVK（v2.7.1-634-g3c6f5083+），2D 无问题，3D 未做压力测试 |
| 打印 / 出图 | ❌ | 未验证（`AcBGPlot`） |
| 云功能 / 账号 | ❌ | 未验证（依赖 WebView2，本 prefix 内没有） |

---

## 环境

本机实测环境：

| 项 | 值 |
|---|---|
| 发行版 | Arch Linux（rolling） |
| 内核 | `7.3.6-arch1-2` |
| 桌面 | GNOME 51.2，**Wayland** 会话 |
| GPU | AMD Radeon (Cezanne / RADV RENOIR) + NVIDIA GTX 1650 |
| Neutron CLI | `1.0.0-beta.44` |
| neutron-wine | `11.10-240`（TkG ntsync 构建） |
| Mud Hut | `0.3.13 build 0bbda35` |
| Wine 运行时 | 打补丁版（含 winewayland / d2d1 / dcomp / dwrite / DXVK） |
| 前缀体积 | 约 12 GB（AutoCAD 2025 prefix） |
| 安装介质 | 2.9 GB |

**前置要求**：

- x86_64 架构，glibc ≥ 2.39
- Wayland 会话（Neutron 主要面向 Wayland；X11 下部分 gate 不生效）
- 磁盘 ≥ 25 GB（Neutron 运行时 + prefix + 安装介质）
- AutoCAD 2025 的官方安装介质（见下文「获取介质」）

---

## 快速开始

```bash
# 1. 装 Neutron（CLI + 运行时）
git clone https://github.com/Nico-LaFoucate/neutron.git
cd neutron
chmod +x scripts/*.sh
./scripts/install-neutron.sh

# 2. 建 prefix
neutron prefix provision --prefix ~/.local/share/neutron/prefixes/autocad2025

# 3. 装 AutoCAD 2025（离线介质，见下文）
./scripts/install-autocad2025.sh --prefix ~/.local/share/neutron/prefixes/autocad2025 \
                                  --media /path/to/AutoCAD_2025_简体中文/Setup

# 4. 修字体（中文必需）
./scripts/fix-wine-cjk.sh  ~/.local/share/neutron/prefixes/autocad2025
./scripts/fix-cad-bigfont.sh ~/.local/share/neutron/prefixes/autocad2025

# 5. 启动
./scripts/launch-autocad2025.sh
```

> ⚠️ 第 2 步必须先跑 `wineboot` 建出空 prefix —— `neutron prefix provision`
> 只改造**已存在**的 prefix，不建空目录。

---

## 安装流程详解

### 1. 装 Neutron

Neutron 的安装分两层：**CLI 本体**（一个 Python 单文件，几百 KB）和**运行时**（打补丁的 Wine，重量级内容）。

```bash
curl -fL --retry 3 -o neutron \
  https://github.com/Nico-LaFoucate/neutron/releases/latest/download/neutron
curl -fL --retry 3 -o SHA256SUMS \
  https://github.com/Nico-LaFoucate/neutron/releases/latest/download/SHA256SUMS

sha256sum -c SHA256SUMS --ignore-missing
chmod +x neutron
./neutron --version
```

`neutron setup --yes` 会装：

| 组件 | 落点 |
|---|---|
| neutron-wine 运行时 | `~/.local/share/neutron/runtime/` |
| Mud Hut（Adobe 安装器） | `~/.local/share/neutron/bin/mudhut` |
| Collider（图形界面） | `~/.local/share/neutron/collider/Collider.AppImage` |
| Microsoft 组件（WebView2 / Mono / Gecko） | `~/.local/share/neutron/` |
| 32 位库 | 系统 `/usr/lib32` |

**建议锁定运行时版本**，避免上游滚动更新触发 prefix 自动迁移：

```bash
./neutron setup --yes --runtime-version 11.10-240
```

装完体检：

```bash
neutron doctor
```

> **为什么不能用系统 wine 启动**：prefix 里带一个「版本戳」（`<prefix>/.update-timestamp`）。
> 运行时版本一变，Neutron 认为 prefix 需要迁移，会跑 `wineboot -u`。
> 系统 wine 带的是另一个戳，混用会报 `version mismatch 988/950`。

---

### 2. 建 AutoCAD 专用 prefix

Neutron 原本是给 Adobe 系应用设计的，`neutron launch` 只认 `premiere / photoshop / lightroom / …`，
**AutoCAD 需要自己装、自己启动**。

```bash
# 先 wineboot 建空 prefix
WINEPREFIX=~/.local/share/neutron/prefixes/autocad2025 wineboot -i

# 再让 Neutron 改造它
neutron prefix provision --prefix ~/.local/share/neutron/prefixes/autocad2025
```

provision 后建议再补 .NET 4.8（AutoCAD 的部分组件需要）：

```bash
neutron programs dotnet --prefix ~/.local/share/neutron/prefixes/autocad2025
```

> **`neutron programs install` 不是装 AutoCAD 的正确入口。**
> 它是给「非 Adobe 的 Windows 程序」用的通用包装器（跑安装器 + 加菜单项），
> 而 AutoCAD 的 ODIS 安装器有自己的 bundle 机制，走 `programs install` 装不上。
> 本机实测 `neutron programs list --prefix .../autocad2025` 返回 `programs: []`，
> 就是因为 AutoCAD 走的是下面的手工 ODIS 流程。

---

### 3. 离线安装 AutoCAD 2025

#### 获取介质

用 Autodesk 官方**离线安装包**（不是联网安装器）：

```
AutoCAD_2025_简体中文/
└── Setup/
    ├── Setup.exe              # ODIS 入口
    ├── setup.xml              # bundle 定义（含 BuildNumber 25.0.58.0）
    ├── UPI2_BOM.xml
    ├── upi_list.json
    ├── ODIS/                  # 安装器本体 + CER 组件
    ├── x64/                   # 各子包（acad / acadshared / acadprivate / ...）
    ├── x86/
    ├── 3rdParty/
    ├── Content/
    ├── SetupRes/
    └── manifest/
```

`setup.xml` 里记录的 bundle 信息：

```xml
<DisplayName>Autodesk AutoCAD 2025 - 简体中文 (Simplified Chinese)</DisplayName>
<PLC>ACD</PLC>
<Release>2025</Release>
<BuildNumber>25.0.58.0</BuildNumber>
```

介质总量约 2.9 GB。

#### 安装

```bash
cd /path/to/AutoCAD_2025_简体中文/Setup

wine Setup.exe \
    -i install \
    --offline_mode \
    -q \
    --install_dest "D:\\Autodesk" \
    --language_code zh-CN \
    --manifest "$(pwd)/setup.xml"
```

关键点：

| 参数 | 作用 |
|---|---|
| `--offline_mode` | **必须**。否则 ODIS 会尝试联网，退化成需要 Autodesk 账号的在线安装 |
| `--install_dest` | 装到哪。这里用 `D:\`（映射到外部 NTFS 盘的目录） |
| `--language_code zh-CN` | 装简体中文包 |
| `--manifest` | 指向 `setup.xml`，让它按离线 bundle 而非联网模式走 |
| `-q` | 静默 |

**必须用 Neutron 那个 wine，不是系统 wine**。本机成功安装的日志尾部：

```
Installation completed for package Autodesk AutoCAD 2025 - 简体中文 (Simplified Chinese)
Installation completed for bundle Autodesk AutoCAD 2025 - 简体中文 (Simplified Chinese)
```

装完的产物：

- `drive_c/Program Files/Autodesk/AutoCAD 2025/` — 2.1 GB，`acad.exe`、`accore.dll`、`acdb25.dll`、**125 个 `.arx`** 插件、六个 Heidi 驱动
- `drive_c/Program Files (x86)/Common Files/Autodesk Shared/AdskLicensing` — 许可服务
- `drive_c/ProgramData/Autodesk/AdskLicensingService/` — 许可数据

---

### 4. 字体修复

**这是整套流程里最容易翻车的一步**，单独展开。

#### 中文为什么变 `?`

先分清两种症状，含义完全不同：

- **方框 `□`** = 字体文件**缺失**
- **问号 `?`** = 字体在，但**里面没有这个字的字形**

本机是问号，所以「去装中文字体」这个直觉从一开始就是错的。

Wine 侧有三层互相覆盖的映射表，**后写的会覆盖先写的**：

| 层 | 位置 | 作用 | 本机状态 |
|---|---|---|---|
| 1 | `HKLM\…\CurrentVersion\Fonts` | 字体文件注册表 | 需修 |
| 2 | `HKCU\Software\Wine\Fonts\Replacements` | 族名替换链 | 需修 |
| 3 | `HKLM\…\FontLink\SystemLink` | GDI+ 缺字回退链 | 需修 |

**第 2 层**是关键。Neutron 会往每个 prefix 写这样一张表：

```text
"SimSun"          = "Noto Serif CJK SC\0Source Han Serif SC\0Adobe Clean\0"
"SimHei"          = "Noto Sans CJK SC\0Source Han Sans SC\0Adobe Clean\0"
"Microsoft YaHei" = "Noto Sans CJK SC\0Source Han Sans SC\0Adobe Clean\0"
```

语义是 **Wine 取第一个「已安装」的族**（Neutron 源码 `_installed_replacement_target` 及其测试均写明）。
如果 `Noto Serif CJK SC` 不存在，就会落到 `Adobe Clean` —— 那是**纯拉丁字体**，没有汉字字形，于是全是 `?`。

> **这里踩过最大的坑**：直接删这张表**完全无效**。
> Neutron 每次启动都会把表写回去（实测 15:35 删掉 → 15:37:03 文件恢复，字节数与备份完全一致）。
> 正确做法是**让第一顺位真实存在**。

**第 3 层**是 Neutron 自己的测试 `tests/test_gdiplus_cjk_links.py` 讲明的：

- GDI+ 遇到字体缺的字，去 `FontLink\SystemLink` 找链接；
- 链接**按「解析后的族名」查**，且必须是 GDI+ 能列出的、**TrueType 轮廓**字体；
- **Noto Sans CJK 是 PostScript（CFF）轮廓，GDI+ 直接忽略** —— 所以光装 Noto CJK 不够，
  还得补 `SIMSUN.TTF,SimSun`、`MSYH.TTF,Microsoft YaHei` 这类指向真 `.ttf`（glyf 轮廓）的链接。

#### 修复脚本

```bash
# 第 2 层：装 Noto CJK，让替换链第一顺位存在
./scripts/fix-wine-cjk.sh ~/.local/share/neutron/prefixes/autocad2025

# 第 1 层 + AutoCAD 侧的 SHX 大字体
./scripts/fix-cad-bigfont.sh ~/.local/share/neutron/prefixes/autocad2025
```

> ⚠️ **改注册表前必须先 `wineserver -k`。**
> 否则 wineserver 退出时会用**内存里的旧表**覆盖磁盘上的改动。
> 本机实测：11:53 写入的 96 条族名，12:20 AutoCAD 退出后被**精确冲掉 24 条**，
> 其余 748 条原封不动 —— 典型的 wineserver 回写特征。
> 脚本都会先备份 `system.reg.bak-*`。

#### AutoCAD 侧的大字体（SHX）

AutoCAD 渲染「TrueType + 字符集」文本时，**汉字字形不来自 TrueType 本身，而来自 STYLE 指定的 SHX 大字体**，
按 `bigfont.ini` 的**代码页索引**选文件。

图纸里的 MTEXT 带行内字体覆盖 `{\fSimSun|b0|c134|p2;`，其中 `c134` = 字符集 134 = **ANSI 936 = GBK 简体**。

AutoCAD 简体中文版对代码页索引 **5（简体）** 期望的文件名是 `scbig.shx`。
而本 prefix 的 Fonts 目录里**没有 `scbig.shx`**，只有：

| 文件 | 字符集范围 | 语种 |
|---|---|---|
| `gbcbig.shx` | a1–fe | **GBK 简体**（含选/动/离） |
| `chineset.shx` | 80–ff | Big5 繁体 |
| `bigfont.shx` | 80–9e | 日文半角 |
| `whgtxt.shx` | a1–c8 | GB2312 区 |

落到非 GBK 的大字体上 → 简体独有字（选 / 动 / 离）画不出来 → 变成 `?`；
而通用汉字仍可画，**所以同一行里既有正常字也有问号** —— 这正是截图里的现象。

`fix-cad-bigfont.sh` 做的三件事：

1. AutoCAD 的 Fonts 目录补齐它期望的文件名：
   `scbig.shx ← gbcbig.shx`、`tcbig.shx ← chineset.shx`、
   `jbigfont.shx ← bigfont.shx`、`kbigfont.shx ← bigfont.shx`
2. `bigfont.ini` 显式登记代码页映射（该 ini 是 **GBK 编码**，读的时候要 `decode('gbk')`）：
   ```text
   GCBBIG.SHX;5   SCBIG.SHX;5   CHINESET.SHX;2   TCBIG.SHX;2
   BIGFONT.SHX;1  JBIGFONT.SHX;1  KBIGFONT.SHX;3
   ```
3. 把 CJK 字体**复制**成族名式文件名放进 `C:\windows\Fonts`
   （`Noto Serif CJK SC.ttc` 等）——
   Neutron 的 `register_prefix_fonts()` 每次启动都用 `splitext(fn)[0]` 生成注册名，
   即**注册名 = 文件名去扩展名**。这样不碰注册表就能让族名被 Wine 解析到，
   也不会被 wineserver 的回写覆盖。

---

### 5. 启动

```bash
./scripts/launch-autocad2025.sh                    # 开一张新图
./scripts/launch-autocad2025.sh /path/to/x.dwg     # 开指定图纸
```

启动脚本做了**四件必须做的事**：

1. `PATH` 里运行时 bin 置顶 + `export WINESERVER`
   —— 否则撞上 `/usr/bin/wineserver`，报 `version mismatch 988/950`。
2. `cd` 到 exe 所在目录 —— AutoCAD 依赖相对路径找 `.crx` / 侧边数据库。
3. **把参数里的 POSIX 路径转成 `Z:\...`** —— 见下文「坑一」，这条最坑。
4. 经 `wine-nobus` 启动 —— 见下文「坑二」，绕开 D-Bus 锁反转死锁。

**必须用虚拟桌面**，否则窗口顶部没有最小化/最大化/关闭三个按钮：

```bash
wine explorer "/desktop=AutoCAD2025,1600x1000" acad.exe <图纸>
```

原因：AutoCAD 自己画标题栏，但那三个按钮依赖 Windows 的 **DWM 非客户区绘制**，
wine 没有这套非客户区合成，于是按钮画不出来。塞进 wine 虚拟桌面后，
由 wine 扮演窗口管理器给窗口套一层真窗框，三个按钮就回来了。

> 这**不是**显卡问题、不是主题问题、也不是分辨率问题。
> 用 `--no-frame` 可退回普通窗口作对照。

---

## 踩坑清单

### 坑一：wine 不翻译 argv 里的路径（黑屏的真凶）

**表现**：窗口开了、Ribbon 正常、中间一大块黑。

**真因**：脚本把 `/home/user/cad2025/AutoCAD 2025/Support/chroma.dwg` 原样交给 `acad.exe`。
**wine 只翻译程序名，不翻译参数**。acad.exe 按 Windows 规则把它解析成
`C:\home\user\cad2025\...`，那个文件不存在；而 AutoCAD 对「开不了的文件」**不报错**，
直接当成「没有图纸」启动 → 退回起始页 → 起始页是 WebView2 → 黑。

**证据**（启动日志）：

```
arg : /home/user/cad2025/AutoCAD 2025/Support/chroma.dwg
Creating swapchain (2044 x 1216)   ← 全是 WebView2 的
CreateSwapChainForHwnd        0 次 ← 绘图窗一次都没建
msedgewebview2.exe            18 次 ← 起始页被反复重建
```

**修法**：启动脚本里的 `to_win()`，把 `/x/y` 变成 `Z:\x\y`。

### 坑二：重启后 PR / PS / CAD 全部打不开

**现象**：三个 prefix 同时坏掉 —— 进程活着，`vis=0` 无窗口；`wine cmd` 40 秒以上无响应；
界面永远停在「正在初始化」。

**真因**：`WINEDEBUG=+mountmgr` 抓到的是：

```
RtlpWaitForCriticalSection ... dlls/mountmgr.sys/device.c: device_section
```

`mountmgr.sys` 主线程在持 `device_section` 临界区处理 MOUNTMGR IOCTL，
宿主 udisks2 的 D-Bus 信号线程同时在等这个锁 —— **锁反转死锁**。
prefix 的「启动完成」事件永不置位，于是所有 wine 程序的启动阶段全部挂住。

**它取决于宿主 D-Bus 的事件流量**（udisks2 / UPower / bluez / NetworkManager），
**与 prefix 内容无关** —— 这解释了为什么三个 app 一起坏、且是重启后才坏。

**修法**：`scripts/wine-nobus` 在 `unshare -Ur -m` 命名空间里用空 tmpfs 遮住 `/run/dbus` 再 exec wine：

| 操作 | 修复前 | 修复后 |
|---|---|---|
| `wine reg query HKCU\Software\Wine` | 40 s 超时 | **1.0 s 返回** |

> 它挡的是**系统总线**，Windows 程序本身不用它，无副作用。
> 若用户命名空间被禁用，脚本会退回普通 wine（死锁复现，但至少能起）。

### 坑三：窗口顶部三个按钮不见了

见[上文「5. 启动」](#5-启动)。用虚拟桌面解决。

### 坑四：点登录弹出来的是白框

**根因**：Autodesk 登录页走内嵌 IE 控件 → Wine Gecko，Gecko 自报 **MSIE 7.0**，
页面里的 `<!--[if lte IE 9]><script src="ieCheck.js">` 判定后跳
`internet-explorer-requirement-chs` 兜底页，就是那个白框。

**判据**：本机许可服务本身是好的：

```bash
curl -I http://127.0.0.1:36677/ui/v1/lgs.html   # 200
```

**修法**：把该地址丢给系统浏览器登录，或 `launch-autocad2025.sh --signin`。
另外**命令行直接带 `.dwg` 启动不会创建起始页**，也就碰不到这条白框路径。

### 坑五：`.dwt` 不能当普通图纸参数

`acad.exe "acad.dwt"` 会被**静默忽略**（同样退回起始页）。新建图纸要用 `/t`：

```
acad.exe /t "Z:\...\UserDataCache\zh-cn\Template\acad.dwt"
```

### 坑六：起始页（WebView2）在 wine 下永远是黑的

```
err: DxgiFactory::CreateSwapChainForComposition: Not implemented
IDXGIFactory2::CreateSwapChainForComposition failed: 0x80004001
GPU process exited unexpectedly: exit_code=34        ← 连崩 6 次
FATAL: GPU process isn't usable. Goodbye.
```

Chromium 合成网页要一条 DirectComposition 交换链，DXVK 的 `dxgi` 没实现它。
**这不是 AutoCAD 的问题** —— 绘图区另走 `CreateSwapChainForHwnd`，完全正常。

试过、都**无效**的路（别重复）：

| 尝试 | 结果 |
|---|---|
| `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--disable-gpu` | 被 AutoCAD 自己传的 API 参数覆盖 |
| 注册表策略 `Policies\Microsoft\Edge\WebView2\AdditionalBrowserArguments` | 参数确实进去了，但 wine 下没有 WARP，仍走 DXVK，仍崩 |
| `AppDefaults\msedgewebview2.exe\DllOverrides` dxgi/d3d11 → `builtin` | wine 内建 dxgi 同样 `E_NOTIMPL`，等于换个坑 |
| 手改 `user.reg` | wineserver 退出时整份回写，静默被覆盖 |

**唯一有效**的办法是**别让它出现**：带图纸启动，或 `/t` 开新图。

### 坑七：`/dev/ntsync` 重启后消失

内核 7.3.6 把 ntsync 注册成 misc 设备后，devtmpfs **不会自动建节点**，
udev 规则只改权限不建节点。需要持久化：

```ini
# /etc/tmpfiles.d/ntsync.conf
c /dev/ntsync 0666 root root - 10:262
```

`systemd-tmpfiles-setup` 会在开机时创建它。

### 坑八：破解版 `acad.exe` 不要拿来排障

装完后界面异常时，机器上的 `acad.exe` 可能已被替换成破解件。
**先还原官方件再谈别的** —— 否则所有「是不是 wine 的问题」的判断都建立在被改过的二进制上。

从官方媒体 `Setup/x64/acad/acad.adix` 取原版（它名义上是 `.adix`，实际是 ZIP）：

```bash
python3 - <<'PY'
import zipfile
z = zipfile.ZipFile('Setup/x64/acad/acad.adix')
name = 'VFS/ProgramFilesX64/Autodesk/AutoCAD%202025/acad.exe'
open('/tmp/acad.exe.official','wb').write(z.read(name))
PY
```

> **本仓库不含、也不分发任何破解件。**

### 坑九：安装器报缺 FreeType

```
Wine cannot find the FreeType font library. To enable Wine to
use TrueType fonts please install a version of FreeType greater than
or equal to 2.0.5.
```

装 `freetype2`（本机为 2.15.0-1）。32 位侧同样需要 `lib32-freetype`。

---

## 脚本说明

| 脚本 | 作用 | 用法 |
|---|---|---|
| `scripts/launch-autocad2025.sh` | 启动器：虚拟桌面 + 路径转换 + nobus + 许可检查 | `launch-autocad2025.sh [--no-frame\|--signin\|--check] [图纸]` |
| `scripts/install-autocad2025.sh` | 用官方离线介质装 AutoCAD 2025 | `install-autocad2025.sh --prefix <p> --media <Setup 目录>` |
| `scripts/launch-autocad2026.sh` | 2026 启动器：Neutron 程序模式 + 默认开图 + 可选 8G 上限 | `launch-autocad2026.sh [--check\|--signin\|--limit\|--start-page] [图纸]` |
| `scripts/install-autocad2026.sh` | 2026 安装器：建 prefix、跳过 CER、跑 Setup.exe --silent | `install-autocad2026.sh --prefix <p> --media <Setup 目录>` |
| `scripts/fix-wine-cjk.sh` | 装 Noto CJK，让 `Fonts\Replacements` 第一顺位真实存在 | `fix-wine-cjk.sh <prefix>...` |
| `scripts/fix-wine-fonts.sh` | 从宿主 Windows 分区同步整库字体、重建 Fonts 键 | `fix-wine-fonts.sh --dry-run <prefix>...` |
| `scripts/fix-cad-bigfont.sh` | 补 AutoCAD 期望的大字体文件名 + 配 `bigfont.ini` + 族名式字体文件 | `fix-cad-bigfont.sh [prefix]` |
| `scripts/wine-nobus` | 遮住 `/run/dbus` 后启动 wine，绕开 mountmgr 锁反转 | `wine-nobus /path/to/wine <args...>` |

**共同注意**：改注册表前必须 `wineserver -k`，否则 wineserver 退出时会用内存里的旧表覆盖磁盘。
脚本都会先备份 `system.reg.bak-*`。这些是对 Neutron 自身映射机制的补救，
属于「知道自己在做什么才用」的修复，**不是常规安装步骤**。

---

## 排障方法论

这一节比任何具体修复都重要。

### 排查工具本身的 `/dev` 是隔离的

- 自动化工具所在 shell 的 `/dev` **只有 7 个基础节点**
  （full/null/random/shm/tty/urandom/zero），连 `/dev/dri`、`/dev/ntsync` 都看不到；
- 在其中跑 32 位程序必段错误、跑 wine 必然 100% 内核态自旋卡死；
- `unshare -Ur` 里也不能 `mknod` 字符设备（需初始用户命名空间的 CAP_MKNOD）；
- 因此**不能在受限环境里判断 wine 的真实运行状态**。

本次因这个坑先后误判过 ntsync 和 32 位兼容层，各浪费一轮。
要用 `systemd-run --user` 绕出去，或让用户在本机终端复测。

### 分清 `□` 和 `?`

- `□` → 字体文件缺失 → 去装字体
- `?` → 字体在但没这个字的字形 → 去查**映射链**，不是查字体文件

搞错方向会浪费大量时间：本机 `simhei.ttf` 的 cmap 有 **28522 项**，
「选、配、环、动、带、葫芦、给、储」一个都不缺。

### 同一个字在不同位置表现不同 → 不是字体问题

如果同一个字在同一行里一处正常一处是 `?`，
那就不是「字体缺这个字形」（同一个字体不会时有时无），
而是**不同文字实体走了不同的渲染路径**（比如行内字体覆盖 `\fSimSun|b0|c134|p2;`）。

### 别改二进制

DWG 有校验和，等长替换 `{\fSimSun|b0|` → `{\fsimhei|b0|` 会让文件损坏。
本机试过，AutoCAD 提示「需要修复」，该副本已删除。

---

## 已知未解决

### 图形区表格文字仍是 `?`

**现象**：AutoCAD **界面**中文完全正常，只有 DWG **图形区**设备材料表里的汉字是 `?`，且是**部分字**：

```text
筒式磁?机????      10吨手????起重机
四管分?器          弱磁?池
SLon—2500立?脉?高梯度磁?机
```

正常的字：筒、式、磁、机、吨、手、起重机、气罐、弱、池、一次旋流器…
变成 `?` 的字：选、配、环、动、带、葫芦、给、储…

**已确认的事实**：

- 图纸 `磨磁车间断面图.dwg`（AC1032，205598 字节）里有 6 处
  MTEXT 行内字体覆盖 `{\fSimSun|b0|c134|p2;}`；
- `acad.fmp` 原本没有任何中文映射，`acad.fmp` 与 `FONTALT` 都没配中文替代；
- SimSun / SimHei / msyh 对这些字的 cmap **全都齐全**；
- `gbcbig.shx` 经解析确认**完整覆盖**选/动/离/式（a1–fe 全段）。

**已试且无效 / 有害的路径**：

| 尝试 | 结果 | 结论 |
|---|---|---|
| 放独立 `simsun.ttf` / `msyh.ttf` 进 AutoCAD 的 `Fonts` | 无变化 | 不是「按文件名找不到字体」 |
| `acad.fmp` 把 `SimSun` → `gbcbig.shx` | **更糟：汉字全变空白** | 这套 wine 下 SHX 中文大字体画不出来 |
| `acad.fmp` 把 `SimSun`/`simplex.shx`/`txt.shx` → `simhei.ttf` | 无变化 | 不是 acad.fmp 能覆盖的层 |
| AutoCAD `STYLE` 命令把所有文字样式改成 `simhei.ttf` | 无变化 | 不是文字样式的主字体指向问题 |
| 直接改 DWG 字节替换行内字体名 | **文件损坏** | DWG 有校验和，不能等长替换 |
| 补 `scbig.shx` + 配 `bigfont.ini` 代码页 5 → GBK | **未验证** | 见下 |

**待验证 / 下一步判据**：

1. `fix-cad-bigfont.sh` 落地后需要**完全退出 AutoCAD 再启动**（wineserver 要重载字体），
   本机尚未收到重启后的效果确认；
2. 若仍失败，在真实桌面用 AutoCAD `STYLE` 对话框**直接看**该表格文字样式当前的
   「SHX 字体 / 大字体 / TrueType」三项实际值 —— **不看猜测，看界面**；
3. 检查 Wine 的 GDI+ 是把 DWG 里的中文当 GBK 还是 Unicode 传入，
   若按 GBK 而字体按 Unicode 索引，就会出现这种「部分字命中、部分字 `?`」的选择性失败。

### 其他未验证项

- 3D 建模、大图纸性能未测（2D 正常）；
- 打印 / 出图（`AcBGPlot`）未验证；
- Autodesk 账号登录、云盘未试（都走 WebView2，本 prefix 内没有 WebView2）。

---

## 延伸文档

| 文档 | 内容 |
|---|---|
| [docs/00-environment.md](docs/00-environment.md) | 实测环境、Neutron 部署布局、安装介质结构、磁盘占用 |
| [docs/troubleshooting.md](docs/troubleshooting.md) | 逐日排障记录：三套映射表、SHX 大字体机制、wineserver 回写、mountmgr 死锁 |
| [docs/README.md](docs/README.md) | 文档索引 + 一分钟速览（症状 → 层级 → 解法对照表） |

---

## 免责声明

- 本仓库**不含也不分发**任何破解件、激活工具或 Autodesk 商业软件的非法副本。
  安装步骤使用 Autodesk 官方公开的离线介质，**需要你自己拥有合法的许可证**。
- AutoCAD 是 Autodesk, Inc. 的注册商标。本项目与 Autodesk 无隶属关系。
- Neutron / neutron-wine 由 [Nico-LaFoucate](https://github.com/Nico-LaFoucate) 开发，
  本仓库只是记录使用过程。
- 使用 wine 运行商业软件涉及许可条款，请自行确认符合你的当地法规与
  Autodesk 的最终用户许可协议（EULA）。

## 参考

- [Neutron](https://github.com/Nico-LaFoucate/neutron) —— CLI 与打补丁的 wine 运行时
- [neutron-wine](https://github.com/Nico-LaFoucate/neutron-wine) —— wine 补丁源码
- [Mud Hut](https://github.com/Nico-LaFoucate/Mud-Hut) —— 离线安装器
- [Collider](https://github.com/Nico-LaFoucate/Collider) —— 图形界面
- 本仓库 `docs/` —— 逐日排障记录，含原始判据

## 许可证

MIT，见 [LICENSE](LICENSE)。
