#!/usr/bin/env zsh
#
# Dotfiles setup: packages, oh-my-zsh + plugins, symlinks, tmux (TPM), and
# Neovim (kaivim-starter). Supports macOS (Homebrew) and Linux (pacman, apt,
# dnf). Safe to re-run: every step skips work that is already done.
#
# Usage: ./setup.sh [options]   (see --help)

setopt ERR_EXIT PIPE_FAIL NO_UNSET EXTENDED_GLOB
autoload -Uz is-at-least

# ---------------------------------------------------------------------------
# Configuration: edit these lists to change what gets set up.
# ---------------------------------------------------------------------------

# Paths relative to both the repo root and $HOME.
SYMLINKS=(
  .zshrc
  .zshenv
  .zsh_functions
  .tmux.conf
  .safe-rm
  .config/tmux-powerline
)

# oh-my-zsh custom plugins, cloned into $ZSH_CUSTOM/plugins/<name>.
typeset -A ZSH_PLUGINS=(
  autoupdate                    https://github.com/TamCore/autoupdate-oh-my-zsh-plugins.git
  you-should-use                https://github.com/MichaelAquilina/zsh-you-should-use.git
  zsh-history-substring-search  https://github.com/zsh-users/zsh-history-substring-search.git
  zsh-autosuggestions           https://github.com/zsh-users/zsh-autosuggestions.git
  zsh-syntax-highlighting       https://github.com/zsh-users/zsh-syntax-highlighting.git
)

# Packages per package manager. Includes shell tooling (.zshrc expects tmux,
# fzf, autojump, safe-rm, gsed on macOS) and kaivim prerequisites (neovim,
# ripgrep, C compiler, make, sqlite, tree-sitter CLI, a Nerd Font).
BREW_PACKAGES=(zsh git curl tmux neovim fzf ripgrep autojump gnu-sed coreutils make safe-rm sqlite tree-sitter-cli)
BREW_CASKS=(font-terminess-ttf-nerd-font)
PACMAN_PACKAGES=(zsh git curl tmux neovim fzf ripgrep base-devel sqlite unzip tree-sitter-cli ttf-terminus-nerd)
AUR_PACKAGES=(autojump safe-rm)  # needs yay or paru
APT_PACKAGES=(zsh git curl ca-certificates tmux fzf ripgrep build-essential autojump safe-rm libsqlite3-dev unzip tar gzip)
DNF_PACKAGES=(zsh git curl tmux neovim fzf ripgrep gcc make autojump-zsh sqlite-devel unzip tar gzip util-linux-user)

# Minimum versions required by kaivim (nvim-treesitter main branch).
MIN_NVIM=0.11.0
MIN_TREE_SITTER=0.25.0

NVIM_STARTER_REPO=https://github.com/kev-cao/kaivim-starter.git
TPM_REPO=https://github.com/tmux-plugins/tpm.git
OMZ_INSTALLER=https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh
NERD_FONT_ZIP=https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Terminus.zip

ALL_STEPS=(packages shell omz links local plugins tmux nvim)

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------

if [[ -t 1 ]]; then
  C_RESET=$'\e[0m' C_BOLD=$'\e[1m' C_DIM=$'\e[2m'
  C_RED=$'\e[31m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_BLUE=$'\e[34m'
else
  C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_BLUE=''
fi

step()  { print -r -- "${C_BOLD}${C_BLUE}==>${C_RESET} ${C_BOLD}$*${C_RESET}"; }
info()  { print -r -- "    $*"; }
ok()    { print -r -- "    ${C_GREEN}✓${C_RESET} $*"; }
skip()  { print -r -- "    ${C_DIM}- $*${C_RESET}"; }
warn()  { print -r -- "    ${C_YELLOW}!${C_RESET} $*" >&2; WARNINGS+=("$*"); }
die()   { print -r -- "${C_RED}${C_BOLD}error:${C_RESET} $*" >&2; exit 1; }

# Run a command, or just print it in dry-run mode.
run() {
  if (( DRY_RUN )); then
    print -r -- "    ${C_DIM}[dry-run] ${(j: :)${(q-)@}}${C_RESET}"
  else
    "$@"
  fi
}

# Run a command as root (via sudo unless we already are root).
as_root() {
  if (( EUID == 0 )); then run "$@"; else run sudo "$@"; fi
}

confirm() {
  (( INTERACTIVE )) || return 0
  local reply
  read -q "reply?    $1 [y/N] " </dev/tty || true
  print
  [[ $reply == y ]]
}

have() { (( $+commands[$1] )); }

usage() {
  cat <<EOF
Usage: ./setup.sh [options]

Sets up the shell environment from this dotfiles repo. Safe to re-run.

Options:
  -i, --interactive     Confirm each step before running it
  -n, --dry-run         Print what would be done without changing anything
  -p, --profile NAME    Value for _PROFILE in ~/.zshenv_local (skips the prompt)
      --only STEPS      Run only these steps (comma-separated)
      --skip STEPS      Skip these steps (comma-separated)
  -h, --help            Show this help

Steps (in order): ${(j:, :)ALL_STEPS}
  packages  Install Homebrew (macOS) and system packages
  shell     Make zsh the login shell
  omz       Install oh-my-zsh
  links     Symlink dotfiles into \$HOME (existing files go to ~/.dotfiles-backup/)
  local     Create ~/.zshenv_local and set _PROFILE
  plugins   Clone oh-my-zsh plugins into \$ZSH_CUSTOM
  tmux      Install TPM and tmux plugins
  nvim      Clone kaivim-starter into ~/.config/nvim and install plugins
EOF
}

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------

INTERACTIVE=0
DRY_RUN=0
PROFILE=''
STEPS=($ALL_STEPS)
WARNINGS=()
BACKUPS=()

while (( $# )); do
  case $1 in
    -i|--interactive) INTERACTIVE=1 ;;
    -n|--dry-run)     DRY_RUN=1 ;;
    -p|--profile)     (( $# >= 2 )) || die "$1 needs a value"; PROFILE=$2; shift ;;
    --profile=*)      PROFILE=${1#*=} ;;
    --only|--skip)
      (( $# >= 2 )) || die "$1 needs a value"
      local -a given=(${(s:,:)2})
      for s in $given; do
        (( ${ALL_STEPS[(Ie)$s]} )) || die "unknown step '$s' (valid: ${(j:, :)ALL_STEPS})"
      done
      if [[ $1 == --only ]]; then STEPS=($given); else STEPS=(${STEPS:|given}); fi
      shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done

want() { (( ${STEPS[(Ie)$1]} )); }

# ---------------------------------------------------------------------------
# Environment detection
# ---------------------------------------------------------------------------

DOTFILES_DIR=${0:A:h}
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
CURRENT_STEP=''

TRAPZERR() {
  print -r -- "${C_RED}${C_BOLD}error:${C_RESET} step '${CURRENT_STEP:-setup}' failed (exit $?)." >&2
  print -r -- "       Fix the problem above and re-run ./setup.sh; completed steps will be skipped." >&2
}

if [[ $OSTYPE == darwin* ]]; then
  OS=macos
  PKG=brew
elif [[ $OSTYPE == linux* ]]; then
  OS=linux
  if   have pacman;  then PKG=pacman
  elif have apt-get; then PKG=apt
  elif have dnf;     then PKG=dnf
  else die "no supported package manager found (need pacman, apt or dnf)"
  fi
else
  die "unsupported OS: $OSTYPE"
fi

case $(uname -m) in
  x86_64|amd64)  ARCH=x86_64 ;;
  arm64|aarch64) ARCH=arm64 ;;
  *)             ARCH=$(uname -m) ;;
esac

[[ -f $DOTFILES_DIR/.zshrc && -d $DOTFILES_DIR/.git ]] \
  || die "run this script from inside the dotfiles repo ($DOTFILES_DIR doesn't look like it)"

# ---------------------------------------------------------------------------
# Step: packages
# ---------------------------------------------------------------------------

ensure_brew() {
  if have brew; then
    skip "Homebrew already installed"
    return
  fi
  info "Installing Homebrew..."
  if (( ! DRY_RUN )); then
    sudo -v  # Homebrew's NONINTERACTIVE mode needs cached sudo credentials.
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  else
    run /bin/bash -c '<homebrew install.sh>'
  fi
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x $b ]]; then eval "$($b shellenv)"; break; fi
  done
  (( DRY_RUN )) || have brew || die "Homebrew installed but 'brew' not found on PATH"
  ok "Homebrew installed"
}

# Print the packages from "$@" that aren't installed yet.
missing_packages() {
  local p
  for p in "$@"; do
    case $PKG in
      brew)   brew list --formula "$p" &>/dev/null || print -r -- "$p" ;;
      pacman) pacman -Q "$p" &>/dev/null           || print -r -- "$p" ;;
      apt)    dpkg -s "$p" &>/dev/null             || print -r -- "$p" ;;
      dnf)    rpm -q "$p" &>/dev/null              || print -r -- "$p" ;;
    esac
  done
}

install_system_packages() {
  local -a pkgs missing
  case $PKG in
    brew)   pkgs=($BREW_PACKAGES) ;;
    pacman) pkgs=($PACMAN_PACKAGES) ;;
    apt)    pkgs=($APT_PACKAGES) ;;
    dnf)    pkgs=($DNF_PACKAGES) ;;
  esac
  missing=($(missing_packages $pkgs))
  if (( ! $#missing )); then
    skip "all $PKG packages already installed"
  else
    info "Installing with $PKG: $missing"
    case $PKG in
      brew)   run brew install $missing ;;
      # Arch doesn't support partial upgrades, so sync and upgrade together.
      pacman) as_root pacman -Syu --needed --noconfirm $missing ;;
      apt)    as_root apt-get update -q
              as_root env DEBIAN_FRONTEND=noninteractive apt-get install -y -q $missing ;;
      dnf)    as_root dnf install -y $missing ;;
    esac
    (( DRY_RUN )) || ok "packages installed"
  fi

  if [[ $PKG == brew ]]; then
    local c
    for c in $BREW_CASKS; do
      if brew list --cask "$c" &>/dev/null; then skip "cask $c already installed"
      else run brew install --cask "$c"; ok "installed cask $c"; fi
    done
  fi

  if [[ $PKG == pacman ]]; then
    missing=($(missing_packages $AUR_PACKAGES))
    if (( ! $#missing )); then
      skip "AUR packages already installed"
    else
      local helper=''
      if have yay; then helper=yay; elif have paru; then helper=paru; fi
      if [[ -n $helper ]] && (( EUID != 0 )); then
        info "Installing from the AUR with $helper: $missing"
        run $helper -S --needed --noconfirm $missing
        ok "AUR packages installed"
      else
        warn "skipped AUR packages ($missing): install yay or paru (as a non-root user) and re-run"
      fi
    fi
  fi

  if [[ $PKG == dnf ]] && ! have safe-rm; then
    warn "safe-rm isn't packaged for Fedora; the rm alias will stay disabled"
  fi
}

# Download a GitHub release binary of neovim when the packaged one is too old
# (Ubuntu ships <0.11).
ensure_neovim_version() {
  local current=''
  have nvim && current=$(nvim --version | head -1 | sed -E 's/^NVIM v([0-9.]+).*/\1/')
  if [[ -n $current ]] && is-at-least $MIN_NVIM $current; then
    skip "neovim $current is new enough"
    return
  fi
  [[ $OS == linux ]] || die "neovim ${current:-missing} is older than $MIN_NVIM"
  info "Installing neovim release build (packaged version: ${current:-none})"
  local url="https://github.com/neovim/neovim/releases/latest/download/nvim-linux-${ARCH}.tar.gz"
  if (( DRY_RUN )); then
    run curl -fsSL $url; run sudo tar -C /opt -xz; run sudo ln -sf /opt/nvim-linux-${ARCH}/bin/nvim /usr/local/bin/nvim
    return
  fi
  local tmp=$(mktemp -d)
  curl -fsSL -o $tmp/nvim.tar.gz $url
  as_root rm -rf /opt/nvim-linux-${ARCH}
  as_root tar -C /opt -xzf $tmp/nvim.tar.gz
  as_root ln -sf /opt/nvim-linux-${ARCH}/bin/nvim /usr/local/bin/nvim
  rm -rf $tmp
  hash -r
  ok "installed $(/usr/local/bin/nvim --version | head -1)"
}

# Download the tree-sitter CLI when no package provides a recent enough one.
ensure_tree_sitter_version() {
  local current=''
  have tree-sitter && current=$(tree-sitter --version | awk '{print $2}')
  if [[ -n $current ]] && is-at-least $MIN_TREE_SITTER $current; then
    skip "tree-sitter $current is new enough"
    return
  fi
  [[ $OS == linux ]] || die "tree-sitter ${current:-missing} is older than $MIN_TREE_SITTER"
  local asset
  case $ARCH in
    x86_64) asset=tree-sitter-linux-x64.gz ;;
    arm64)  asset=tree-sitter-linux-arm64.gz ;;
    *)      warn "no tree-sitter release for $ARCH; install tree-sitter-cli >= $MIN_TREE_SITTER yourself"; return ;;
  esac
  info "Installing tree-sitter CLI release build (current: ${current:-none})"
  local url="https://github.com/tree-sitter/tree-sitter/releases/latest/download/$asset"
  if (( DRY_RUN )); then
    run curl -fsSL $url; run sudo install -m 755 tree-sitter /usr/local/bin/tree-sitter
    return
  fi
  local tmp=$(mktemp -d)
  curl -fsSL $url | gunzip > $tmp/tree-sitter
  as_root install -m 755 $tmp/tree-sitter /usr/local/bin/tree-sitter
  rm -rf $tmp
  hash -r
  ok "installed $(/usr/local/bin/tree-sitter --version)"
}

# Nerd Font for kaivim icons. Homebrew and pacman install it as a package; on
# other Linux distros, download it, but only where fontconfig exists (i.e. a
# desktop, not a headless server).
ensure_nerd_font() {
  [[ $PKG == apt || $PKG == dnf ]] || return 0
  local dest="$HOME/.local/share/fonts/NerdFonts/Terminus"
  if [[ -d $dest ]]; then
    skip "Terminus Nerd Font already installed"
  elif ! have fc-cache; then
    skip "no fontconfig (headless?): skipping Nerd Font; install one on the machine running your terminal"
  else
    info "Installing Terminus Nerd Font into $dest"
    if (( DRY_RUN )); then run curl -fsSL $NERD_FONT_ZIP; run unzip -d $dest; return; fi
    local tmp=$(mktemp -d)
    curl -fsSL -o $tmp/font.zip $NERD_FONT_ZIP
    mkdir -p $dest
    unzip -oq $tmp/font.zip -d $dest
    rm -rf $tmp
    fc-cache -f $dest >/dev/null
    ok "font installed"
  fi
}

step_packages() {
  [[ $OS == macos ]] && ensure_brew
  install_system_packages
  rehash  # pick up newly installed binaries in $commands
  ensure_neovim_version
  ensure_tree_sitter_version
  ensure_nerd_font
}

# ---------------------------------------------------------------------------
# Step: shell
# ---------------------------------------------------------------------------

step_shell() {
  local zsh_path current
  zsh_path=$(command -v zsh)
  if [[ $OS == macos ]]; then
    current=$(dscl . -read "$HOME" UserShell | awk '{print $2}')
  else
    current=$(getent passwd "$USER" | cut -d: -f7)
  fi
  if [[ ${current:t} == zsh ]]; then
    skip "login shell is already $current"
    return
  fi
  if ! grep -qx "$zsh_path" /etc/shells; then
    info "Adding $zsh_path to /etc/shells"
    if (( DRY_RUN )); then run sudo tee -a /etc/shells
    else print -r -- "$zsh_path" | as_root tee -a /etc/shells >/dev/null; fi
  fi
  as_root chsh -s "$zsh_path" "$USER"
  ok "login shell changed to $zsh_path"
}

# ---------------------------------------------------------------------------
# Step: omz
# ---------------------------------------------------------------------------

step_omz() {
  if [[ -d $HOME/.oh-my-zsh ]]; then
    skip "oh-my-zsh already installed"
    return
  fi
  info "Installing oh-my-zsh"
  if (( DRY_RUN )); then
    run sh -c '<oh-my-zsh install.sh>'
  else
    RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL $OMZ_INSTALLER)"
  fi
  ok "oh-my-zsh installed"
}

# ---------------------------------------------------------------------------
# Step: links
# ---------------------------------------------------------------------------

backup() {
  local target=$1 rel=${1#$HOME/}
  run mkdir -p "${BACKUP_DIR}/${rel:h}"
  run mv "$target" "$BACKUP_DIR/$rel"
  BACKUPS+=("$rel")
}

step_links() {
  local rel src dest
  for rel in $SYMLINKS; do
    src="$DOTFILES_DIR/$rel"
    dest="$HOME/$rel"
    if [[ ! -e $src ]]; then
      warn "$rel isn't in the repo; skipping"
      continue
    fi
    if [[ -L $dest && ${dest:A} == ${src:A} ]]; then
      skip "$rel already linked"
      continue
    fi
    if [[ -e $dest || -L $dest ]]; then
      info "Backing up existing ~/$rel"
      backup "$dest"
    fi
    run mkdir -p "${dest:h}"
    run ln -s "$src" "$dest"
    ok "~/$rel -> $src"
  done
}

# ---------------------------------------------------------------------------
# Step: local
# ---------------------------------------------------------------------------

step_local() {
  local file="$HOME/.zshenv_local"
  if [[ -f $file ]] && grep -q '_PROFILE=' "$file"; then
    skip "~/.zshenv_local already sets _PROFILE"
    return
  fi
  local profile=$PROFILE
  if [[ -z $profile ]]; then
    if [[ -t 0 ]] && (( ! DRY_RUN )); then
      read "profile?    Profile for this machine (personal, cockroachlabs) [personal]: " </dev/tty
    fi
    profile=${profile:-personal}
  fi
  if (( DRY_RUN )); then
    run write "$file" "export _PROFILE=\"$profile\""
    return
  fi
  if [[ ! -f $file ]]; then
    print -r -- "# Machine-specific settings, sourced at the top of ~/.zshenv. Not tracked in git." > "$file"
  fi
  print -r -- "export _PROFILE=\"$profile\"" >> "$file"
  ok "wrote _PROFILE=$profile to ~/.zshenv_local"
}

# ---------------------------------------------------------------------------
# Step: plugins
# ---------------------------------------------------------------------------

step_plugins() {
  # ZSH_CUSTOM comes from DOTFILES_REPO, which ~/.zshenv derives from where it's
  # symlinked to. Source it in a clean zsh to get the same value the shell will.
  local repo
  if [[ -L $HOME/.zshenv ]]; then
    repo=$(zsh -fc 'source ~/.zshenv >/dev/null 2>&1; print -r -- $DOTFILES_REPO')
  fi
  if [[ -z $repo ]]; then
    (( DRY_RUN )) || die "couldn't read DOTFILES_REPO from ~/.zshenv; run the 'links' step first"
    repo=$DOTFILES_DIR
  fi
  [[ ${repo:A} == ${DOTFILES_DIR:A} ]] \
    || die "~/.zshenv says DOTFILES_REPO=$repo but this repo is $DOTFILES_DIR"
  local custom="$repo/.oh-my-zsh/custom"
  info "ZSH_CUSTOM=$custom"

  local name dest
  for name in ${(ko)ZSH_PLUGINS}; do
    dest="$custom/plugins/$name"
    if [[ -d $dest ]]; then
      skip "$name already installed"
    else
      run git clone -q --depth 1 "${ZSH_PLUGINS[$name]}" "$dest"
      ok "installed $name"
    fi
  done
}

# ---------------------------------------------------------------------------
# Step: tmux
# ---------------------------------------------------------------------------

step_tmux() {
  local tpm="$HOME/.tmux/plugins/tpm"
  if [[ -d $tpm ]]; then
    skip "TPM already installed"
  else
    run git clone -q --depth 1 $TPM_REPO "$tpm"
    ok "installed TPM"
  fi
  info "Installing tmux plugins"
  if (( DRY_RUN )); then
    run "$tpm/bin/install_plugins"
    return
  fi
  # Use a throwaway tmux server so this never touches a running session.
  local sock=$(mktemp -d)
  if env -u TMUX TMUX_TMPDIR=$sock zsh -fc \
      "tmux new-session -d -s dotfiles-setup && '$tpm/bin/install_plugins'" >/dev/null; then
    ok "tmux plugins installed"
  else
    warn "TPM plugin install failed; press prefix + I inside tmux to retry"
  fi
  env -u TMUX TMUX_TMPDIR=$sock tmux kill-server &>/dev/null || true
  rm -rf $sock
}

# ---------------------------------------------------------------------------
# Step: nvim
# ---------------------------------------------------------------------------

step_nvim() {
  local dest="$HOME/.config/nvim"
  if [[ -e $dest || -L $dest ]]; then
    local remote=''
    [[ -d $dest/.git ]] && remote=$(git -C "$dest" remote get-url origin 2>/dev/null || true)
    if [[ $remote == *kaivim-starter* ]]; then
      skip "~/.config/nvim is already kaivim-starter ($remote)"
    else
      warn "~/.config/nvim already exists and isn't kaivim-starter; left it alone"
    fi
    return
  fi
  run git clone -q $NVIM_STARTER_REPO "$dest"
  ok "cloned kaivim-starter into ~/.config/nvim"

  info "Installing Neovim plugins (lazy.nvim sync, may take a minute)"
  if (( DRY_RUN )); then
    run nvim --headless '+Lazy! sync' +qa
  elif nvim --headless '+Lazy! sync' +qa &>/dev/null; then
    ok "Neovim plugins installed"
  else
    warn "headless plugin install failed; they'll install on first launch of nvim"
  fi
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

print -r -- "${C_BOLD}Dotfiles setup${C_RESET}  ${C_DIM}repo: $DOTFILES_DIR | os: $OS ($PKG, $ARCH)${C_RESET}"
(( DRY_RUN )) && print -r -- "${C_YELLOW}Dry run: nothing will be changed.${C_RESET}"
(( EUID == 0 )) && [[ $OS == macos ]] && die "don't run this as root on macOS (Homebrew refuses)"

if (( ! DRY_RUN && EUID != 0 )) && [[ $OS == linux ]] && { want packages || want shell }; then
  step "Requesting sudo (for package installs and chsh)"
  sudo -v
fi

typeset -A STEP_TITLES=(
  packages "Installing packages"
  shell    "Setting login shell"
  omz      "Installing oh-my-zsh"
  links    "Linking dotfiles"
  local    "Setting up ~/.zshenv_local"
  plugins  "Installing oh-my-zsh plugins"
  tmux     "Setting up tmux"
  nvim     "Setting up Neovim"
)

for s in $ALL_STEPS; do
  want $s || continue
  CURRENT_STEP=$s
  step "${STEP_TITLES[$s]}"
  if ! confirm "Run step '$s'?"; then
    skip "skipped by user"
    continue
  fi
  step_$s
done
CURRENT_STEP=''

print
if (( $#BACKUPS )); then
  print -r -- "${C_YELLOW}${C_BOLD}Backed up existing files to $BACKUP_DIR:${C_RESET}"
  printf '    %s\n' $BACKUPS
fi
if (( $#WARNINGS )); then
  print -r -- "${C_YELLOW}${C_BOLD}Warnings:${C_RESET}"
  printf '    %s\n' $WARNINGS
fi
print -r -- "${C_GREEN}${C_BOLD}Done.${C_RESET} Restart your terminal to start using the new shell."
