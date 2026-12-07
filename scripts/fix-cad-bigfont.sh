#!/usr/bin/env bash
# fix-cad-bigfont.sh —— 修复 AutoCAD 2025 (wine / Neutron) 下部分汉字显示为 "?"
#
# 用法: fix-cad-bigfont.sh [prefix 目录]
#   默认: $HOME/.local/share/neutron/prefixes/autocad2025
#
# ------------------------------------------------------------------
# 根因
# ------------------------------------------------------------------
# 图纸 MTEXT 用 {\fSimSun|b0|c134|p2;  —— c134 = 字符集134 = ANSI 936 = GBK 简体。
# AutoCAD 渲染「TrueType + 字符集」文本时:
#     拉丁字形 <- TrueType(SimSun) 本身
#     汉字字形 <- STYLE 指定的大字体(bigfont), 按 bigfont.ini 的【代码页索引】选文件
# AutoCAD 简体中文版对代码页索引 5(简体)期望的文件名是 scbig.shx;
# 而本 prefix 的 Fonts 目录里只有 gbcbig.shx(a1-fe, GBK) —— 落到非 GBK 大字体上,
# 简体独有字(选/动/离)就画不出 -> "?"。通用汉字仍可画, 所以同一行里
# 有的字正常、有的变问号。
#
# ------------------------------------------------------------------
# 为什么不能靠改 system.reg 修
# ------------------------------------------------------------------
# wineserver 退出时会把内存里的注册表整体写回磁盘, 覆盖任何外部改动。
# 实测: 11:53 写入 96 条族名 -> 12:20 AutoCAD 退出后被【精确冲掉 24 条】,
# 其余 748 条原封不动 —— 典型 wineserver 回写特征。
#
# 所以本脚本只动三处【不受回写影响】的位置:
#   1) AutoCAD 自己的 Fonts 目录(补它期望的文件名)
#   2) bigfont.ini(代码页映射)
#   3) 字体【文件名】(Neutron 按文件名生成注册名, 等于绕过注册表)
set -uo pipefail

PREFIX="${1:-$HOME/.local/share/neutron/prefixes/autocad2025}"
ACAD_FONTS="$PREFIX/drive_c/Program Files/Autodesk/AutoCAD 2025/Fonts"
WIN_FONTS="$PREFIX/drive_c/windows/Fonts"

# bigfont.ini 在 AppData/Roaming 下, 用户名可能不同 —— 自动找
INI=""
for d in "$PREFIX"/drive_c/users/*/AppData/Roaming/Autodesk/AutoCAD*/R*/chs/Support; do
    [ -f "$d/bigfont.ini" ] && INI="$d/bigfont.ini" && break
done

[ -d "$ACAD_FONTS" ] || { echo "找不到 AutoCAD Fonts 目录: $ACAD_FONTS"; exit 1; }

copy_font() {
    local dir="$1" src="$2" dst="$3"
    [ -d "$dir" ] || { echo "  跳过 (无 $dir)"; return; }
    [ -f "$dir/$src" ] || { echo "  跳过 $dst (缺 $src)"; return; }
    if [ -f "$dir/$dst" ] && cmp -s "$dir/$src" "$dir/$dst"; then
        echo "  = $dst 已就位"
    else
        cp "$dir/$src" "$dir/$dst" && echo "  ✓ $dst <- $src"
    fi
}

echo "===== 0) 停掉 wineserver ====="
# 必须先停: wineserver 退出时会把内存里的旧注册表写回磁盘。
# 这里只做提示 —— 若 prefix 正被使用，请自行先关掉 AutoCAD。
if command -v wineserver >/dev/null 2>&1 && wineserver -k >/dev/null 2>&1; then
    echo "  ✓ wineserver 已停止"
else
    echo "  ⚠️  无法停止 wineserver。若 AutoCAD 正在运行，请先完全退出再执行本脚本，"
    echo "      否则注册表改动会被 wineserver 回写覆盖。"
fi

echo
echo "===== 1) 补齐 AutoCAD 期望的大字体文件名 ====="
copy_font "$ACAD_FONTS" gbcbig.shx    scbig.shx      # GBK 简体 (a1-fe)
copy_font "$ACAD_FONTS" chineset.shx   tcbig.shx      # Big5 繁体 (80-ff)
copy_font "$ACAD_FONTS" bigfont.shx    jbigfont.shx   # 日文 (80-9e)
copy_font "$ACAD_FONTS" bigfont.shx    kbigfont.shx   # 韩文

echo
echo "===== 2) 配置 bigfont.ini 的代码页映射 ====="
if [ -n "$INI" ] && [ -f "$INI" ]; then
    echo "  目标: $INI"
    cp -n "$INI" "$INI.bak-$(date +%m%d-%H%M%S)" 2>/dev/null || true
    python3 - "$INI" <<'PYEOF'
import sys
p = sys.argv[1]
raw = open(p, 'rb').read()
# 该 ini 是 GBK 编码; 保留原注释, 重写有效映射行
head = [l for l in raw.split(b'\r\n') if l.strip().startswith(b'#')]
mapping = (b"GCBBIG.SHX;5\r\n"      # 简体中文 -> GBK
           b"SCBIG.SHX;5\r\n"
           b"CHINESET.SHX;2\r\n"    # 繁体中文 -> Big5
           b"TCBIG.SHX;2\r\n"
           b"BIGFONT.SHX;1\r\n"     # 日文
           b"JBIGFONT.SHX;1\r\n"
           b"KBIGFONT.SHX;3\r\n")   # 韩文
open(p, 'wb').write(b'\r\n'.join(head) + b'\r\n\r\n' + mapping)
for l in mapping.decode('gbk').strip().split('\r\n'):
    print("   ", l)
PYEOF
else
    echo "  (未找到 bigfont.ini, 跳过 —— AutoCAD 首次运行后才会生成)"
fi

echo
echo "===== 3) 让 Wine 能解析到正确族名 (文件名式注册, 不受回写影响) ====="
# Neutron 的 register_prefix_fonts() 用 add(splitext(fn)[0] + suffix, fn) 注册,
# 即【注册名 = 文件名去扩展名】。所以把文件复制成族名式的名字即可。
copy_font "$WIN_FONTS" NotoSerifCJK-Regular.ttc "Noto Serif CJK SC.ttc"
copy_font "$WIN_FONTS" NotoSerifCJK-Bold.ttc    "Noto Serif CJK SC Bold.ttc"
copy_font "$WIN_FONTS" NotoSansCJK-Regular.ttc  "Noto Sans CJK SC.ttc"
copy_font "$WIN_FONTS" NotoSansCJK-Bold.ttc     "Noto Sans CJK SC Bold.ttc"

echo
echo "完成。完全退出 AutoCAD 后重新启动即可生效 (wineserver 需要重载字体)。"
echo "注意: 本脚本只处理【大字体与族名】这一层。图形区仍显示 ? 的，"
echo "      见 docs/troubleshooting.md 第八节 —— 那是另一条链路。"
