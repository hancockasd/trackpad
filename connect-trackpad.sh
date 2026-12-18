#!/bin/zsh
#
# connect-trackpad.sh — 在 Mac mini 上自动配对并连接 Magic Trackpad
#
# 用法:
#   ./connect-trackpad.sh                # 使用内置地址
#   ./connect-trackpad.sh 设备地址       # 指定地址
#   ./connect-trackpad.sh "设备名称"     # 按名称查找
#
# 依赖: blueutil（brew install blueutil）
# 前置: 触控板处于"可配对"状态（例如已断开 Air、或关掉电源后重新打开）
#
set -u

# launchd 启动环境 PATH 很精简，需要显式加上 Homebrew 路径
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

DEVICE_NAME="Magic Track"
DEFAULT_ADDR="AA:BB:CC:DD:EE:FF"

LOG="$HOME/Library/Logs/connect-trackpad.log"
log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null; }

if [[ -t 1 ]]; then
  # 在终端手动运行时：不弹通知，多试几次
  notify() { :; }
  MAX_ATTEMPTS=5
  PAIR_TIMEOUT=10
else
  # 被 launchd 开机自动调用时：结果用通知提示，后台保持安静
  notify() { osascript -e "display notification \"$2\" with title \"$1\"" >/dev/null 2>&1; }
  MAX_ATTEMPTS=3
  PAIR_TIMEOUT=8
fi

notify_once() {
  local marker="$HOME/Library/Logs/.connect-trackpad-notified"
  if [[ ! -f "$marker" ]] || (( $(date +%s) - $(stat -f %m "$marker") > 600 )); then
    touch "$marker"
    notify "$1" "$2"
  fi
}

command -v blueutil >/dev/null 2>&1 || {
  echo "错误: 未找到 blueutil，请先执行: brew install blueutil" >&2
  exit 1
}

# 确保蓝牙开启
blueutil --power on >/dev/null 2>&1

addr="${1:-$DEFAULT_ADDR}"

# 参数不是蓝牙地址格式时，按名称在“已配对/最近”列表和扫描结果里查找
if [[ ! "$addr" =~ ^[0-9a-fA-F]{2}([0-9a-fA-F]{10}|(-[0-9a-fA-F]{2}){5}|(:[0-9a-fA-F]{2}){5})$ ]]; then
  found=$(blueutil --paired 2>/dev/null | grep -i "$addr" | head -1 | awk '{print $2}')
  if [[ -z "$found" ]]; then
    echo "配对列表里没找到，扫描附近的设备（约 10 秒）..."
    found=$(blueutil --inquiry 10 2>/dev/null | grep -i "$addr" | head -1 | awk '{print $2}')
  fi
  if [[ -z "$found" ]]; then
    echo "错误: 找不到名为 \"$addr\" 的设备" >&2
    exit 1
  fi
  addr="$found"
fi

echo "目标设备: $addr"

is_connected() {
  blueutil --is-connected "$addr" 2>/dev/null | grep -qx "1"
}

# 1) 已经连接就直接结束
if is_connected; then
  echo "已连接，无需操作。"
  exit 0
fi

# 2) 配对记录仍然有效时直接连接（比如触控板只是关机后重新开机）
echo "尝试直接连接..."
blueutil --connect "$addr" >/dev/null 2>&1
sleep 2
if is_connected; then
  echo "连接成功: $addr"
  notify "Magic Trackpad" "已连接 ($addr)"
  log "connected: $addr (direct)"
  exit 0
fi

# 3) 清理可能残留的旧配对记录，然后重新配对（带重试和超时）
blueutil --unpair "$addr" >/dev/null 2>&1 || true

pair_with_timeout() {
  (
    blueutil --pair "$1" >/dev/null 2>&1 &
    pid=$!
    waited=0
    while (( waited < PAIR_TIMEOUT )); do
      sleep 1
      if ! kill -0 "$pid" 2>/dev/null; then
        wait "$pid"
        exit $?
      fi
      waited=$((waited + 1))
    done
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    exit 1
  )
}

paired=0
i=1
while (( i <= MAX_ATTEMPTS )); do
  echo "配对尝试 $i/$MAX_ATTEMPTS ..."
  if pair_with_timeout "$addr"; then
    paired=1
    break
  fi
  sleep 2
  i=$((i + 1))
done

if (( paired == 0 )); then
  echo "配对失败。" >&2
  echo "请确认:" >&2
  echo "  1. 触控板已与 MacBook Air 断开（Air 睡眠/关机，或先断开蓝牙）;" >&2
  echo "  2. 触控板处于配对模式（必要时关掉再打开电源，指示灯应开始闪烁）;" >&2
  echo "  3. 重新运行本脚本。" >&2
  log "pair failed: $addr"
  notify_once "Magic Trackpad" "未能连接：请确认触控板已断开 Air 并处于配对模式"
  exit 1
fi

# 4) 配对成功后确认连接（Magic Trackpad 配对后一般会自动连接）
echo "配对成功，等待连接..."
for _ in {1..15}; do
  if is_connected; then
    echo "配对并连接成功: $addr"
    notify "Magic Trackpad" "已连接 ($addr)"
    log "connected: $addr (paired)"
    exit 0
  fi
  sleep 1
done

blueutil --connect "$addr" >/dev/null 2>&1
sleep 2
if is_connected; then
  echo "配对并连接成功: $addr"
  notify "Magic Trackpad" "已连接 ($addr)"
  log "connected: $addr (paired)"
else
  echo "已配对但未能确认连接，请到 系统设置 > 蓝牙 查看设备状态。" >&2
  log "paired but not connected: $addr"
  exit 1
fi
