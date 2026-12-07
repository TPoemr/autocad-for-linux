#!/usr/bin/env bash
# launch-autocad2025.sh —— AutoCAD 2025 (Neutron / neutron-wine) 启动器
#
# 用法:
#   launch-autocad2025.sh                    # 开一张新图
#   launch-autocad2025.sh /path/to/x.dwg     # 开指定图纸（POSIX 路径自动转 Z:\）
#   launch-autocad2025.sh --check            # 只打印环境自检，不启动
#   launch-autocad2025.sh --no-frame         # 不进虚拟桌面（窗口没有最小化/最大化/关闭）
#   launch-autocad2025.sh --signin           # 只把 Autodesk 登录页丢给系统浏览器
#
# 关于虚拟桌面（默认开启）：
#   AutoCAD 自己画标题栏，但最小化/最大化/关闭那三个按钮靠 Windows 的 DWM 绘制，
#   wine 画不出来 —— 窗口顶部就只剩一条空条子。塞进 wine 虚拟桌面后由 wine 扮演
#   窗口管理器给窗口套真窗框，三个按钮就回来了。
#   想换桌面尺寸：AUTOCAD2025_DESKTOP=1920x1200 launch-autocad2025.sh
#
# 关于 wine-nobus：
#   wine 的 mountmgr 会和宿主 udisks2 的 D-Bus 信号线程锁反转死锁，
#   prefix 的启动事件永远不置位，界面就卡在「正在初始化」。详见 scripts/wine-nobus。
set -euo pipefail

# ---------- 路径 ----------
prefix="${AUTOCAD2025_PREFIX:-$HOME/.local/share/neutron/prefixes/autocad2025}"
neutron_root="${NEUTRON_ROOT:-$HOME/.local/share/neutron}"
runtime_ver="${NEUTRON_WINE_VERSION:-11.10-240}"
winebin="$neutron_root/runtime/neutron-wine-$runtime_ver/bin"
exe_dir="$prefix/drive_c/Program Files/Autodesk/AutoCAD 2025"
template_win='C:\users\ZY\Documents\Drawing1.dwg'
template_posix="$prefix/drive_c/users/ZY/Documents/Drawing1.dwg"
dwt_posix="$prefix/drive_c/users/ZY/AppData/Local/Autodesk/AutoCAD 2025/R25.0/chs/Template/acad.dwt"
license_url='http://127.0.0.1:36677/ui/v1/lgs.html?brandingVersion=2&featureId=ACD&featureVer=2025.0.0.F&locale=zh_CN'

# 允许 wine 装在别处（neutron-deploy 布局）
if [[ ! -x "$winebin/wine" ]]; then
    alt="$neutron_root/xdg/data/neutron/runtimes/neutron-wine-$runtime_ver/bin"
    [[ -x "$alt/wine" ]] && winebin="$alt"
fi

# ---------- 参数 ----------
args=()
want_frame=1
want_check=0
for arg in "$@"; do
    case "$arg" in
        --start-page) want_frame=1; args+=("/t") ;;
        --no-frame)   want_frame=0 ;;
        --signin)     xdg-open "$license_url" >/dev/null 2>&1 & exit 0 ;;
        --check)      want_check=1 ;;
        -h|--help)    sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *)            args+=("$arg") ;;
    esac
done

# POSIX 路径 -> Z:\ 路径。wine 只翻译程序名，不翻译 argv —— 这条不给对就是黑屏。
to_win() {
    local p="$1"
    case "$p" in
        [A-Za-z]:*) printf '%s' "$p"; return 0 ;;
        /*)        p="Z:$p" ;;
        *)         printf '%s' "$p"; return 0 ;;
    esac
    printf '%s' "${p//\//\\}"
}

win_args=()
for a in "${args[@]:-}"; do
    [[ -z "$a" ]] && continue
    win_args+=("$(to_win "$a")")
done

# 不带图纸时开一张新图。注意 /t 模板在 wine 下不可靠，
# 而「命令行给一个 .dwg」是实测有效的路径。
if (( ${#win_args[@]} == 0 )); then
    if [[ ! -f "$template_posix" ]]; then
        mkdir -p "$(dirname "$template_posix")"
        [[ -f "$dwt_posix" ]] && cp "$dwt_posix" "$template_posix"
    fi
    if [[ -f "$template_posix" ]]; then
        win_args=("$template_win")
    else
        win_args=("/t" "$(to_win "$dwt_posix")")
    fi
fi

# ---------- 自检 ----------
check() {
    local ok=0
    printf '=== AutoCAD 2025 启动自检 ===\n'
    printf 'prefix      : %s\n' "$prefix"
    printf 'runtime bin : %s\n' "$winebin"
    printf 'exe 目录    : %s\n' "$exe_dir"
    printf '参数(Windows): %s\n' "${win_args[*]:-(无)}"
    printf '虚拟桌面    : %s\n' "$([[ $want_frame -eq 1 ]] && echo "开启 ($desktop_size)" || echo 关闭)"
    printf '\n'
    [[ -d "$prefix/drive_c" ]]          && printf '  ✅ prefix 存在\n'      || { printf '  ❌ prefix 不存在\n'; ok=1; }
    [[ -x "$winebin/wine" ]]            && printf '  ✅ wine 可执行\n'      || { printf '  ❌ wine 不可执行: %s\n' "$winebin/wine"; ok=1; }
    [[ -f "$exe_dir/acad.exe" ]]        && printf '  ✅ acad.exe 存在\n'   || { printf '  ❌ acad.exe 缺失\n'; ok=1; }
    [[ -d "$prefix/drive_c/Program Files (x86)/Common Files/Autodesk Shared/AdskLicensing" ]] \
        && printf '  ✅ AdskLicensing 已安装\n' || printf '  ⚠️  未找到 AdskLicensing\n'
    if curl -fsS -o /dev/null --max-time 3 "$license_url" 2>/dev/null; then
        printf '  ✅ 许可服务在线 (%s)\n' "$license_url"
    else
        printf '  ⚠️  许可服务未响应 —— 登录请跑: launch-autocad2025.sh --signin\n'
    fi
    return $ok
}

desktop_size="${AUTOCAD2025_DESKTOP:-1600x1000}"
if (( want_check )); then
    check
    exit $?
fi

if ! check; then
    printf '\n环境自检未通过，先解决上面标 ❌ 的项。\n' >&2
    exit 1
fi

# ---------- 环境 ----------
export WINEPREFIX="$prefix"
export WINEARCH=win64
export WINESERVER="$winebin/wineserver"
export PATH="$winebin:$PATH"
export WINEDEBUG=-all
export WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS='--disable-gpu --disable-direct-composition --disable-gpu-compositing'

cd "$exe_dir"

# 必须经由 wine-nobus（见脚本头注释）
if [[ -x "$HOME/.local/bin/wine-nobus" ]]; then
    wine_run=("$HOME/.local/bin/wine-nobus" "$winebin/wine")
else
    wine_run=("$winebin/wine")
fi

printf '【提示】若弹出「需要 Internet Explorer 11」白框：把下面地址贴进浏览器登录。\n'
printf '        %s\n' "$license_url"

if (( want_frame == 1 )); then
    "${wine_run[@]}" explorer "/desktop=AutoCAD2025,$desktop_size" acad.exe "${win_args[@]}" &
else
    "${wine_run[@]}" acad.exe "${win_args[@]}" &
fi
wait $!
