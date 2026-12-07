#!/usr/bin/env bash
# install-autocad2025.sh —— 用 Autodesk 官方离线介质在 wine prefix 里装 AutoCAD 2025
#
# 用法:
#   install-autocad2025.sh --prefix <prefix 目录> --media <Setup 目录> [--language zh-CN]
#
# 例:
#   install-autocad2025.sh \
#     --prefix ~/.local/share/neutron/prefixes/autocad2025 \
#     --media /path/to/AutoCAD_2025_简体中文/Setup
#
# 重要:
#   * 必须用 Neutron 的 wine，不能用系统 wine（prefix 带版本戳，混用会报 version mismatch）
#   * --offline_mode 必须给，否则 ODIS 会尝试联网，退化成需要 Autodesk 账号的在线安装
#   * 改注册表前会 wineserver -k，避免 wineserver 退出时用内存旧表覆盖磁盘改动
set -euo pipefail

prefix=""
media=""
language="zh-CN"
install_dest="D:\\Autodesk"

usage() { sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

while (( $# )); do
    case "$1" in
        --prefix)      prefix="${2:-}"; shift 2 ;;
        --media)       media="${2:-}"; shift 2 ;;
        --language)    language="${2:-}"; shift 2 ;;
        --install-dest) install_dest="${2:-}"; shift 2 ;;
        -h|--help)     usage ;;
        *) echo "未知参数: $1" >&2; usage ;;
    esac
done

[ -n "$prefix" ] || { echo "缺少 --prefix" >&2; exit 1; }
[ -n "$media" ]  || { echo "缺少 --media" >&2; exit 1; }
[ -d "$media" ]  || { echo "介质目录不存在: $media" >&2; exit 1; }
[ -f "$media/Setup.exe" ] || { echo "介质里没有 Setup.exe: $media" >&2; exit 1; }

# ---------- 定位 Neutron 的 wine ----------
neutron_root="${NEUTRON_ROOT:-$HOME/.local/share/neutron}"
runtime_ver="${NEUTRON_WINE_VERSION:-11.10-240}"
winebin="$neutron_root/runtime/neutron-wine-$runtime_ver/bin"
if [[ ! -x "$winebin/wine" ]]; then
    alt="$neutron_root/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin"
    [[ -x "$alt/wine" ]] && winebin="$alt"
fi
if [[ ! -x "$winebin/wine" ]]; then
    echo "找不到 Neutron 的 wine。先跑 neutron setup，或设 NEUTRON_ROOT / NEUTRON_WINE_VERSION。" >&2
    exit 1
fi

export WINEPREFIX="$prefix"
export WINEARCH=win64
export WINESERVER="$winebin/wineserver"
export PATH="$winebin:$PATH"
export WINEDEBUG=-all
# mscoree/mshtml 置空：让 wine 走内置实现，否则 .NET 安装器与 Gecko 会抢
export WINEDLLOVERRIDES="mscoree,mshtml="

mkdir -p "$prefix"

echo "=== [1/6] 准备 prefix ==="
if [[ ! -d "$prefix/drive_c" ]]; then
    "$winebin/wine" wineboot -i >/dev/null 2>&1 || true
fi
# 关键：wineserver 会把内存里的注册表整体写回磁盘。
# 后续要改注册表，所以先把它停掉，避免旧值覆盖新值。
"$winebin/wineserver" -k >/dev/null 2>&1 || true
sleep 1
"$winebin/wineserver" -w >/dev/null 2>&1 || true

echo "=== [2/6] 设置 Windows 版本为 win10 ==="
"$winebin/wine" reg add 'HKCU\Software\Wine' /v Version /d win10 /f >/dev/null 2>&1 || true

echo "=== [3/6] 检查 FreeType ==="
if ! "$winebin/wine" reg query 'HKCU\Software\Wine' >/dev/null 2>&1; then
    echo "  ⚠️  wine 无法响应。若日志里有 'cannot find the FreeType font library'，"
    echo "      请先装 freetype2 与 lib32-freetype。"
fi

echo "=== [4/6] 关闭 mono / 设置 DLL 覆盖 ==="
"$winebin/wine" reg add 'HKCU\Software\Wine\DllOverrides' /v mscoree /d '' /f >/dev/null 2>&1 || true
"$winebin/wine" reg add 'HKCU\Software\Wine\DllOverrides' /v mshtml /d '' /f >/dev/null 2>&1 || true

echo "=== [5/6] 运行 ODIS 静默安装 ==="
echo "    介质    : $media"
echo "    安装目标: $install_dest"
echo "    日志    : $prefix/autocad-install.log"
cd "$media"

# 用 wine-nobus 启动，绕开 mountmgr 与宿主 udisks2 的 D-Bus 锁反转
runner=("$winebin/wine")
if [[ -x "$HOME/.local/bin/wine-nobus" ]]; then
    runner=("$HOME/.local/bin/wine-nobus" "$winebin/wine")
fi

set +e
"${runner[@]}" Setup.exe \
    -i install \
    --offline_mode \
    -q \
    --install_dest "$install_dest" \
    --language_code "$language" \
    --manifest "$media/setup.xml" \
    > "$prefix/autocad-install.log" 2>&1
rc=$?
set -e
echo "    Setup.exe 退出码: $rc"
echo "    日志尾部:"
tail -5 "$prefix/autocad-install.log" 2>/dev/null | sed 's/^/      /'

echo "=== [6/6] 校验安装结果 ==="
ok=0
if [[ -f "$prefix/drive_c/Program Files/Autodesk/AutoCAD 2025/acad.exe" ]]; then
    echo "  ✅ acad.exe 已安装"
    arx=$(find "$prefix/drive_c/Program Files/Autodesk/AutoCAD 2025" -iname '*.arx' 2>/dev/null | wc -l)
    echo "  ✅ .arx 插件: $arx 个"
else
    echo "  ❌ 没找到 acad.exe —— 安装失败，看日志: $prefix/autocad-install.log"
    ok=1
fi
if [[ -d "$prefix/drive_c/Program Files (x86)/Common Files/Autodesk Shared/AdskLicensing" ]]; then
    echo "  ✅ AdskLicensing 已安装"
else
    echo "  ⚠️  未找到 AdskLicensing"
fi

echo
if (( ok )); then
    echo "下一步: 修字体（中文必需），再启动"
    echo "  ./scripts/fix-wine-cjk.sh    $prefix"
    echo "  ./scripts/fix-cad-bigfont.sh $prefix"
    echo "  ./scripts/launch-autocad2025.sh"
else
    echo "安装未完成。" >&2
fi
exit $ok
