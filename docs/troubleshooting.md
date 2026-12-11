# 排障记录：AutoCAD 2025 中文 `?` 与 wine 全盘卡死

> 本文是 2026-12-06 至 12-07 两天的排障记录，保留原始判据与失败路径。
> **目的不是「给个能用的答案」，而是让后来者别再走一遍死路。**
>
> 结论先行：
> - 界面中文（`?` → 正常）**已修复**；
> - AutoCAD 2025 可启动、窗口完整、能开图；
> - **图形区表格文字仍是 `?`，未解决**，原因与界面字体不是同一条链路。
>
> 未解决部分在文末明确列出，不写成「已修好」。

**环境**：Arch Linux / kernel 7.3.6 · neutron-wine `11.10-240`（TkG ntsync 构建）·
GNOME 51.2 Wayland · AutoCAD 2025 简体中文（Autodesk 官方离线安装器，25.0.58.0）

---

## 一、先分清症状

排障第一步不是猜，是分类：

| 症状 | 含义 | 该查什么 |
|---|---|---|
| 方框 `□` | 字体文件**缺失** | 字体装没装、路径对不对 |
| 问号 `?` | 字体在，但**没有这个字的字形** | **映射链**，不是字体文件 |
| 白框 | 内嵌浏览器页没渲染出来 | IE 控件 / WebView2 / GPU 合成链 |

本机图形区是问号 → 「去装中文字体」这个直觉从一开始就错了。

---

## 二、三套互相覆盖的映射表

真正起作用的是三层，且**后写的会覆盖先写的**。

### 2.1 第一层：`Fonts` 键 —— Neutron 把宿主字体全灌成 `Z:` 路径

Neutron 的 `register_prefix_fonts()` 在 provision 时跑 `fc-list : file`，把主机字体
以 `Z:\home\…`、`Z:\usr\…` 写进 `HKLM\…\CurrentVersion\Fonts`；
而真正需要的 `C:\windows\Fonts\*.ttf` 一条都没有。

更麻烦的是 **wine 每次启动还会把 fontconfig 扫到的字体再写回注册表**（实测 178 → 242 条），
所以只在注册表里删 `Z:` 条目没用 —— 必须让字体文件**真的躺在** `C:\windows\Fonts` 里。

`scripts/fix-wine-fonts.sh` 从宿主 Windows 分区整库同步
（348 个文件里取 138 TTF + 15 TTC，跳过 192 个 wine 用不上的 `.fon` 位图字体），
再用 `fc-scan` 提取族名重建 Fonts 键。实测：photoshop 178 / premiere 160 / autocad2025 276 个字体。

### 2.2 第二层：`Replacements` 表 —— 中文全指向纯拉丁字体

PS 界面请求 `SimSun`，而这张表里写的是：

```text
"SimSun"          = "Noto Serif CJK SC\0Source Han Serif SC\0Adobe Clean\0"
"SimHei"          = "Noto Sans CJK SC\0Source Han Sans SC\0Adobe Clean\0"
"Microsoft YaHei" = "Noto Sans CJK SC\0Source Han Sans SC\0Adobe Clean\0"
"Segoe UI"        = "Adobe Clean\0Selawik\0Tahoma\0"
```

语义是 **Wine 取第一个「已安装」的族**（Neutron 源码 `_installed_replacement_target`
与自己的测试都写明）。前两个 Noto CJK 族当时没装，于是落到 `Adobe Clean` ——
`AdobeClean-*.otf` 是纯拉丁字体，没有汉字字形，全部画成 `?`。

> **这里踩过一个大坑**：直接删掉这 35 条映射**完全无效**，
> 因为 Neutron 每次启动都会把表写回去
> （实测 15:35 删掉 → 15:37:03 文件恢复，字节数与备份完全一致）。
>
> 正确做法是让**第一顺位真实存在**：`scripts/fix-wine-cjk.sh` 把宿主
> `/usr/share/fonts/noto-cjk/{NotoSans,NotoSerif}CJK-{Regular,Bold}.ttc`
> 复制进 prefix 的 `C:\windows\Fonts` 并登记（TTC 含 SC/TC/JP/KR/HK 五族，一次覆盖所有 CJK 链）。

> 顺带：prefix 里原有的 `NotoSansSC-VF.ttf` / `NotoSerifSC-VF.ttf` 族名是 `Noto Sans SC`
> （少了 `CJK`），且是**可变字体**，不满足替换链的族名，等于没装。

### 2.3 第三层：`FontLink\SystemLink` —— GDI+ 只认 TrueType 轮廓

Neutron 自己的测试 `tests/test_gdiplus_cjk_links.py` 讲得很清楚：

- GDI+ 遇到字体缺的字，会去 `HKLM\…\FontLink\SystemLink` 找链接；
- 链接**按「解析后的族名」查**，且族名必须是 GDI+ 能列出的、**TrueType 轮廓**字体自己的名字；
- **Noto Sans CJK 是 PostScript（CFF）轮廓，GDI+ 直接忽略**。

因此要补的是 `MSYH.TTF,Microsoft YaHei`、`SIMSUN.TTF,SimSun` 这类
指向真正 `.ttf`（glyf 轮廓）的链接，并且挂在 `SimSun`、`Arial`、`Tahoma` 等
「GDI+ 实际会解析到」的族下面。已对 autocad2025 prefix 补过 15 个族。

---

## 三、AutoCAD 侧的第二套机制：SHX 大字体

Wine 侧的映射表修好后，**界面中文正常了，图形区仍不是**。
说明 AutoCAD 有它自己的一套字体引擎。

### 3.1 行内字体覆盖与 `c134`

图纸里的 MTEXT 带行内字体覆盖：

```
{\fSimSun|b0|c134|p2;
```

- `\fSimSun` → 字体 = SimSun（TrueType）
- `|b0` → 不加粗
- `|c134` → **字符集 134 = ANSI 936 = GBK 简体中文**
- `|p2` → 段落属性

AutoCAD 渲染「TrueType + 字符集」文本时：
**拉丁字形来自 TrueType 本身，汉字字形来自 STYLE 指定的大字体（bigfont）**，
按 `bigfont.ini` 的**代码页索引**选文件。

### 3.2 `bigfont.ini` 是关键

`drive_c/users/<用户>/AppData/Roaming/Autodesk/AutoCAD 2025/R25.0/chs/Support/bigfont.ini`
是 AutoCAD 记录 SHX 大字体映射的配置文件。**它是 GBK 编码**，用 `decode('gbk')` 读。

内容形如：

```text
# 注释里写明: SCBIG.SHX;5 —— 代码页索引 5 = 简体中文
```

AutoCAD 简体中文版对代码页索引 **5（简体）** 期望的文件名是 `scbig.shx`。
而本 prefix 的 Fonts 目录里**没有 `scbig.shx`**，只有：

| 文件 | 字符集范围 | 语种 | 能画「选/动/离」吗 |
|---|---|---|---|
| `gbcbig.shx` | a1–fe | GBK 简体 | ✅ 能 |
| `chineset.shx` | 80–ff | Big5 繁体 | ❌ 不能 |
| `bigfont.shx` | 80–9e | 日文半角 | ❌ 不能 |
| `whgtxt.shx` | a1–c8 | GB2312 区 | ⚠️ 部分 |

落到非 GBK 的大字体上 → 简体独有字画不出来 → `?`；
而通用汉字仍可画，**所以同一行里既有正常字也有问号**。

> 这解释了那个最反常的现象：**同一行里「立」是正常宋体，「式」却是问号。**
> 不是整行字体问题，是单字级别的映射失败。

### 3.3 解析 SHX 大字体字符集的方法

想知道某个 `.shx` 覆盖哪些码位，解析头部即可：

```python
import struct
b = open(path, 'rb').read(40)
assert b[:11] == b'AutoCAD-86 ' and b[11:12] == b'b'   # 'b' = bigfont, 'u' = unifont
r = b[26:]
start = struct.unpack_from('<H', r, 5)[0]
end   = struct.unpack_from('<H', r, 7)[0]
```

`gbcbig.shx` 的实测输出：`a1-fe`，与文档描述的 GBK 双字节区一致。

进一步解析字形表（每条 = `u16 code, u8 flags, u16 length`，长度覆盖 `code..code+length`）
可确认 `gbcbig.shx` **完整覆盖**选/动/离/式 —— 问题纯粹是 AutoCAD 找不到它期望的文件名。

### 3.4 修复

`scripts/fix-cad-bigfont.sh` 做三件事：

1. AutoCAD Fonts 目录补齐它期望的文件名
   （`scbig.shx←gbcbig.shx`、`tcbig.shx←chineset.shx`、
   `jbigfont.shx←bigfont.shx`、`kbigfont.shx←bigfont.shx`）
2. `bigfont.ini` 显式登记代码页映射
3. 把 CJK 字体**复制**成族名式文件名放进 `C:\windows\Fonts`
   （`Noto Serif CJK SC.ttc` 等）

第 3 点单独说明：Neutron 的 `register_prefix_fonts()` 每次启动都用
`add(splitext(fn)[0] + suffix, fn)` 注册，即**注册名 = 文件名去扩展名**。
所以只要文件名是 `Noto Serif CJK SC.ttc`，Neutron 每次都会自动注册出
`Noto Serif CJK SC` 这个族名 —— **不用碰注册表，也不会被回写覆盖**。

---

## 四、wineserver 回写：为什么改注册表会「看起来没生效」

### 4.1 现象

11:53 往 `system.reg` 写入 96 条族名注册项，12:20 退出 AutoCAD 后，
再打开发现那 96 条**被精确冲掉 24 条，其余 748 条原封不动**。

### 4.2 机制

**wineserver 退出时会把内存里的注册表整体写回磁盘。**
如果 wineserver 在你改文件**之前**就已启动，它内存里就是旧值 —— 退出时会把你的改动覆盖掉。

「精确冲掉我加的、其余原样保留」正是这个机制的典型特征。

### 4.3 由此得出的硬规则

> **改 `system.reg` 之前必须 `wineserver -k`。**
> 否则退出时用内存旧表覆盖磁盘改动。

需要长期生效的修复，**优先落在**：
- AutoCAD 自己的目录（`Fonts/`、`Support/`）
- 字体**文件名**（Neutron 按文件名生成注册名）

这两处都不受回写影响。本仓库的 `fix-cad-bigfont.sh` 就是按这个原则设计的。

---

## 五、mountmgr 与 udisks2 的锁反转（全盘卡死）

这条与字体无关，但同样致命，单列一节。

### 5.1 现象

重启后三个 prefix（PR / PS / CAD）**同时**坏掉：

- 进程活着，`vis=0` 无窗口；
- `wine cmd` 40 秒以上无响应；
- `wine reg add` 30 秒超时；
- 界面永远停在「正在初始化」。

### 5.2 两个被证伪的假设（记下来是为了少走回头路）

| 假设 | 为什么被推翻 |
|---|---|
| `/dev/ntsync` 丢了，TkG 硬编码 ntsync 导致卡死 | 用户侧 `ls -l /dev/ntsync` 显示 14:07 就在、权限 0666；`neutron doctor` 报 `ok ntsync active`。**是排查工具的沙箱看不到设备** |
| 32 位兼容层坏了（`ld-linux.so.2` 段错误、i386 preloader 自旋） | 工具 shell 的 `/dev` 是隔离的，用 `systemd-run --user` 绕出去后 32 位完全正常。**沙箱内测 32 位必崩，不能用来判断宿主状态** |

### 5.3 真因与判据

打开调试后抓到的是 `winedevice.exe` 各占满一个核：

```bash
WINEDEBUG=+mountmgr wine reg query 'HKCU\Software\Wine'
# RtlpWaitForCriticalSection ... dlls/mountmgr.sys/device.c: device_section
```

`mountmgr.sys` 主线程在持 `device_section` 临界区处理 MOUNTMGR IOCTL，
宿主 udisks2 的 D-Bus 信号线程同时在等这个锁 —— **锁反转死锁**。
prefix 的「启动完成」事件永不置位，于是所有 wine 程序的启动阶段全部挂住。

它取决于宿主 D-Bus 的事件流量（udisks2 / UPower / bluez / NetworkManager），
**与 prefix 内容无关** —— 这解释了为什么三个 app 一起坏、且是重启后才坏。

### 5.4 修法

新增 `scripts/wine-nobus`：在 `unshare -Ur -m` 命名空间里用空 tmpfs 遮住 `/run/dbus`
再 exec wine。已接入启动器的 launch 模式。

| 操作 | 修复前 | 修复后 |
|---|---|---|
| `wine reg query HKCU\Software\Wine` | 40 s 超时 | **1.0 s 返回** |

> 它挡的是**系统总线**，Windows 程序本身不用它，无副作用。
> 若用户命名空间被禁用，脚本会退回普通 wine（死锁复现，但至少能起）。

### 5.5 `ntsync` 设备节点需要持久化

虽然不是这次卡死的根因，`/dev/ntsync` 重启后消失仍是真问题：
内核 7.3.6 把 ntsync 注册成 misc 设备后，devtmpfs **不会自动建节点**，
udev 规则只改权限不建节点。

```ini
# /etc/tmpfiles.d/ntsync.conf
c /dev/ntsync 0666 root root - 10:262
```

`systemd-tmpfiles-setup` 会在开机时创建它。

---

## 六、其他坑（简表）

| 现象 | 根因 | 修法 |
|---|---|---|
| 窗口顶部没有最小化/最大化/关闭 | AutoCAD 自己画标题栏，但按钮依赖 DWM 非客户区绘制，wine 没有 | `wine explorer "/desktop=AutoCAD2025,1600x1000" acad.exe` |
| 登录弹出一片白框 | Autodesk 登录页走 IE 控件 → Wine Gecko 自报 MSIE 7.0 → 跳「需要 IE 11」兜底页 | 把 `http://127.0.0.1:36677/ui/v1/lgs.html` 丢给系统浏览器；或带 `.dwg` 启动避开起始页 |
| 窗口开了但中间一大块黑 | wine 不翻译 argv 里的路径，AutoCAD 把 `/home/...` 解析成 `C:\home\...`，打不开文件就静默退回起始页 | 启动脚本的 `to_win()` 转成 `Z:\...` |
| `acad.exe "x.dwt"` 被静默忽略 | `.dwt` 不是普通图纸参数 | 用 `/t` |
| 起始页（WebView2）必黑，`exit_code=34` | Chromium 合成网页要 DirectComposition 交换链，DXVK 的 dxgi 未实现 | 别让起始页出现：带图纸启动或 `/t` |
| 2026：文件对话框不出现 / 对话框字体错乱 | `NEUTRON_ROLE_GATE=1`（默认）扣住还没有 xdg role 的对话框 surface | 启动时 `export NEUTRON_ROLE_GATE=0`；两处 `FixedProfile\General Configuration` 的 `FileDialog=1` |
| 2026：ViewCube 黑块但能点击 / 提示“已禁用硬件加速” | 自定义 Heidi 驱动路径带结尾 `\`，拼接成 `Drv\\acaddm17.hdi`，依赖加载失败，AutoCAD 记录 FailureStatus/ProblemState 并禁用加速 | 退出 AutoCAD 后运行 `scripts/fix-cad-viewcube-accel.sh <prefix>`，重启 |
| 安装器报 `cannot find the FreeType font library` | 缺 freetype2 / lib32-freetype | `pacman -S freetype2 lib32-freetype` |

---

## 七、方法论：排查工具本身的 `/dev` 是隔离的

这条比任何具体修复都重要。

- 自动化工具所在 shell 的 `/dev` **只有 7 个基础节点**
  （full/null/random/shm/tty/urandom/zero），连 `/dev/dri`、`/dev/ntsync` 都看不到；
- 在其中跑 32 位程序必段错误、跑 wine 必然 100% 内核态自旋卡死；
- `unshare -Ur` 里也不能 `mknod` 字符设备（需初始用户命名空间的 CAP_MKNOD）；
- 因此**不能在这个环境里判断 wine 的真实运行状态**，
  所有「我实测卡死/崩溃」的结论都要用 `systemd-run --user` 或让用户在本机终端复测一遍。

本次因这个坑先后误判过 ntsync 和 32 位兼容层，各浪费一轮。

### 另外三条通用判据

1. **别改二进制**。DWG 有校验和，等长替换 `{\fSimSun|b0|` → `{\fsimhei|b0|`
   会让文件损坏，AutoCAD 提示「需要修复」。
2. **同一个字在不同位置表现不同 → 不是字体问题**。
   同一个字体不会时有时无，那是不同实体走了不同渲染路径。
3. **核对字体字形表**再下结论。本机 `simhei.ttf` 的 cmap 有 28522 项，
   「选、配、环、动、带、葫芦、给、储」一个都不缺 ——
   方向错了就一直在错的路上找。

---

## 八、图形区表格文字仍是 `?` —— 未解决

### 8.1 现象与边界

AutoCAD 2025 **界面**中文（标题栏、Ribbon、菜单）完全正常，
只有 DWG **图形区**设备材料表里的汉字是 `?`，且是**部分字**：

```text
筒式磁?机????      10吨手????起重机
四管分?器          弱磁?池
SLon—2500立?脉?高梯度磁?机
```

正常的字：筒、式、磁、机、吨、手、起重机、气罐、弱、池、一次旋流器…
变成 `?` 的字：选、配、环、动、带、葫芦、给、储…

### 8.2 图纸侧证据

`磨磁车间断面图.dwg`（AC1032，205598 字节）里有 6 处
MTEXT 行内字体覆盖 `{\fSimSun|b0|}`；`acad.fmp` 原本没有任何中文映射，
`acad.fmp` 与 `FONTALT` 都没有配置中文替代。

### 8.3 已试且无效 / 有害的路径

| 尝试 | 结果 | 结论 |
|---|---|---|
| 放独立 `simsun.ttf` / `msyh.ttf` 进 AutoCAD 的 `Fonts` | 无变化 | 不是「按文件名找不到字体」 |
| `acad.fmp` 把 `SimSun` → `gbcbig.shx` | **更糟：汉字全变空白** | 这套 wine 下 SHX 中文大字体画不出来 |
| `acad.fmp` 把 `SimSun`/`simplex.shx`/`txt.shx` → `simhei.ttf` | 无变化 | 不是 acad.fmp 能覆盖的层 |
| AutoCAD `STYLE` 命令把所有文字样式改成 `simhei.ttf` | 无变化 | 不是文字样式的主字体指向问题 |
| 直接改 DWG 字节，把 `{\fSimSun\|b0\|` 换成 `{\fsimhei\|b0\|` | **文件损坏**，提示「需要修复」 | DWG 有校验和，不能等长替换；该副本已删除 |

**核对过字体本身**：`simhei.ttf` 的 cmap 有 28522 项，
「选、配、环、动、带、葫芦、给、储…」**一个都不缺**。
所以剩余 `?` 不是字形覆盖问题，而是文字绘制链路（GDI+ / 图形引擎）的编码或链接问题。

### 8.4 下一步判据（别再猜字体文件）

1. 等 `fix-cad-bigfont.sh` 那次改动的**重启验证结果**；
2. 若仍失败，在真实桌面用 AutoCAD `STYLE` 对话框**直接看**该表格文字样式当前的
   「SHX 字体 / 大字体 / TrueType」三项实际值 —— 不看猜测，看界面；
3. 检查 Wine 的 GDI+ 是把 DWG 里的中文当 GBK 还是 Unicode 传入，
   若按 GBK 而字体按 Unicode 索引，就会出现「部分字命中、部分字 `?`」这种选择性失败。

---

## 九、脚本清单

| 脚本 | 作用 |
|---|---|
| `scripts/wine-nobus` | 遮住 `/run/dbus` 后启动 wine，绕开 mountmgr 锁反转 |
| `scripts/fix-wine-fonts.sh` | 从宿主 Windows 同步整库字体、重建 Fonts 键 |
| `scripts/fix-wine-cjk.sh` | 装 Noto CJK，补齐 `Replacements` 第一顺位 |
| `scripts/fix-cad-bigfont.sh` | 补 AutoCAD 大字体文件名 + 配 `bigfont.ini` + 族名式字体文件 |
| `scripts/install-autocad2025.sh` | 用官方离线介质装 AutoCAD 2025 |
| `scripts/launch-autocad2025.sh` | 启动器（虚拟桌面 + 路径转换 + nobus + 许可自检） |

> **共同注意**：改注册表前必须 `wineserver -k`，否则 wineserver 退出时会用内存里的旧表覆盖磁盘。
> 脚本都会先备份 `system.reg.bak-*`。这些是对 Neutron 自身映射机制的补救，
> 属于「知道自己在做什么才用」的修复，不是常规安装步骤。
