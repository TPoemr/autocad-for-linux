# 文档索引

按阅读顺序排列。

| 文档 | 内容 |
|---|---|
| [autocad-2026.md](autocad-2026.md) | **AutoCAD 2026 完整记录**：CER 1627、DDA 下载卡死、Neutron 程序启动、内存实测、许可端口 37757、`clic://` 认证限制 |
| [00-environment.md](00-environment.md) | 实测环境、Neutron 部署布局、安装介质结构、磁盘占用 |
| [troubleshooting.md](troubleshooting.md) | 逐日排障记录：三套映射表、SHX 大字体、wineserver 回写、mountmgr 死锁 |

主流程与命令见 [README](../README.md)。

---

## 一分钟速览

**问题症状与对应解法**：

| 症状 | 层级 | 解法 | 脚本 |
|---|---|---|---|
| 界面中文全是 `?` | Wine `Fonts\Replacements` 替换链落到纯拉丁字体 | 让第一顺位 `Noto Serif CJK SC` 真实存在 | `fix-wine-cjk.sh` |
| 同上，且 GDI+ 仍缺字 | `FontLink\SystemLink` 缺 TrueType 轮廓链接 | 补 `SIMSUN.TTF` / `MSYH.TTF` 类链接 | `fix-wine-fonts.sh` |
| 图形区表格部分字 `?` | AutoCAD 找不到期望的 SHX 大字体文件名 | 补 `scbig.shx` + 配 `bigfont.ini` | `fix-cad-bigfont.sh` |
| 窗口没有最小化/最大化/关闭 | wine 无 DWM 非客户区绘制 | 用 wine 虚拟桌面 | `launch-autocad2025.sh` |
| 重启后所有 wine 程序卡死 | mountmgr 与 udisks2 的 D-Bus 锁反转 | 遮住 `/run/dbus` | `wine-nobus` |
| 窗口开了但中间是黑的 | wine 不翻译 argv 里的路径 | POSIX 路径转 `Z:\` | `launch-autocad2025.sh` |
| 登录弹出白框 | Gecko 自报 MSIE 7.0，撞上「需要 IE 11」兜底页 | 用系统浏览器登录 | `--signin` |

---

## 核心判据（记下来，少走弯路）

1. **方框 `□` ≠ 问号 `?`**
   - `□` = 字体文件缺失 → 去装字体
   - `?` = 字体在但没这个字形 → 去查**映射链**
2. **同一个字在不同位置表现不同 → 不是字体问题**
   同一个字体不会时有时无，那是不同实体走了不同渲染路径。
3. **改注册表前必须 `wineserver -k`**
   否则 wineserver 退出时会用内存里的旧表覆盖磁盘改动。
4. **别改 DWG 二进制**
   DWG 有校验和，等长替换会让文件损坏。
5. **沙箱里的 `/dev` 是隔离的**
   不能在受限环境里判断 wine 的真实运行状态，用 `systemd-run --user` 绕出去。
6. **问号 ≠ 缺字**。问号说明**字体在，但没有这个字的字形**——
   方向应该是查映射链（谁把请求路由到了哪个字体），而不是反复装字体。
