#!/bin/zsh
#
# release-trackpad.sh — 释放触控板：断开连接 + 蓝牙电源重启，让对端能抢连
#
# 用法:
#   ./release-trackpad.sh              # 读取同目录 trackpad.conf
#   ./release-trackpad.sh 设备地址     # 指定地址（覆盖 conf）
#
# 依赖: blueutil（brew install blueutil）
# 注意: 故意不 unpair。双机同时保留配对记录，切换靠 connect/disconnect，
#       unpair 会破坏对端的 bond，导致下次需要重新配对。
#
set -u

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
CONF="$SCRIPT_DIR/trackpad.conf"

# 默认值（conf 未加载时的后备）
DEVICE_ADDR="AA:BB:CC:DD:EE:FF"
DEVICE_NAME="Magic Track"
BT_CYCLE_SLEEP=3

[[ -f "$CONF" ]] && source "$CONF"

command -v blueutil >/dev/null 2>&1 || {
  echo "错误: 未找到 blueutil，请先执行: brew install blueutil" >&2
  exit 1
}

addr="${1:-$DEVICE_ADDR}"

echo "释放触控板: $addr"

# 断开连接（已断开时静默跳过）
blueutil --disconnect "$addr" >/dev/null 2>&1 || true

# 蓝牙电源重启，给触控板一个"被释放"的信号，让对端 --connect 更容易抢到
# Step 0 实测：如果裸 --connect 对端能稳定工作，可在 trackpad.conf 把 BT_CYCLE_SLEEP=0 跳过此步
if (( BT_CYCLE_SLEEP > 0 )); then
  echo "蓝牙重启（${BT_CYCLE_SLEEP}s）..."
  blueutil -p 0
  sleep "$BT_CYCLE_SLEEP"
  blueutil -p 1
fi

echo "已释放，等待对端抢连。"
