#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/install-kind.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/log.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/privileges.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/install-fs.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/packages.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/download.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/pinned-source.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/kwin-effect.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/toolchain.sh"
source "$(dirname "${BASH_SOURCE[0]}")/lib/update-state.sh"

export BUNDLE_DIR="${BUNDLE_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SOURCE_DIR="${CAELESTIA_SOURCE_DIR:-$BUNDLE_DIR}"
SHELL_DIR="$BUNDLE_DIR/shell"

write_shell_environment() {
    local env_d="$HOME/.config/environment.d"
    local plasma_env_d="$HOME/.config/plasma-workspace/env"
    local rc

    info "Writing the shell environment to $env_d/caelestia.conf"
    mkdir -p "$env_d"
    cat > "$env_d/caelestia.conf" << EOF
QML2_IMPORT_PATH=$(install_qml_import_path)
CAELESTIA_LIB_DIR=$(install_lib_dir)
CAELESTIA_BIN_DIR=$(install_bin_dir)
CAELESTIA_SHELL_CONFIG=$(install_shell_config)
EOF
    ok "Shell environment written."

    info "Writing the Plasma session environment to $plasma_env_d/caelestia.sh"
    mkdir -p "$plasma_env_d"
    cat > "$plasma_env_d/caelestia.sh" << EOF
#!/bin/sh
export PATH="$(install_bin_dir)\${PATH:+:\$PATH}"
export QML2_IMPORT_PATH="$(install_qml_import_path)\${QML2_IMPORT_PATH:+:\$QML2_IMPORT_PATH}"
export CAELESTIA_LIB_DIR="$(install_lib_dir)"
export CAELESTIA_BIN_DIR="$(install_bin_dir)"
export CAELESTIA_SHELL_CONFIG="$(install_shell_config)"
EOF
    chmod +x "$plasma_env_d/caelestia.sh"
    ok "Plasma session environment written."

    for rc in "$HOME/.bashrc" "$HOME/.config/fish/config.fish" "$HOME/.zshrc"; do
        [[ -f "$rc" ]] || continue
        if grep -q 'CAELESTIA_LIB_DIR\|QML2_IMPORT_PATH.*caelestia' "$rc"; then
            sed -i '/CAELESTIA_LIB_DIR/d; /QML2_IMPORT_PATH.*caelestia/d' "$rc"
            info "Removed the Caelestia environment lines from ${rc##*/}"
        fi
    done
}

packaged_shell_setup() {
    write_shell_environment

    skip "Nothing to build: the shell tree is the package's."
}

if install_is_packaged; then
    packaged_shell_setup
    exit 0
fi


if command -v ninja >/dev/null 2>&1; then
    CMAKE_GENERATOR="Ninja"
else
    warn "ninja not found; falling back to Unix Makefiles (builds will be slower)."
    CMAKE_GENERATOR="Unix Makefiles"
fi

caelestia_toolchain_stamp() {
    local cmake_ver qt_ver cava protobuf openssl
    cmake_ver="$(cmake --version | head -n1 | grep -oE '[0-9]+\.[0-9]+' | head -n1)"
    qt_ver="$(pkg-config --modversion Qt6Core 2>/dev/null | grep -oE '^[0-9]+\.[0-9]+' || true)"
    cava="$(cava_state)"
    protobuf="$(pkg-config --modversion protobuf 2>/dev/null || true)"
    openssl="$(pkg-config --modversion openssl 2>/dev/null || true)"
    printf 'bundle:%s cmake:%s qt6core:%s gen:%s cava:%s protobuf:%s openssl:%s\n' \
        "$BUNDLE_DIR" "$cmake_ver" "$qt_ver" "$CMAKE_GENERATOR" "$cava" "$protobuf" "$openssl"
}

caelestia_normalise_stamp() {
    sed -E -e 's/cmake version //' -e 's/([0-9]+\.[0-9]+)\.[0-9]+/\1/g'
}

prepare_build_dir() {
    local dir="$1"
    if [[ -f "$dir/CMakeCache.txt" && -f "$dir/.caelestia_toolchain_stamp" ]] \
        && [[ "$(caelestia_normalise_stamp < "$dir/.caelestia_toolchain_stamp")" \
            == "$(caelestia_toolchain_stamp | caelestia_normalise_stamp)" ]]; then
        return 0
    fi
    rm -rf "$dir"
    mkdir -p "$dir"
    caelestia_toolchain_stamp > "$dir/.caelestia_toolchain_stamp"
}

show_build_errors() {
    local log="$1"
    grep -E 'error:|FAILED:|ninja: build stopped|CMake Error|make(\[[0-9]+\])?: \*\*\*|undefined reference|ld: ' "$log" || true
    echo "----- last 20 lines of $log -----"
    tail -n 20 "$log"
}

BUILD_JOBS="${CAELESTIA_BUILD_JOBS:-}"
if [[ -z "$BUILD_JOBS" ]]; then
    BUILD_JOBS=$(( $(nproc 2>/dev/null || echo 2) - 1 ))
    if [[ $BUILD_JOBS -lt 1 ]]; then
        BUILD_JOBS=1
    fi
fi

BUILD_LOAD="$(nproc 2>/dev/null || echo 2)"

caelestia_build() {
    if command -v nice >/dev/null 2>&1; then
        nice -n 10 "$@"
    else
        "$@"
    fi
}

cleanup_legacy_lockscreen() {
    if command -v kpackagetool6 >/dev/null 2>&1; then
        kpackagetool6 -t Plasma/Wallpaper -r net.dosowisko.PlasmaApplicationWallpaper >/dev/null 2>&1 || true
    fi
    rm -rf "$HOME/.local/share/plasma/wallpapers/net.dosowisko.PlasmaApplicationWallpaper" 2>/dev/null || true
    rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/wallpaper-plugin-installed" 2>/dev/null || true

    if command -v kwriteconfig6 >/dev/null 2>&1; then
        kwriteconfig6 --file kscreenlockerrc --group Greeter --key WallpaperPlugin "org.kde.image" 2>/dev/null || true
        kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group net.dosowisko.PlasmaApplicationWallpaper --group General --key command --delete 2>/dev/null || true
        kwriteconfig6 --file kscreenlockerrc --group Greeter --group Wallpaper --group net.dosowisko.PlasmaApplicationWallpaper --group General --key fps --delete 2>/dev/null || true
        kwriteconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key alwaysShowClock --delete 2>/dev/null || true
        kwriteconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key showMediaControls --delete 2>/dev/null || true
        kwriteconfig6 --file kscreenlockerrc --group "Greeter" --key "Theme" --delete 2>/dev/null || true
    fi
}

cleanup_legacy_fonts() {
    local -a roots=(
        "$(dirname -- "$(install_shell_config)")/assets/fonts"
        "${XDG_DATA_HOME:-$HOME/.local/share}/caelestia/assets/fonts"
    )
    local -a removed
    local root entry

    for root in "${roots[@]}"; do
        [[ -d "$root" ]] || continue

        removed=()
        for entry in SF-Pro SF-Mono google-sans-flex; do
            if [[ -e "$root/$entry" ]]; then
                rm -rf "${root:?}/$entry"
                removed+=("$entry")
            fi
        done

        if [[ "$(head -n 1 "$root/README.md" 2>/dev/null || true)" == "# Fonts" ]]; then
            rm -f "$root/README.md"
        fi

        rmdir "$root" 2>/dev/null || true

        if [[ ${#removed[@]} -gt 0 ]]; then
            ok "Reclaimed the fonts an older install left in $root (${removed[*]}); the shell no longer loads them."
        fi
    done
}

SHELL_PRUNE_KEEP=(
    shell.json
    .current_commit
    .current_version
    .update_branch
    .checkout
    assets/fonts
    assets/icons/yet-another-monochrome-icon-set
)

prune_deployed_shell() {
    local listing="$1" prefix="$2"
    local root pruned
    local -a removed=()

    root="$(dirname -- "$(install_shell_config)")"

    pruned="$(prune_install_root "$root" "$listing" "$prefix" "${SHELL_PRUNE_KEEP[@]}")" \
        || warn "Could not remove everything an older revision left in $root."

    [[ -n "$pruned" ]] || return 0
    mapfile -t removed <<< "$pruned"

    ok "Removed ${#removed[@]} path(s) the new revision no longer ships."
    printf '     %s\n' "${removed[@]:0:5}"
    if [[ ${#removed[@]} -gt 5 ]]; then
        printf '     ... and %s more\n' "$(( ${#removed[@]} - 5 ))"
    fi
}

install_lockscreen_greeter() {
    local src="$BUNDLE_DIR/src/kde/shells/caelestia.desktop"
    local dest="$HOME/.local/share/plasma/shells/caelestia.desktop"

    if [[ ! -d "$src" ]]; then
        warn "Caelestia lock screen greeter source not found: $src"
        return 1
    fi

    info "Installing Caelestia lock screen greeter."
    if ! atomic_replace_tree "$src" "$dest" metadata.json; then
        warn "Failed to install Caelestia lock screen greeter to $dest"
        return 1
    fi

    ok "Caelestia lock screen greeter installed."
}

configure_lockscreen_greeter() {
    if ! command -v kwriteconfig6 >/dev/null 2>&1; then
        warn "KDE config tools (kwriteconfig6) not found. Skipping KDE Lock Screen configuration."
        return 1
    fi

    local shell_pkg="$HOME/.local/share/plasma/shells/caelestia.desktop"
    if [[ ! -d "$shell_pkg" || ! -f "$shell_pkg/metadata.json" ]]; then
        warn "Caelestia lock screen shell package not found at $shell_pkg. Skipping lock screen configuration to prevent session lockout."
        return 1
    fi

    if kwriteconfig6 --file plasmashellrc --group "Shell" --key "ShellPackage" "caelestia.desktop" 2>/dev/null; then
        ok "KDE Lock Screen configured to use Caelestia greeter."
    else
        warn "Failed to apply KDE Lock Screen configuration."
        return 1
    fi

    if command -v howdy >/dev/null 2>&1 || command -v visage >/dev/null 2>&1; then
        kwriteconfig6 --file kscreenlockerrc --group "Authenticators" --key "Face" "true" 2>/dev/null || true
    fi
}

sparsify_checkout_paths() {
    local rule path sparse_file

    for rule in "$@"; do
        path="${rule%/}"
        [[ -e "$BUNDLE_DIR/$path" ]] && continue

        (
            cd "$BUNDLE_DIR" || exit 0
            sparse_file="$(git rev-parse --git-path info/sparse-checkout 2>/dev/null || true)"
            [[ -n "$sparse_file" && -f "$sparse_file" ]] || exit 0

            grep -q "^$rule" "$sparse_file" 2>/dev/null || echo "$rule" >> "$sparse_file"
            git read-tree -mu HEAD 2>/dev/null ||
                git checkout HEAD -- "$path" 2>/dev/null || true
        )
    done
    return 0
}

CCACHE_DIR="${CCACHE_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/ccache}"
export CCACHE_DIR
mkdir -p "$CCACHE_DIR"
if command -v ccache >/dev/null 2>&1; then
    ccache --max-size 8G >/dev/null 2>&1 || true
    export CCACHE_SLOPPINESS="${CCACHE_SLOPPINESS:-pch_defines,time_macros}"
    export CCACHE_COMPILERCHECK="${CCACHE_COMPILERCHECK:-content}"
    export CCACHE_BASEDIR="${CCACHE_BASEDIR:-$BUNDLE_DIR}"
fi


if [[ "${CAELESTIA_SETUP_RUNNING:-0}" == "0" ]]; then
    info "Running standalone update mode... ensuring prerequisites."

    if [[ -f "$BUNDLE_DIR/scripts/02a-submodules.sh" ]]; then
        bash "$BUNDLE_DIR/scripts/02a-submodules.sh" || die "Failed to initialize submodules"
    fi

    sparsify_checkout_paths installer/ assets/ uninstall.sh

    if [[ -f "$BUNDLE_DIR/scripts/02-all-packages.sh" && -d "$BUNDLE_DIR/installer" ]]; then
        info "Checking core, shell, theme, and utility dependencies..."
        caelestia_run_trusted_script "$BUNDLE_DIR/scripts/02-all-packages.sh" || warn "02-all-packages.sh reported warnings"
    else
        warn "Skipping the dependency check: scripts/02-all-packages.sh or installer/ is missing."
    fi

    info "Deleting yet-another-monochrome-icon-set for lag free update..."
    if [ -z "${SHELL_DIR-}" ]; then
        warn "SHELL_DIR is not set. Aborting deletion to prevent system damage."
        return 1 2>/dev/null || exit 1
    fi
    TARGET_DIR="$SHELL_DIR/assets/icons/yet-another-monochrome-icon-set"
    if [ -d "$TARGET_DIR" ]; then
        if ! rm -rf "$TARGET_DIR"; then
            warn "Failed to delete yet-another-monochrome-icon-set."
            return 1 2>/dev/null || exit 1
        fi
    fi

    info "Installing Caelestia Services..."
    if [[ -f "$BUNDLE_DIR/scripts/06-services.sh" ]]; then
        caelestia_run_trusted_script "$BUNDLE_DIR/scripts/06-services.sh" || warn "06-services.sh failed"
    fi

    info "Updating autostart environment variables"
    if [[ -f "$BUNDLE_DIR/scripts/10-autostart.sh" ]]; then
        bash "$BUNDLE_DIR/scripts/10-autostart.sh" || warn "10-autostart.sh failed"
    fi
fi

info "Building the Caelestia shell..."

if [ ! -d "$SHELL_DIR" ]; then
    err "Shell directory not found at $SHELL_DIR!"
    exit 1
fi

if command -v python3 >/dev/null 2>&1 && [[ -f "$BUNDLE_DIR/.github/scripts/check_qml_deployment.py" ]]; then
    python3 "$BUNDLE_DIR/.github/scripts/check_qml_deployment.py" --source-root "$SHELL_DIR" || {
        err "QML source compatibility validation failed."
        exit 1
    }
fi

cd "$SHELL_DIR" || exit 1

shell_qt_abi() {
    pkg-config --modversion Qt6Core 2>/dev/null | grep -oE '^[0-9]+\.[0-9]+' || true
}

shell_release_tag() {
    local source_dir="${CAELESTIA_SOURCE_DIR:-$BUNDLE_DIR}"
    sed -nE 's/^[[:space:]]*VERSION=//p' "$source_dir/.github/version.env" 2>/dev/null | tr -d '[:space:]'
}

checkout_may_use_prebuilt() {
    local head revision source_dir="${CAELESTIA_SOURCE_DIR:-$BUNDLE_DIR}"
    revision="$(shell_release_tag)"
    [[ -n "$revision" ]] || return 1

    head="$(git -C "$source_dir" rev-parse HEAD 2>/dev/null || true)"
    [[ -n "$head" ]] || return 1

    if [[ "$(git -C "$source_dir" describe --tags --exact-match "$head" 2>/dev/null || true)" == "$revision" ]]; then
        return 0
    fi

    [[ "$(git -C "$source_dir" branch --show-current 2>/dev/null || true)" == "main" ]] || return 1
    [[ "$head" == "$(git -C "$source_dir" rev-parse --verify --quiet refs/remotes/origin/main 2>/dev/null || true)" ]]
}

prebuilt_modules_resolve() {
    local root="$1" module unresolved result missing=0
    command -v ldd >/dev/null 2>&1 || return 0
    while IFS= read -r -d '' module; do
        result="$(ldd "$module" 2>/dev/null || true)"
        unresolved="$(printf '%s\n' "$result" | grep -E '=>[[:space:]]+not found' || true)"
        [[ -n "$unresolved" ]] || continue
        missing=1
        printf '  %s\n%s\n' "${module#"$root"/}" "$unresolved" >&2
    done < <(find "$root" -type f -name 'libcaelestia-*.so*' -print0 2>/dev/null)
    (( missing == 0 ))
}

try_download_prebuilt_shell() {
    local arch qt_abi tag tmp_archive url asset candidate listing staging
    arch="$(uname -m)"
    [[ "$arch" == "x86_64" ]] || return 1
    [[ -f /etc/arch-release ]] || return 1
    qt_abi="$(shell_qt_abi)"
    tag="$(shell_release_tag)"
    [[ -n "$qt_abi" && -n "$tag" ]] || return 1

    tmp_archive="$(mktemp --suffix=.tar.gz)"
    url=""
    info "Downloading prebuilt shell artifacts (${tag}, Qt ${qt_abi})..."
    for asset in "caelestia-kde-${arch}-qt${qt_abi}.tar.gz" "caelestia-shell-${arch}-qt${qt_abi}.tar.gz"; do
        candidate="https://github.com/caelestia-kde/caelestia/releases/download/${tag}/${asset}"
        if fetch_asset "$candidate" "$tmp_archive" --progress-bar; then
            url="$candidate"
            break
        fi
        rm -f "$tmp_archive"
    done
    if [[ -z "$url" ]]; then
        warn "No prebuilt shell artifacts published for ${tag} (Qt ${qt_abi}) - falling back to a local build."
        return 1
    fi

    if ! fetch_verified_asset "$url" "$tmp_archive" "" install downloaded; then
        warn "Refusing to use prebuilt shell artifacts for $url - falling back to a local build."
        rm -f "$tmp_archive"
        return 1
    fi
    ok "Prebuilt shell artifacts match the published checksum."

    if ! archive_entries_are_safe "$tmp_archive"; then
        warn "Refusing to extract $url: the archive has setuid, setgid or escaping entries."
        rm -f "$tmp_archive"
        return 1
    fi

    info "Extracting prebuilt shell artifacts..."
    mkdir -p "$HOME/.local" "$HOME/.config"
    listing="$(mktemp)" || {
        rm -f "$tmp_archive"
        return 1
    }
    if ! tar -tzf "$tmp_archive" > "$listing" \
        || ! grep -q '^bin/' "$listing" \
        || ! grep -q '^lib/caelestia/' "$listing"; then
        warn "Prebuilt shell artifact has no CMake-owned CLI/data tree - falling back to a local build."
        rm -f "$listing" "$tmp_archive"
        return 1
    fi

    staging="$(mktemp -d)" || {
        rm -f "$listing" "$tmp_archive"
        return 1
    }
    if ! tar -C "$staging" -xzf "$tmp_archive" lib; then
        warn "Failed to unpack the prebuilt shell archive for a dependency check."
        rm -rf "$staging"
        rm -f "$listing" "$tmp_archive"
        return 1
    fi
    if ! prebuilt_modules_resolve "$staging/lib"; then
        warn "Prebuilt shell artifacts need shared libraries this system does not provide - falling back to a local build."
        rm -rf "$staging"
        rm -f "$listing" "$tmp_archive"
        return 1
    fi
    rm -rf "$staging"

    if ! tar -C "$HOME/.local" -xzf "$tmp_archive" lib bin \
        || ! tar -C "$HOME/.config" -xzf "$tmp_archive" quickshell; then
        warn "Failed to extract the prebuilt shell archive"
        rm -f "$listing" "$tmp_archive"
        return 1
    fi
    rm -f "$tmp_archive"

    prune_deployed_shell "$listing" "quickshell/caelestia"
    rm -f "$listing"
    return 0
}

backup_shell_config() {
    local src="$HOME/.config/quickshell/caelestia"
    local root="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/backups"

    if [[ ! -d "$src" ]]; then
        return 0
    fi

    local dest
    if ! dest="$(snapshot_dir "$src" "$root" "quickshell-caelestia" 3)"; then
        err "Could not back up shell configuration into: $root"
        return 1
    fi

    info "Backed up shell configuration to $dest"
    return 0
}

backup_shell_config || exit 1

# Force local build on this fork so local C++ modules and QML patches are preserved
export CAELESTIA_FORCE_BUILD_SHELL="${CAELESTIA_FORCE_BUILD_SHELL:-1}"

SHELL_PREBUILT=0
if [[ -z "${CAELESTIA_FORCE_BUILD_SHELL:-}" ]] \
    && checkout_may_use_prebuilt \
    && command -v curl >/dev/null 2>&1; then
    if try_download_prebuilt_shell; then
        SHELL_PREBUILT=1
        ok "Using prebuilt shell artifacts from the release."
    fi
fi


if [[ "$SHELL_PREBUILT" -eq 1 ]]; then
    info "Skipping local shell build; prebuilt artifacts installed."
else
    if ! linguist_tools_available; then
        info "Installing Qt Linguist tools for UI translations..."
        install_linguist_tools "$BASE_DISTRO" || warn "Linguist tools install failed; the shell will stay in English."
    fi

    info "Configuring CMake..."
    prepare_build_dir build
    cmake -G "$CMAKE_GENERATOR" -B build -DCMAKE_BUILD_TYPE=Release -DCAELESTIA_CACHE_DEPS=ON -DCAELESTIA_FAST_LINKER=ON -DCAELESTIA_OFFLINE="${CAELESTIA_OFFLINE:-OFF}" -DCMAKE_INSTALL_PREFIX="$HOME/.local" -DINSTALL_BINDIR="bin" -DINSTALL_DATADIR="lib/caelestia" -DINSTALL_QSCONFDIR="$HOME/.config/quickshell/caelestia" -DINSTALL_LIBDIR="lib/caelestia" -DINSTALL_QMLDIR="lib/qt6/qml" || {
        err "CMake configuration failed."
        exit 1
    }

    info "Building with $BUILD_JOBS parallel jobs..."
    BUILD_LOG="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/shell-build.log"
    mkdir -p "$(dirname "$BUILD_LOG")"
    set +e
    caelestia_build cmake --build build -j"$BUILD_JOBS" -- -l "$BUILD_LOAD" 2>&1 | tee "$BUILD_LOG" | grep -vE --line-buffered 'warning:|note:'
    _build_rc=${PIPESTATUS[0]}
    set -e
    if [[ $_build_rc -ne 0 ]]; then
        err "Build failed. Full log: $BUILD_LOG"
        show_build_errors "$BUILD_LOG"
        exit 1
    fi

    info "Installing to user local dir..."
    if ! cmake --install build 2>&1 | tee -a "$BUILD_LOG"; then
        err "Installation failed. Full log: $BUILD_LOG"
        exit 1
    fi

    prune_deployed_shell build/install_manifest.txt "$(dirname -- "$(install_shell_config)")"
fi

WS_STAMP="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/workspace-tracker.installed"

ws_built_effect() {
    kwin_effect_built_file kwin-effects/workspace-tracker/build kwin_workspace_tracker.so
}

ws_signature() {
    kwin_effect_signature "" "$1" "$2"
}

ws_installed_path() {
    kwin_effect_installed_file "$(basename "$1")"
}

ws_leave_effect_off() {
    ws_installed_path kwin_workspace_tracker.so >/dev/null 2>&1 && return 0

    rm -f "$WS_STAMP"
    if command -v kwriteconfig6 >/dev/null 2>&1; then
        kwriteconfig6 --file kwinrc --group Plugins --key kwin_workspace_trackerEnabled false
    fi
    qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
    info "Workspace tracking is off until the effect can be installed."
}

info "Building and installing workspace-tracker KWin Effect..."
WS_INSTALLED=0
WS_RECONFIGURE=1
if kwin_effect_build_and_install \
    kwin-effects/workspace-tracker/build \
    kwin-effects/workspace-tracker \
    kwin_workspace_tracker.so \
    "$WS_STAMP" "" workspace-tracker; then
    WS_INSTALLED=1
    WS_RECONFIGURE="$KWIN_EFFECT_RECONFIGURE"
else
    ws_leave_effect_off
fi

if [[ $WS_INSTALLED -eq 1 ]]; then
    if command -v kwriteconfig6 >/dev/null 2>&1; then
        kwriteconfig6 --file kwinrc --group Plugins --key kwin_workspace_trackerEnabled true
    fi
    if [[ $WS_RECONFIGURE -eq 1 ]]; then
        qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect kwin_workspace_tracker 2>/dev/null || true
        qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
        ok "Installed workspace-tracker to KDE."
    fi
else
    ws_leave_effect_off
fi

ROUNDED_CORNERS_REV_FILE="$BUNDLE_DIR/scripts/kde-rounded-corners-revision"
ROUNDED_CORNERS_URL="https://github.com/matinlotfali/KDE-Rounded-Corners.git"
RC_STAMP="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/rounded-corners.installed"

rc_installed_path() {
    kwin_effect_installed_file kwin4_effect_shapecorners.so
}

rc_restore_darkly_rounding() {
    local state="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/window-rounding-darkly" original
    command -v kwriteconfig6 >/dev/null 2>&1 || return 0
    [[ -f "$state" ]] || return 0
    original="$(tr -d '[:space:]' < "$state" 2>/dev/null || true)"
    [[ "$original" == "false" ]] || original="true"
    kwriteconfig6 --file darklyrc --group "Windeco" --key "RoundedCorners" "$original" 2>/dev/null || true
    rm -f "$state"
}

rc_installed_effect_usable() {
    local installed kwin_ver
    installed="$(rc_installed_path)" || return 1
    kwin_ver="$(kwin_plugin_version)"
    [[ -z "$kwin_ver" || "$kwin_ver" == "unknown" || "$(kwin_effect_plugin_version "$installed")" == "$kwin_ver" ]]
}

rc_leave_effect_off() {
    rm -f "$RC_STAMP"
    if rc_installed_effect_usable; then
        return 0
    fi

    if command -v kwriteconfig6 >/dev/null 2>&1; then
        kwriteconfig6 --file kwinrc --group Plugins --key kwin4_effect_shapecornersEnabled false 2>/dev/null || true
    fi
    if command -v qdbus6 >/dev/null 2>&1; then
        qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect kwin4_effect_shapecorners 2>/dev/null || true
        qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
    fi
    rc_restore_darkly_rounding
    info "Rounded window corners stay off until the effect can be installed."
}

info "Building and installing rounded corners KWin effect..."
RC_INSTALLED=0
RC_SOURCE=""
RC_BUILD=""
RC_REV=""
if [[ ! -f "$ROUNDED_CORNERS_REV_FILE" ]]; then
    warn "Missing KDE-Rounded-Corners revision file; skipping the rounded corners effect."
    rc_leave_effect_off
elif ! RC_REV="$(<"$ROUNDED_CORNERS_REV_FILE")" || [[ ! "$RC_REV" =~ ^[0-9a-f]{40}$ ]]; then
    warn "Invalid KDE-Rounded-Corners revision; skipping the rounded corners effect."
    RC_REV=""
    rc_leave_effect_off
elif ! RC_SOURCE="$(fetch_pinned_git_source kde-rounded-corners "$ROUNDED_CORNERS_URL" "$RC_REV" 2>/dev/null)"; then
    warn "Could not fetch KDE-Rounded-Corners at $RC_REV; skipping the rounded corners effect."
    rc_leave_effect_off
else
    RC_BUILD="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia-kde/rounded-corners-build-${RC_REV}"
    rc_extra_allows=()
    while IFS= read -r rc_plugin_root; do
        rc_extra_allows+=(--allow "${rc_plugin_root#/}/kwin/effects/configs/kwin_shapecorners_config.so")
    done < <(kwin_plugin_roots)
    rc_extra_allows+=(
        --allow usr/share/kwin/shaders/shapecorners.frag
        --allow usr/share/kwin/shaders/shapecorners_core.frag
        --allow usr/share/locale/
    )
    if kwin_effect_build_and_install \
        "$RC_BUILD" \
        "$RC_SOURCE" \
        kwin4_effect_shapecorners.so \
        "$RC_STAMP" "$RC_REV" rounded-corners \
        "${rc_extra_allows[@]}"; then
        RC_INSTALLED=1
    else
        rc_leave_effect_off
    fi
fi

if [[ $RC_INSTALLED -eq 1 ]]; then
    # The shell owns enabling and configuring the effect; here we only reload an
    # already-enabled instance after replacing its binary.
    if command -v kreadconfig6 >/dev/null 2>&1 && command -v qdbus6 >/dev/null 2>&1; then
        rc_enabled="$(kreadconfig6 --file kwinrc --group Plugins --key kwin4_effect_shapecornersEnabled 2>/dev/null || true)"
        if [[ "$rc_enabled" == "true" ]]; then
            qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.unloadEffect kwin4_effect_shapecorners 2>/dev/null || true
            qdbus6 org.kde.KWin /Effects org.kde.kwin.Effects.loadEffect kwin4_effect_shapecorners 2>/dev/null || true
            qdbus6 org.kde.KWin /KWin reconfigure 2>/dev/null || true
        fi
    fi
    ok "Installed rounded corners KWin effect."
fi

QML_BASE="$HOME/.local/lib/qt6/qml"
QML_MODULES=(
    Caelestia
    Caelestia/Components
    Caelestia/Config
    Caelestia/Settings
    Caelestia/Models
    Caelestia/Services
    Caelestia/Services/QuickShare
    Caelestia/Blobs
    Caelestia/Images
    Caelestia/Layouts
    M3Shapes
)

for module in "${QML_MODULES[@]}"; do
    module_dir="$QML_BASE/$module"
    if [[ ! -f "$module_dir/qmldir" ]]; then
        err "Missing QML module metadata: $module_dir/qmldir"
        exit 1
    fi

    shopt -s nullglob
    plugin_files=("$module_dir"/*.so)
    shopt -u nullglob
    if [[ ${#plugin_files[@]} -eq 0 ]]; then
        err "Missing QML plugin library in $module_dir"
        exit 1
    fi
done

export QML2_IMPORT_PATH="$QML_BASE${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"

info "Installing the privileged helpers..."
for helper in quickshare_setup.sh ollama_setup.sh face_auth_setup.sh; do
    if installed_helper="$(install_privileged_helper "$BUNDLE_DIR/shell/scripts/$helper")"; then
        ok "Privileged helper installed to $installed_helper"
    else
        warn "Could not install $helper as a root-owned helper; the matching feature will ask for a manual run."
    fi
done

XE_HELPER_SRC="$(install_bin_dir)/caelestia-xe-helper"
if [[ -x "$XE_HELPER_SRC" ]]; then
    installed_xe_helper=""
    if installed_xe_helper="$(install_privileged_helper "$XE_HELPER_SRC")" \
        && command -v setcap >/dev/null 2>&1 \
        && caelestia_sudo setcap cap_perfmon=ep "$installed_xe_helper" 2>/dev/null; then
        ok "Intel Xe GPU helper installed to $installed_xe_helper with CAP_PERFMON."
    else
        if [[ -n "$installed_xe_helper" ]]; then
            caelestia_sudo rm -f "$installed_xe_helper" 2>/dev/null || true
        fi
        warn "Could not install caelestia-xe-helper with CAP_PERFMON; Intel GPU usage will stay unavailable."
    fi
fi

write_shell_environment

mkdir -p ~/.local/bin ~/.config/systemd/user

install -m 644 "$BUNDLE_DIR/scripts/lib/update-state.sh" "$(install_lib_dir)/update-state.sh"
install -m 644 "$BUNDLE_DIR/scripts/lib/update-history.sh" "$(install_lib_dir)/update-history.sh"
info "Installing the update-checker units..."
install -m 644 "$BUNDLE_DIR/src/systemd/caelestia-update-checker.service" ~/.config/systemd/user/caelestia-update-checker.service
install -m 644 "$BUNDLE_DIR/src/systemd/caelestia-update-checker.timer" ~/.config/systemd/user/caelestia-update-checker.timer
if [[ -n "${XDG_RUNTIME_DIR:-}" ]]; then
    systemctl --user daemon-reload || true
    systemctl --user enable --now caelestia-update-checker.timer || true
    ok "Update-checker timer enabled"
else
    info "Skipping update-checker timer setup (no XDG_RUNTIME_DIR)"
fi

DEST_DIR="$HOME/.config/quickshell/caelestia/assets/icons/yet-another-monochrome-icon-set"
TMP_DIR="${DEST_DIR}.tmp"

mkdir -p "$(dirname "$DEST_DIR")"

rm -rf "$TMP_DIR"
mkdir -p "$TMP_DIR"

if rsync -a --chmod=u+w --exclude='.git' "$BUNDLE_DIR/src/yet-another-monochrome-icon-set/" "$TMP_DIR/"; then
    rm -rf "$DEST_DIR"
    mv "$TMP_DIR" "$DEST_DIR"
    info "Yet another monochrome icon set copied successfully."
else
    rm -rf "$TMP_DIR"
    warn "Failed to copy yet-another-monochrome-icon-set."
fi

record_installed_revision "$SOURCE_DIR" "$HOME/.config/quickshell/caelestia" || true

cleanup_legacy_fonts

if [[ "${CAELESTIA_SKIP_DEPLOY:-0}" == "0" && "${APPLY_LOCKSCREEN:-true}" != "false" ]]; then
    cleanup_legacy_lockscreen
    if install_lockscreen_greeter; then
        configure_lockscreen_greeter || true
    fi
elif [[ "${APPLY_LOCKSCREEN:-true}" == "false" ]]; then
    skip "Lock screen greeter disabled by user choice."
else
    info "KDE Lock Screen installation and configuration skipped."
fi

ok "Caelestia Shell and KDE Bridges built and installed successfully to user directory."
