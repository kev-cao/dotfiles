# Machine-specific settings (e.g. _PROFILE). Sourced first so the rest of this
# file can depend on them.
if [ -f "$HOME/.zshenv_local" ]; then
  source "$HOME/.zshenv_local"
fi

export _PROFILE="${_PROFILE:-personal}"

# The repo this file lives in, found by resolving the ~/.zshenv symlink.
export DOTFILES_REPO="${DOTFILES_REPO:-${${(%):-%x}:A:h}}"

export EDITOR=nvim
export PICTURES_FOLDER=$HOME/pictures
export XDG_CONFIG_HOME=$HOME/.config
export XDG_DOWNLOAD_DIR=$HOME/downloads
if [[ -n "$XDG_RUNTIME_DIR" && -S "$XDG_RUNTIME_DIR/ssh-agent.socket" ]]; then
  export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent.socket"
fi

# Set up input method environment variables for fcitx
export QT_IM_MODULE=fcitx
export XMODIFIERS=@im=fcitx

MAC_OS=0
if [[ "$OSTYPE" == "darwin"* ]]; then
  MAC_OS=1
fi

export PATH="$PATH:/usr/local/go/bin"
if (( $+commands[go] )); then
  export GOPATH="$(go env GOPATH)"
  export PATH="$PATH:$GOPATH/bin"
fi
export PATH="$PATH:$HOME/.local/bin"
export PATH="$PATH:$HOME/.cargo/bin"

if [ $MAC_OS -eq 1 ]; then
  export PATH="/opt/homebrew/bin:$PATH"
  export PATH="/opt/homebrew/opt/make/libexec/gnubin:$PATH"
  export PATH="/opt/homebrew/opt/coreutils/bin":$PATH
  export PATH="$PATH:/Library/Frameworks/Python.framework/Versions/3.11/bin"
  export OBSIDIAN_VAULT_PATH=$HOME/Documents/obsidian
else
  export OBSIDIAN_VAULT_PATH=$HOME/documents/obsidian
fi

if [ "$_PROFILE" = "cockroachlabs" ]; then
  export COCKROACH_ROOT="$GOPATH/src/github.com/cockroachlabs/cockroach"
  export CR_MANAGED_ROOT="$GOPATH/src/github.com/cockroachlabs/managed-service"
  export MSO_REPO_DIR="$GOPATH/src/github.com/cockroachlabs/managed-service"

  export PATH="$COCKROACH_ROOT:$PATH"
  export PATH="$COCKROACH_ROOT/bin:$PATH"
  export PATH="$PATH:$CR_MANAGED_ROOT/bin"
  export PATH="$PATH:$CR_MANAGED_ROOT/console/migrations"
  export PATH="$PATH:$HOME/playground/scripts/replication/bin"
  export PATH="$PATH:$HOME/scripts"
  export NODE_PATH="${COCKROACH_ROOT}/pkg/ui/workspaces/cluster-ui/node_modules"
  export PNPM_HOME="/Users/kevin/Library/pnpm"
  case ":$PATH:" in
    *":$PNPM_HOME:"*) ;;
    *) export PATH="$PNPM_HOME:$PATH" ;;
  esac

  export GCEWORKER_ZONE="us-east4-b"
  export CLUSTER="kevincao-test"
  export AWS_PROFILE="CRLShared"

  export VAULT_ADDR="https://127.0.0.1:8201"
  export VAULT_CACERT="${CR_MANAGED_ROOT}/pkg/config/vault.staging.ca.crt.pem"
  if [ -f ~/.vault-token.staging ]; then
    export VAULT_TOKEN="$(cat ~/.vault-token.staging)"
  fi
fi

if [ -f $HOME/.cargo/env ]; then
  . "$HOME/.cargo/env"
fi
