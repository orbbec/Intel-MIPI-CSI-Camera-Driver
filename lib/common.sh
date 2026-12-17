set -Eeuo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
cd "$ROOT"
KERNEL=6.17.0-14-generic
PKG=g300-driver-intel-v1.0.09-k$KERNEL
PATCHES="$ROOT/src/patch/ARL/v1.0.09"
mkdir -p logs downloads work
exec 9>"$ROOT/work/run.lock"
flock -n 9 || { echo '另一个 g3xx 步骤正在运行'; exit 1; }
LOG="$ROOT/logs/$(date +%Y%m%d-%H%M%S)-$(basename "$0" .sh)-$$.log"
note() { printf '%s\n' "$*"; }
touch "$LOG"
exec > >(tee -a "$LOG") 2>&1
note "日志：$LOG"
trap 'rc=$?; if ((rc)); then note "步骤失败，详情见 $LOG"; fi' EXIT
