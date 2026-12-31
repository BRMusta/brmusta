# Application launcher, converted from run.sh.
# Keep this file next to apps.json and config.json.
#
#   nix-shell                              enter the shell, then use `launch`
#   nix-shell --run launch                 interactive menu
#   nix-shell --run 'launch APP [APP...]'  launch apps one after another
#   nix-shell --run 'launch -u APP'        upgrade the app's packages, then launch
#   nix-shell --run 'launch -l'            list apps
{ pkgs ? import <nixpkgs> { } }:

let
  inherit (pkgs) lib;

  config = lib.importJSON ./config.json;

  python = pkgs.python314;

  # Nix picks Node.js by major version only (26.15.1 -> nodejs_26).
  # Without node_version, the nixpkgs default is used.
  nodeVersion = config.node_version or null;
  nodejs =
    if nodeVersion == null then pkgs.nodejs
    else
      let attr = "nodejs_${lib.versions.major nodeVersion}";
      in pkgs.${attr} or (throw "${attr} is not in this nixpkgs; try a newer channel");

  # Shared libraries that wheels from PyPI (numpy, PyQt6, ...) expect on Linux.
  wheelLibs = lib.optionals pkgs.stdenv.hostPlatform.isLinux (with pkgs; [
    stdenv.cc.cc.lib zlib zstd glib dbus fontconfig freetype expat
    libGL libxkbcommon wayland krb5 nss nspr alsa-lib
    libx11 libxcb libxext libxrender libxi libxrandr libxdamage
    libxfixes libxcomposite libxtst libxkbfile libsm libice
    libxcb-cursor libxcb-image libxcb-keysyms libxcb-render-util libxcb-wm
  ]);

  launch = pkgs.writeTextFile {
    name = "launch";
    destination = "/bin/launch";
    executable = true;
    checkPhase = ''
      ${pkgs.zsh}/bin/zsh -n "$target"
    '';
    text = ''
      #!${pkgs.zsh}/bin/zsh
      emulate -R zsh
      setopt no_unset pipe_fail

      # The real project folder, not a copy in the Nix store.
      readonly script_dir=${lib.escapeShellArg (toString ./.)}
      readonly apps_path=$script_dir/apps.json
      readonly config_path=$script_dir/config.json
      # Separate from run.sh's .venv/py and .venv/js, which are not compatible.
      readonly py_venv=$script_dir/.venv/nix-py
      readonly js_prefix=$script_dir/.venv/nix-js

      log()  { print -ru2 -- "[$(date +'%Y-%m-%d %H:%M:%S')] $*" }
      die()  { log "ERROR: $*"; exit 1 }
      usage() { print "Usage: launch [-u] [-l] [-h] [APP...]" }

      # json FILE KEY...  prints the value at that key path.
      # Lists and objects print one item (or key) per line; missing/null prints nothing.
      json() {
          local file=$1
          shift
          jq -r '
              reduce $ARGS.positional[] as $k (.; if type == "object" then .[$k] else null end)
              | if type == "object" then keys_unsorted[]
                elif type == "array" then .[]
                elif . == null then empty
                else . end
          ' "$file" --args "$@"
      }

      # Call these only inside a subshell so nothing leaks into the menu.
      use_python() {
          export VIRTUAL_ENV=$py_venv
          path=($py_venv/bin $path)
          ${lib.optionalString pkgs.stdenv.hostPlatform.isLinux ''
            export LD_LIBRARY_PATH=${lib.makeLibraryPath wheelLibs}''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
          ''}
      }

      use_node() {
          export npm_config_prefix=$js_prefix NPM_CONFIG_PREFIX=$js_prefix
          export NODE_PATH=$js_prefix/lib/node_modules
          path=($js_prefix/bin $path)
      }

      init_python() {
          # -x is false for a dangling link, e.g. after nix garbage collection
          [[ -x $py_venv/bin/python && $py_venv/bin/python -ef ${python}/bin/python ]] && return
          log "Creating Python venv in $py_venv"
          uv venv --clear --python ${python}/bin/python "$py_venv" \
              || die "Could not create the Python venv"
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

          packages=(''${(f)"$(json "$apps_path" "$app" package)"})
          dir=$(json "$apps_path" "$app" path)
          dir=''${dir:-$script_dir}
          dir=''${dir/#\~/$HOME}
          host=$(json "$config_path" host)
          port=$(json "$config_path" port)
          port=''${port:-$(json "$apps_path" "$app" port)}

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

      [[ -r $apps_path && -r $config_path ]] || die "apps.json or config.json not found in $script_dir"

      # Ctrl-C stops the running app but keeps the launcher alive.
      trap ':' INT

      apps_list=$(json "$apps_path") || die "apps.json is not valid JSON"
      json "$config_path" >/dev/null || die "config.json is not valid JSON"
      apps=(''${(f)apps_list})

      if (( list )); then
          print -l -- $apps
          exit 0
      fi

      init_python
      if (( $# )); then
          rc=0
          for app in "$@"; do
              app_command "$app" || rc=$?
          done
          exit $rc
      else
          show_menu
      fi
    '';
  };
in
pkgs.mkShell {
  packages = [ launch python nodejs pkgs.uv pkgs.jq pkgs.zsh ];

  # Use the Nix Python; uv's downloaded builds do not run on NixOS.
  UV_PYTHON_DOWNLOADS = "never";

  shellHook = ''
    echo "Run 'launch' for the menu, or 'launch -h' for help." >&2
  '';
}
