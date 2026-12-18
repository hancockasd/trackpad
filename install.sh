#!/bin/zsh
#
# install.sh — Magic Trackpad 一键切换方案安装脚本
#
# 在两台 Mac 上各跑一次，按提示完成配置。
# 脚本是幂等的，跑多次没关系。
#
set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

SCRIPT_DIR="${0:A:h}"
BIN_DIR="$HOME/bin"
AGENT_DIR="$HOME/Library/LaunchAgents"
SKHD_DIR="$HOME/.config/skhd"

green()  { print -P "%F{green}✓ $*%f"; }
yellow() { print -P "%F{yellow}⚠ $*%f"; }
red()    { print -P "%F{red}✗ $*%f"; }
info()   { print -P "%F{cyan}→ $*%f"; }

echo ""
echo "========================================="
echo "  Magic Trackpad 一键切换 · 安装脚本"
echo "========================================="
echo ""

# ── 1. Homebrew ───────────────────────────────────────────
info "检查 Homebrew..."
if ! command -v brew >/dev/null 2>&1; then
  red "未找到 Homebrew，请先安装: https://brew.sh"
  exit 1
fi
green "Homebrew 已就绪"

# ── 2. blueutil ───────────────────────────────────────────
info "检查 blueutil..."
if ! command -v blueutil >/dev/null 2>&1; then
  info "安装 blueutil..."
  brew install blueutil
fi
green "blueutil $(blueutil --version 2>/dev/null || echo '已安装')"

# ── 3. skhd ───────────────────────────────────────────────
info "检查 skhd..."
if ! command -v skhd >/dev/null 2>&1; then
  info "安装 skhd..."
  brew install koekeishiya/formulae/skhd
fi
green "skhd 已安装"

# ── 4. 复制脚本到 ~/bin ───────────────────────────────────
info "复制脚本到 $BIN_DIR ..."
mkdir -p "$BIN_DIR"
for script in grab-trackpad.sh release-trackpad.sh; do
  cp "$SCRIPT_DIR/$script" "$BIN_DIR/$script"
  chmod +x "$BIN_DIR/$script"
done
cp "$SCRIPT_DIR/trackpad.conf" "$BIN_DIR/trackpad.conf"
green "脚本已复制"

# ── 5. 配置 trackpad.conf ────────────────────────────────
CONF="$BIN_DIR/trackpad.conf"
source "$CONF" 2>/dev/null || true

echo ""
echo "── 配置两台 Mac 的地址 ──────────────────────────────"
echo "   本机: $(scutil --get ComputerName 2>/dev/null || hostname)"
echo ""

if [[ "${MINI_HOST:-}" == "REPLACE_WITH_MINI_ADDRESS" || -z "${MINI_HOST:-}" ]]; then
  echo -n "  Mac mini 的地址（如 mini.example.local 或 192.0.2.100）: "
  read mini_host
  [[ -n "$mini_host" ]] && sed -i '' "s|MINI_HOST=.*|MINI_HOST=\"$mini_host\"|" "$CONF"
  green "MINI_HOST=$mini_host"
else
  green "MINI_HOST 已配置: $MINI_HOST"
fi

if [[ "${AIR_HOST:-}" == "REPLACE_WITH_AIR_ADDRESS" || -z "${AIR_HOST:-}" ]]; then
  echo -n "  MacBook Air 的地址（如 air.example.local 或 192.0.2.101）: "
  read air_host
  [[ -n "$air_host" ]] && sed -i '' "s|AIR_HOST=.*|AIR_HOST=\"$air_host\"|" "$CONF"
  green "AIR_HOST=$air_host"
else
  green "AIR_HOST 已配置: $AIR_HOST"
fi

# ── 6. 安装三个 LaunchAgent ──────────────────────────────
info "安装 LaunchAgents..."
mkdir -p "$AGENT_DIR"

for label in grab-trackpad grab-trackpad-mini grab-trackpad-air; do
  plist_src="$SCRIPT_DIR/com.user.$label.plist"
  plist_dst="$AGENT_DIR/com.user.$label.plist"
  if [[ -f "$plist_src" ]]; then
    cp "$plist_src" "$plist_dst"
    launchctl bootout "gui/$(id -u)/com.user.$label" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$plist_dst" 2>/dev/null \
      && green "com.user.$label 已加载" \
      || yellow "com.user.$label 加载失败（可能权限问题，继续）"
  fi
done

# ── 7. skhd 配置 ──────────────────────────────────────────
info "配置 skhd..."
mkdir -p "$SKHD_DIR"
SKHD_CONF="$SKHD_DIR/skhdrc"

if [[ -f "$SKHD_CONF" ]] && grep -q "grab-trackpad" "$SKHD_CONF" 2>/dev/null; then
  green "skhdrc 已有触控板切换配置，跳过"
elif [[ -f "$SKHD_CONF" ]]; then
  echo "" >> "$SKHD_CONF"
  cat "$SCRIPT_DIR/skhdrc" >> "$SKHD_CONF"
  green "已追加到现有 skhdrc"
else
  cp "$SCRIPT_DIR/skhdrc" "$SKHD_CONF"
  green "skhdrc 已创建"
fi

skhd --start-service 2>/dev/null || skhd --reload 2>/dev/null || true
green "skhd 已启动"

# ── 8. SSH 连通性检查 ─────────────────────────────────────
echo ""
info "检查 SSH 连通性..."
source "$CONF" 2>/dev/null || true
user="${REMOTE_USER:-$(whoami)}"

for host_var in MINI_HOST AIR_HOST; do
  host="${(P)host_var}"
  [[ -z "$host" || "$host" == REPLACE* ]] && continue
  if ssh -o ConnectTimeout=3 -o BatchMode=yes "$user@$host" 'echo ok' >/dev/null 2>&1; then
    green "SSH 连通: $user@$host"
  else
    yellow "SSH 不通: $host"
    echo "    → 确认 $host 已开启 Remote Login，并已互拷 SSH 密钥"
    echo "      ssh-copy-id $user@$host"
  fi
done

# ── 完成 ─────────────────────────────────────────────────
echo ""
echo "========================================="
green "安装完成！"
echo ""
echo "  Cmd + {（Cmd+Shift+[）→ 切到 Mac mini"
echo "  Cmd + }（Cmd+Shift+]）→ 切到 MacBook Air"
echo ""
echo "  首次使用快捷键会弹辅助功能授权弹窗 → 点允许"
echo "  若连接失败 → System Settings → Privacy → Bluetooth → 给 skhd 授权"
echo ""
echo "  手动测试（不依赖快捷键）:"
echo "    ~/bin/grab-trackpad.sh --target mini"
echo "    ~/bin/grab-trackpad.sh --target air"
echo "========================================="
