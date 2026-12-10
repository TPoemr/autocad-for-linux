#!/usr/bin/env bash
# install-autocad2026.sh —— 用 Autodesk 官方离线介质在 Neutron prefix 里装 AutoCAD 2026
#
# 用法:
#   install-autocad2026.sh --media <Setup 目录> [--prefix <prefix>]
#                          [--work-dir <工作目录>] [--language zh-CN]
#                          [--install-dest <Windows 路径>] [--timeout 1800]
#                          [--reuse-work] [--fresh-work] [--skip-provision] [--dry-run]
#
# 例:
#   ./scripts/install-autocad2026.sh \
#     --prefix "$HOME/.local/share/neutron/prefixes/autocad2026" \
#     --media  "/path/to/CAD2026 V60/Setup"
#
# 它做什么:
#   1. 建/确认 prefix（wineboot -i），再跑 neutron prefix provision
#   2. 把介质复制到可写工作目录（ASCII 路径），删掉 acadprivate 里的 CER 依赖
#   3. 运行 Setup.exe --silent，等待 AutoCAD 2026/acad.exe 出现
#   4. 校验 acad.exe、.arx、AdskLicensing
#
# 它不做什么: 不绕过授权、不修改 AutoCAD 本体、不自动登录 Autodesk 账号。
#
# 重要:
#   * 必须用 Neutron 的 wine，不能用系统 wine（prefix 带版本戳）
#   * CER 服务在 Wine 下安装失败（MSI 1627）会导致 ODIS 整体回滚，所以必须删依赖
#   * 如果 Setup.exe 外层不退，不要杀所有子进程；DDA 子进程还要继续安装
#   * 本脚本按实测流程编写；不同介质/运行时版本可能需要在 docs/autocad-2026.md 里对照排障
#   * 脚本使用路径 A（Setup.exe --silent）。若它卡在 Preparing/长时间不退，
#     按 docs/autocad-2026.md §5.3 路径 B 用临时 DDA Installer 接手
set -euo pipefail

prefix=""
media=""
work=""
language=""
install_dest=""
timeout=1800
reuse_work=0
fresh_work=0
skip_provision=0
dry_run=0

usage() { sed -n '2,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while (( $# )); do
    case "$1" in
        --prefix)        prefix="${2:-}"; shift 2 ;;
        --media)         media="${2:-}"; shift 2 ;;
        --work-dir)      work="${2:-}"; shift 2 ;;
        --language)      language="${2:-}"; shift 2 ;;
        --install-dest)  install_dest="${2:-}"; shift 2 ;;
        --timeout)       timeout="${2:-}"; shift 2 ;;
        --reuse-work)    reuse_work=1; shift ;;
        --fresh-work)    fresh_work=1; shift ;;
        --skip-provision) skip_provision=1; shift ;;
        --dry-run)       dry_run=1; shift ;;
        -h|--help)       usage; exit 0 ;;
        *) echo "未知参数: $1" >&2; usage >&2; exit 2 ;;
    esac
done

[[ -n "$media" ]] || { echo "缺少 --media <Setup 目录>" >&2; exit 2; }
[[ -d "$media" ]] || { echo "介质目录不存在: $media" >&2; exit 1; }
[[ -f "$media/Setup.exe" ]] || { echo "介质里没有 Setup.exe: $media" >&2; exit 1; }
[[ -f "$media/setup.xml" ]] || { echo "介质里没有 setup.xml: $media" >&2; exit 1; }
[[ -f "$media/x64/acadprivate/pkg.acadprivate.xml" ]] || {
    echo "介质里没有 x64/acadprivate/pkg.acadprivate.xml: $media" >&2; exit 1; }

prefix="${prefix:-$HOME/.local/share/neutron/prefixes/autocad2026}"
work="${work:-$HOME/.cache/autocad2026-media}"

# ---------- Neutron 布局 ----------
neutron_root="${NEUTRON_ROOT:-$HOME/.local/share/neutron}"
if [[ -f "$neutron_root/env.sh" ]]; then
    # shellcheck disable=SC1091
    . "$neutron_root/env.sh"
    neutron_root="${NEUTRON_ROOT:-$neutron_root}"
fi
runtime_ver="${NEUTRON_WINE_VERSION:-11.10-240}"
winebin="$neutron_root/runtime/neutron-wine-$runtime_ver/bin"
if [[ ! -x "$winebin/wine" ]]; then
    alt="$neutron_root/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin"
    [[ -x "$alt/wine" ]] && winebin="$alt"
fi
if [[ ! -x "$winebin/wine" ]]; then
    echo "找不到 Neutron 的 wine（runtime $runtime_ver）。先跑 neutron setup，或设 NEUTRON_ROOT / NEUTRON_WINE_VERSION。" >&2
    exit 1
fi
neutron_bin="$neutron_root/neutron"
if [[ ! -x "$neutron_bin" ]]; then
    neutron_bin="$(command -v neutron || true)"
fi
[[ -n "$neutron_bin" && -x "$neutron_bin" ]] || {
    echo "找不到 neutron CLI。先跑 neutron setup，或把它放进 PATH。" >&2; exit 1; }

echo "=== AutoCAD 2026 安装 ==="
echo "  prefix : $prefix"
echo "  media  : $media"
echo "  work   : $work"
echo "  wine   : $winebin/wine"
echo "  runtime: $runtime_ver"

if (( dry_run )); then
    echo
    echo "[dry-run] 将执行："
    echo "  1. wineboot -i（如果没有 drive_c）"
    echo "  2. neutron prefix provision $prefix"
    echo "  3. 复制介质到 $work，并删除 CER 依赖"
    echo "  4. Setup.exe --silent，等待 acad.exe"
    exit 0
fi

# ---------- 1. prefix ----------
mkdir -p "$prefix"
if [[ ! -d "$prefix/drive_c" ]]; then
    echo "=== [1/5] 初始化 prefix（wineboot -i） ==="
    WINEPREFIX="$prefix" WINEARCH=win64 "$winebin/wine" wineboot -i >/dev/null 2>&1 || true
fi
[[ -d "$prefix/drive_c" ]] || { echo "prefix 创建失败: $prefix" >&2; exit 1; }

if (( skip_provision == 0 )); then
    echo "=== [2/5] neutron prefix provision ==="
    "$neutron_bin" prefix provision "$prefix"
else
    echo "=== [2/5] 跳过 provision（--skip-provision） ==="
fi

# ---------- 2. 工作介质 ----------
if (( fresh_work )) && [[ -d "$work" ]]; then
    echo "=== 清理旧工作介质: $work ==="
    rm -rf -- "$work"
fi
if [[ -f "$work/Setup.exe" ]]; then
    echo "=== [3/5] 复用已有工作介质: $work ==="
    if (( reuse_work == 0 )); then
        echo "  （介质可能已不是最新；需要重新复制请加 --fresh-work）"
    fi
else
    echo "=== [3/5] 复制介质到工作目录（约 3 GB） ==="
    mkdir -p "$work"
    cp -a "$media/." "$work/"
fi

# ---------- 3. 删 CER 依赖 ----------
manifest="$work/x64/acadprivate/pkg.acadprivate.xml"
[[ -f "$manifest" ]] || { echo "工作介质缺 $manifest" >&2; exit 1; }
if grep -q 'pkg.cer.xml' "$manifest"; then
    cp -a "$manifest" "$manifest.bak-$(date +%Y%m%d-%H%M%S)"
    python3 - "$manifest" <<'PY'
import sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().splitlines(True)
out = [ln for ln in lines if "pkg.cer.xml" not in ln]
open(p, "w", encoding="utf-8").writelines(out)
print(f"  removed {len(lines) - len(out)} CER dependency line(s)")
PY
else
    echo "  CER 依赖已不存在，跳过"
fi
python3 - "$manifest" <<'PY'
import sys, xml.etree.ElementTree as ET
ET.parse(sys.argv[1])
print("  XML 校验通过")
PY

# ---------- 4. 安装 ----------
log="$prefix/autocad2026-install.log"
: > "$log"
echo "=== [4/5] 运行 Setup.exe --silent（日志: $log） ==="
echo "  提示: Setup.exe 外层可能长时间不退出；以 acad.exe 出现为准。"
extra=()
if [[ -n "$language" ]]; then extra+=(--language_code "$language"); fi
if [[ -n "$install_dest" ]]; then extra+=(--install_dest "$install_dest"); fi

(
    cd "$work"
    WINEPREFIX="$prefix" WINEARCH=win64 WINEDEBUG=-all \
        "$winebin/wine" ./Setup.exe --silent "${extra[@]}" >>"$log" 2>&1
) &
setup_pid=$!

acad_exe="$prefix/drive_c/Program Files/Autodesk/AutoCAD 2026/acad.exe"
deadline=$((SECONDS + timeout))
setup_dead_at=0
ok=0
while (( SECONDS < deadline )); do
    if [[ -f "$acad_exe" ]]; then ok=1; break; fi
    if ! kill -0 "$setup_pid" 2>/dev/null; then
        # 外层退出后 DDA 子进程可能仍在安装；最多再等 5 分钟
        if (( setup_dead_at == 0 )); then setup_dead_at=$SECONDS; fi
        if (( SECONDS - setup_dead_at > 300 )); then break; fi
    fi
    sleep 10
done

if (( ok == 0 )); then
    echo "❌ 超时：没有出现 $acad_exe" >&2
    echo "   日志尾部：" >&2
    tail -20 "$log" >&2 || true
    echo "   排障见 docs/autocad-2026.md §5.3 / §11" >&2
    WINEPREFIX="$prefix" "$winebin/wineserver" -k >/dev/null 2>&1 || true
    exit 1
fi

# 等 DDA/安装阶段稳定下来，然后收掉外层引导器
echo "  acad.exe 已出现，等待安装收尾..."
sleep 20
WINEPREFIX="$prefix" "$winebin/wineserver" -k >/dev/null 2>&1 || true

# ---------- 5. 校验 ----------
echo "=== [5/5] 校验 ==="
arx=$(find "$prefix/drive_c/Program Files/Autodesk/AutoCAD 2026" -iname '*.arx' 2>/dev/null | wc -l)
echo "  ✅ acad.exe : $acad_exe"
echo "  ✅ .arx     : $arx 个"
if [[ -d "$prefix/drive_c/Program Files (x86)/Common Files/Autodesk Shared/AdskLicensing" ]]; then
    echo "  ✅ AdskLicensing 已安装"
else
    echo "  ⚠️  未找到 AdskLicensing"
fi

echo
echo "下一步："
echo "  ./scripts/launch-autocad2026.sh --check"
echo "  ./scripts/launch-autocad2026.sh \\"
echo "      \"$HOME/Documents/Drawing1.dwg\""
echo
echo "认证：在 AutoCAD 内嵌 WebView2 里登录（右上角「登录」或「激活」）。"
echo "宿主浏览器只能查看本地认证页，clic:// 回调无法完成登录。"
