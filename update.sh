#!/usr/bin/env bash
export PATH="$HOME/.local/bin:$PATH"
export CAELESTIA_FORCE_BUILD_SHELL="${CAELESTIA_FORCE_BUILD_SHELL:-1}"

set -uo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib/log.sh"
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib/privileges.sh"
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib/install-fs.sh"
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib/runtime-dir.sh"
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib/submodules.sh"
source "$(dirname "${BASH_SOURCE[0]}")/scripts/lib/update-state.sh"

section() {
    local title="$1"
    echo
    echo "-------------------------------------------------------------"
    echo "  $title"
    echo "-------------------------------------------------------------"
}

export BUNDLE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$BUNDLE_DIR" || die "Could not enter $BUNDLE_DIR"

# The update state files caelestia-update writes and the shell reads. A run started here
# has to leave the same account behind, or the Updates page cannot say what happened.
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
CONFIG_DIR="$HOME/.config/quickshell/caelestia"

# What this run installs, and what it started from. Both are the channel until the run
# knows which build it landed on.
TARGET_LABEL="main"
FROM_LABEL="unknown"

record_result() { # <result> <label> [code] [logout]
    update_state_write_record "$STATE_DIR" last-update "$1" "$2" "${3:-0}" "${4:-0}" || true
    update_state_log_run "$STATE_DIR" "$FROM_LABEL" "$2" "${BRANCH:-main}" "$1" "0" || true
}

# A step that fails is news too. Without a record the page goes back to offering the
# update it just watched fail, as if nothing had been attempted.
fail() {
    warn "$1"
    record_result failed "$TARGET_LABEL" 1
    exit 1
}

# Whether a person is watching: a prompt needs a terminal, and a run started by the shell
# has none, so what a prompt would ask has to be decided instead of asked.
INTERACTIVE=0
if (exec </dev/tty >/dev/tty) 2>/dev/null; then
    INTERACTIVE=1
fi

ask_yes_no() {
    local prompt="${1:-}" answer=""
    [[ "${CAELESTIA_ASSUME_NO:-0}" == "1" ]] && return 1
    (exec < /dev/tty > /dev/tty) 2>/dev/null || return 1
    printf '%s' "$prompt" > /dev/tty 2>/dev/null || return 1
    read -r answer < /dev/tty 2>/dev/null || return 1
    [[ "$answer" =~ ^[Yy]([Ee][Ss])?$ ]]
}

log_out_now() {
    if [[ -n "${CAELESTIA_LOGOUT_CMD:-}" ]]; then
        eval "$CAELESTIA_LOGOUT_CMD"
    elif command -v qdbus6 >/dev/null 2>&1; then
        qdbus6 org.kde.Shutdown /Shutdown org.kde.Shutdown.logout
    elif command -v qdbus >/dev/null 2>&1; then
        qdbus org.kde.Shutdown /Shutdown org.kde.Shutdown.logout
    else
        return 1
    fi
}

# Whether the update touched shell/, which a restart cannot put under the plugin the
# running process already loaded. Unknown or uncomparable revisions count as changed:
# a logout nobody needed costs less than a shell running new QML on an old plugin.
shell_changed() {
    local previous="$1" new="$2" changed
    [[ -n "$previous" && -n "$new" ]] || return 0
    [[ "$previous" != "$new" ]] || return 1
    if [[ "$previous" =~ ^[0-9a-fA-F]{7,40}$ && "$new" =~ ^[0-9a-fA-F]{7,40}$ ]] \
        && changed="$(git -C "$BUNDLE_DIR" diff --name-only "$previous" "$new" 2>/dev/null)"; then
        grep -q '^shell/' <<< "$changed"
        return
    fi
    return 0
}

wait_for_shell_start() {
    local scheme="$1" since="$2" timeout="$3" waited=0

    while :; do
        if [[ -f "$scheme" ]]; then
            (( $(stat -c %Y -- "$scheme" 2>/dev/null || echo 0) > since )) && return 0
        fi
        shell_running && return 0
        (( waited >= timeout )) && return 1
        sleep 1
        waited=$((waited + 1))
    done
}

shell_running() {
    pgrep -f -- "caelestia/shell.qml" >/dev/null 2>&1
}

caelestia_env_args() {
    local file="$HOME/.config/environment.d/caelestia.conf" line

    [[ -f "$file" ]] || return 0
    while IFS= read -r line; do
        [[ "$line" =~ ^([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || continue
        printf -- '--setenv=%s=%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    done < "$file"
}

# Prevent concurrent update runs from racing on git/CMake/config writes.
caelestia_runtime_dir || die "Could not secure the runtime directory for the update lock."
if command -v flock >/dev/null 2>&1; then
    if ! { exec 9>"$CAELESTIA_RUNTIME_DIR/update.lock"; }; then
        die "Could not open the update lock in $CAELESTIA_RUNTIME_DIR."
    fi
    flock -n 9 || { echo "Another Caelestia update is already running."; exit 1; }
else
    warn "flock is missing (util-linux); two updates started at once cannot be told apart."
fi

section "Step 1 - Source Code Update"

info "Checking dependencies..."
for cmd in git cmake make; do
    if ! command -v "$cmd" &> /dev/null; then
        die "Required command '$cmd' is missing. Please install it first."
    fi
done

if [ -d "$BUNDLE_DIR/.git" ]; then
    info "Fetching remote branches..."
    git -C "$BUNDLE_DIR" fetch origin || warn "Failed to fetch from origin. Network issue?"

    if [ -n "${1:-}" ]; then
        BRANCH="$1"
        if [[ "$BRANCH" != "main" && "$BRANCH" != "dev" ]]; then
            warn "Branch '$BRANCH' is not allowed. Falling back to main."
            BRANCH="main"
        fi
        info "Using provided branch: $BRANCH"
    else
        if [ -t 1 ]; then
            BRANCHES="main dev"
            echo
            info "Available remote branches (default: main):"
            BRANCH=""
            select BRANCH in $BRANCHES; do
                if [ -z "$REPLY" ]; then
                    BRANCH="main"
                    info "Defaulted to branch: $BRANCH"
                    break
                elif [ -n "$BRANCH" ]; then
                    info "Selected branch: $BRANCH"
                    break
                else
                    warn "Invalid selection. Please enter a valid number or press Enter for main."
                fi
            done
            if [ -z "$BRANCH" ]; then
                BRANCH="main"
                info "Defaulted to branch: $BRANCH"
            fi
        else
            BRANCH=$(git -C "$BUNDLE_DIR" rev-parse --abbrev-ref HEAD)
            if [ -z "$BRANCH" ] || [ "$BRANCH" == "HEAD" ]; then
                BRANCH="main"
            fi
            info "Auto-detected branch: $BRANCH (GUI Mode)"
        fi
    fi

    if [[ "$BRANCH" != "main" && "$BRANCH" != "dev" ]]; then
        warn "Branch '$BRANCH' is not allowed. Falling back to main."
        BRANCH="main"
    else
        # git ls-remote reports 2 when no ref matched and something else when the query
        # itself failed. Only a branch that is gone may move the user to main: treating an
        # unreachable remote the same way silently changed a dev checkout's update channel.
        BRANCH_STATUS=0
        git -C "$BUNDLE_DIR" ls-remote --exit-code --heads origin "$BRANCH" >/dev/null 2>&1 \
            || BRANCH_STATUS=$?
        if [ "$BRANCH_STATUS" -eq 2 ]; then
            warn "Remote branch '$BRANCH' not found. Falling back to main."
            BRANCH="main"
        elif [ "$BRANCH_STATUS" -ne 0 ]; then
            die "Could not reach origin to verify branch '$BRANCH'. Nothing was changed; try again once the network is back."
        fi
    fi
    TARGET_LABEL="$BRANCH"

    STASHED=0
    if ! git -C "$BUNDLE_DIR" diff-index --quiet HEAD --; then
        warn "You have uncommitted changes in the repository."
        info "Stashing your local changes..."
        git -C "$BUNDLE_DIR" stash -m "Auto-stash before Caelestia update" || die "Failed to stash changes."
        STASHED=1
        # Said now, not after the pull: an update that fails part-way exits before the
        # closing summary, and the user still needs to know where their changes went.
        warn "Your local uncommitted changes are in the git stash; recover them with 'git stash pop'."
    fi

    PRE_PULL_REV="$(git -C "$BUNDLE_DIR" rev-parse HEAD 2>/dev/null || true)"

    info "Checking out $BRANCH..."
    git -C "$BUNDLE_DIR" checkout "$BRANCH" || die "Failed to checkout $BRANCH"

    info "Pulling latest changes for $BRANCH..."
    git -C "$BUNDLE_DIR" pull --ff-only origin "$BRANCH" || \
        die "Failed to update from origin/$BRANCH. If this checkout has its own commits, rebase it onto origin/$BRANCH and run the update again."

    if [[ -f "$BUNDLE_DIR/.gitmodules" ]]; then
        info "Syncing submodules..."
        prune_removed_submodules "$BUNDLE_DIR"
        git -C "$BUNDLE_DIR" submodule sync --recursive >/dev/null 2>&1 || true
        git -C "$BUNDLE_DIR" submodule update --init --recursive || \
            die "Failed to initialize submodules"
    fi

    # The rest of this run is the previous revision's copy of this script and its
    # libraries. When the update changed it, the new copy is what should finish the job.
    if [ "${CAELESTIA_UPDATE_REEXECED:-0}" != "1" ] && [ -n "$PRE_PULL_REV" ]; then
        REVISED="$(git -C "$BUNDLE_DIR" diff --name-only "$PRE_PULL_REV" HEAD -- update.sh 2>/dev/null || true)"
        if [ -n "$REVISED" ] && [ -f "$BUNDLE_DIR/update.sh" ]; then
            info "update.sh changed in this update; restarting it with the new copy."
            export CAELESTIA_UPDATE_REEXECED=1
            exec bash "$BUNDLE_DIR/update.sh" "$BRANCH"
        fi
    fi

    if [ "$STASHED" -eq 1 ]; then
        echo
        warn "Your local uncommitted changes stay in the git stash until you run 'git stash pop'."
    fi
else
    warn "Not a git repository. Skipping source code update."
fi

section "Step 2 - Core Updates"

if [ ! -f "$BUNDLE_DIR/scripts/03-deploy-configs.sh" ] || [ ! -f "$BUNDLE_DIR/scripts/08-build-shell.sh" ]; then
    die "Critical internal scripts are missing from $BUNDLE_DIR/scripts/"
fi

if [ -f "$HOME/.config/caelestia-kde/install.env" ]; then
    set -a
    # shellcheck disable=SC1091
    . "$HOME/.config/caelestia-kde/install.env"
    set +a
fi

trap 'caelestia_stop_sudo_keepalive' EXIT

PREV_REV="$(cat "$CONFIG_DIR/.current_commit" 2>/dev/null || true)"

bash "$BUNDLE_DIR/scripts/03-deploy-configs.sh" || fail "Config deployment failed."

info "Building the Caelestia shell UI..."
bash "$BUNDLE_DIR/scripts/08-build-shell.sh" || fail "Shell build failed."

info "Re-applying system tweaks..."
bash "$BUNDLE_DIR/scripts/09-system-tweaks.sh" || warn "System tweaks step reported errors (non-fatal)."

caelestia_stop_sudo_keepalive

NEW_REV="$(cat "$CONFIG_DIR/.current_commit" 2>/dev/null || true)"

FROM_LABEL="$(update_state_build_label "${BRANCH:-main}" "${PREV_REV:-}" "$FROM_LABEL")"
TARGET_LABEL="$(update_state_build_label "${BRANCH:-main}" "${NEW_REV:-}" "$TARGET_LABEL")"

if command -v caelestia >/dev/null 2>&1; then
    CAELESTIA_BIN=$(command -v caelestia)
elif [[ -x "$HOME/.local/bin/caelestia" ]]; then
    CAELESTIA_BIN="$HOME/.local/bin/caelestia"
elif [[ -x "/usr/local/bin/caelestia" ]]; then
    CAELESTIA_BIN="/usr/local/bin/caelestia"
elif [[ -x "/usr/bin/caelestia" ]]; then
    CAELESTIA_BIN="/usr/bin/caelestia"
else
    CAELESTIA_BIN="caelestia"
fi

SHELL_IPC=""
if [[ -x "$HOME/.local/bin/caelestia-shell-ipc" ]]; then
    SHELL_IPC="$HOME/.local/bin/caelestia-shell-ipc"
fi

section "Update Completed Successfully"
echo
info "The core shell and bridge scripts have been updated."
info "System tweaks were re-applied; a choice you have made since the install was left alone."

# The same decision caelestia-update makes: a rebuilt shell cannot be swapped under the
# running process, so only a logout loads it. A restart is enough for everything else.
if shell_changed "$PREV_REV" "$NEW_REV"; then
    echo
    if ask_yes_no "The shell itself was rebuilt. Restarting it is not enough, so log out to load it. Log out now? [y/N] "; then
        info "Logging out..."
        if log_out_now; then
            record_result ok "$TARGET_LABEL" 0 0
            exit 0
        fi
        warn "Could not log out automatically; log out manually to load the new shell."
    else
        info "Log out when convenient to load the new shell."
    fi
    record_result ok "$TARGET_LABEL" 0 1
    echo
    echo "Check logs by running: $CAELESTIA_BIN shell -l"
    exit 0
fi

echo
if [ "$INTERACTIVE" -ne 0 ] && ! ask_yes_no "Restart the Caelestia shell to load the update? [y/N] "; then
    info "The update will apply the next time the shell starts."
    record_result ok "$TARGET_LABEL" 0 0
    exit 0
fi

echo "Restarting bridge and shell to apply changes..."

if "$CAELESTIA_BIN" shell -k 2>/dev/null; then
    :
elif [[ -n "$SHELL_IPC" ]] && "$SHELL_IPC" quit 2>/dev/null; then
    :
else
    pkill -f "quickshell.*caelestia/shell.qml" 2>/dev/null || true
fi

SCHEME_FILE="$STATE_DIR/scheme.json"
SCHEME_BEFORE="$(stat -c %Y -- "$SCHEME_FILE" 2>/dev/null || echo 0)"

QUICKSHELL_PATH="$(command -v quickshell 2>/dev/null || command -v qs 2>/dev/null || echo quickshell)"
RESTART_SCRIPT="$BUNDLE_DIR/shell/scripts/restart_shell.sh"

# The starts below do not go through the autostart wrapper, so they do not get the mode
# the health record chose. Safe mode is the one mode that must still apply.
SAFE_MODE_FLAG="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/safe-mode"
SAFE_MODE=0
if [[ -e "$SAFE_MODE_FLAG" ]]; then
    SAFE_MODE=1
fi
CRASHREPORT_URL="https://github.com/caelestia-kde/caelestia/issues/new?template=crash.yml"

if [[ -x "$RESTART_SCRIPT" ]] && bash "$RESTART_SCRIPT" 2>/dev/null; then
    :
elif [[ -n "$SHELL_IPC" ]]; then
    "$SHELL_IPC" start 2>/dev/null &
elif command -v systemd-run >/dev/null 2>&1; then
    mapfile -t SESSION_ENV < <(caelestia_env_args)
    SAFE_MODE_SETENV=()
    if [[ "$SAFE_MODE" == 1 ]]; then
        SAFE_MODE_SETENV=(--setenv=CAELESTIA_SAFE_MODE=1)
    fi
    systemd-run --user --quiet --collect --unit=caelestia-shell-update \
        --description="Caelestia Shell" \
        "${SESSION_ENV[@]}" \
        --setenv=QS_NO_RELOAD_POPUP=1 \
        --setenv=QS_DROP_EXPENSIVE_FONTS=1 \
        --setenv=QS_CRASHREPORT_URL="$CRASHREPORT_URL" \
        --setenv=QSG_RENDER_LOOP=threaded \
        --setenv=QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000 \
        --setenv=DISABLE_MANGOHUD=1 \
        "${SAFE_MODE_SETENV[@]}" \
        -- "$QUICKSHELL_PATH" -n -p "$HOME/.config/quickshell/caelestia/shell.qml" &
else
    if [[ -f "$HOME/.config/environment.d/caelestia.conf" ]]; then
        set -a
        # shellcheck disable=SC1091
        . "$HOME/.config/environment.d/caelestia.conf"
        set +a
    fi
    export QML2_IMPORT_PATH="${QML2_IMPORT_PATH:-$HOME/.local/lib/qt6/qml:$HOME/.config/quickshell/caelestia}"
    export CAELESTIA_LIB_DIR="${CAELESTIA_LIB_DIR:-$HOME/.local/lib/caelestia}"
    export QS_NO_RELOAD_POPUP=1
    export QS_DROP_EXPENSIVE_FONTS=1
    export QS_CRASHREPORT_URL="$CRASHREPORT_URL"
    export QSG_RENDER_LOOP=threaded
    export QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
    export DISABLE_MANGOHUD=1
    if [[ "$SAFE_MODE" == 1 ]]; then
        export CAELESTIA_SAFE_MODE=1
    fi
    stdbuf -oL -eL "$QUICKSHELL_PATH" -n -p "$HOME/.config/quickshell/caelestia/shell.qml" >/dev/null 2>&1 &
fi

if wait_for_shell_start "$SCHEME_FILE" "$SCHEME_BEFORE" 15; then
    echo "Shell restarted successfully!"
else
    warn "The restarted shell has not written $SCHEME_FILE and no Caelestia shell process is running."
    echo "If the shell doesn't start, restart it with the same wrapper the shell uses:"
    echo "  bash \"\$HOME/.config/quickshell/caelestia/scripts/restart_shell.sh\""
    echo "Check logs by running: $CAELESTIA_BIN shell -l"
fi

record_result ok "$TARGET_LABEL" 0 0
