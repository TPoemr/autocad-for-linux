#!/usr/bin/env bash
# launch-autocad2026.sh —— AutoCAD 2026 (Neutron / neutron-wine) 启动器
#
# 用法:
#   launch-autocad2026.sh                    # 直接开 Drawing1（避开起始页）
#   launch-autocad2026.sh /path/to/x.dwg     # 开指定图纸
#   launch-autocad2026.sh --start-page       # 进 AutoCAD 起始页（WebView2，内存占用大）
#   launch-autocad2026.sh --check            # 只打印环境自检，不启动
#   launch-autocad2026.sh --signin           # 打开本地认证页（只能查看；登录用内嵌 WebView2）
#   launch-autocad2026.sh --limit            # 6G MemoryHigh / 8G MemoryMax，超了只杀 CAD
#
# 说明:
#   * 2026 用 neutron programs launch 启动，自动带程序级 DXVK/override/WebView2 配置
#   * 默认不限制内存；--limit 或 AUTOCAD2026_LIMIT=1 才套 cgroup
#   * 认证页的登录按钮会调 clic://，Linux 浏览器接不了；请在 AutoCAD 内嵌 WebView2 登录
#   * 不需要 wine 虚拟桌面：Neutron 的 Wayland 驱动能给出完整标题栏
set -euo pipefail

SELF="$(readlink -f "$0")"
prefix="${AUTOCAD2026_PREFIX:-$HOME/.local/share/neutron/prefixes/autocad2026}"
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
neutron_bin="$neutron_root/neutron"
if [[ ! -x "$neutron_bin" ]]; then
    neutron_bin="$(command -v neutron || true)"
fi

program_id="autocad-2026"
app_id="neutron-program-autocad-2026-autocad2026"
exe="$prefix/drive_c/Program Files/Autodesk/AutoCAD 2026/acad.exe"
win_user="${AUTOCAD2026_WIN_USER:-${USER:-$(id -un)}}"
license_log="$prefix/drive_c/ProgramData/Autodesk/AdskLicensingService/Log/AdskLicensingService.log"

check=0
signin=0
limit="${AUTOCAD2026_LIMIT:-0}"
start_page=0
files=()

usage() { sed -n '2,20p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

while (( $# )); do
    case "$1" in
        --check)      check=1; shift ;;
        --signin)     signin=1; shift ;;
        --limit)      limit=1; shift ;;
        --start-page) start_page=1; shift ;;
        -h|--help)    usage; exit 0 ;;
        --)           shift; while (( $# )); do files+=("$1"); shift; done ;;
        -*)           echo "未知参数: $1" >&2; usage >&2; exit 2 ;;
        *)            files+=("$1"); shift ;;
    esac
done

license_port() {
    local p=""
    if [[ -f "$license_log" ]]; then
        p="$(grep -oE 'HTTP server nunning on 127\.0\.0\.1:[0-9]+' "$license_log" 2>/dev/null \
             | tail -1 | sed 's/.*://')"
    fi
    printf '%s' "${p:-37757}"
}

license_url() {
    printf 'http://127.0.0.1:%s/ui/v1/lgs.html?brandingVersion=2&featureId=ACD&featureVer=2026.0.0.F&locale=zh_CN' \
        "$(license_port)"
}

if (( signin )); then
    url="$(license_url)"
    if command -v curl >/dev/null 2>&1 && ! curl -fsS -o /dev/null --max-time 3 "$url"; then
        echo "许可服务未响应（$url）。先启动一次 AutoCAD，让 AdskLicensingService 起来。" >&2
        exit 3
    fi
    echo "只打开本地认证页。注意：页面里的登录按钮走 clic://，Linux 浏览器接不了；" >&2
    echo "完成登录请用 AutoCAD 内嵌 WebView2（右上角「登录」或「激活(A)」）。" >&2
    if command -v xdg-open >/dev/null 2>&1; then
        xdg-open "$url" >/dev/null 2>&1 &
    else
        printf '%s\n' "$url"
    fi
    exit 0
fi

check_env() {
    local ok=0 port url
    printf '=== AutoCAD 2026 启动自检 ===\n'
    printf 'prefix      : %s\n' "$prefix"
    printf 'runtime bin : %s\n' "$winebin"
    printf 'neutron     : %s\n' "${neutron_bin:-（未找到）}"
    printf 'exe         : %s\n' "$exe"
    printf '\n'
    [[ -d "$prefix/drive_c" ]] && printf '  ✅ prefix 存在\n' || { printf '  ❌ prefix 不存在\n'; ok=1; }
    [[ -x "$winebin/wine" ]] && printf '  ✅ wine 可执行\n' || { printf '  ❌ wine 不可执行: %s\n' "$winebin/wine"; ok=1; }
    [[ -n "$neutron_bin" && -x "$neutron_bin" ]] && printf '  ✅ neutron CLI\n' || { printf '  ❌ 找不到 neutron CLI\n'; ok=1; }
    [[ -f "$exe" ]] && printf '  ✅ acad.exe 存在\n' || { printf '  ❌ acad.exe 缺失\n'; ok=1; }
    [[ -f "$prefix/neutron-programs.json" ]] && printf '  ✅ 程序记录存在\n' || printf '  ⚠️  尚无程序记录（首次启动会创建）\n'

    port="$(license_port)"
    url="$(license_url)"
    if command -v curl >/dev/null 2>&1 && curl -fsS -o /dev/null --max-time 3 "$url"; then
        printf '  ✅ 许可服务在线 (127.0.0.1:%s)\n' "$port"
    else
        printf '  ⚠️  许可服务未响应（端口 %s）—— 先启动 AutoCAD\n' "$port"
    fi

    if command -v nvidia-smi >/dev/null 2>&1; then
        printf '  GPU: '
        nvidia-smi --query-gpu=name,memory.used,memory.total --format=csv,noheader 2>/dev/null | head -1 || true
    fi
    return "$ok"
}

if (( check )); then
    check_env
    exit $?
fi

[[ -f "$exe" ]] || { echo "acad.exe 不存在: $exe（先跑 install-autocad2026.sh）" >&2; exit 1; }
[[ -n "$neutron_bin" && -x "$neutron_bin" ]] || { echo "找不到 neutron CLI" >&2; exit 1; }

# ---------- 程序记录 ----------
json="$prefix/neutron-programs.json"
shortcut=""
main_lnk="$(find "$prefix/drive_c/users/$win_user/AppData/Roaming/Microsoft/Windows/Start Menu/Programs/Autodesk" \
    -name '*.lnk' -path '*AutoCAD 2026*' 2>/dev/null | grep -Ev '移植|批处理|签名|参照|重置' | head -1 || true)"
if [[ -n "$main_lnk" ]]; then
    rel="${main_lnk#"$prefix/drive_c/"}"
    shortcut="C:\\${rel//\//\\}"
fi

python3 - "$json" "$shortcut" <<'PY'
import json, os, sys
path, shortcut = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(path, encoding="utf-8"))
except Exception:
    data = {"programs": []}
progs = data.setdefault("programs", [])
if not any(p.get("id") == "autocad-2026" for p in progs):
    progs.append({
        "id": "autocad-2026",
        "name": "AutoCAD 2026",
        "exe": "C:\\Program Files\\Autodesk\\AutoCAD 2026\\acad.exe",
        "args": "",
        "workdir": "C:\\Program Files\\Autodesk\\AutoCAD 2026",
        "icon": "C:\\Program Files\\Autodesk\\AutoCAD 2026\\acad.exe",
        "icon_index": 0,
        "description": "Autodesk AutoCAD 2026",
        "shortcut": shortcut,
    })
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=1)
        fh.write("\n")
    os.replace(tmp, path)
    print(f"  wrote {path}")
PY

# ---------- 默认图纸（避开起始页） ----------
if (( start_page == 0 )) && (( ${#files[@]} == 0 )); then
    doc="$HOME/Documents/Drawing1.dwg"
    template="$(find "$prefix/drive_c/users/$win_user/AppData/Local/Autodesk" \
        -path '*AutoCAD 2026*' -name 'acad.dwt' 2>/dev/null | head -1 || true)"
    if [[ ! -f "$doc" && -n "$template" ]]; then
        mkdir -p "$(dirname "$doc")"
        cp "$template" "$doc"
    fi
    [[ -f "$doc" ]] && files=("$doc")
fi

# ---------- 内存上限（可选） ----------
if (( limit )) && (( ${AUTOCAD2026_SCOPED:-0} == 0 )) && command -v systemd-run >/dev/null 2>&1; then
    if systemd-run --user --scope -p MemoryHigh=6G -p MemoryMax=8G -p MemorySwapMax=0 -- true >/dev/null 2>&1; then
        exec systemd-run --user --scope \
            -p MemoryHigh=6G -p MemoryMax=8G -p MemorySwapMax=0 \
            -- env AUTOCAD2026_SCOPED=1 "$SELF" "$@"
    fi
    echo "⚠️  systemd-run 不可用，按不限制内存启动" >&2
fi

export NEUTRON_WAYLAND_APP_ID="$app_id"
# Wayland 下对话框字体错乱 / 文件对话框不出现：ROLE_GATE=1 会把还没有 xdg role
# 的对话框 surface 扣住。设为 0 后对话框正常出现，字体也恢复正常（2026-12-11 实测）。
# 需要对比时可显式 NEUTRON_ROLE_GATE=1 覆盖。
export NEUTRON_ROLE_GATE="${NEUTRON_ROLE_GATE:-0}"
if (( ${AUTOCAD2026_SCOPED:-0} == 1 )); then
    # scope 内：launch 返回后继续等 acad.exe 退出，保持 cgroup 存活
    "$neutron_bin" programs launch --prefix "$prefix" --log "$program_id" "${files[@]}"
    for _ in 1 2 3 4 5 6; do
        pgrep -f "$exe" >/dev/null 2>&1 && break
        sleep 5
    done
    while pgrep -f "$exe" >/dev/null 2>&1; do sleep 5; done
else
    exec "$neutron_bin" programs launch --prefix "$prefix" --log "$program_id" "${files[@]}"
fi
