#!/bin/zsh
#
# grab-trackpad.sh — 把触控板切到指定 Mac
#
# 用法:
#   grab-trackpad.sh              # 切到本机
#   grab-trackpad.sh --target mini  # 切到 mini（在任意一台上按 Cmd+{ 触发）
#   grab-trackpad.sh --target air   # 切到 Air （在任意一台上按 Cmd+} 触发）
#
# 逻辑:
#   目标是本机 → 本机直接 connect
#   目标是对端 → ssh 到对端让它自己 connect（对端同样运行这个脚本，不带参数）
#
# 依赖: blueutil（brew install blueutil）
#
set -u

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
CONF="$SCRIPT_DIR/trackpad.conf"

# 默认值
DEVICE_ADDR="AA:BB:CC:DD:EE:FF"
DEVICE_NAME="Magic Track"
MINI_HOST=""
AIR_HOST=""
REMOTE_USER="$(whoami)"
BT_CYCLE_SLEEP=3

[[ -f "$CONF" ]] && source "$CONF"

LOG="$HOME/Library/Logs/grab-trackpad.log"
log() { echo "$(date '+%F %T') $*" | tee -a "$LOG" 2>/dev/null; }
notify() { osascript -e "display notification \"$2\" with title \"$1\"" >/dev/null 2>&1 || true; }

command -v blueutil >/dev/null 2>&1 || {
  log "错误: 未找到 blueutil，请先 brew install blueutil"
  notify "Magic Trackpad" "错误: 未找到 blueutil"
  exit 1
}

# ── 解析参数 ──────────────────────────────────────────────
TARGET=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --target) TARGET="$2"; shift 2 ;;
    *) shift ;;
  esac
done

# 判断目标是不是对端
is_remote_target() {
  local my_hostname
  my_hostname="$(scutil --get LocalHostName 2>/dev/null || hostname)"
  case "$TARGET" in
    mini)
      # 目标是 mini，但本机也是 mini → 本机就是目标
      [[ "$my_hostname" != *"$(echo "${MINI_HOST%.local}")"* ]] && [[ -n "$MINI_HOST" ]]
      ;;
    air)
      [[ "$my_hostname" != *"$(echo "${AIR_HOST%.local}")"* ]] && [[ -n "$AIR_HOST" ]]
      ;;
    *) return 1 ;;  # 没有指定 target，或者 target 是 local → 本机处理
  esac
}

# ── 如果目标是对端，SSH 过去让对端自己抢 ─────────────────
if is_remote_target; then
  case "$TARGET" in
    mini) remote_host="$MINI_HOST" ;;
    air)  remote_host="$AIR_HOST"  ;;
  esac
  log "目标是 $TARGET ($remote_host)，SSH 过去触发..."
  ssh -o ConnectTimeout=5 \
      -o BatchMode=yes \
      -o StrictHostKeyChecking=accept-new \
      "${REMOTE_USER}@${remote_host}" \
      "export PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH; ~/bin/grab-trackpad.sh" \
    && log "已通知 $remote_host 抢连" \
    || { log "SSH 到 $remote_host 失败"; notify "Magic Trackpad" "无法连接 $remote_host"; exit 1; }
  exit 0
fi

# ── 本机抢连 ─────────────────────────────────────────────
is_connected() {
  blueutil --is-connected "$DEVICE_ADDR" 2>/dev/null | grep -qx "1"
}

if is_connected; then
  log "触控板已在本机，无需切换。"
  exit 0
fi

log "开始抢连: $DEVICE_ADDR"

# 先通知当前持有方释放（OTHER_HOST 是对端地址）
OTHER_HOST="${OTHER_HOST:-}"
# 如果 OTHER_HOST 没有单独设，根据本机角色推断
if [[ -z "$OTHER_HOST" ]]; then
  my_hostname="$(scutil --get LocalHostName 2>/dev/null || hostname)"
  if [[ "$my_hostname" == *"$(echo "${MINI_HOST%.local}")"* ]]; then
    OTHER_HOST="$AIR_HOST"
  else
    OTHER_HOST="$MINI_HOST"
  fi
fi

if [[ -n "$OTHER_HOST" ]]; then
  log "通知 $OTHER_HOST 释放..."
  ssh -o ConnectTimeout=2 \
      -o BatchMode=yes \
      -o StrictHostKeyChecking=accept-new \
      "${REMOTE_USER}@${OTHER_HOST}" \
      "export PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH; ~/bin/release-trackpad.sh" >/dev/null 2>&1 \
    && log "对端已释放" \
    || log "对端 ssh 失败（可能在睡眠），继续本地抢连..."
fi

# 本地抢连，带重试
MAX_ATTEMPTS=4
CONNECT_WAIT=8

attempt=1
while (( attempt <= MAX_ATTEMPTS )); do
  log "连接尝试 $attempt/$MAX_ATTEMPTS ..."
  blueutil --connect "$DEVICE_ADDR" --wait-connect "$CONNECT_WAIT" >/dev/null 2>&1
  if is_connected; then
    log "连接成功: $DEVICE_ADDR"
    notify "Magic Trackpad" "已切换到本机 ✓"
    exit 0
  fi
  attempt=$(( attempt + 1 ))
  [[ $attempt -le $MAX_ATTEMPTS ]] && sleep 1
done

log "连接失败（尝试 $MAX_ATTEMPTS 次）"
notify "Magic Trackpad" "切换失败 — 请检查触控板是否开机"
exit 1
