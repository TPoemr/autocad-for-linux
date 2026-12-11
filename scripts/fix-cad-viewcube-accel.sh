#!/usr/bin/env bash
# fix-cad-viewcube-accel.sh —— 修复 AutoCAD 2026 ViewCube 黑块 / 硬件加速被禁用
#
# 用法: fix-cad-viewcube-accel.sh [prefix 目录]
#   默认: $HOME/.local/share/neutron/prefixes/autocad2026
#
# 背景:
#   AutoCAD 2026 在 Wine 下会尝试加载自定义 Heidi 驱动（acaddm17.hdi）。
#   注册表里 CustomHeidiDriverPath 以 "\" 结尾，AutoCAD 再拼一个 "\"，得到
#   "Drv\\acaddm17.hdi"；Wine 在这条路径下算错依赖搜索目录，heidi17.dll、
#   Effects11.dll、OGS*.dll、AcPal.dll 全部 not found。
#   AutoCAD 记录 FailureStatus/ProblemState 并禁用硬件加速，ViewCube 因此变成黑块
#   （但点击仍能切换视图）。
#
# 本脚本做的事（只动 prefix 的注册表文件，先备份）:
#   1) 删除 CustomHeidiDriver / CustomHeidiDriverPath
#   2) 删除 FailureStatus / ProblemState
#   3) 删除 3DGS Configuration\Certification 子树（重新认证）
#
# 要求: 先完全退出 AutoCAD；本脚本不会自动启动应用。
set -uo pipefail

PREFIX="${1:-$HOME/.local/share/neutron/prefixes/autocad2026}"

for f in user.reg system.reg; do
    [ -f "$PREFIX/$f" ] || { echo "找不到 $PREFIX/$f（prefix 路径不对？）" >&2; exit 1; }
done

# 只匹配 prefix 内的 Wine 进程，避免 pgrep 命中本脚本自身
if pgrep -f "$PREFIX/drive_c" >/dev/null 2>&1; then
    echo "prefix 里还有进程在跑。请先完全退出 AutoCAD，再执行本脚本。" >&2
    exit 3
fi

BK="$PREFIX/reg-backup-viewcube-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BK" || { echo "无法创建备份目录 $BK" >&2; exit 1; }
cp -a "$PREFIX/user.reg" "$PREFIX/system.reg" "$BK/" || exit 1
echo "已备份: $BK"

python3 - "$PREFIX" <<'PY'
import os, sys

base = sys.argv[1]
for fn in ("user.reg", "system.reg"):
    path = os.path.join(base, fn)
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    out = []
    skip = False
    removed = 0
    for line in lines:
        if line.startswith("["):
            skip = ("Certification" in line and "3DGS Configuration" in line)
        if skip:
            removed += 1
            continue
        s = line.strip()
        if (s.startswith('"CustomHeidiDriver"')
                or s.startswith('"CustomHeidiDriverPath"')
                or s.startswith('"FailureStatus"')
                or s.startswith('"ProblemState"')):
            removed += 1
            continue
        out.append(line)
    open(path, "w", encoding="utf-8").write("\n".join(out) + "\n")
    print(f"  {fn}: 删除 {removed} 行")
PY

echo
echo "完成。重新启动 AutoCAD 后应满足："
echo "  - 不再弹「Heidi 模块加载错误」"
echo "  - 右上角 ViewCube 正常显示（不再是黑块）"
echo "  - 图形加速保持开启"
echo
echo "如果以后确实需要自定义 Heidi 驱动，可从 $BK 恢复 user.reg/system.reg。"
