#!/usr/bin/env bash
# install_zsh.sh
# Installs Zsh + Oh-My-Zsh + Powerlevel10k + popular plugins on Debian.
# Safe to run multiple times (idempotent).

if [ -z "${BASH_VERSION:-}" ]; then
  exec bash "$0" "$@"
fi

set -euo pipefail

TARGET_USER="${SUDO_USER:-$USER}"
TARGET_HOME=$(eval echo "~$TARGET_USER")
ZSH_CUSTOM="${TARGET_HOME}/.oh-my-zsh/custom"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
info()    { echo "[INFO]  $*"; }
success() { echo "[OK]    $*"; }
warn()    { echo "[WARN]  $*"; }

require_root() {
  if [[ $EUID -ne 0 ]]; then
    echo "[ERROR] Please run this script with sudo: sudo bash $0"
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# 1. Install Zsh and base dependencies
# ---------------------------------------------------------------------------
install_zsh() {
  info "Ensuring base dependencies are installed..."
  apt-get update -qq
  apt-get install -y zsh git curl fontconfig
  success "zsh $(zsh --version | awk '{print $2}') and dependencies ready."
}

# ---------------------------------------------------------------------------
# 2. Install Oh-My-Zsh (unattended, no shell change yet)
# ---------------------------------------------------------------------------
install_ohmyzsh() {
  if [[ -d "${TARGET_HOME}/.oh-my-zsh" ]]; then
    info "Oh-My-Zsh already installed at ${TARGET_HOME}/.oh-my-zsh"
  else
    info "Installing Oh-My-Zsh for user '${TARGET_USER}'..."
    sudo -u "$TARGET_USER" env \
      RUNZSH=no \
      CHSH=no \
      KEEP_ZSHRC=yes \
      sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
    success "Oh-My-Zsh installed."
  fi
}

# ---------------------------------------------------------------------------
# 3. Install Powerlevel10k theme
# ---------------------------------------------------------------------------
install_p10k() {
  local dest="${ZSH_CUSTOM}/themes/powerlevel10k"
  if [[ -d "$dest" ]]; then
    info "Powerlevel10k already present, pulling latest..."
    sudo -u "$TARGET_USER" git -C "$dest" pull --ff-only
  else
    info "Cloning Powerlevel10k theme..."
    sudo -u "$TARGET_USER" git clone --depth=1 \
      https://github.com/romkatv/powerlevel10k.git \
      "$dest"
    success "Powerlevel10k installed."
  fi
}

# ---------------------------------------------------------------------------
# 4. Install plugins
# ---------------------------------------------------------------------------
install_plugin() {
  local name="$1"
  local repo="$2"
  local dest="${ZSH_CUSTOM}/plugins/${name}"
  if [[ -d "$dest" ]]; then
    info "Plugin '${name}' already present, pulling latest..."
    sudo -u "$TARGET_USER" git -C "$dest" pull --ff-only
  else
    info "Cloning plugin '${name}'..."
    sudo -u "$TARGET_USER" git clone --depth=1 "$repo" "$dest"
    success "Plugin '${name}' installed."
  fi
}

# ---------------------------------------------------------------------------
# 5. Install MesloLGS NF fonts (required for Powerlevel10k icons)
# ---------------------------------------------------------------------------
install_fonts() {
  local font_dir="/usr/local/share/fonts/meslo-nerd"
  local base_url="https://github.com/romkatv/powerlevel10k-media/raw/master"

  # Associative map: filename on disk -> URL-encoded remote filename
  declare -A fonts=(
    ["MesloLGS NF Regular.ttf"]="MesloLGS%20NF%20Regular.ttf"
    ["MesloLGS NF Bold.ttf"]="MesloLGS%20NF%20Bold.ttf"
    ["MesloLGS NF Italic.ttf"]="MesloLGS%20NF%20Italic.ttf"
    ["MesloLGS NF Bold Italic.ttf"]="MesloLGS%20NF%20Bold%20Italic.ttf"
  )

  if fc-list | grep -q "MesloLGS NF"; then
    info "MesloLGS NF fonts already installed."
    return
  fi

  info "Installing MesloLGS NF fonts (Powerlevel10k recommended fonts)..."
  mkdir -p "$font_dir"
  for filename in "${!fonts[@]}"; do
    local encoded="${fonts[$filename]}"
    curl -fsSL --output "${font_dir}/${filename}" "${base_url}/${encoded}"
  done
  fc-cache -fv "$font_dir" &>/dev/null
  success "MesloLGS NF fonts installed."
}

# ---------------------------------------------------------------------------
# 6. Write .zshrc
# ---------------------------------------------------------------------------
write_zshrc() {
  local zshrc="${TARGET_HOME}/.zshrc"

  # Back up existing .zshrc if it has content
  if [[ -s "$zshrc" ]] && ! grep -q "ZSH_THEME=\"powerlevel10k" "$zshrc"; then
    local backup="${zshrc}.bak.$(date +%Y%m%d%H%M%S)"
    cp "$zshrc" "$backup"
    info "Backed up existing .zshrc to ${backup}"
  fi

  info "Writing .zshrc for user '${TARGET_USER}'..."
  sudo -u "$TARGET_USER" tee "$zshrc" > /dev/null <<'EOF'
# Enable Powerlevel10k instant prompt (keep at top of .zshrc)
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

export ZSH="$HOME/.oh-my-zsh"

ZSH_THEME="powerlevel10k/powerlevel10k"

plugins=(
  git
  zsh-autosuggestions
  zsh-syntax-highlighting
)

source $ZSH/oh-my-zsh.sh

# User configuration
export EDITOR='nano'
export LANG='en_US.UTF-8'

# Aliases
alias ll='ls -lah --color=auto'
alias la='ls -A'
alias grep='grep --color=auto'

# Load Powerlevel10k config if it exists
[[ -f ~/.p10k.zsh ]] && source ~/.p10k.zsh
EOF
  success ".zshrc written."
}

# ---------------------------------------------------------------------------
# 7. Set Zsh as the default shell
# ---------------------------------------------------------------------------
set_default_shell() {
  local zsh_bin
  zsh_bin=$(command -v zsh)
  local current_shell
  current_shell=$(getent passwd "$TARGET_USER" | cut -d: -f7)

  if [[ "$current_shell" == "$zsh_bin" ]]; then
    info "Zsh is already the default shell for '${TARGET_USER}'."
  else
    info "Setting Zsh as the default shell for '${TARGET_USER}'..."
    chsh -s "$zsh_bin" "$TARGET_USER"
    success "Default shell changed to Zsh."
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  require_root
  info "=== Zsh + Oh-My-Zsh + Powerlevel10k setup for user '${TARGET_USER}' ==="

  install_zsh
  install_ohmyzsh
  install_p10k
  install_plugin "zsh-autosuggestions"  "https://github.com/zsh-users/zsh-autosuggestions.git"
  install_plugin "zsh-syntax-highlighting" "https://github.com/zsh-users/zsh-syntax-highlighting.git"
  install_fonts
  write_zshrc
  set_default_shell

  echo ""
  success "=== All done! ==="
  echo ""
  echo "  Next steps:"
  echo "  1. Set your terminal font to 'MesloLGS NF' in your terminal settings."
  echo "  2. Log out and back in (or run 'exec zsh') to start using Zsh."
  echo "  3. Powerlevel10k will launch its setup wizard on first run."
  echo ""
}

main "$@"
