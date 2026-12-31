#!/usr/bin/env zsh
#
# Application launcher. Requires: zsh, uv
#
#   ./run.sh                 interactive menu
#   ./run.sh APP [APP...]    launch apps directly, one after another
#   ./run.sh -u APP          upgrade the app's packages, then launch
#   ./run.sh -l              list apps
#   ./run.sh -h              help

emulate -R zsh
setopt no_unset pipe_fail

readonly script_dir=${0:A:h}
readonly apps_path=$script_dir/apps.json
readonly config_path=$script_dir/config.json
readonly py_venv=$script_dir/.venv/py
readonly js_venv=$script_dir/.venv/js

log()  { print -ru2 -- "[$(date +'%Y-%m-%d %H:%M:%S')] $*" }
die()  { log "ERROR: $*"; exit 1 }
usage() { print "Usage: ${ZSH_ARGZERO:t} [-u] [-l] [-h] [APP...]" }

# json FILE KEY...  prints the value at that key path.
# Lists and objects print one item (or key) per line; missing/null prints nothing.
json() {
    "$py_venv/bin/python" - "$@" <<'PY'
import json, sys

with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
for key in sys.argv[2:]:
    data = data.get(key) if isinstance(data, dict) else None
if isinstance(data, (list, dict)):
    print(*data, sep="\n")
elif data is not None:
    print(data)
PY
}

# The activate scripts are not needed: setting these variables is enough.
# Call these only inside a subshell so nothing leaks into the menu.
use_python() {
    export VIRTUAL_ENV=$py_venv
    path=($py_venv/bin $path)
}

use_node() {
    export NODE_VIRTUAL_ENV=$js_venv
    export npm_config_prefix=$js_venv NPM_CONFIG_PREFIX=$js_venv
    export NODE_PATH=$js_venv/lib/node_modules
    path=($js_venv/bin $path)
}

init_python() {
    [[ -x $py_venv/bin/python ]] && return
    log "Creating Python venv in $py_venv"
    uv venv --allow-existing "$py_venv" || die "Could not create the Python venv"
}

init_node() {
    [[ -x $js_venv/bin/node && -x $js_venv/bin/npm ]] && return
    local version
    version=$(json "$config_path" node_version) || return
    log "Creating Node.js ${version:-lts} env in $js_venv"
    (
        use_python
        uv pip install --upgrade nodeenv || exit
        # --force: reuse the folder left behind by an interrupted install
        nodeenv --force --node="${version:-lts}" "$js_venv" || exit
        use_node
        npm install --global npm
    ) || { log "Node.js setup failed"; return 1 }
}

# ensure_packages ENV PACKAGE...  installs what is missing (everything with -u).
ensure_packages() {
    local kind=$1 pkg
    local -a wanted
    shift
    for pkg in "$@"; do
        if (( ! update )); then
            if [[ $kind == python ]]; then
                uv pip show "$pkg" &>/dev/null && continue
            else
                npm list --global --depth=0 "$pkg" &>/dev/null && continue
            fi
        fi
        wanted+=$pkg
    done
    (( $#wanted )) || return 0

    log "Installing: $wanted"
    if [[ $kind == python ]]; then
        uv pip install --upgrade $wanted
    else
        npm install --global $wanted
    fi
}

app_command() {
    local app=$1 kind run dir port host
    local -a packages

    kind=$(json "$apps_path" "$app" env) || return
    run=$(json "$apps_path" "$app" run) || return
    [[ -n $kind && -n $run ]] || { log "Unknown or incomplete app: $app"; return 1 }
    [[ $kind == (python|nodejs) ]] || { log "Unsupported environment: $kind"; return 1 }

    packages=(${(f)"$(json "$apps_path" "$app" package)"})
    dir=$(json "$apps_path" "$app" path)
    dir=${dir:-$script_dir}
    dir=${dir/#\~/$HOME}
    host=$(json "$config_path" host)
    port=$(json "$config_path" port)
    port=${port:-$(json "$apps_path" "$app" port)}

    if [[ $kind == nodejs ]]; then
        init_node || return
    fi

    log "Launching $app..."
    (
        if [[ $kind == python ]]; then use_python; else use_node; fi
        mkdir -p -- "$dir" && cd -- "$dir" || exit
        ensure_packages $kind $packages || exit
        # apps.json may refer to $HOST and $PORT; eval expands them.
        HOST=$host PORT=$port
        eval "$run"
    )
    local rc=$?
    # 130 = stopped with Ctrl-C, which is the normal way to stop a server
    (( rc == 0 || rc == 130 )) || log "$app exited with status $rc"
    return $rc
}

show_menu() {
    local app PS3="Select app option to launch: "
    print "=============================="
    print "     Application Launcher     "
    print "=============================="
    select app in $apps quit; do
        case $app in
            quit) log "Exiting script."; break ;;
            "")   log "Invalid option. Please try again." ;;
            *)    app_command "$app" ;;
        esac
    done
}

# --- main ---
integer update=0 list=0
while getopts ':ulh' opt; do
    case $opt in
        u) update=1 ;;
        l) list=1 ;;
        h) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done
shift $(( OPTIND - 1 ))

(( $+commands[uv] )) || die "uv is not installed: https://docs.astral.sh/uv/"
[[ -r $apps_path && -r $config_path ]] || die "apps.json or config.json not found in $script_dir"

# Ctrl-C stops the running app but keeps the launcher alive.
trap ':' INT

init_python
apps_list=$(json "$apps_path") || die "apps.json is not valid JSON"
json "$config_path" >/dev/null || die "config.json is not valid JSON"
apps=(${(f)apps_list})

if (( list )); then
    print -l -- $apps
elif (( $# )); then
    rc=0
    for app in "$@"; do
        app_command "$app" || rc=$?
    done
    exit $rc
else
    show_menu
fi
