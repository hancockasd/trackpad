#!/bin/zsh
#
# watch-trackpad.sh — mini 侧自动抢连守护
#
# 定位：换掉旧的 connect-trackpad.sh，只保留它唯一有用的那件事——
#       当触控板空闲、不在本机时，替无头的 mini 发一次 host-initiated connect。
#
# 唯一但致命的区别：**永不 unpair、永不无条件 pair**。
#   旧脚本每 60s 先 unpair 再配对：12 天 7492 次配对尝试只成功 7 次，是掉电根因；
#   而且 bond 被它毁掉后，触控板的正常重连会被 macOS 当成"新配对请求"，弹出
#   "连接请求来自 AA:BB:CC:DD:EE:FF" 的确认框 —— 无头的 mini 没人能点。
#
# 出手节奏刻意和旧脚本保持一致（60s 一次），因为 mini → Air 是你在 Air 的
# Magic Switch 里手动连接的，mini 出手太勤会抢在你前面，反而让你点不动。
#
set -u

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
CONF="$SCRIPT_DIR/trackpad.conf"

DEVICE_ADDR="AA:BB:CC:DD:EE:FF"
WATCH_POLL=3                # 本机状态查询间隔（秒）。纯本机查询，不产生无线流量
WATCH_COOLDOWN=25           # 触控板刚离开本机后的让路时间（秒）
WATCH_CONNECT_INTERVAL=60   # 抢连出手间隔（秒），与旧脚本同频
WATCH_CONNECT_WAIT=6        # 单次 connect 的等待上限（秒）
WATCH_REPAIR_INTERVAL=1800  # 配对记录真的丢了才修复，且 30 分钟内最多一次

[[ -f "$CONF" ]] && source "$CONF"

LOG="$HOME/Library/Logs/watch-trackpad.log"
log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null; }

command -v blueutil >/dev/null 2>&1 || { log "错误: 未找到 blueutil"; exit 1; }

DEVICE_ADDR_DASHED="$(echo "$DEVICE_ADDR" | tr ':' '-' | tr 'A-Z' 'a-z')"

is_connected() { blueutil --is-connected "$DEVICE_ADDR" 2>/dev/null | grep -qx "1"; }
# 本机是否还留着配对记录 —— 只有这个信号能证明 bond 真的坏了
is_bonded() { blueutil --paired 2>/dev/null | grep -qi "$DEVICE_ADDR_DASHED"; }

# 配对修复：只在本机配对记录确实不存在时触发，且限频。
# 无头的 mini 一旦丢了 bond 就再也回不来，所以这条自愈能力必须保留。
repair_bond() {
  log "本机配对记录缺失，尝试修复配对"
  blueutil --pair "$DEVICE_ADDR" >/dev/null 2>&1 &
  local pair_pid=$!
  local i=0
  while (( i < 10 )); do
    kill -0 $pair_pid 2>/dev/null || break
    sleep 1
    i=$(( i + 1 ))
  done
  kill $pair_pid 2>/dev/null
  sleep 2
}

log "守护启动: poll=${WATCH_POLL}s cooldown=${WATCH_COOLDOWN}s connect=${WATCH_CONNECT_INTERVAL}s"

now=$(date +%s)
last_connected_at=$now
last_attempt_at=$now
last_repair_at=0
state="unknown"

while true; do
  now=$(date +%s)

  if is_connected; then
    [[ "$state" != "here" ]] && { log "触控板在本机"; state="here"; }
    last_connected_at=$now
    sleep "$WATCH_POLL"
    continue
  fi

  state="away"

  # 刚离开本机：让路，给对端（或你手动在 Air 上的连接）时间
  (( now - last_connected_at < WATCH_COOLDOWN )) && { sleep "$WATCH_POLL"; continue; }
  # 出手间隔没到：继续等
  (( now - last_attempt_at < WATCH_CONNECT_INTERVAL )) && { sleep "$WATCH_POLL"; continue; }

  last_attempt_at=$now

  if ! is_bonded && (( last_repair_at == 0 || now - last_repair_at >= WATCH_REPAIR_INTERVAL )); then
    last_repair_at=$now
    repair_bond
  fi

  blueutil --connect "$DEVICE_ADDR" --wait-connect "$WATCH_CONNECT_WAIT" >/dev/null 2>&1
  if is_connected; then
    log "抢连成功"
  else
    log "抢连未成功（多半在对端手里），${WATCH_CONNECT_INTERVAL}s 后再试"
  fi
done
