# ===============
# === History ===
# ===============

HISTFILE=~/.zsh_history
HISTSIZE=50000
SAVEHIST=50000

setopt EXTENDED_HISTORY        # record timestamp + duration
setopt SHARE_HISTORY           # share history live between sessions
setopt HIST_IGNORE_ALL_DUPS    # drop older copy when a command is repeated
setopt HIST_IGNORE_SPACE       # lines starting with a space aren't saved
setopt HIST_REDUCE_BLANKS      # trim superfluous whitespace
setopt HIST_VERIFY             # show !! expansions before running them

# =====================
# === Shell options ===
# =====================

setopt AUTO_CD                 # type a directory name to cd into it
setopt AUTO_PUSHD              # cd pushes onto the directory stack
setopt PUSHD_IGNORE_DUPS
setopt PUSHD_SILENT
setopt INTERACTIVE_COMMENTS    # allow # comments at the prompt
setopt EXTENDED_GLOB
setopt NO_BEEP
setopt COMPLETE_IN_WORD
setopt NO_FLOW_CONTROL         # free up Ctrl-S / Ctrl-Q

# ===================
# === Environment ===
# ===================

export EDITOR="${EDITOR:-vim}"
export PAGER="${PAGER:-less}"
export LESS='-R -F -X -i -M'   # colors, quit if one screen, smartcase search
typeset -U path PATH           # de-duplicate PATH entries
# Prepend user paths
[ -d "$HOME/bin" ]        && path=("$HOME/bin" $path)
[ -d "$HOME/.local/bin" ] && path=("$HOME/.local/bin" $path)
# Flatpak paths
[ -d "$HOME/.local/share/flatpak/exports/bin" ] && path=("$HOME/.local/share/flatpak/exports/bin" $path)
[ -d "/var/lib/flatpak/exports/bin" ] && path=("/var/lib/flatpak/exports/bin" $path)
# Nix / NixOS profile paths
[ -d "$HOME/.nix-profile/bin" ] && path+=( "$HOME/.nix-profile/bin" )
[ -d "/nix/var/nix/profiles/default/bin" ] && path+=( "/nix/var/nix/profiles/default/bin" )
[ -d "/run/current-system/sw/bin" ] && path+=( "/run/current-system/sw/bin" )

# ==============
# === Prompt ===
# ==============

autoload -Uz colors && colors
autoload -Uz vcs_info add-zsh-hook

# Git branch in the prompt
zstyle ':vcs_info:*' enable git
zstyle ':vcs_info:git:*' formats ' (%b%u%c)'
zstyle ':vcs_info:git:*' actionformats ' (%b|%a%u%c)'
zstyle ':vcs_info:git:*' check-for-changes true
zstyle ':vcs_info:git:*' unstagedstr '*'
zstyle ':vcs_info:git:*' stagedstr '+'

add-zsh-hook precmd vcs_info
setopt PROMPT_SUBST

PROMPT='%B%F{green}%n@%m%f%b:%B%F{blue}%~%f%b%F{yellow}${vcs_info_msg_0_}%f %(?.%#.%F{red}%#%f) '
RPROMPT='%(?..%F{red}[%?]%f)'   # exit code on the right when non-zero

# ===============
# === Aliases ===
# ===============

if [ -x /usr/bin/dircolors ]; then
    test -r ~/.dircolors && eval "$(dircolors -b ~/.dircolors)" || eval "$(dircolors -b)"
    alias ls='ls --color=auto'
    alias grep='grep --color=auto'
    alias diff='diff --color=auto'
fi

alias ll='pwd && ls -lAh'
alias edit='sudo -e'
alias ports='ss -tulpn'
alias reload='exec zsh'
alias df='df -h'
alias free='free -h'

# Alias definitions kept in a separate file
if [ -f ~/.zsh_aliases ]; then
    . ~/.zsh_aliases
fi

# =================
# === Functions ===
# =================

# Create directory and enter-it
mkcd() { mkdir -p -- "$1" && cd -- "$1"; }

extract() {
    # Extract archives files
    [ -f "$1" ] || { echo "extract: '$1' is not a file" >&2; return 1; }
    case "$1" in
        *.tar.bz2|*.tbz2) tar xjf "$1" ;;
        *.tar.gz|*.tgz)   tar xzf "$1" ;;
        *.tar.xz|*.txz)   tar xJf "$1" ;;
        *.tar.zst)        tar --zstd -xf "$1" ;;
        *.tar)            tar xf "$1" ;;
        *.bz2)            bunzip2 "$1" ;;
        *.gz)             gunzip "$1" ;;
        *.xz)             unxz "$1" ;;
        *.zip)            unzip "$1" ;;
        *.7z)             7z x "$1" ;;
        *)                echo "extract: unknown archive type '$1'" >&2; return 1 ;;
    esac
}

ghpull() {
    # ghp: fast-forward pull every git repo under ~/Documents/GitHub
    local github_dir="$HOME/Documents/GitHub" d rc=0
    [[ -d $github_dir ]] || { echo "GitHub directory not found: $github_dir" >&2; return 0; }
    for d in "$github_dir"/*/; do
        [[ -e ${d}.git ]] || continue
        echo "Updating $d"
        git -C "$d" pull --ff-only || { echo "Failed to update $d" >&2; rc=1; }
    done
    return $rc
}

upgrade() (
    # upgrade.sh — update every package manager detected on the system.
    # Compatible with POSIX sh (dash, ash, busybox), bash and zsh.
    #
    # Installation: source this file from ~/.bashrc, ~/.zshrc or ~/.profile
    #   . ~/upgrade.sh
    #
    # Usage:
    #   upgrade                   # update everything that is detected
    #   upgrade -n                # dry run: print the commands without running them
    #   upgrade -l                # list the detected package managers
    #   upgrade apt flatpak uv    # only the ones given
    #   upgrade -s npm -s cargo   # everything except the ones skipped
    #   upgrade fwupd             # firmware (never run by default)
    #
    # Options:
    #   -n, --dry-run   show the commands without executing them
    #   -l, --list      list detected package managers and exit
    #   -s, --skip PM   skip a package manager (can be repeated)
    #   -h, --help      show this help
    #
    # Environment:
    #   NO_COLOR        disable colored output
    #
    # Exit status: 0 = everything succeeded, 1 = at least one manager failed,
    #              2 = usage error.
    #
    # Note: the function body is a subshell ( ... ), so no variable or helper
    # function leaks into your interactive shell.
    # zsh: POSIX behaviour (word splitting, traps, etc.)
    if [ -n "${ZSH_VERSION-}" ]; then emulate -L sh; fi

    ALL="apt dnf5 dnf yum pacman zypper eopkg apk xbps emerge nix brew port pkg \
    softwareupdate flatpak snap uv pip pipx conda npm pnpm bun cargo rustup gem \
    composer deno"
    OPT_IN="fwupd"   # only run when explicitly requested

    DRY=0
    LIST=0
    EXPLICIT=""
    SKIP=""
    OK=""
    FAILED=""
    KEEPALIVE=""
    START=$(date +%s)

    # ---------- output ----------
    if [ -t 1 ] && [ -z "${NO_COLOR-}" ]; then
        C_B=$(printf '\033[1;34m'); C_G=$(printf '\033[1;32m')
        C_Y=$(printf '\033[1;33m'); C_R=$(printf '\033[1;31m'); C_0=$(printf '\033[0m')
    else
        C_B=""; C_G=""; C_Y=""; C_R=""; C_0=""
    fi

    msg()  { printf '\n%s==> %s%s\n' "$C_G" "$*" "$C_0"; }
    warn() { printf '%s!! %s%s\n' "$C_Y" "$*" "$C_0" >&2; }
    has()  { command -v "$1" >/dev/null 2>&1; }

    # Run a command (or only print it in dry-run mode).
    run() {
        printf '%s+ %s%s\n' "$C_B" "$*" "$C_0"
        if [ "$DRY" -eq 1 ]; then return 0; fi
        "$@"
    }

    # Like run, but a failure is not fatal.
    soft() { run "$@" || warn "failure ignored: $*"; return 0; }

    # Is $1 a package manager this script knows about?
    known() {
        case " $ALL $OPT_IN " in *" $1 "*) return 0 ;; esac
        return 1
    }

    cleanup() {
        if [ -n "$KEEPALIVE" ]; then
            kill "$KEEPALIVE" 2>/dev/null
            KEEPALIVE=""
        fi
    }

    usage() {
        cat <<EOF
Usage: upgrade [-n|--dry-run] [-l|--list] [-s|--skip PM]... [PM ...]

Options:
  -n, --dry-run   show the commands without executing them
  -l, --list      list detected package managers and exit
  -s, --skip PM   skip a package manager (can be repeated)
  -h, --help      show this help

Package managers:
  $ALL
Opt-in only (must be named explicitly):
  $OPT_IN
EOF
    }

    # ---------- arguments ----------
    while [ $# -gt 0 ]; do
        case $1 in
            -n|--dry-run) DRY=1 ;;
            -l|--list)    LIST=1 ;;
            -s|--skip)
                if [ $# -lt 2 ]; then warn "$1 requires an argument"; exit 2; fi
                shift
                known "$1" || { warn "unknown package manager: $1"; exit 2; }
                SKIP="$SKIP $1" ;;
            -h|--help)    usage; exit 0 ;;
            --)           shift; break ;;
            -*)           warn "unknown option: $1"; usage >&2; exit 2 ;;
            *)
                known "$1" || { warn "unknown package manager: $1"; exit 2; }
                EXPLICIT="$EXPLICIT $1" ;;
        esac
        shift
    done
    # Anything left after "--" is treated as a package manager name.
    while [ $# -gt 0 ]; do
        known "$1" || { warn "unknown package manager: $1"; exit 2; }
        EXPLICIT="$EXPLICIT $1"
        shift
    done

    # ---------- privileges ----------
    if [ "$(id -u)" -eq 0 ]; then SUDO=""
    elif has sudo; then SUDO="sudo"
    elif has doas; then SUDO="doas"
    else SUDO=""
    fi

    # ---------- availability ----------
    available() {
        case $1 in
            apt)   has apt-get ;;
            dnf)   has dnf && ! has dnf5 ;;
            yum)   has yum && ! has dnf && ! has dnf5 ;;
            nix)   has nixos-rebuild || has nix-env ;;
            pip)   has python3 || has python || has pip ;;
            conda) has mamba || has conda ;;
            fwupd) has fwupdmgr ;;
            *)     has "$1" ;;
        esac
    }

    # ================= System package managers =================

    up_apt() {
        run $SUDO apt-get update                || return 1
        run $SUDO apt-get full-upgrade -y       || return 1
        run $SUDO apt-get autoremove --purge -y || return 1
        run $SUDO apt-get autoclean -y
    }

    # $1 = dnf5 | dnf | yum
    up_dnf_like() {
        if [ "$1" = yum ]; then
            run $SUDO yum clean expire-cache || return 1
            run $SUDO yum -y upgrade         || return 1
            if has package-cleanup; then
                run $SUDO package-cleanup --oldkernels --count=2 -y || return 1
            fi
        else
            run $SUDO "$1" upgrade --refresh -y || return 1
            old=$("$1" repoquery --installonly --latest-limit=-2 -q 2>/dev/null)
            if [ -n "$old" ]; then
                run $SUDO "$1" remove -y $old || return 1
            fi
        fi
        run $SUDO "$1" autoremove -y
    }
    up_dnf5() { up_dnf_like dnf5; }
    up_dnf()  { up_dnf_like dnf; }
    up_yum()  { up_dnf_like yum; }

    up_pacman() {
        run $SUDO pacman -Syu --noconfirm || return 1
        orphans=$(pacman -Qdtq 2>/dev/null)
        if [ -n "$orphans" ]; then
            run $SUDO pacman -Rns --noconfirm $orphans || return 1
        fi
        if has paccache; then soft $SUDO paccache -rk2; fi
        # AUR (as a regular user, never with sudo)
        if [ "$(id -u)" -eq 0 ]; then
            warn "pacman: running as root, AUR helpers skipped"
        elif has paru; then soft paru -Sua --noconfirm
        elif has yay; then soft yay -Sua --noconfirm
        fi
    }

    up_zypper() {
        run $SUDO zypper --non-interactive refresh || return 1
        # Tumbleweed = rolling release -> dup; Leap/SLE -> update
        if grep -qi tumbleweed /etc/os-release 2>/dev/null; then
            run $SUDO zypper --non-interactive dup    || return 1
        else
            run $SUDO zypper --non-interactive update || return 1
        fi
        soft $SUDO zypper --non-interactive purge-kernels
        unneeded=$(zypper --non-interactive packages --unneeded 2>/dev/null \
            | awk -F'|' 'NR>4 {gsub(/ /,"",$3); if ($3 != "") print $3}')
        if [ -n "$unneeded" ]; then
            run $SUDO zypper --non-interactive remove $unneeded || return 1
        fi
        run $SUDO zypper --non-interactive clean -a
    }

    up_eopkg() {
        run $SUDO eopkg upgrade -y || return 1
        if has usysconf; then soft $SUDO usysconf run -f; fi
        soft $SUDO eopkg remove-orphans -y
        soft $SUDO eopkg delete-cache -y
    }

    up_apk() {
        run $SUDO apk update  || return 1
        run $SUDO apk upgrade || return 1
        soft $SUDO apk cache clean
    }

    up_xbps() {
        run $SUDO xbps-install -Suy || return 1
        soft $SUDO xbps-remove -oy
        soft $SUDO xbps-remove -Oy
    }

    up_emerge() {
        if has emaint; then run $SUDO emaint -a sync || return 1
        else run $SUDO emerge --sync || return 1
        fi
        run $SUDO emerge --ask=n --update --deep --newuse @world || return 1
        run $SUDO emerge --ask=n --depclean
    }

    up_nix() {
        if has nixos-rebuild && [ -e /etc/NIXOS ]; then
            run $SUDO nixos-rebuild switch --upgrade || return 1
            soft $SUDO nix-collect-garbage --delete-older-than 30d
        else
            run nix-env -u
        fi
    }

    up_brew() {
        run brew update     || return 1
        run brew upgrade    || return 1
        run brew autoremove || return 1
        run brew cleanup
    }

    up_port() {
        run $SUDO port selfupdate       || return 1
        run $SUDO port upgrade outdated || return 1
        soft $SUDO port reclaim --disable-reminders
    }

    up_pkg() {   # FreeBSD / DragonFly / Termux
        run $SUDO pkg update     || return 1
        run $SUDO pkg upgrade -y || return 1
        soft $SUDO pkg autoremove -y
        soft $SUDO pkg clean -y
    }

    up_softwareupdate() {   # macOS
        run $SUDO softwareupdate --install --all
    }

    # ================= Universal package formats =================

    up_flatpak() {
        run flatpak update --assumeyes || return 1
        run flatpak uninstall --unused --assumeyes
    }

    up_snap() {
        run $SUDO snap refresh || return 1
        # Remove old, disabled revisions (a failure is reported, not hidden)
        stale=$(LANG=C snap list --all 2>/dev/null | awk '/disabled/{print $1 ":" $3}')
        rc=0
        for item in $stale; do
            run $SUDO snap remove "${item%%:*}" --revision="${item##*:}" || rc=1
        done
        return $rc
    }

    # Firmware: only on explicit request (`upgrade fwupd`)
    up_fwupd() {
        soft fwupdmgr refresh --force
        run fwupdmgr update -y
    }

    # ================= Languages / developer tools =================

    up_uv() {
        # fails if uv was installed by another manager (brew, pip, ...)
        soft uv self update
        run uv tool upgrade --all
    }

    up_pip() {
        # PEP 668: leave the system Python alone, only touch an active venv/conda env
        if [ -z "${VIRTUAL_ENV-}${CONDA_PREFIX-}" ]; then
            warn "pip: no active virtual environment, skipped (see uv/pipx)"
            return 0
        fi
        py=python3; has python3 || py=python
        run "$py" -m pip install --upgrade pip || return 1
        outdated=$("$py" -m pip list --outdated --format=freeze 2>/dev/null | cut -d= -f1)
        if [ -n "$outdated" ]; then
            run "$py" -m pip install --upgrade $outdated
        fi
    }

    up_pipx() { run pipx upgrade-all; }

    up_conda() {
        if has mamba; then run mamba update --all -y
        else run conda update --all -y
        fi
    }

    up_npm()  { run npm update -g; }
    up_pnpm() { run pnpm update -g; }

    up_bun() {
        soft bun upgrade
        run bun update -g
    }

    up_cargo() {
        if has cargo-install-update; then
            run cargo install-update -a
        else
            warn "cargo: install 'cargo-update' (cargo install cargo-update), skipped"
        fi
    }

    up_rustup()   { run rustup update; }

    up_gem() {
        # System Ruby: the gem directory is not writable, fall back to user gems
        gemdir=$(gem env gemdir 2>/dev/null)
        if [ -n "$gemdir" ] && [ -w "$gemdir" ]; then
            run gem update
        else
            run gem update --user-install
        fi
    }

    up_composer() { run composer global update; }
    up_deno()     { run deno upgrade; }

    # ================= Helpers for the main program =================

    # Does the system need a reboot after the updates?
    reboot_needed() {
        if [ -e /var/run/reboot-required ]; then return 0; fi
        if has needs-restarting && ! needs-restarting -r >/dev/null 2>&1; then
            return 0
        fi
        # Arch: the running kernel's modules disappear after a kernel update
        if has pacman && [ "$(uname -s)" = Linux ] \
            && [ ! -d "/usr/lib/modules/$(uname -r)" ]; then
            return 0
        fi
        return 1
    }

    # Print a duration in seconds as "Xm Ys".
    fmt_time() {
        if [ "$1" -ge 60 ]; then printf '%dm %ds' $(($1 / 60)) $(($1 % 60))
        else printf '%ds' "$1"
        fi
    }

    # ================= Main program =================

    if [ -n "$EXPLICIT" ]; then TARGETS=$EXPLICIT; else TARGETS=$ALL; fi

    if [ "$LIST" -eq 1 ]; then
        for pm in $ALL $OPT_IN; do
            if available "$pm"; then printf '%s\n' "$pm"; fi
        done
        exit 0
    fi

    if [ -z "$SUDO" ] && [ "$(id -u)" -ne 0 ]; then
        warn "neither sudo nor doas found: system package managers will probably fail"
    fi

    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM

    if [ "$SUDO" = sudo ] && [ "$DRY" -eq 0 ]; then
        if sudo -n true >/dev/null 2>&1; then
            # Passwordless sudo (e.g. ChromeOS Linux/"penguin", containers,
            # NOPASSWD sudoers): nothing to ask, nothing to keep alive.
            :
        else
            # Ask for the password once, then keep the credentials fresh
            # so long upgrades do not trigger a second prompt.
            sudo -v || { warn "sudo authentication failed"; exit 1; }
            (
                while sleep 50; do sudo -n -v 2>/dev/null || exit 0; done
            ) >/dev/null 2>&1 &
            KEEPALIVE=$!
        fi
    fi

    for pm in $TARGETS; do
        case " $SKIP " in *" $pm "*) continue ;; esac
        if ! available "$pm"; then
            if [ -n "$EXPLICIT" ]; then warn "$pm: not found"; fi
            continue
        fi
        if ! command -v "up_$pm" >/dev/null 2>&1; then
            warn "$pm: no handler available"
            continue
        fi
        msg "$pm"
        t0=$(date +%s)
        if "up_$pm"; then
            OK="$OK $pm"
        else
            FAILED="$FAILED $pm"
            warn "$pm: failed (continuing with the next one)"
        fi
        printf '%s(%s took %s)%s\n' "$C_B" "$pm" "$(fmt_time $(($(date +%s) - t0)))" "$C_0"
    done

    printf '\n%s== Summary ==%s\n' "$C_G" "$C_0"
    printf 'Succeeded:%s\n' "${OK:- none}"
    printf 'Total time: %s\n' "$(fmt_time $(($(date +%s) - START)))"

    if [ "$DRY" -eq 0 ] && reboot_needed; then
        printf '%sA reboot is recommended.%s\n' "$C_Y" "$C_0"
    fi

    if [ -n "$FAILED" ]; then
        printf '%sFailed   :%s%s\n' "$C_R" "$FAILED" "$C_0" >&2
        exit 1
    fi
    exit 0
)

# ==================
# === Completion ===
# ==================

# Cache the completion dump and only rebuild it once a day.
autoload -Uz compinit
_zcompdump="${XDG_CACHE_HOME:-$HOME/.cache}/zcompdump"
mkdir -p "${_zcompdump:h}"
if [[ -n ${_zcompdump}(#qN.mh+24) ]]; then
    compinit -d "$_zcompdump"
else
    compinit -C -d "$_zcompdump"
fi
unset _zcompdump

zstyle ':completion:*' menu select
zstyle ':completion:*' list-colors "${(s.:.)LS_COLORS}"
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '%F{yellow}-- %d --%f'
zstyle ':completion:*' use-cache yes
zstyle ':completion:*' cache-path "${XDG_CACHE_HOME:-$HOME/.cache}/zsh/compcache"
zstyle ':completion:*:*:kill:*' menu yes select
zstyle ':completion:*:kill:*' force-list always

# ====================
# === Key bindings ===
# ====================

bindkey -e
bindkey '^[[A' history-beginning-search-backward   # Up: search by typed prefix
bindkey '^[[B' history-beginning-search-forward    # Down
bindkey '^[[H'  beginning-of-line            # Home
bindkey '^[[F'  end-of-line                  # End
bindkey '^[[3~' delete-char                  # Delete
bindkey '^[[1;5C' forward-word               # Ctrl-Right
bindkey '^[[1;5D' backward-word              # Ctrl-Left
bindkey '^[[Z'  reverse-menu-complete        # Shift-Tab

autoload -Uz edit-command-line
zle -N edit-command-line
bindkey '^X^E' edit-command-line             # edit current line in $EDITOR

# ===============
# === Plugins ===
# ===============

# Install either way:
#   sudo apt install zsh-autosuggestions zsh-syntax-highlighting

# zsh-autosuggestions
for f in ~/.zsh/zsh-autosuggestions/zsh-autosuggestions.zsh \
         /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh \
         /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh; do
    [ -r "$f" ] && { . "$f"; break; }
done
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
bindkey '^[[1;5C' forward-word               # keep Ctrl-Right as word-move
bindkey '^F' autosuggest-accept 2>/dev/null  # Ctrl-F accepts suggestion (→ also works)

# fzf: Ctrl-R fuzzy history, Ctrl-T file picker, Alt-C cd
if command -v fzf >/dev/null 2>&1; then
    if fzf --zsh >/dev/null 2>&1; then
        source <(fzf --zsh)
    else
        for f in /usr/share/doc/fzf/examples/key-bindings.zsh /usr/share/fzf/key-bindings.zsh; do
            [ -r "$f" ] && { . "$f"; break; }
        done
    fi
fi

# zsh-syntax-highlighting (must be sourced last)
for f in ~/.zsh/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
         /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh \
         /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh; do
    [ -r "$f" ] && { . "$f"; break; }
done
unset f

# Machine-specific overrides (not tracked in dotfiles)
[ -f ~/.zshrc.local ] && . ~/.zshrc.local

# ==============
# === Custom ===
# ==============

# --- ChromeOS ---
alias zed='env -u WAYLAND_DISPLAY ZED_ALLOW_EMULATED_GPU=1 zed'
alias qgis='QT_QPA_PLATFORM=xcb qgis'
