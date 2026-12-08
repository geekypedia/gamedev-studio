#!/usr/bin/env bash

################################################################################
# COPYRIGHT NOTICE
#
# This script has been authored by:
#     Om Girish Talsania
#
# It is released freely for use, modification, redistribution, and integration
# into personal, educational, or commercial projects.
#
# You are permitted to adapt, extend, and improve this script without restriction,
# provided that its original intent of open and accessible development tooling
# is preserved.
################################################################################

set +e

INSTALLED=()
FAILED=()
MANUAL=()

success() {
    INSTALLED+=("$1")
    echo "✓ $1"
}

failure() {
    FAILED+=("$1")
    MANUAL+=("$1")
    echo "✗ $1"
}

# -----------------------------
# FLAGS
# -----------------------------

ESSENTIAL=0
FORCE_UPDATE=0
RUN_UPGRADE_STEP=0
UPDATE_ONLY=""

LIST_STEPS=0
EXPECT_UPDATE_VALUE=0

SKIP_LIST=""
EXPECT_SKIP_VALUE=0

REMOVE_LIST=""
EXPECT_REMOVE_VALUE=0

SKIP_DOWNLOADS=0

for arg in "$@"; do
    case "$arg" in
        --essential|-e)
            ESSENTIAL=1
            ;;
        --force|-f)
            FORCE_UPDATE=1
            ;;
        --skip-downloads|-sd)
            SKIP_DOWNLOADS=1
            ;;
        --upgrade)
            RUN_UPGRADE_STEP=1
            ;;
        --update|-u)
            EXPECT_UPDATE_VALUE=1
            ;;
        --skip|-s)
            EXPECT_SKIP_VALUE=1
            ;;
        --remove|-rm)
            EXPECT_REMOVE_VALUE=1
            ;;
        --like|-lk)
            LIKE_SEARCH=1
            ;;
        --list|-l)
            LIST_STEPS=1
            ;;
        --help|-h)
            echo "Usage: $0 [--essential|-e] [--force|-f] [--skip-downloads|-sd] [--upgrade] [--update|-u <step>] [--skip|-s <step>] [--like|-lk] [--list|-l]"
            exit 0
            ;;
        *)
            if [[ "$EXPECT_UPDATE_VALUE" -eq 1 ]]; then
                UPDATE_ONLY="$arg"
                EXPECT_UPDATE_VALUE=0
            elif [[ "$EXPECT_SKIP_VALUE" -eq 1 ]]; then
                SKIP_LIST="$arg"
                EXPECT_SKIP_VALUE=0
            elif [[ "$EXPECT_REMOVE_VALUE" -eq 1 ]]; then
                REMOVE_LIST="$arg"
                EXPECT_REMOVE_VALUE=0
            else
                echo "Unknown option: $arg"
                echo "Usage: $0 [--essential|-e] [--force|-f] [--skip-downloads|-sd] [--upgrade] [--update|-u <step>] [--skip|-s <step>] [--like|-lk] [--list|-l] [--remove|-rm]"
                exit 1
            fi
            ;;
    esac
done

# Catch dangling flags missing their required arguments
if [[ "$EXPECT_UPDATE_VALUE" -eq 1 ]] || [[ "$EXPECT_SKIP_VALUE" -eq 1 ]] || [[ "$EXPECT_REMOVE_VALUE" -eq 1 ]]; then
    echo "Error: Missing value for --update or --skip option."
    exit 1
fi

if [[ "$ESSENTIAL" -eq 1 ]]; then
    EXEC_SCRIPT_PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/$(basename -- "${BASH_SOURCE[0]}")"
    "$EXEC_SCRIPT_PATH" -u apt,deps,code-setup,code,codium,godot,godot-templates,gdevelop,renpy,ctjs,microstudio,whimtale,gb-studio,defold,gimp,krita,pixelorama,libresprite,tiled,ldtk,audacity,lmms,carla,kdenlive,obs,famistudio
    exit 1
fi

# -----------------------------
# GLOBAL VARIABLES
# -----------------------------

APPLICATION_ID="5ddd20fa-76f4-40a2-8fc1-9599cac0924e"
TMP_DIR="/tmp/$APPLICATION_ID"

# -----------------------------
# SAFE HELPERS
# -----------------------------

ownership(){

    REAL_USER="${SUDO_USER:-$USER}"
    
    echo "Taking ownership of $BASE and $TMP_DIR ..."
    
    # Take ownership of the whole gamedev tree
    sudo chown -R "$REAL_USER:$REAL_USER" "$BASE"

    # Take ownership of the tmp directory
    sudo chown -R "$REAL_USER:$REAL_USER" "$TMP_DIR"

    echo "Ownership taken by $REAL_USER ..."

}

ownership_nvm(){

    REAL_USER="${SUDO_USER:-$USER}"
    
    echo "Taking ownership of npm and nvm"
    
    sudo chown -R "$REAL_USER:$REAL_USER" ~/.npm
    sudo chown -R "$REAL_USER:$REAL_USER" ~/.nvm

}

safe_exists(){
    local out="$1"

    if [[ "$FORCE_UPDATE" -eq 0 || "$SKIP_DOWNLOADS" -eq 1 ]]; then
        if [[ -s "$out" ]]; then
            echo "✓ Cleanup not required for $out"
            return 0
        fi
        return 1
    else
        return 1
    fi
}

safe_wget() {
    local url="$1"
    local out="$2"

    if [ -z "$url" ] || [ "$url" = "null" ]; then
        echo "⚠️ safe_wget: empty URL"
        return 1
    fi

    mkdir -p "$TMP_DIR"
    local tmpfile="$TMP_DIR/$(basename "$out")"

    # Skip download if update isn't forced and we already have the file
    if [[ "$FORCE_UPDATE" -eq 0 || "$SKIP_DOWNLOADS" -eq 1 ]]; then
        if [[ -s "$out" ]]; then
            echo "✓ Already downloaded: $out"
            return 0
        fi

        if [[ -s "$tmpfile" ]]; then
            echo "✓ Already downloaded: $tmpfile"
            mv "$tmpfile" "$out"
            return 0
        fi
    fi

    echo "⬇️ Downloading: $url"

    download() {
        if command -v curl >/dev/null 2>&1; then
            curl -L --fail --progress-bar -C - "$url" -o "$1"
        elif command -v wget >/dev/null 2>&1; then
            wget -c --show-progress -O "$1" "$url"
        else
            echo "❌ Neither curl nor wget is installed"
            return 1
        fi
    }

    ownership

    # Try requested location first
    if download "$out"; then
        [ -s "$out" ] && return 0
    fi

    echo "⚠️ Primary download path failed, retrying in isolated tmp..."

    if download "$tmpfile"; then
        if [ -s "$tmpfile" ]; then
            mv "$tmpfile" "$out" 2>/dev/null || {
                echo "⚠️ Cannot move to target, keeping in sandbox: $tmpfile"
                return 0
            }
            return 0
        fi
    fi

    echo "⚠️ Download failed"
    return 1
}

safe_wget_legacy() {
    local url="$1"
    local out="$2"

    if [ -z "$url" ] || [ "$url" = "null" ]; then
        echo "⚠️ safe_wget: empty URL"
        return 1
    fi

    echo "⬇️ Downloading: $url"

    # Create isolated temp directory per run
    #local TMP_DIR="/tmp/5ddd20fa-76f4-40a2-8fc1-9599cac0924e"
    mkdir -p "$TMP_DIR"

    download() {
        if command -v curl >/dev/null 2>&1; then
            curl -L --fail --progress-bar "$url" -o "$1"
        elif command -v wget >/dev/null 2>&1; then
            wget --show-progress -O "$1" "$url"
        else
            echo "❌ Neither curl nor wget is installed"
            return 1
        fi
    }

    # Try requested location first
    if download "$out"; then
        [ -s "$out" ] && return 0
    fi

    echo "⚠️ Primary download path failed, retrying in isolated tmp..."

    local tmpfile="$TMP_DIR/$(basename "$out")"

    if download "$tmpfile"; then
        if [ -s "$tmpfile" ]; then
            mv "$tmpfile" "$out" 2>/dev/null || {
                echo "⚠️ Cannot move to target, keeping in sandbox: $tmpfile"
                return 0
            }
            return 0
        fi
    fi

    echo "⚠️ Download failed"
    return 1
}

safe_wget_silent() {
    local url="$1"
    local out="$2"

    if [ -z "$url" ] || [ "$url" = "null" ]; then
        return 1
    fi

    wget -q -O "$out" "$url"
    [ -s "$out" ]
}

apt_updated_within_2h() {
  local last
  last=$(find /var/lib/apt/lists -type f -printf '%T@\n' 2>/dev/null | sort -n | tail -1)
  [[ -n "$last" ]] && awk -v t="$last" 'BEGIN { exit !(systime() - t <= 7200) }'
}

set_first_run() {
  mkdir -p "$TMP_DIR"
  touch "$TMP_DIR/gamedev-studio-first-run"
}

first_run() {
  [[ -f "$TMP_DIR/gamedev-studio-first-run" ]]
}

safe_find_exec() {
    find "$1" -type f -executable 2>/dev/null | head -n 1
}

is_installed() {
    command -v "$1" >/dev/null 2>&1
}

is_deb_installed() {
    dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"
}

is_vst3_installed() {
    find /usr/lib/vst3 /usr/local/lib/vst3 "$HOME/.vst3" \
        -maxdepth 1 \
        -type d \
        -iname "$1.vst3" \
        -print -quit 2>/dev/null | grep -q .
}

list_header(){
    # List only
    if [[ "$LIST_STEPS" -eq 1 ]]; then
        printf "%-25s | %-40s\n" "Package" "Description"
        printf "%-25s | %-40s\n" "-------" "-----------"
        return 0
    fi

}

should_run_step() {
    local STEP_NAME="$1"

    # if no filter → run everything
    [[ -z "$UPDATE_ONLY" ]] && return 0
    
    if [[ -n "$LIKE_SEARCH" ]]; then
        # match step name (case-insensitive, partial match)
        echo "$STEP_NAME" | grep -qi "$UPDATE_ONLY"
    else
        # exact step name match, case-insensitive
        [[ "${STEP_NAME,,}" == "${UPDATE_ONLY,,}" ]]
    fi
}

run_step() {
    local NAME="$1"
    local DESCRIPTION="$2"
    local CHECK_CMD="$3"
    shift 2

    # List only
    if [[ "$LIST_STEPS" -eq 1 ]]; then
        printf "%-25s | %-40s\n" "$NAME" "$DESCRIPTION"
        return 0
    fi
    
    # Skip if --update filter is active and doesn't match
    # if [[ -n "$UPDATE_ONLY" ]]; then
    #     if ! should_run_step "$NAME"; then
    #         # echo "⏭ Skipping $NAME (filtered by --update $UPDATE_ONLY)"
    #         return 0
    #     fi
    # fi

    # Skip if --update filter is active and doesn't match
    if [[ -n "$UPDATE_ONLY" ]]; then
        IFS=',' read -ra UPDATE_ITEMS <<< "$UPDATE_ONLY"
    
        UPDATE_MATCH=0
    
        for item in "${UPDATE_ITEMS[@]}"; do
            if ( UPDATE_ONLY="$item"; ! should_run_step "$NAME" ); then
                continue
            fi
    
            UPDATE_MATCH=1
            break
        done
    
        if [[ "$UPDATE_MATCH" -eq 0 ]]; then
            return 0
        fi
    fi


    # Skip if in --skip list
    if [[ -n "$SKIP_LIST" ]]; then
        IFS=',' read -ra SKIP_ITEMS <<< "$SKIP_LIST"

        for item in "${SKIP_ITEMS[@]}"; do
            if [[ "$item" == "$NAME" ]]; then
                echo
                echo "--------------------------------------------------------------------------------"
                echo "⏭ Skipping $DESCRIPTION ($NAME) (requested via --skip)"
                echo "--------------------------------------------------------------------------------"
                return 0
            fi
        done
    fi

    # Uninstall if in --remove list
    if [[ -n "$REMOVE_LIST" ]]; then
        IFS=',' read -ra REMOVE_ITEMS <<< "$REMOVE_LIST"
    
        for item in "${REMOVE_ITEMS[@]}"; do
            if [[ "$item" == "$NAME" ]]; then
                echo
                echo "--------------------------------------------------------------------------------"
                echo "🗑 Uninstalling $DESCRIPTION ($NAME) (requested via --remove)"
                echo "--------------------------------------------------------------------------------"
    
                uninstall_app "$NAME"    
                break
            fi
        done

        return 0
    fi    

    echo
    echo "--------------------------------------------------"
    echo "Installing: $DESCRIPTION ($NAME)"
    echo "--------------------------------------------------"

    # IMPORTANT: always fail-safe check evaluation
    local SKIP=0

    if [[ "$FORCE_UPDATE" -eq 0 ]]; then
        if eval "$CHECK_CMD"; then
            SKIP=1
        fi
    fi

    if [[ "$SKIP" -eq 1 ]]; then
        echo "✓ $DESCRIPTION ($NAME) already installed (skipping)"
        INSTALLED+=("$DESCRIPTION ($NAME) (already present)")
        return 0
    fi

    if [[ "$FORCE_UPDATE" -eq 1 ]]; then
        echo "⚠ Force mode: reinstalling $DESCRIPTION ($NAME)"
    fi

    # run install safely (NEVER break script even if step crashes)
    (
        set +e
        eval "$*"
    )

    local EXIT_CODE=$?

    if [[ $EXIT_CODE -eq 0 ]]; then
        success "$DESCRIPTION ($NAME)"
    else
        echo "⚠️ $DESCRIPTION ($NAME) failed (continuing...)"
        failure "$DESCRIPTION ($NAME)"
    fi

    return 0
}

run_step_legacy() {
    local NAME="$1"
    local CHECK_CMD="$2"
    shift 2

    echo
    echo "--------------------------------------------------"
    echo "Installing: $NAME"
    echo "--------------------------------------------------"

    if [[ "$FORCE_UPDATE" -eq 0 ]] && eval "$CHECK_CMD"; then
        echo "✓ $NAME already installed (skipping)"
        INSTALLED+=("$NAME (already present)")
        return 0
    fi

    if [[ "$FORCE_UPDATE" -eq 1 ]]; then
        echo "⚠ Force mode: reinstalling $NAME"
    fi

    if eval "$*"; then
        success "$NAME"
    else
        failure "$NAME"
    fi
}

is_ok() {
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null 2>&1 || return 1
    done
    return 0
}

is_any_ok() {
    for cmd in "$@"; do
        command -v "$cmd" >/dev/null 2>&1 && return 0
    done
    return 1
}

is_pip_installed() {
    python3 -c "import $1" 2>/dev/null
}

get_timestamp() {
    date +"%Y-%m-%d-%H-%M-%S"
}

add_path_entry() {
    local path_entry="$1"
    local profile_file="$2"

    grep -qxF "export PATH=\"$path_entry:\$PATH\"" "$profile_file" || \
        echo "export PATH=\"$path_entry:\$PATH\"" >> "$profile_file"

    source "$profile_file"
}

add_path_entry_all() {
    local path_entry="$1"

    add_path_entry "$path_entry" "$HOME/.profile"
    add_path_entry "$path_entry" "$HOME/.bashrc"

}

ensure_vst_dir(){
    sudo mkdir -p /usr/lib/vst
    sudo mkdir -p /usr/lib/vst3
    sudo mkdir -p /usr/lib/clap
    mkdir -p ~/.vst
    mkdir -p ~/.vst3
    mkdir -p ~/.clap
}

register_vst(){
    local APP_TMP_DIR="$1"
    sudo find "$APP_TMP_DIR" -name "*.vst3" -exec cp -a {} /usr/lib/vst3/ \;
    sudo find "$APP_TMP_DIR" -name "*.clap" -exec cp -a {} /usr/lib/clap/ \;
    sudo find "$APP_TMP_DIR" -name "*.so" -exec cp -a {} /usr/lib/vst/ \;
    find "$APP_TMP_DIR" -name "*.vst3" -exec cp -a {} ~/.vst3/ \;
    find "$APP_TMP_DIR" -name "*.clap" -exec cp -a {} ~/.clap/ \;
    find "$APP_TMP_DIR" -name "*.so" -exec cp -a {} ~/.vst/ \;    
}

register_vst_bin() {
    local APP_NAME="$1"
    local APP_BINS="${2:-$APP_NAME}"

    local APP_TMP_DIR="$TMP_DIR/$APP_NAME"
    ensure_vst_dir
    register_vst "$APP_TMP_DIR"
    
    local APP_BASE_DIR="$BASE/tools/$APP_NAME"

    sudo rm -rf "$APP_BASE_DIR"
    sudo mkdir -p "$(dirname "$APP_BASE_DIR")"
    sudo mv "$APP_TMP_DIR" "$APP_BASE_DIR"

    IFS=',' read -ra BIN_LIST <<< "$APP_BINS"

    local FIRST=1

    for REL_PATH in "${BIN_LIST[@]}"; do
        REL_PATH="${REL_PATH#"${REL_PATH%%[![:space:]]*}"}"
        REL_PATH="${REL_PATH%"${REL_PATH##*[![:space:]]}"}"

        local APP_BIN="$APP_BASE_DIR/$REL_PATH"
        local APP_TITLE
        APP_TITLE="$(basename "$REL_PATH")"

        local BIN_NAME
        # if [ $FIRST -eq 1 ]; then
        #     BIN_NAME="$APP_NAME"
        #     FIRST=0
        # else
        #     #BIN_NAME="$(echo "$APP_TITLE" | tr '[:upper:]' '[:lower:]')"
        #     BIN_NAME="$(basename "$REL_PATH" \
        #         | tr '[:upper:]' '[:lower:]' \
        #         | sed -E 's/[[:space:]]+/-/g; s/[^a-z0-9._-]+/-/g; s/-+/-/g; s/^-|-$//g')"

        # fi
        BIN_NAME="$(echo "$APP_TITLE" \
            | tr '[:upper:]' '[:lower:]' \
            | sed -E '
                s/[[:space:]]+/-/g
                s/[^a-z0-9._-]+/-/g
                s/-+/-/g
                s/^-|-$//g
            ')"


        register_bin "$BIN_NAME" "$APP_BIN" "$APP_TITLE" "AudioVideo;Audio;"
    done
}

register_vst_bin_deprecated(){
        local APP_NAME="$1"
        local APP_NAME_TITLE="${2:-$APP_NAME}"
        
        local APP_TMP_DIR="$TMP_DIR/$APP_NAME"
        ensure_vst_dir
            
        sudo find "$APP_TMP_DIR" -name "*.vst3" -exec cp -r {} /usr/lib/vst3/ \;
        sudo find "$APP_TMP_DIR" -name "*.clap" -exec cp -r {} /usr/lib/clap/ \;
        find "$APP_TMP_DIR" -name "*.vst3" -exec cp -r {} ~/.vst3/ \;
        find "$APP_TMP_DIR" -name "*.clap" -exec cp -r {} ~/.clap/ \;
         
        local APP_BASE_DIR="$BASE"/tools/"$APP_NAME"
        
        sudo mv "$APP_TMP_DIR" "$APP_BASE_DIR"
        
        local APP_BIN="$APP_BASE_DIR"/"$APP_NAME_TITLE"
        
        register_bin "$APP_NAME" "$APP_BIN" "$APP_NAME_TITLE" "AudioVideo;Audio;"     
}

# -----------------------------
# BINARY REGISTRY (FIX)
# -----------------------------

copy_ctjs_icon() {
    local CT_INSTALL="$1"

    if [ -z "$CT_INSTALL" ] || [ ! -d "$CT_INSTALL" ]; then
        echo "⚠️ Invalid ct.js install path"
        return 1
    fi

    local SRC="$CT_INSTALL/linux64/package.nw/ct_ide.png"
    local DEST="$CT_INSTALL/linux64/icon.png"

    if [ ! -f "$SRC" ]; then
        echo "⚠️ ct.js icon not found at expected path: $SRC"
        return 1
    fi

    cp "$SRC" "$DEST"

    echo "🖼️ ct.js icon set: $DEST"
}

copy_ctjs_icon_rec() {
    local CT_INSTALL="$1"

    if [ -z "$CT_INSTALL" ] || [ ! -d "$CT_INSTALL" ]; then
        echo "⚠️ Invalid CTJS install path"
        return 1
    fi

    echo "🎯 Searching ct.js icon in $CT_INSTALL..."

    # Prefer common Electron / ct.js icon locations
    local ICON
    ICON=$(find "$CT_INSTALL" \
        -type f \( \
            -iname "ct_ide.png" \
            -o -iname "icon.png" \
            -o -iname "ctjs.png" \
            -o -iname "icon.ico" \
            -o -iname "*.png" \
        \) \
        | grep -Ei "(icon|ctjs)" \
        | head -n 1)

    # fallback: any reasonably sized png (avoid random assets if possible)
    if [ -z "$ICON" ]; then
        ICON=$(find "$CT_INSTALL" -type f -iname "*.png" | head -n 1)
    fi

    if [ -z "$ICON" ]; then
        echo "⚠️ No icon found for ct.js"
        return 1
    fi

    local DEST="$CT_INSTALL/icon.png"

    cp "$ICON" "$DEST"

    echo "🖼️ ct.js icon copied to: $DEST"
}

extract_appimage_icon() {
    local appimage="$1"

    if [ -z "$appimage" ] || [ ! -f "$appimage" ]; then
        echo "⚠️ Invalid AppImage path"
        return 1
    fi

    if [[ "$appimage" != *.AppImage ]]; then
        echo "⚠️ Not an AppImage: $appimage"
        return 1
    fi

    local dir icon_path tmpdir

    dir=$(dirname "$appimage")
    icon_path="$dir/icon.png"
    tmpdir="$TMP_DIR/appimage_extract_$$"

    # skip if already exists
    if [ -f "$icon_path" ]; then
        echo "✅ Icon already exists: $icon_path"
        return 0
    fi

    echo "🎯 Extracting icon from AppImage: $appimage"

    mkdir -p "$tmpdir"

    chmod +x "$appimage"

    cd "$tmpdir"
    # extract AppImage filesystem
    if "$appimage" --appimage-extract >/dev/null 2>&1; then

        # 1. Best case: .DirIcon (most AppImages)
        if [ -f squashfs-root/.DirIcon ]; then
            cp squashfs-root/.DirIcon "$icon_path"

        # 2. Common Linux icon locations
        else
            ICON=$(find squashfs-root \
                -type f \
                \( -iname "*.png" -o -iname "*.svg" -o -iname "*.xpm" \) \
                | grep -Ei "(icon|logo|app)" \
                | head -n 1)

            if [ -n "$ICON" ]; then
                cp "$ICON" "$icon_path"
            fi
        fi

        rm -rf squashfs-root
    else
        echo "⚠️ AppImage extraction failed"
        return 1
    fi
    cd ~

    if [ -f "$icon_path" ]; then
        echo "🖼️ Icon saved: $icon_path"
    else
        echo "⚠️ No icon found inside AppImage"
        return 1
    fi
}

extract_appimage_icon_from_symlnk() {
    local app="$1"

    local bin
    bin=$(command -v "$app" 2>/dev/null)

    if [ -z "$bin" ]; then
        echo "⚠️ $app not found"
        return 1
    fi

    local appimage
    appimage=$(readlink -f "$bin")

    if [ -z "$appimage" ] || [[ "$appimage" != *.AppImage ]]; then
        echo "⚠️ $app does not point to an AppImage"
        return 1
    fi

    local dir
    dir=$(dirname "$appimage")

    local icon_path="$dir/icon.png"

    # skip if already extracted
    if [ -f "$icon_path" ]; then
        echo "✅ Icon already exists for $app"
        return 0
    fi

    echo "🎯 Extracting icon for $app from AppImage..."

    # AppImage extract mode (no execution required)
    if "$appimage" --appimage-extract >/dev/null 2>&1; then
        if [ -f squashfs-root/.DirIcon ]; then
            cp squashfs-root/.DirIcon "$icon_path"
        elif [ -f squashfs-root/usr/share/icons/hicolor/256x256/apps/*.png ]; then
            cp squashfs-root/usr/share/icons/hicolor/256x256/apps/*.png "$icon_path" 2>/dev/null || true
        fi

        rm -rf squashfs-root
    else
        echo "⚠️ Failed to extract AppImage for $app"
        return 1
    fi

    if [ -f "$icon_path" ]; then
        echo "🖼️ Icon saved: $icon_path"
    else
        echo "⚠️ Icon not found inside AppImage"
    fi
}

create_desktop_entry() {
    local app="$1"
    local display_name="${2:-$1}"
    local base_path="$3"
    local category="$4"
    local bin_params="$5"
    local terminal="$6"
    local wmc="$7"

    # How to know StartupWMClass
    # Run the following command
    # xprop WM_CLASS 
    # Select an open window. The output will be something like
    # WM_CLASS(STRING) = "code", "Code"
    # use the Code
    # StartupWMClass=Code

    local bin
    bin=$(command -v "$app" 2>/dev/null)

    if [ -z "$bin" ]; then
        echo "⚠️ Cannot create desktop entry: $app not found"
        return 1
    fi

    local real_bin
    real_bin=$(readlink -f "$bin")

    local base_dir
    if [ -n "$base_path" ]; then
        base_dir="$base_path"
    else
        base_dir=$(dirname "$real_bin")
    fi

    if [ -z "$category" ]; then
        category="Development;GameDev;"
    fi

    local icon=""

    echo "🎯 Resolving icon for $app..."

    # -------------------------------------------------------
    # 1. Try system theme icons first (BEST OPTION)
    # -------------------------------------------------------
    for i in "$app" "$(echo "$app" | tr '[:lower:]' '[:upper:]')" "$(echo "$app" | tr '[:upper:]' '[:lower:]')"; do
        if gtk-update-icon-cache -q /usr/share/icons/hicolor 2>/dev/null; then
            :
        fi

        if [ -n "$(find /usr/share/icons /usr/share/pixmaps -iname "$i.*" 2>/dev/null | head -n1)" ]; then
            icon=$(find /usr/share/icons /usr/share/pixmaps -iname "$i.*" 2>/dev/null | head -n1)
            break
        fi
    done

    # -------------------------------------------------------
    # 2. Try icon next to executable (same folder only)
    # -------------------------------------------------------
    if [ -z "$icon" ]; then
        icon=$(find "$base_dir" -maxdepth 1 -type f \
            \( -iname "*.png" -o -iname "*.svg" -o -iname "*.xpm" \) \
            | grep -Ei "(icon|logo|app|$app)" \
            | head -n1)
    fi

    # -------------------------------------------------------
    # 3. Try ONE level deep ONLY (avoid random deep assets)
    # -------------------------------------------------------
    if [ -z "$icon" ]; then
        icon=$(find "$base_dir" -mindepth 2 -maxdepth 2 -type f \
            \( -iname "*.png" -o -iname "*.svg" \) \
            | grep -Ei "(icon|logo|$app)" \
            | head -n1)
    fi

    # -------------------------------------------------------
    # 4. Fallback: system icon name
    # -------------------------------------------------------
    if [ -z "$icon" ]; then
        icon="$app"
    fi

    bin_full="$bin"
    if [ -n "$bin_params" ]; then
        bin_full="${bin} ${bin_params}"
    fi

    sudo tee "/usr/share/applications/${app}.desktop" >/dev/null <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=$display_name
Exec=$bin_full
Icon=$icon
Terminal=${terminal:+true}${terminal:-false}
Categories=$category
StartupNotify=true
${wmc:+StartupWMClass=$wmc}
EOF

    sudo chmod 644 "/usr/share/applications/${app}.desktop"

    command -v update-desktop-database >/dev/null 2>&1 &&
        sudo update-desktop-database /usr/share/applications >/dev/null 2>&1 || true

    echo "🖥️ Desktop launcher created: $display_name"
}

register_bin() {
    local name="$1"
    local target="$2"
    local display_name="${3:-$name}"
    local category="$4"
    local bin_params="$5"
    local wmc="$6"

    if [ -z "$target" ] || [ ! -f "$target" ]; then
        echo "⚠ Cannot register $name (missing binary: $target)"
        return 1
    fi

    chmod +x "$target"
    sudo ln -sf "$target" /usr/local/bin/"$name"

    create_desktop_entry "$name" "$display_name" "" "$category" "$bin_params" "" "$wmc"
}


# -----------------------------
# APT REPO
# -----------------------------

apt_cleanup_repo() {
  local pattern="$1"

  echo "🧹 Searching APT configs for: $pattern"

  # Find all repo files containing the pattern
  grep -Rsl "$pattern" /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null | while read -r file; do
    echo "🔍 Found in: $file"

    # Show current entries (debug-safe)
    grep -n "$pattern" "$file" || true
  done
}

fix_microsoft_repo() {
  echo "🧹 Cleaning ONLY Microsoft VS Code repo entries..."

  local TARGET="packages.microsoft.com/repos/code"

  # Remove from all .list files in sources.list.d
  for f in /etc/apt/sources.list.d/*.list; do
    [ -e "$f" ] || continue

    if grep -q "$TARGET" "$f"; then
      echo "🗑 Cleaning file: $f"
      sudo sed -i "\|$TARGET|d" "$f"

      # If file becomes empty, remove it
      if [ ! -s "$f" ]; then
        sudo rm -f "$f"
      fi
    fi
  done

  # Remove from main sources.list only those lines
  if grep -q "$TARGET" /etc/apt/sources.list 2>/dev/null; then
    echo "🧹 Cleaning /etc/apt/sources.list"
    sudo sed -i "\|$TARGET|d" /etc/apt/sources.list
  fi

  # Remove ONLY Microsoft keyrings (not everything APT-related)
  sudo rm -f /usr/share/keyrings/ms.gpg
  sudo rm -f /usr/share/keyrings/microsoft.gpg
  sudo rm -f /etc/apt/keyrings/microsoft.gpg

  sudo mkdir -p /etc/apt/keyrings

  echo "✅ Microsoft repo cleaned safely"
}

setup_microsoft_repo() {
  echo "🔑 Adding clean Microsoft VS Code repo..."

  curl -fsSL https://packages.microsoft.com/keys/microsoft.asc |
    gpg --dearmor |
    sudo tee /etc/apt/keyrings/microsoft.gpg >/dev/null

  echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/code stable main" |
    sudo tee /etc/apt/sources.list.d/vscode.list >/dev/null

  sudo apt update -y || true
  echo "✅ VS Code repo ready"
}

check_apt_conflicts() {
  echo "🔎 Checking for Signed-By conflicts..."

  grep -R "signed-by" /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null |
  awk -F: '{print $2}' |
  sort |
  uniq -c |
  awk '$1 > 1 {print "⚠️ Duplicate entry:", $0}'
}

is_npm_installed() {
    npm list -g --depth=0 "$1" >/dev/null 2>&1 ||
    command -v "$1" >/dev/null 2>&1
}

is_nvm_usable() {
    export NVM_DIR="$(eval echo ~${SUDO_USER:-$USER})/.nvm"; [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
}

reload_nvm() {
    export NVM_DIR="$(eval echo ~${SUDO_USER:-$USER})/.nvm"

    if [ -s "$NVM_DIR/nvm.sh" ]; then
        . "$NVM_DIR/nvm.sh"
        nvm use --lts >/dev/null 2>&1 || true
        hash -r
    fi
}

# -----------------------------
# INSTALLER ENGINE
# -----------------------------

gh_asset() {
    local repo="$1"
    local match1="$2"
    local match2="$3"
    local ext="$4"

    curl -s "https://api.github.com/repos/$repo/releases/latest" |
    jq -r --arg m1 "$match1" --arg m2 "$match2" --arg ext "$ext" '
        .assets[]
        | select(.name | test($m1; "i"))
        | select(.name | test($m2; "i"))
        | select(.name | endswith($ext))
        | .browser_download_url
    ' | head -n1
}

gdrive_download() {
    local file_id="$1"
    local out="$2"

    echo "⬇️ Google Drive download: $file_id"

    # first request (may return confirm page)
    curl -L -c /tmp/gcookie -s \
      "https://drive.google.com/uc?export=download&id=$file_id" \
      > /tmp/gpage.html

    # extract confirm token if present
    CONFIRM=$(grep -o 'confirm=[^&"]*' /tmp/gpage.html | head -n1 | cut -d= -f2)

    if [ -n "$CONFIRM" ]; then
        curl -L -b /tmp/gcookie \
          "https://drive.google.com/uc?export=download&confirm=$CONFIRM&id=$file_id" \
          -o "$out"
    else
        curl -L \
          "https://drive.google.com/uc?export=download&id=$file_id" \
          -o "$out"
    fi

    [ -s "$out" ]
}

install_engine() {
    local name="$1"
    shift
    local url="$1"
    local type="$2"
    local dest="$3"

    echo "⬇️ Installing $name"

    mkdir -p "$dest"

    case "$type" in
        appimage)
            safe_wget "$url" "$dest/$name.AppImage" || return 0
            chmod +x "$dest/$name.AppImage"
            register_bin "$name" "$dest/$name.AppImage"
        ;;

        zip)
            safe_wget "$url" "$TMP_DIR/$name.zip" || return 0
            unzip -o "$TMP_DIR/$name.zip" -d "$dest" || return 0
        ;;

        tar.gz)
            safe_wget "$url" "$TMP_DIR/$name.tar.gz" || return 0
            tar -xzf "$TMP_DIR/$name.tar.gz" -C "$dest" || return 0
        ;;

        tar.bz2)
            safe_wget "$url" "$TMP_DIR/$name.tar.bz2" || return 0
            tar -xjf "$TMP_DIR/$name.tar.bz2" -C "$dest" || return 0
        ;;
    esac
}

# -------------------------------------------------------------------------------------------------------------------------------------------------
# REUSABLE FUNCTIONS
# -------------------------------------------------------------------------------------------------------------------------------------------------

get_godot_export_template_url() {
    local JSON="$1"
    local VER="$2"
    local MONO="$3"

    echo "$JSON" | jq -r --arg ver "$VER" --arg mono "$MONO" "
        (if type == \"array\" then . else [.] end)
        | [
            .[]
            | select(\$ver == \"\" or (.tag_name | contains(\$ver)))
            | .assets[]?
            | select(.name? != null)
            | select(.name | test(\"export_templates\"))
            | select(\$mono == \"\" or (.name | test(\"mono\"; \"i\")))
            | .browser_download_url
        ]
        | first // empty
    "
}

godot_export_templates(){
    mkdir -p "$TMP_DIR"

    local APP="$1"
    local PROJECT="$2"
    local VER="$3"
    local MONO="${4:+.mono}"
    local ALIAS="${5:-$APP}"
    local VERFIX="$6"

    local API="https://api.github.com/repos/$PROJECT/releases"
    local API_LATEST="$API"/latest
    
    echo "🌐 Fetching $APP export templates..."

    # GitHub's actual "latest release"
    RELEASE_JSON_LATEST=$(curl -fsSL "$API_LATEST")
    LATEST_VERSION=$(echo "$RELEASE_JSON_LATEST" | jq -r ".tag_name // empty")
    
    # LATEST_DOWNLOAD_URL=$(echo "$RELEASE_JSON_LATEST" | jq -r "
    #   [.assets[]?
    #    | select(.name? != null)
    #    | select(.name | test(\"export_templates\"))
    #    | .browser_download_url]
    #   | first // empty
    # ")
    LATEST_DOWNLOAD_URL=$(get_godot_export_template_url "$RELEASE_JSON_LATEST" "" "$MONO")
    
    # First release returned by the releases API
    RELEASE_JSON=$(curl -fsSL "$API")
    FIRST_VERSION=$(echo "$RELEASE_JSON" | jq -r ".[0].tag_name // empty")
    # FIRST_DOWNLOAD_URL=$(echo "$RELEASE_JSON" | jq -r "
    #   .[]
    #   | .assets[]?
    #   | select(.name? != null)
    #   | select(.name | test(\"export_templates\"))
    #   | .browser_download_url
    #   | first
    # ")
    FIRST_DOWNLOAD_URL=$(get_godot_export_template_url "$RELEASE_JSON" "" "$MONO")
    
    # Release matching the version passed in $VER
    FIXED_VERSION=$(echo "$RELEASE_JSON" | jq -r --arg ver "$VER" '
        [.[] | select(.tag_name | contains($ver))] | first | .tag_name // empty
    ')
    # FIXED_DOWNLOAD_URL=$(echo "$RELEASE_JSON" | jq -r --arg ver "$VER" "
    #   [.[] 
    #    | select(.tag_name | contains(\$ver))
    #    | .assets[]?
    #    | select(.name? != null)
    #    | select(.name | test(\"export_templates\"))
    #    | .browser_download_url]
    #   | first // empty
    # ")
    FIXED_DOWNLOAD_URL=$(get_godot_export_template_url "$RELEASE_JSON" "$VER" "$MONO")
    
    #Additional stripping logic
    LATEST_VERSION=$(echo "$LATEST_VERSION" | sed -E 's/^[^0-9]*//; s/-/./g')
    LATEST_VERSION="${LATEST_VERSION}${MONO:+$MONO}"
    LATEST_VERSION="${LATEST_VERSION}${VERFIX:+$VERFIX}"
    FIRST_VERSION=$(echo "$FIRST_VERSION" | sed -E 's/^[^0-9]*//; s/-/./g')
    FIRST_VERSION="${FIRST_VERSION}${MONO:+$MONO}"
    FIRST_VERSION="${FIRST_VERSION}${VERFIX:+$VERFIX}"
    FIXED_VERSION=$(echo "$FIXED_VERSION" | sed -E 's/^[^0-9]*//; s/-/./g')
    FIXED_VERSION="${FIXED_VERSION}${MONO:+$MONO}"
    FIXED_VERSION="${FIXED_VERSION}${VERFIX:+$VERFIX}"
    
    # detect installed Godot version
    INSTALLED_VERSION_RAW=$($APP --version 2>/dev/null || true)

    # normalize: 4.7.stable.official.xxxxx → 4.7.stable
    if [ -n "$INSTALLED_VERSION_RAW" ]; then
        INSTALLED_VERSION=$(echo "$INSTALLED_VERSION_RAW" | sed 's/\.official.*//')
        INSTALLED_VERSION="${INSTALLED_VERSION%% *}"
        INSTALLED_VERSION_TAG=$(echo "$INSTALLED_VERSION" | sed -E 's/^([0-9]+\.[0-9]+\.[0-9]+).*/\1/')
    else
        INSTALLED_VERSION=""
    fi

    # INSTALLED_DOWNLOAD_URL=$(echo "$RELEASE_JSON" | jq -r --arg ver "$INSTALLED_VERSION" "
    #   [.[] 
    #    | select(.tag_name | contains(\$ver))
    #    | .assets[]?
    #    | select(.name? != null)
    #    | select(.name | test(\"export_templates\"))
    #    | .browser_download_url]
    #   | first // empty
    # ")
    INSTALLED_DOWNLOAD_URL=$(get_godot_export_template_url "$RELEASE_JSON" "$INSTALLED_VERSION_TAG" "$MONO")
    
    # decide version
    if [ "$FORCE_UPDATE" -eq 1 ]; then
        VERSION="${LATEST_VERSION:-$FIRST_VERSION}"
        TEMPLATE_URL="${LATEST_DOWNLOAD_URL:-$FIRST_DOWNLOAD_URL}"
    else
        VERSION="$INSTALLED_VERSION"
        TEMPLATE_URL="$INSTALLED_DOWNLOAD_URL"
    fi

    # fallback
    if [ -z "$VERSION" ] || [ "$VERSION" = "-" ]; then
        VERSION="${FIXED_VERSION:-${LATEST_VERSION:-${FIRST_VERSION:-$INSTALLED_VERSION}}}"
        TEMPLATE_URL="${FIXED_DOWNLOAD_URL:-${LATEST_DOWNLOAD_URL:-${FIRST_DOWNLOAD_URL:-$INSTALLED_DOWNLOAD_URL}}}"
    fi
    
    #if VER is passed use it
    if [ -n "$VER" ]; then
        VERSION="$FIXED_VERSION"
        TEMPLATE_URL="$FIXED_DOWNLOAD_URL"
    fi

    if [[ "$VERSION" == 3.* ]]; then
        TMPL_PREFIX=""
    else
        TMPL_PREFIX="export_"
    fi
    
    TMPL_DIR="${TMPL_PREFIX}templates"
    TEMPLATE_DIR="$HOME/.local/share/$ALIAS/$TMPL_DIR/$VERSION"

    # skip if already installed
    if [ "$FORCE_UPDATE" -eq 0 ] && [ -d "$TEMPLATE_DIR" ] && [ "$(ls -A "$TEMPLATE_DIR" 2>/dev/null)" ]; then
        echo "✅ Already installed for $VERSION"
        return 0
    fi
    
    echo "⬇️ Searching $APP export templates for $VERSION"
    
    # TEMPLATE_URL=$(echo "$RELEASE_JSON" | jq -r "
    #   .[]
    #   | .assets[]?
    #   | select(.name? != null)
    #   | select(.name | test(\"export_templates\"))
    #   | .browser_download_url
    # " | head -n 1)
    
    if [ -z "$TEMPLATE_URL" ]; then
        echo "⚠️ No export templates found in GitHub releases"
        echo "📦 Available assets (first release):"
        echo "$RELEASE_JSON" | jq -r ".[0].assets[].name? // empty"
        return 1
    fi
    
    echo "⬇️ Downloading: $TEMPLATE_URL"
    
    TEMPLATE_FILE="$TMP_DIR"/"$APP"_templates.tpz

    # Clean Template URL
    TEMPLATE_URL="$(printf '%s' "$TEMPLATE_URL" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    
    safe_wget "$TEMPLATE_URL" "$TEMPLATE_FILE" || {
        echo "⚠️ Download failed"
        return 1
    }
    
    mkdir -p "$TEMPLATE_DIR"
    
    unzip -o "$TEMPLATE_FILE" -d "$TEMPLATE_DIR" || {
        echo "⚠️ Unzip failed"
        return 1
    }

    # Godot .tpz archives may contain a top-level templates/ directory.
    # Move its contents directly into TEMPLATE_DIR.
    if [ -d "$TEMPLATE_DIR/templates" ]; then
        echo "📂 Flattening templates directory..."
    
        mv "$TEMPLATE_DIR/templates/"* "$TEMPLATE_DIR/" 2>/dev/null || true
        mv "$TEMPLATE_DIR/templates/".[!.]* "$TEMPLATE_DIR/" 2>/dev/null || true
        mv "$TEMPLATE_DIR/templates/"..?* "$TEMPLATE_DIR/" 2>/dev/null || true
    
        rmdir "$TEMPLATE_DIR/templates" 2>/dev/null || true
    fi    
    
    echo "✅ Installed $APP templates for $VERSION"
}

godot_export_templates_latest(){
    godot_export_templates godot "godotengine/godot"
}

GODOT3_VERSION="3.6.3"

godot_export_templates_v3(){
    godot_export_templates godot3 "godotengine/godot" "$GODOT3_VERSION" "" "godot"
}

godot_export_templates_mono(){
    godot_export_templates godotnet "godotengine/godot" "" "mono" "godot"
}

redot_export_templates_latest(){
    godot_export_templates redot "redot-engine/redot-engine"
}

blazium_export_templates_latest(){
    godot_export_templates blazium "blazium-games/blazium" "" "" "" ".release"
}

faster_godot_export_templates_latest(){
    godot_export_templates faster-godot "vorvek/faster-godot"
}

# -----------------------------

install_tal_vst_from_url() {
    local URL="$1"
    local ZIP_NAME
    local EXTRACT_DIR

    ZIP_NAME="$(basename "$URL")"
    EXTRACT_DIR="$TMP_DIR/${ZIP_NAME%.zip}"

    echo "⬇️ Downloading $(basename "$URL" .zip)..."

    safe_wget "$URL" "$TMP_DIR/$ZIP_NAME" || {
        echo "⚠️ Download failed"
        return 1
    }

    mkdir -p "$EXTRACT_DIR"

    unzip -q "$TMP_DIR/$ZIP_NAME" -d "$EXTRACT_DIR" || {
        echo "⚠️ Extraction failed"
        return 1
    }

    register_vst "$EXTRACT_DIR"

    echo "✅ $(basename "$URL" .zip) installed"
}

install_tal_vst_from_name() {
    local APP_NAME="$1"
    local URL="https://tal-software.com/downloads/plugins/${APP_NAME}_64_linux.zip"
    install_tal_vst_from_url $URL
}



# -----------------------------

uninstall_app() {
    local APP_NAME="$1"

    echo "[uninstall] APP_NAME=$APP_NAME"

    # --------------------------------------------------------
    # Remove symlink/binary
    # --------------------------------------------------------

    echo "[uninstall] Removing /usr/local/bin/$APP_NAME"
    sudo unlink "/usr/local/bin/$APP_NAME" 2>/dev/null || true

    # --------------------------------------------------------
    # Remove desktop entry
    # --------------------------------------------------------

    echo "[uninstall] Removing /usr/share/applications/$APP_NAME.desktop"
    sudo rm -f "/usr/share/applications/$APP_NAME.desktop" 2>/dev/null || true

    # --------------------------------------------------------
    # Remove application directory
    #
    # Applications may be installed under:
    #   $BASE/engine/$APP_NAME
    #   $BASE/tools/$APP_NAME
    # --------------------------------------------------------

    local APP_DIR

    for APP_DIR in \
        "$BASE/engine/$APP_NAME" \
        "$BASE/tools/$APP_NAME"
    do
        if [[ -e "$APP_DIR" ]]; then
            echo "[uninstall] Removing $APP_DIR"
            rm -rf "$APP_DIR" 2>/dev/null || true
        fi
    done

    # --------------------------------------------------------
    # Try APT
    # --------------------------------------------------------

    echo "[uninstall] Trying apt..."

    if command -v apt >/dev/null 2>&1; then
        sudo apt remove -y "$APP_NAME" 2>/dev/null || true
    fi

    # --------------------------------------------------------
    # Try Flatpak
    # --------------------------------------------------------

    echo "[uninstall] Trying flatpak..."

    if command -v flatpak >/dev/null 2>&1; then
        flatpak uninstall -y "$APP_NAME" 2>/dev/null || true
    fi

    # --------------------------------------------------------
    # Try Snap
    # --------------------------------------------------------

    echo "[uninstall] Trying snap..."

    if command -v snap >/dev/null 2>&1; then
        sudo snap remove "$APP_NAME" 2>/dev/null || true
    fi

    echo "[uninstall] Finished"
    return 0
}

# -----------------------------


# -------------------------------------------------------------------------------------------------------------------------------------------------
# ITCH.IO DOWNLOADER
# -------------------------------------------------------------------------------------------------------------------------------------------------

itchio_parser_py() {
    cat <<'PY'
import sys
from html.parser import HTMLParser

html_file = sys.argv[1]
download_text = sys.argv[2].replace("**", "").strip()

print(f"[python] HTML_FILE={html_file}", file=sys.stderr)
print(f"[python] DOWNLOAD_TEXT={download_text!r}", file=sys.stderr)

with open(html_file, "r", encoding="utf-8", errors="replace") as f:
    html = f.read()

print(f"[python] Read {len(html)} bytes from HTML", file=sys.stderr)


class ItchParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)

        self.depth = 0
        self.upload = None
        self.upload_depth = None
        self.result = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        classes = set((attrs.get("class") or "").split())

        # ------------------------------------------------------------
        # Enter .upload
        # ------------------------------------------------------------
        if (
            tag == "div"
            and "upload" in classes
            and self.upload is None
        ):
            self.upload = {
                "depth": self.depth,
                "upload_id": None,
            }

            self.upload_depth = self.depth

            print(
                f"[python] ENTER .upload depth={self.depth}",
                file=sys.stderr
            )

        # ------------------------------------------------------------
        # Everything below this point is evaluated while inside
        # the current .upload.
        # ------------------------------------------------------------
        if self.upload is not None:

            # --------------------------------------------------------
            # Find upload ID
            # --------------------------------------------------------
            if tag == "a" and "download_btn" in classes:
                print(
                    f"[python] Found .download_btn: {attrs}",
                    file=sys.stderr
                )

                for key in (
                    "data-upload_id",
                    "data-upload-id",
                    "upload_id",
                    "upload-id",
                ):
                    if key in attrs:
                        value = attrs[key]

                        print(
                            f"[python] Found {key}={value!r}",
                            file=sys.stderr
                        )

                        if value:
                            self.upload["upload_id"] = value
                            break

                print(
                    f"[python] Current upload_id="
                    f"{self.upload['upload_id']!r}",
                    file=sys.stderr
                )

            # --------------------------------------------------------
            # Find upload title
            # --------------------------------------------------------
            if tag == "strong":
                title = attrs.get("title", "")

                print(
                    f"[python] Found <strong> title={title!r}",
                    file=sys.stderr
                )

                if title:
                    title_matches = (
                        download_text.casefold()
                        in title.casefold()
                    )

                    print(
                        f"[python] Checking title: "
                        f"'{download_text}' in '{title}' "
                        f"=> {title_matches}",
                        file=sys.stderr
                    )

                    if title_matches:
                        upload_id = self.upload["upload_id"]

                        print(
                            f"[python] MATCHED TITLE",
                            file=sys.stderr
                        )

                        print(
                            f"[python] upload_id for matched "
                            f".upload = {upload_id!r}",
                            file=sys.stderr
                        )

                        if upload_id:
                            self.result = upload_id

                            print(
                                f"[python] RESULT={self.result}",
                                file=sys.stderr
                            )

        # Always update depth AFTER processing the start tag.
        self.depth += 1

    def handle_endtag(self, tag):
        self.depth -= 1

        # Leave the .upload when we reach its original depth.
        if (
            tag == "div"
            and self.upload is not None
            and self.depth == self.upload["depth"]
        ):
            print(
                f"[python] LEAVE .upload "
                f"upload_id={self.upload['upload_id']!r}",
                file=sys.stderr
            )

            self.upload = None
            self.upload_depth = None


print("[python] Starting HTML parser...", file=sys.stderr)

parser = ItchParser()
parser.feed(html)

print(
    f"[python] Parser finished, result={parser.result!r}",
    file=sys.stderr
)

if parser.result:
    print(parser.result)
PY
}

itchio_parser_py4() {
    cat <<'PY'
import sys
from html.parser import HTMLParser

html_file = sys.argv[1]
download_text = sys.argv[2]

download_text = download_text.replace("**", "").strip()

print(f"[python] HTML_FILE={html_file}", file=sys.stderr)
print(f"[python] DOWNLOAD_TEXT={download_text!r}", file=sys.stderr)

with open(html_file, "r", encoding="utf-8", errors="replace") as f:
    html = f.read()

print(f"[python] Read {len(html)} bytes from HTML", file=sys.stderr)


class ItchParser(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)

        self.depth = 0
        self.upload = None
        self.result = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        classes = set((attrs.get("class") or "").split())

        # Start of:
        #
        # <div class="upload">
        #
        if tag == "div" and "upload" in classes:
            self.upload = {
                "depth": self.depth,
                "upload_id": None,
            }

            print(
                f"[python] Found .upload at depth {self.depth}",
                file=sys.stderr
            )

            return

        # Find the download button inside this upload:
        #
        # <a class="button download_btn"
        #    data-upload_id="13624211">
        #
        if (
            self.upload is not None
            and tag == "a"
            and "download_btn" in classes
        ):
            print(
                f"[python] Found .download_btn: {attrs}",
                file=sys.stderr
            )

            for key in (
                "data-upload_id",
                "data-upload-id",
                "upload_id",
                "upload-id",
            ):
                value = attrs.get(key)

                if value:
                    self.upload["upload_id"] = value

                    print(
                        f"[python] Found upload ID using "
                        f"{key}: {value}",
                        file=sys.stderr
                    )

                    break

        # Find:
        #
        # <strong title="">
        #
        if (
            self.upload is not None
            and tag == "strong"
        ):
            title = attrs.get("title", "")

            print(
                f"[python] Found <strong>, title={title!r}",
                file=sys.stderr
            )

            if download_text.casefold() in title.casefold():
                print(
                    f"[python] MATCH: {download_text!r} "
                    f"is in {title!r}",
                    file=sys.stderr
                )

                upload_id = self.upload["upload_id"]

                if upload_id:
                    self.result = upload_id

                    print(
                        f"[python] FOUND UPLOAD_ID={upload_id}",
                        file=sys.stderr
                    )

                else:
                    print(
                        "[python] ERROR: matching title has no "
                        "upload ID",
                        file=sys.stderr
                    )

        self.depth += 1

    def handle_endtag(self, tag):
        self.depth -= 1

        # We have left the .upload container.
        if (
            self.upload is not None
            and self.depth <= self.upload["depth"]
        ):
            print(
                f"[python] Leaving .upload "
                f"(upload_id={self.upload['upload_id']})",
                file=sys.stderr
            )

            # Don't discard the result once we've found it.
            if self.result is None:
                self.upload = None


print("[python] Starting HTML parser...", file=sys.stderr)

parser = ItchParser()
parser.feed(html)

if parser.result:
    print(
        f"[python] Returning upload ID: {parser.result}",
        file=sys.stderr
    )

    # IMPORTANT:
    # stdout contains ONLY the value Bash should capture.
    print(parser.result)
else:
    print(
        "[python] No matching upload ID found",
        file=sys.stderr
    )
PY
}

# -----------------------------

get_itchio_url() {
    local URL="$1"
    local DOWNLOAD_TEXT="$2"

    local APP_NAME="${3:-}"
    if [[ -z "$APP_NAME" ]]; then
        APP_NAME="${URL%/}"
        APP_NAME="${APP_NAME##*/}"
        APP_NAME="${APP_NAME%%\?*}"
        APP_NAME="${APP_NAME%%\#*}"
    fi

    local HTML_FILE="${TMP_DIR}/${APP_NAME}.html"

    echo "[get_itchio_url] URL=$URL" >&2
    echo "[get_itchio_url] DOWNLOAD_TEXT=$DOWNLOAD_TEXT" >&2
    echo "[get_itchio_url] HTML_FILE=$HTML_FILE" >&2

    curl -fsSL \
        -A "Mozilla/5.0" \
        "$URL" \
        -o "$HTML_FILE" || {
        echo "[get_itchio_url] ERROR: HTML download failed" >&2
        return 1
    }

    local UPLOAD_ID

    UPLOAD_ID="$(
        itchio_parser_py |
            python3 - "$HTML_FILE" "$DOWNLOAD_TEXT"
    )" || {
        echo "[get_itchio_url] ERROR: parser failed" >&2
        return 1
    }

    echo "[get_itchio_url] UPLOAD_ID=$UPLOAD_ID" >&2

    if [[ -z "$UPLOAD_ID" ]]; then
        echo "[get_itchio_url] ERROR: no upload ID" >&2
        return 1
    fi

    local FILE_URL="${URL%/}/file/${UPLOAD_ID}"
    local RESPONSE

    echo "[get_itchio_url] FILE_URL=$FILE_URL" >&2

    RESPONSE="$(
        curl -fsSL \
            -A "Mozilla/5.0" \
            -X POST \
            "$FILE_URL"
    )" || {
        echo "[get_itchio_url] ERROR: POST failed" >&2
        return 1
    }

    echo "[get_itchio_url] POST completed" >&2

    local GET_URL

    GET_URL="$(
        printf '%s' "$RESPONSE" |
            jq -er '.url'
    )" || {
        echo "[get_itchio_url] ERROR: failed to extract URL" >&2
        return 1
    }

    printf '[get_itchio_url] GET_URL=<%q>\n' "$GET_URL" >&2

    if [[ -z "$GET_URL" ]]; then
        echo "[get_itchio_url] ERROR: empty GET_URL" >&2
        return 1
    fi

    # THE ONLY stdout emitted by this function.
    printf '%s\n' "$GET_URL"
}

# -----------------------------


find_linux_executable() {
    local BASE_DIR="$1"
    local PREFERRED_NAME="$2"

    local APP_BIN=""
    local file_path
    local FILE_INFO
    local BASENAME

    echo "[find_linux_executable] BASE_DIR=$BASE_DIR" >&2
    echo "[find_linux_executable] PREFERRED_NAME=$PREFERRED_NAME" >&2

    while IFS= read -r -d '' file_path; do
        FILE_INFO="$(file -b "$file_path")"

        echo "[find_linux_executable] Checking: $file_path" >&2
        echo "[find_linux_executable] Type: $FILE_INFO" >&2

        if [[ "$FILE_INFO" == ELF* ]]; then
            BASENAME="$(basename "$file_path")"

            echo "[find_linux_executable] ELF found: $file_path" >&2

            # Prefer an ELF whose filename matches the application name.
            if [[ -n "$PREFERRED_NAME" && "$BASENAME" == "$PREFERRED_NAME" ]]; then
                APP_BIN="$file_path"
                echo "[find_linux_executable] Preferred executable found: $APP_BIN" >&2
                break
            fi

            # Otherwise remember the first ELF we find.
            if [[ -z "$APP_BIN" ]]; then
                APP_BIN="$file_path"
            fi
        fi
    done < <(
        find "$BASE_DIR" -type f -print0
    )

    if [[ -z "$APP_BIN" ]]; then
        echo "[find_linux_executable] No ELF executable found" >&2
        return 1
    fi

    echo "[find_linux_executable] Returning: $APP_BIN" >&2
    printf '%s\n' "$APP_BIN"
}

# -----------------------------

download_and_register_app_legacy() {
    local GET_URL="$1"
    local APP_NAME="$2"
    local APP_TITLE="$3"
    local APP_BASE="$4"
    local APP_PATH="$5"
    local ALT_ICON_PATH="$6"
    local APP_CATEGORY="${7:-Development;GameDev;}"
    local APP_BIN_PARAMS="$8"
    local APP_WMC="$9"

    local DOWNLOAD_DIR="$TMP_DIR/$APP_NAME"
    local DOWNLOAD_FILE="$DOWNLOAD_DIR/download"
    local FOUND_APPIMAGE=""
    local FILE_TYPE=""
    local EXTRACTED_DIR="$DOWNLOAD_DIR/extracted"
    local APP_BIN=""

    echo "[download] APP_NAME=$APP_NAME"
    echo "[download] APP_TITLE=$APP_TITLE"
    echo "[download] APP_BASE=$APP_BASE"
    echo "[download] APP_PATH=$APP_PATH"
    echo "[download] DOWNLOAD_DIR=$DOWNLOAD_DIR"

    # --------------------------------------------------------
    # Download
    # --------------------------------------------------------

    # rm -rf "$DOWNLOAD_DIR"
    mkdir -p "$DOWNLOAD_DIR"

    echo "[download] Downloading..."

    safe_wget "$GET_URL" "$DOWNLOAD_FILE" || {
        echo "⚠️ $APP_TITLE download failed"
        return 1
    }

    echo "[download] Download completed: $DOWNLOAD_FILE"

    # --------------------------------------------------------
    # Determine downloaded file type
    # --------------------------------------------------------

    FILE_TYPE="$(file -b "$DOWNLOAD_FILE")"

    echo "[download] FILE_TYPE=$FILE_TYPE"

    if [[ "$FILE_TYPE" == *"AppImage"* ]]; then

        echo "[download] Download is an AppImage"

        FOUND_APPIMAGE="$DOWNLOAD_FILE"

    elif [[ "$FILE_TYPE" == *"Zip archive"* ||
            "$FILE_TYPE" == *"ZIP archive"* ]] ||
         unzip -t "$DOWNLOAD_FILE" >/dev/null 2>&1; then

        echo "[download] Download is a ZIP archive"

        rm -rf "$EXTRACTED_DIR"
        mkdir -p "$EXTRACTED_DIR"

        echo "[download] Extracting to $EXTRACTED_DIR"

        unzip -q "$DOWNLOAD_FILE" -d "$EXTRACTED_DIR" || {
            echo "⚠️ Failed to extract $APP_TITLE"
            return 1
        }

        echo "[download] ZIP extraction completed"

        FOUND_APPIMAGE="$(
            find "$EXTRACTED_DIR" \
                -type f \
                \( -iname "*.AppImage" -o -iname "*.appimage" \) \
                -print -quit
        )"

        if [[ -n "$FOUND_APPIMAGE" ]]; then
            echo "[download] Found AppImage: $FOUND_APPIMAGE"
        else
            echo "[download] No AppImage found in ZIP"
        fi

    else

        echo "⚠️ Unknown downloaded file type: $FILE_TYPE"
        return 1

    fi

    # --------------------------------------------------------
    # AppImage route
    #
    # Applies to both:
    #   - directly downloaded AppImage
    #   - AppImage found inside ZIP
    # --------------------------------------------------------

    if [[ -n "$FOUND_APPIMAGE" ]]; then

        echo "[download] Processing as AppImage"

        safe_exists "$APP_PATH" || {
            rm -rf "$APP_BASE"
            mkdir -p "$APP_BASE"
        }

        echo "[download] Moving AppImage:"
        echo "[download]   $FOUND_APPIMAGE"
        echo "[download]   -> $APP_PATH"

        mv "$FOUND_APPIMAGE" "$APP_PATH" || {
            echo "⚠️ Failed to move AppImage to $APP_PATH"
            return 1
        }

        extract_appimage_icon "$APP_PATH" || {
            if [[ -n "$ALT_ICON_PATH" ]]; then
                safe_wget \
                    "$ALT_ICON_PATH" \
                    "$APP_BASE/icon.png" || {
                    echo "⚠️ Failed to download $APP_TITLE icon"
                }
            fi
        }

        register_bin "$APP_NAME" "$APP_PATH" "$APP_TITLE" "$APP_CATEGORY" "$APP_BIN_PARAMS" "$APP_WMC"

        return $?
    fi

    # --------------------------------------------------------
    # Non-AppImage route
    # --------------------------------------------------------

    echo "[download] Processing as non-AppImage application"

    rm -rf "$APP_BASE"

    mkdir -p "$(dirname "$APP_BASE")"

    echo "[download] Moving extracted application:"
    echo "[download]   $EXTRACTED_DIR"
    echo "[download]   -> $APP_BASE"

    # mv "$EXTRACTED_DIR" "$APP_BASE" || {
    #     echo "⚠️ Failed to move application to $APP_BASE"
    #     return 1
    # }
    local SUBDIRS=("$EXTRACTED_DIR"/*/)
    
    if [[ ${#SUBDIRS[@]} -eq 1 ]]; then
        mv "${SUBDIRS[0]}" "$APP_BASE" || {
            echo "⚠️ Failed to move application to $APP_BASE"
            return 1
        }
    else
        mv "$EXTRACTED_DIR" "$APP_BASE" || {
            echo "⚠️ Failed to move application to $APP_BASE"
            return 1
        }
    fi    

    if [[ -n "$ALT_ICON_PATH" ]]; then
        safe_wget \
            "$ALT_ICON_PATH" \
            "$APP_BASE/icon.png" || {
            echo "⚠️ Failed to download $APP_TITLE icon"
        }
    fi

    APP_BIN="$(find_linux_executable "$APP_BASE" "$APP_NAME")" || {
        echo "⚠️ Could not find executable inside $APP_BASE"
        return 1
    }

    echo "[download] APP_BIN=$APP_BIN"

    register_bin "$APP_NAME" "$APP_BIN" "$APP_TITLE" "$APP_CATEGORY" "$APP_BIN_PARAMS" "$APP_WMC"
}

# -----------------------------

# ============================================================
# Detect whether a file is an AppImage
# ============================================================

is_appimage() {
    local FILE="$1"

    # AppImage type 2 magic: "AI\x02" at offset 8
    [[ "$(dd if="$FILE" bs=1 skip=8 count=3 2>/dev/null)" == $'AI\x02' ]]
}


# ============================================================
# Find an AppImage recursively inside a directory
# ============================================================

find_appimage() {
    local SEARCH_DIR="$1"
    local FILE_PATH

    while IFS= read -r -d '' FILE_PATH; do
        if is_appimage "$FILE_PATH"; then
            printf '%s\n' "$FILE_PATH"
            return 0
        fi
    done < <(
        find "$SEARCH_DIR" -type f -print0
    )

    return 1
}


# ============================================================
# Extract ZIP archive
# ============================================================

extract_app_archive() {
    local DOWNLOAD_FILE="$1"
    local EXTRACTED_DIR="$2"
    local APP_TITLE="$3"

    echo "[download] Extracting archive" >&2
    echo "[download] EXTRACTED_DIR=$EXTRACTED_DIR" >&2

    rm -rf "$EXTRACTED_DIR"
    mkdir -p "$EXTRACTED_DIR"

    unzip -q "$DOWNLOAD_FILE" -d "$EXTRACTED_DIR" || {
        echo "⚠️ Failed to extract $APP_TITLE" >&2
        return 1
    }

    echo "[download] ZIP extraction completed" >&2
}


# ============================================================
# Prepare downloaded application
#
# Returns through stdout:
#   - AppImage path
#   - extracted directory path
#
# All debug output goes to stderr so it does not become part
# of the returned value when using command substitution.
# ============================================================

prepare_downloaded_app() {
    local DOWNLOAD_FILE="$1"
    local EXTRACTED_DIR="$2"
    local DOWNLOAD_DIR="$3"
    local APP_NAME="$4"
    local APP_TITLE="$5"

    local FILE_TYPE=""
    local FOUND_APPIMAGE=""
    local APPIMAGE_FILE=""

    echo "[prepare] DOWNLOAD_FILE=$DOWNLOAD_FILE" >&2
    echo "[prepare] EXTRACTED_DIR=$EXTRACTED_DIR" >&2
    echo "[prepare] DOWNLOAD_DIR=$DOWNLOAD_DIR" >&2
    echo "[prepare] APP_NAME=$APP_NAME" >&2

    FILE_TYPE="$(file -b "$DOWNLOAD_FILE")"

    echo "[prepare] FILE_TYPE=$FILE_TYPE" >&2

    # --------------------------------------------------------
    # Direct AppImage
    # --------------------------------------------------------

    if is_appimage "$DOWNLOAD_FILE"; then

        echo "[prepare] Download is an AppImage" >&2

        APPIMAGE_FILE="$DOWNLOAD_DIR/${APP_NAME}.AppImage"

        echo "[prepare] Renaming:" >&2
        echo "[prepare]   $DOWNLOAD_FILE" >&2
        echo "[prepare]   -> $APPIMAGE_FILE" >&2

        cp "$DOWNLOAD_FILE" "$APPIMAGE_FILE" || {
            echo "⚠️ Failed to rename AppImage" >&2
            return 1
        }

        # Return the AppImage path.
        printf '%s\n' "$APPIMAGE_FILE"

        return 0
    fi

    # --------------------------------------------------------
    # ZIP archive
    # --------------------------------------------------------

    if [[ "$FILE_TYPE" == *"Zip archive"* ||
          "$FILE_TYPE" == *"ZIP archive"* ]] ||
       unzip -t "$DOWNLOAD_FILE" >/dev/null 2>&1; then

        echo "[prepare] Download is a ZIP archive" >&2

        extract_app_archive \
            "$DOWNLOAD_FILE" \
            "$EXTRACTED_DIR" \
            "$APP_TITLE" || return 1

        # Look for an actual AppImage anywhere inside the
        # extracted directory, including subdirectories.
        FOUND_APPIMAGE="$(find_appimage "$EXTRACTED_DIR")"

        if [[ -n "$FOUND_APPIMAGE" ]]; then

            echo "[prepare] Found AppImage: $FOUND_APPIMAGE" >&2

            # Return the AppImage path.
            printf '%s\n' "$FOUND_APPIMAGE"

            return 0
        fi

        echo "[prepare] No AppImage found in ZIP" >&2

        # No AppImage, so return the extracted directory.
        printf '%s\n' "$EXTRACTED_DIR"

        return 0
    fi

    # --------------------------------------------------------
    # Unknown file type
    # --------------------------------------------------------

    echo "⚠️ Unknown downloaded file type: $FILE_TYPE" >&2
    return 1
}


# ============================================================
# Install/register AppImage
#
# Applies to both:
#   - directly downloaded AppImage
#   - AppImage found inside ZIP
# ============================================================

install_appimage() {
    local FOUND_APPIMAGE="$1"
    local APP_BASE="$2"
    local ALT_ICON_PATH="$3"
    local APP_NAME="$4"
    local APP_TITLE="$5"
    local APP_CATEGORY="$6"
    local APP_BIN_PARAMS="$7"
    local APP_WMC="$8"

    local APP_PATH="$APP_BASE/${APP_NAME}.AppImage"

    echo "[download] Processing as AppImage"

    # Only remove/recreate APP_BASE when APP_PATH does not
    # already exist.
    safe_exists "$APP_PATH" || {
        rm -rf "$APP_BASE"
        mkdir -p "$APP_BASE"
    }

    echo "[download] Moving AppImage:"
    echo "[download]   $FOUND_APPIMAGE"
    echo "[download]   -> $APP_PATH"

    mv "$FOUND_APPIMAGE" "$APP_PATH" || {
        echo "⚠️ Failed to move AppImage to $APP_PATH"
        return 1
    }

    # Try to extract the icon from the AppImage first.
    # If that fails, use the alternate icon URL.
    extract_appimage_icon "$APP_PATH" || {
        if [[ -n "$ALT_ICON_PATH" ]]; then
            safe_wget \
                "$ALT_ICON_PATH" \
                "$APP_BASE/icon.png" || {
                echo "⚠️ Failed to download $APP_TITLE icon"
            }
        fi
    }

    register_bin \
        "$APP_NAME" \
        "$APP_PATH" \
        "$APP_TITLE" \
        "$APP_CATEGORY" \
        "$APP_BIN_PARAMS" \
        "$APP_WMC"
}


# ============================================================
# Install/register extracted non-AppImage application
# ============================================================

install_extracted_app() {
    local EXTRACTED_DIR="$1"
    local APP_BASE="$2"
    local ALT_ICON_PATH="$3"
    local APP_NAME="$4"
    local APP_TITLE="$5"
    local APP_CATEGORY="$6"
    local APP_BIN_PARAMS="$7"
    local APP_WMC="$8"

    local SUBDIRS
    local APP_BIN

    echo "[download] Processing as non-AppImage application"

    # Always recreate APP_BASE for the extracted application.
    rm -rf "$APP_BASE"

    mkdir -p "$(dirname "$APP_BASE")"

    echo "[download] Moving extracted application:"
    echo "[download]   $EXTRACTED_DIR"
    echo "[download]   -> $APP_BASE"

    # If the ZIP contains exactly one top-level directory,
    # use that directory as APP_BASE.
    #
    # Otherwise move the entire extracted directory to APP_BASE.
    SUBDIRS=("$EXTRACTED_DIR"/*/)

    if [[ ${#SUBDIRS[@]} -eq 1 ]]; then

        mv "${SUBDIRS[0]}" "$APP_BASE" || {
            echo "⚠️ Failed to move application to $APP_BASE"
            return 1
        }

    else

        mv "$EXTRACTED_DIR" "$APP_BASE" || {
            echo "⚠️ Failed to move application to $APP_BASE"
            return 1
        }

    fi

    # There is no AppImage from which to extract an icon,
    # so use the alternate icon if one was provided.
    if [[ -n "$ALT_ICON_PATH" ]]; then
        safe_wget \
            "$ALT_ICON_PATH" \
            "$APP_BASE/icon.png" || {
            echo "⚠️ Failed to download $APP_TITLE icon"
        }
    fi

    # Find the actual Linux ELF executable, including
    # executables located inside subdirectories.
    APP_BIN="$(find_linux_executable "$APP_BASE" "$APP_NAME")" || {
        echo "⚠️ Could not find executable inside $APP_BASE"
        return 1
    }

    echo "[download] APP_BIN=$APP_BIN"

    register_bin \
        "$APP_NAME" \
        "$APP_BIN" \
        "$APP_TITLE" \
        "$APP_CATEGORY" \
        "$APP_BIN_PARAMS" \
        "$APP_WMC"
}


# ============================================================
# Main reusable download/install function
# ============================================================

download_and_register_app() {
    local GET_URL="$1"
    local APP_NAME="$2"
    local APP_TITLE="$3"
    local APP_BASE="$4"
    local ALT_ICON_PATH="$5"
    local APP_CATEGORY="${6:-Development;GameDev;}"
    local APP_BIN_PARAMS="$7"
    local APP_WMC="$8"

    local DOWNLOAD_DIR="$TMP_DIR/$APP_NAME"
    local DOWNLOAD_FILE="$DOWNLOAD_DIR/download"
    local EXTRACTED_DIR="$DOWNLOAD_DIR/extracted"
    local APP_CONTENT=""

    echo "[download] APP_NAME=$APP_NAME"
    echo "[download] APP_TITLE=$APP_TITLE"
    echo "[download] APP_BASE=$APP_BASE"
    echo "[download] APP_PATH=$APP_PATH"
    echo "[download] DOWNLOAD_DIR=$DOWNLOAD_DIR"

    # --------------------------------------------------------
    # Download
    # --------------------------------------------------------

    mkdir -p "$DOWNLOAD_DIR"

    safe_wget "$GET_URL" "$DOWNLOAD_FILE" || {
        echo "⚠️ $APP_TITLE download failed"
        return 1
    }

    echo "[download] Download completed: $DOWNLOAD_FILE"

    # --------------------------------------------------------
    # Determine downloaded content
    #
    # prepare_downloaded_app returns the resulting path through
    # stdout. Its debug output goes to stderr, so it remains
    # visible while APP_CONTENT receives only the path.
    # --------------------------------------------------------

    APP_CONTENT="$(
        prepare_downloaded_app \
            "$DOWNLOAD_FILE" \
            "$EXTRACTED_DIR" \
            "$DOWNLOAD_DIR" \
            "$APP_NAME" \
            "$APP_TITLE"
    )" || return 1

    echo "[download] APP_CONTENT=$APP_CONTENT"

    # --------------------------------------------------------
    # AppImage route
    #
    # Applies to:
    #   - directly downloaded AppImage
    #   - AppImage found inside ZIP
    # --------------------------------------------------------

    if is_appimage "$APP_CONTENT"; then

        install_appimage \
            "$APP_CONTENT" \
            "$APP_BASE" \
            "$ALT_ICON_PATH" \
            "$APP_NAME" \
            "$APP_TITLE" \
            "$APP_CATEGORY" \
            "$APP_BIN_PARAMS" \
            "$APP_WMC"

        return $?
    fi

    # --------------------------------------------------------
    # Non-AppImage route
    #
    # APP_CONTENT is the extracted directory.
    # --------------------------------------------------------

    install_extracted_app \
        "$APP_CONTENT" \
        "$APP_BASE" \
        "$ALT_ICON_PATH" \
        "$APP_NAME" \
        "$APP_TITLE" \
        "$APP_CATEGORY" \
        "$APP_BIN_PARAMS" \
        "$APP_WMC"
}

# -----------------------------

download_from_itchio() {
    local URL="$1"
    local DOWNLOAD_TEXT="$2"
    local APP_TYPE="${3:-engines}"

    local APP_NAME="$4"
    if [[ -z "$APP_NAME" ]]; then
        APP_NAME="${URL%/}"
        APP_NAME="${APP_NAME##*/}"
        APP_NAME="${APP_NAME%%\?*}"
        APP_NAME="${APP_NAME%%\#*}"
    fi    

    local APP_TITLE="${5:-${APP_NAME}}"

    local ALT_ICON_PATH="$6"

    local APP_CATEGORY="${7:-Development;GameDev;}"
    local APP_BIN_PARAMS="$8"
    local APP_WMC="$9"
    
    echo >&2
    echo "========== download_from_itchio ==========" >&2
    echo "[download_from_itchio] URL=$URL" >&2
    echo "[download_from_itchio] DOWNLOAD_TEXT=$DOWNLOAD_TEXT" >&2

    local GET_URL

    echo "[download_from_itchio] Calling get_itchio_url..." >&2

    GET_URL="$(get_itchio_url "$URL" "$DOWNLOAD_TEXT" "$APP_NAME")"

    local STATUS=$?

    echo "[download_from_itchio] get_itchio_url exit status=$STATUS" >&2
    echo "[download_from_itchio] GET_URL=$GET_URL" >&2

    if [[ $STATUS -ne 0 ]]; then
        echo "[download_from_itchio] ERROR: get_itchio_url failed" >&2
        return "$STATUS"
    fi

    if [[ -z "$GET_URL" ]]; then
        echo "[download_from_itchio] ERROR: GET_URL is empty" >&2
        return 1
    fi

    echo "[download_from_itchio] Calling safe_wget..." >&2
    echo "[download_from_itchio] safe_wget URL=$GET_URL" >&2

    local APP_BASE="${BASE}/${APP_TYPE}/${APP_NAME}"
    

     download_and_register_app \
            "$GET_URL" \
            "$APP_NAME" \
            "$APP_TITLE" \
            "$APP_BASE" \
            "$ALT_ICON_PATH" \
            "$APP_CATEGORY" \
            "$APP_BIN_PARAMS" \
            "$APP_WMC"
}

whimtale_download() {
    download_from_itchio \
        "https://ctjs.itch.io/whimtale" \
        "Linux x64" \
        "" \
        "whimtale" \
        "Whimtale"
}

ogmo_download() {
    download_from_itchio \
        "https://ogmoeditor.itch.io/editor" \
        "Ogmo Editor (amd64)" \
        "tools" \
        "ogmoeditor" \
        "Ogmo Editor" \
        "https://avatars.githubusercontent.com/u/55803837?s=200&v=4" \
        "Graphics;"
}


# -------------------------------------------------------------------------------------------------------------------------------------------------

# -----------------------------
# INIT
# -----------------------------

init() {

    echo "========================================="
    echo "🎮 Game Dev Studio Installer (Ubuntu)"
    echo "========================================="
    
    BASE="/opt/gamedev"
    BIN="/usr/local/bin"
    
    if [[ "$LIST_STEPS" -ne 1 ]]; then
        # Create base directories as root
        sudo mkdir -p "$BASE"
        sudo mkdir -p "$BIN"
        
        # Create tmp
        sudo mkdir -p "$TMP_DIR"

        # Take ownership
        ownership
    fi

    # Now create subfolders as normal user (no sudo needed)
    mkdir -p "$BASE"/{engines,tools}
    
}

prep(){
    
    # -----------------------------
    # SYSTEM FLOW
    # -----------------------------
    
    run_step "apt" "APT Update" "first_run" '
        sudo apt update -y
        set_first_run
    '
    
    if [[ "$RUN_UPGRADE_STEP" -eq 1 ]]; then
    run_step "upgrade" "APT Upgrade" "true" '
    sudo apt upgrade -y
    '
    fi
    
    run_step "deps" "System Dependencies Install" \
    "is_ok git curl wget unzip jq pv flatpak dotnet python3 pipx" '
    # 1. System & Repository Management (Crucial for finding other packages)
    sudo apt install -y software-properties-common
    
    # 2. Network & Core Data Retrieval (Needed to download external files)
    sudo apt install -y curl
    sudo apt install -y wget
    sudo apt install -y gnupg
    sudo apt install -y git
    
    # 3. Base Compilation & System Libraries (Provides core development headers)
    sudo apt install -y build-essential
    sudo apt install -y libfuse2
    sudo apt install -y libsdl2-dev
    sudo apt install -y libsdl2-image-dev
    sudo apt install -y ntfs-3g
    sudo apt install -y g++ 

    # 4. Python Environment (Best to build on top of core compilers)
    sudo apt install -y python3
    sudo apt install -y python3-pip
    sudo apt install -y python3-venv
    sudo apt install -y python3-tk
    sudo apt install -y pipx
    pipx ensurepath
    
    # 5. Alternative Package & File Managers
    sudo apt install -y flatpak
    sudo apt install -y exfatprogs
    
    # 6. File & Text Utilities
    sudo apt install -y unzip
    sudo apt install -y jq
    
    # 7. System Monitoring & GUI Tools (Rely heavily on text/file utilities)
    sudo apt install -y inotify-tools
    sudo apt install -y pv
    sudo apt install -y zenity
    sudo apt install -y papirus-icon-theme
    sudo apt install -y plank

    # 8. dotnet
    # sudo apt install -y dotnet-runtime-8.0
    sudo apt install -y dotnet-sdk-8.0
    sudo apt install -y dotnet-sdk-10.0

    # 9. clang
    sudo apt install -y make
    sudo apt install -y clang
    sudo apt install -y libvulkan-dev
    sudo apt install -y libgtk-3-dev
    sudo apt install -y libssl-dev
    sudo apt install -y libxi-dev
    sudo apt install -y libxrandr-dev
    sudo apt install -y libxcursor-dev
    sudo apt install -y libasound2-dev

    #10. Other libraries
    sudo apt install -y libopenal1

    #11. pacstall
    sudo bash -c "$(wget -q https://pacstall.dev/q/install -O -)"
    pacstall -I pacstall
    pacstall -I deskcut-deb
    
'

    run_step "rofi" "Rofi" "is_installed rofi" '
    echo "Installing rofi ..."
    sudo apt install -y rofi
    echo "rofi installed ..."
    
    if [[ ! -d "$TMP_DIR"/rofi-themes-collection ]]; then
        echo "Cloning rofi-themes-collection ..."
        git clone https://github.com/lr-tech/rofi-themes-collection.git "$TMP_DIR"/rofi-themes-collection
    else
        echo "rofi-themes-collection already cloned ..."
    fi
    mkdir -p ~/.local/share/rofi/themes/
    cp -r "$TMP_DIR"/rofi-themes-collection/themes/* ~/.local/share/rofi/themes/

    if [[ ! -d "$TMP_DIR"/rofi-adi1090x ]]; then
        echo "Cloning adi1090x rofi themes ..."
        git clone https://github.com/adi1090x/rofi.git "$TMP_DIR"/rofi-adi1090x
    else
        echo "adi1090x rofi themes already cloned ..."
    fi

    echo "Making the setup executable for adi1090x rofi themes ..."
    chmod +x "$TMP_DIR"/rofi-adi1090x/setup.sh

    ROFI_DIR="$HOME/.config/rofi"

    ROFI_BACKUPDIR="${ROFI_DIR}.${REAL_USER}"
    ROFI_BACKUPDIR_ROOT="${ROFI_DIR}.${USER}"
    
    BACKUP_TS=$(get_timestamp)
    
    BACKUP_DESTDIR="${ROFI_BACKUPDIR}.${BACKUP_TS}"
    BACKUP_DESTDIR_ROOT="${ROFI_BACKUPDIR_ROOT}.${BACKUP_TS}"
    
    if [[ -d "$ROFI_BACKUPDIR" ]]; then
        echo "rofi backup config for adi1090x already exists for $REAL_USER ..."
        mv "$ROFI_BACKUPDIR" "$BACKUP_DESTDIR"
    fi
    
    if [[ -d "$ROFI_BACKUPDIR_ROOT" ]]; then
        echo "rofi backup config for adi1090x already exists for $USER ..."
        mv "$ROFI_BACKUPDIR_ROOT" "$BACKUP_DESTDIR_ROOT"
    fi
    
    if [[ -d "$ROFI_DIR" ]]; then
        echo "rofi config for adi1090x already exists ..."
        mv "$ROFI_DIR" "${BACKUP_DESTDIR}.original"
    fi

    echo "Installing adi1090x rofi themes ..."
    cd "$TMP_DIR"/rofi-adi1090x && ./setup.sh

    ownership

    sudo tee /usr/local/bin/rofiapplauncher << 'EOF'
#!/bin/bash
rofi -show drun -theme ~/.config/rofi/launchers/type-3/style-10.rasi
EOF

    sudo chmod +x /usr/local/bin/rofiapplauncher
    
    create_desktop_entry "rofiapplauncher" "Rofi App Launcher" "" "Other;"

    '

    
    # -----------------------------
    # GPU DRIVERS
    # -----------------------------
    
    if [[ "$RUN_UPGRADE_STEP" -eq 1 ]]; then
    run_step "drivers" "GPU Drivers" "nvidia-smi >/dev/null 2>&1 || lspci | grep -i nvidia" '
    sudo ubuntu-drivers autoinstall
    '
    fi
    
    # -----------------------------
    # FLATPAK
    # -----------------------------
    
    run_step "flatpak" "Flatpak" "is_installed flatpak" '
    sudo apt install flatpak
    flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    '
    run_step "bottles" "Bottles (For running Windows Applications)" "is_installed bottles" '
    flatpak install -y flathub com.usebottles.bottles || true
    '

    # -----------------------------
    # OTHER PREREQ TOOLS
    # -----------------------------
    run_step "docklike" "Docklike Taskbar" "dpkg -s xfce4-docklike-plugin >/dev/null 2>&1" '
    . /etc/os-release

    if [[ "$ID" != "linuxmint" ]]; then
        echo "Not Linux Mint — skipping."
        exit 0
    fi

    desktop="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}"

    if [[ "$desktop" != *XFCE* && "$desktop" != *Xfce* && "$desktop" != *xfce* ]]; then
        echo "Not Xfce — skipping."
        exit 0
    fi

    sudo add-apt-repository ppa:newman2x/xfce4-docklike
    sudo apt update
    sudo apt install -y xfce4-docklike-plugin
    '
}

execute(){
    
    # -----------------------------
    # NODE / NVM
    # -----------------------------
    
    run_step "node" "Node.js LTS using NVM" "is_nvm_usable" '
    NVM_PATH="$(eval echo ~${SUDO_USER:-$USER})/.nvm/nvm.sh"
    [ ! -s "$NVM_PATH" ]
    ' '
    
    NVM_DIR="$(eval echo ~${SUDO_USER:-$USER})/.nvm"
    
    if [ ! -d "$NVM_DIR" ]; then
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash
    fi
    
    export NVM_DIR="$NVM_DIR"
    [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
    
    # ensure nvm exists
    if ! command -v nvm >/dev/null 2>&1; then
        echo "⚠️ NVM not loaded"

            # Existing system node?
            if command -v node >/dev/null 2>&1 && ! command -v nvm >/dev/null 2>&1; then
            
                # npm missing?
                if ! command -v npm >/dev/null 2>&1; then
                    echo "Installing npm for existing system Node..."
                    sudo apt update
                    sudo apt install -y npm
                fi
            
                echo "Using existing system Node $(node -v)"
                return 0
            fi
        
        return 0
    fi
    
    # detect current node version
    CURRENT_NODE=$(node -v 2>/dev/null || true)
    
    # detect LTS target
    LTS_NODE="lts/*"
    
    # check if already using LTS (simple heuristic)
    if nvm current 2>/dev/null | grep -q "lts"; then
        echo "✓ Already using LTS Node: $(nvm current)"
    else
        echo "⬇️ Installing/activating LTS Node..."
    
        nvm install --lts
        nvm use --lts
        nvm alias default "lts/*"
    fi
    
    echo "✅ NVM + LTS Node installed"
    
    #######################################################
    INSTALL_USER="${SUDO_USER:-$USER}"
    USER_HOME="$(eval echo "~$INSTALL_USER")"
    BASHRC="$USER_HOME/.bashrc"
    
    sudo -u "$INSTALL_USER" bash <<EOF
    grep -q 'export NVM_DIR="\$HOME/.nvm"' "$BASHRC" || cat >> "$BASHRC" <<'EOT'
    
    # NVM
    export NVM_DIR="\$HOME/.nvm"
    [ -s "\$NVM_DIR/nvm.sh" ] && \. "\$NVM_DIR/nvm.sh"
    EOT
    EOF


    ZSHRC="$USER_HOME/.zshrc"

    sudo -u "$INSTALL_USER" bash <<EOF
    touch "$ZSHRC"
    grep -q 'export NVM_DIR="\$HOME/.nvm"' "$ZSHRC" || cat >> "$ZSHRC" <<'EOT'
    
    # NVM
    export NVM_DIR="\$HOME/.nvm"
    [ -s "\$NVM_DIR/nvm.sh" ] && \. "\$NVM_DIR/nvm.sh"
    EOT
    EOF
    #######################################################
    echo ".bashrc and .zshrc updated"
    
    '

    if [[ "$LIST_STEPS" -ne 1 ]]; then
        reload_nvm
        ownership_nvm
    fi


    run_step "node-fallback" "Node.js LTS using NVM (fallback method)" "is_nvm_usable" '
    INSTALL_USER="${SUDO_USER:-$USER}"
    NVM_PATH="$(eval echo "~$INSTALL_USER")/.nvm/nvm.sh"
    [ ! -s "$NVM_PATH" ]
' '
    INSTALL_USER="${SUDO_USER:-$USER}"
    USER_HOME="$(eval echo "~$INSTALL_USER")"
    NVM_DIR="$USER_HOME/.nvm"

    # Install NVM as the real user
    if [ ! -s "$NVM_DIR/nvm.sh" ]; then
        sudo -u "$INSTALL_USER" env HOME="$USER_HOME" bash -c \
            "curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.39.7/install.sh | bash"
    fi

    # Load NVM
    export NVM_DIR="$NVM_DIR"
    . "$NVM_DIR/nvm.sh"

    # Install/use LTS Node
    nvm install --lts
    nvm alias default lts/*
    nvm use --lts

    echo "✅ NVM $(nvm --version)"
    echo "✅ Node $(node -v)"
    echo "✅ npm $(npm -v)"

    #######################################################
    INSTALL_USER="${SUDO_USER:-$USER}"
    USER_HOME="$(eval echo "~$INSTALL_USER")"
    BASHRC="$USER_HOME/.bashrc"
    
    sudo -u "$INSTALL_USER" bash <<EOF
    grep -q 'export NVM_DIR="\$HOME/.nvm"' "$BASHRC" || cat >> "$BASHRC" <<'EOT'
    
    # NVM
    export NVM_DIR="\$HOME/.nvm"
    [ -s "\$NVM_DIR/nvm.sh" ] && \. "\$NVM_DIR/nvm.sh"
    EOT
    EOF


    ZSHRC="$USER_HOME/.zshrc"

    sudo -u "$INSTALL_USER" bash <<EOF
    touch "$ZSHRC"
    grep -q 'export NVM_DIR="\$HOME/.nvm"' "$ZSHRC" || cat >> "$ZSHRC" <<'EOT'
    
    # NVM
    export NVM_DIR="\$HOME/.nvm"
    [ -s "\$NVM_DIR/nvm.sh" ] && \. "\$NVM_DIR/nvm.sh"
    EOT
    EOF
    #######################################################
    echo ".bashrc and .zshrc updated"
    '

    run_step "node-legacy" "Node.js Legacy using APT" "is_ok node" '
        sudo apt install -y nodejs
    '

    run_step "npm-legacy" "NPM Legacy using APT" "is_ok npm" '
        sudo apt install -y npm
    '
    
    run_step "tsc" "TypeScript Compiler" "is_installed tsc" '
        sudo apt install node-typescript -y
    '
    
    run_step "typescript" "TypeScript" "is_npm_installed typescript" '
        npm install -g typescript --progress=true --verbose
    '

    run_step "itchio-downloader" "Itch.IO Downloader" "is_npm_installed itchio-downloader" '
        npm install -g itchio-downloader --progress=true --verbose
    '

    run_step "vite" "Vite" "is_installed vite" '
        npm install -g vite --progress=true --verbose
    '
    
    run_step "create-vite" "Create Vite" "is_installed create-vite" '
        npm install -g create-vite --progress=true --verbose
    '
    
    run_step "create-react-app" "React CLI" "is_installed create-react-app" '
        npm install -g create-react-app --progress=true --verbose
    '
    
    run_step "phaser" "Phaser CLI" "is_npm_installed phaser" '
        npm install -g phaser --progress=true --verbose
    '
    
    run_step "excalibur" "Excalibur CLI" "is_npm_installed excalibur" '
        npm install -g excalibur --progress=true --verbose
    '
    
    run_step "nw" "NW.js CLI" "is_npm_installed nw" '
        npm install -g nw --progress=true --verbose
    '
    
    run_step "electron" "Electron CLI" "is_npm_installed electron" '
        npm install -g electron --progress=true --verbose
    '

    run_step "babylonjs" "BabylonJS" "is_npm_installed @babylonjs/core" '
        npm install -g @babylonjs/core --progress=true --verbose || echo "⚠️ BabylonJS Core install failed"
        npm install -g @babylonjs/loaders --progress=true --verbose || echo "⚠️ BabylonJS Loaders install failed"
        npm install -g @babylonjs/gui --progress=true --verbose || echo "⚠️ BabylonJS GUI install failed"
        npm install -g @babylonjs/materials --progress=true --verbose || echo "⚠️ BabylonJS Materials install failed"
        npm install -g @babylonjs/procedural-textures --progress=true --verbose || echo "⚠️ BabylonJS Procedural Textures install failed"
        npm install -g @babylonjs/post-processes --progress=true --verbose || echo "⚠️ BabylonJS Post Processes install failed"
        npm install -g @babylonjs/inspector --progress=true --verbose || echo "⚠️ BabylonJS Inspector install failed"
        npm install -g @babylonjs/havok --progress=true --verbose || echo "⚠️ BabylonJS Havok install failed"
    '
    
    
    run_step "love.js" "Love.JS" "is_npm_installed love.js" '
        npm install -g love.js --progress=true --verbose || echo "⚠️ Love.JS install failed"
    '

    run_step "makelove" "Love2D build tool" "is_installed makelove" '
        pipx install makelove
        pipx inject makelove "setuptools<70" --force
    '

    # -----------------------------
    # CODE EDITORS
    # -----------------------------
    
    run_step "code-setup" "VS Code Repo Setup" "is_installed code" '
    echo "🧹 Cleaning old VS Code / Microsoft repository definitions..."
    
    # Remove all known VS Code / Microsoft repo definitions
    sudo rm -f /etc/apt/sources.list.d/vscode.list
    sudo rm -f /etc/apt/sources.list.d/vscode.sources
    
    sudo rm -f /etc/apt/sources.list.d/*vscode*.list
    sudo rm -f /etc/apt/sources.list.d/*vscode*.sources
    
    sudo rm -f /etc/apt/sources.list.d/*microsoft*.list
    sudo rm -f /etc/apt/sources.list.d/*microsoft*.sources
    
    # Remove any inline VS Code entries from main sources.list
    sudo sed -i "\|packages.microsoft.com/repos/code|d" /etc/apt/sources.list 2>/dev/null || true
    
    # Remove old keyrings
    sudo rm -f /usr/share/keyrings/ms.gpg
    sudo rm -f /usr/share/keyrings/microsoft.gpg
    sudo rm -f /etc/apt/keyrings/microsoft.gpg
    
    # Create keyring directory
    sudo mkdir -p /etc/apt/keyrings
    
    echo "🔑 Installing Microsoft signing key..."
    
    curl -fsSL https://packages.microsoft.com/keys/microsoft.asc |
    sudo gpg --dearmor -o /etc/apt/keyrings/microsoft.gpg
    
    echo "📦 Adding VS Code repository..."
    
    echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/microsoft.gpg] https://packages.microsoft.com/repos/code stable main" |
    sudo tee /etc/apt/sources.list.d/vscode.list >/dev/null
    
    echo "🔍 Active VS Code repo definitions:"
    grep -R "packages.microsoft.com/repos/code" /etc/apt 2>/dev/null || true
    
    echo "🔄 Updating package cache..."
    sudo apt update -y || {
        echo "⚠️ apt update failed"
        return 0
    }
    
    echo "✅ VS Code repository configured"
    '
    
    run_step "code" "VS Code Install" "is_installed code" '
    sudo apt install -y code || {
        echo "⚠️ VS Code installation failed"
        return 0
    }
    '
    
    run_step "code-server" "Code Server" "is_installed code-server" '
    curl -fsSL https://code-server.dev/install.sh | sudo bash || {
      echo "⚠️ code-server install failed"
      return 0
    }
    '
    
    run_step "codium" "VSCodium" "is_installed codium" '
        curl -fsSL https://repo.vscodium.dev/vscodium.gpg \
          | gpg --dearmor \
          | sudo tee /usr/share/keyrings/vscodium.gpg >/dev/null && \
        sudo curl -fsSL -o /etc/apt/sources.list.d/vscodium.sources \
          https://repo.vscodium.dev/vscodium.sources

        sudo apt update
        sudo apt install codium

    '

    run_step "zed" "Zed IDE" "is_installed zed" '
        curl -f https://zed.dev/install.sh | sh
    '

    run_step "pulsar" "Pulsar Editor" "is_installed pulsar" '
        API="https://api.github.com/repos/pulsar-edit/pulsar/releases/latest"
    
        echo "🌐 Fetching Pulsar latest release..."
    
        DEB_URL=$(curl -s "$API" | jq -r "
          .assets[]
          | select(.name != null)
          | select(.name | endswith(\".deb\"))
          | select(.name | contains(\"amd64\"))
          | .browser_download_url
        " | head -n 1)
    
        if [ -z "$DEB_URL" ]; then
            echo "⚠️ Pulsar AMD64 Linux DEB not found"
            curl -s "$API" | jq -r ".assets[].name"
            return 1
        fi
    
        echo "⬇️ Downloading: $DEB_URL"
    
        safe_wget "$DEB_URL" "$TMP_DIR/pulsar.deb" || {
            echo "⚠️ Download failed"
            return 1
        }
    
        echo "📦 Installing Pulsar..."
    
        sudo dpkg -i "$TMP_DIR/pulsar.deb" || {
            echo "⚠️ dpkg failed, fixing dependencies..."
            sudo apt install -f -y || {
                echo "⚠️ dependency fix failed"
                return 1
            }
        }
    
        echo "✅ Pulsar installed successfully"
    '   
    
    run_step "devin-desktop" "Devin Desktop IDE (formerly Windsurf)" "is_installed devin-desktop" '    
        local tmp_key="$(mktemp)"
        trap '\''rm -f "$tmp_key"'\'' EXIT
    
        wget -qO- "https://windsurf-stable.codeiumdata.com/wVxQEIWkwPUEAGf3/windsurf.gpg" \
            | gpg --dearmor > "$tmp_key"
    
        sudo install -D -o root -g root -m 644 \
            "$tmp_key" \
            /etc/apt/keyrings/windsurf-stable.gpg
    
        echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/windsurf-stable.gpg] https://windsurf-stable.codeiumdata.com/wVxQEIWkwPUEAGf3/apt stable main" \
            | sudo tee /etc/apt/sources.list.d/windsurf.list > /dev/null
    
        sudo apt update
        sudo apt install -y devin-desktop
    '

    run_step "positron" "Positron IDE" "is_installed positron" '
        local tmp_deb="$(mktemp --suffix=.deb)"
        trap '\''rm -f "$tmp_deb"'\'' EXIT
    
        wget -qO "$tmp_deb" \
            "https://cdn.posit.co/positron/releases/deb/linux-x64/Positron-2026.09.1-2-x64.deb"
    
        sudo apt install -y "$tmp_deb"
    '

    run_step "busybox" "BusyBox" "command -v busybox" '
        sudo apt install -y busybox
    '

    run_step "http-server" "HTTP Server" "is_installed http-server" '
    npm install -g http-server || echo "⚠️ http-server install failed"
    '
    
    run_step "serve" "Serve" "is_installed serve" '
    npm install -g serve || echo "⚠️ serve install failed"
    '
    
    run_step "sqlite" "SQLite (CLI)" "is_installed sqlite3" '
    sudo apt install -y sqlite3 sqlite3-tools || echo "⚠️ SQLite install failed"
    '
    
    run_step "sqlitebrowser" "SQLite Browser" "is_installed sqlitebrowser" '
    echo "📦 Installing DB Browser for SQLite..."
    
    sudo apt install -y sqlitebrowser || {
        echo "⚠️ Failed to install sqlitebrowser"
        return 0
    }
    
    echo "🧭 Verifying installation..."
    if command -v sqlitebrowser >/dev/null 2>&1; then
        echo "✅ SQLite Browser installed successfully"
    else
        echo "⚠️ Installation completed but binary not found"
    fi
    '
    
    # -----------------------------
    # WEB BROWSER
    # -----------------------------
    
    run_step "chrome" "Chromium Browser" "is_any_ok chromium chromium-browser google-chrome google-chrome-stable" '
        if sudo apt install -y chromium-browser; then
            echo "✅ Chromium installed via APT"
        elif sudo apt install -y chromium; then
            echo "✅ Chromium installed via APT"
        else
            echo "⚠️ APT install failed, trying Flatpak (Flathub)..."
    
            if ! command -v flatpak >/dev/null 2>&1; then
                sudo apt install -y flatpak || {
                    echo "❌ Flatpak installation failed"
                    return 0
                }
            fi
    
            flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
            if flatpak install -y flathub org.chromium.Chromium; then
                echo "✅ Chromium installed via Flathub"
            else
                echo "⚠️ Flatpak install failed, trying Snap..."
    
                if ! command -v snap >/dev/null 2>&1; then
                    sudo apt install -y snapd || {
                        echo "❌ Snapd installation failed"
                        return 0
                    }
                fi
    
                if sudo snap install chromium; then
                    echo "✅ Chromium installed via Snap"
                else
                    echo "⚠️ Snap install failed, installing Google Chrome using updated apt..."
                        
                    # Try installing from Google APT repository first
                    if ! command -v google-chrome >/dev/null 2>&1 && \
                       ! command -v google-chrome-stable >/dev/null 2>&1; then
                    
                        echo "Adding Google Chrome APT repository..."

                        # Create keyrings directory
                        sudo install -d -m 0755 /etc/apt/keyrings

                        
                        # Download and install Google signing key
                        wget -qO- https://dl.google.com/linux/linux_signing_key.pub | \
                            gpg --dearmor | \
                            sudo tee /etc/apt/keyrings/google-chrome.gpg > /dev/null
                        
                        # Add Google Chrome repository
                        echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main" | \
                            sudo tee /etc/apt/sources.list.d/google-chrome.list

                        sudo apt update
                    
                        if sudo apt install -y google-chrome-stable; then
                    
                            echo "✅ Google Chrome installed via APT repository."
                    
                        else
                            echo "⚠️ APT installation failed, falling back to downloaded .deb..."
                    
                            mkdir -p "$TMP_DIR"
                            CHROME_DEB="$TMP_DIR/chrome.deb"
                    
                            safe_wget \
                                https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
                                "$CHROME_DEB" || {
                                    echo "⚠️ Download failed"
                                    return 0
                                }
                    
                            sudo dpkg -i "$CHROME_DEB" || {
                                echo "⚠️ dpkg install had dependency issues, fixing..."
                            }
                    
                            if sudo apt install -f -y; then
                                if command -v google-chrome >/dev/null 2>&1 || \
                                   command -v google-chrome-stable >/dev/null 2>&1; then
                                    echo "✅ Google Chrome installed via downloaded .deb"
                                else
                                    echo "⚠️ Chrome installation completed but executable not found"
                                    return 0
                                fi
                            else
                                echo "⚠️ apt dependency fix failed"
                                return 0
                            fi
                        fi
                    else
                        echo "✅ Google Chrome is already installed."
                    fi                   
                fi
            fi
        fi
    '
    
    # -----------------------------
    # GAME ENGINES
    # -----------------------------
    
    run_step "godot" "Godot" "is_installed godot" '
    mkdir -p "$TMP_DIR"
    
    GODOT_URL=$(
      curl -s https://api.github.com/repos/godotengine/godot/releases/latest |
      jq -r ".assets[] | select(.name|test(\"linux.*x86_64.*zip\")) | .browser_download_url" |
      head -n 1
    )
    
    if [ -z "$GODOT_URL" ]; then
        echo "⚠️ Godot download URL not found"
        return 1
    fi
    
    GODOT_ZIP="$TMP_DIR/godot.zip"
    
    safe_wget "$GODOT_URL" "$GODOT_ZIP" || {
        echo "⚠️ Godot download failed"
        return 1
    }
    
    rm -rf "$TMP_DIR/godot"
    mkdir -p "$TMP_DIR/godot"
    
    unzip -o "$GODOT_ZIP" -d "$TMP_DIR/godot" || {
        echo "⚠️ Godot unzip failed"
        return 1
    }
    
    GODOT_BIN=$(find "$TMP_DIR/godot" -type f -executable -name "*x86_64*" | head -n 1)
    
    if [ -z "$GODOT_BIN" ]; then
        echo "⚠️ Godot binary not found"
        return 1
    fi

    GODOT_DIR=$(dirname "$GODOT_BIN")
    
    rm -rf /opt/gamedev/engines/godot
    mkdir -p /opt/gamedev/engines

    cp -a "$GODOT_DIR" /opt/gamedev/engines/godot
    
    sudo install -Dm755 "$GODOT_BIN" /opt/gamedev/engines/godot/godot
    
    register_bin godot /opt/gamedev/engines/godot/godot "Godot"
    '

    run_step "godotnet" "Godot.NET" "is_installed godotnet" '
    mkdir -p "$TMP_DIR"
    
    GODOTNET_URL=$(
      curl -s https://api.github.com/repos/godotengine/godot/releases/latest |
      jq -r ".assets[] | select(.name|test(\"mono.*linux.*x86_64.*zip\")) | .browser_download_url" |
      head -n 1
    )
    
    if [ -z "$GODOTNET_URL" ]; then
        echo "⚠️ Godot .NET download URL not found"
        return 1
    fi
    
    GODOTNET_ZIP="$TMP_DIR/godotnet.zip"
    
    safe_wget "$GODOTNET_URL" "$GODOTNET_ZIP" || {
        echo "⚠️ Godot .NET download failed"
        return 1
    }
    
    rm -rf "$TMP_DIR/godotnet"
    mkdir -p "$TMP_DIR/godotnet"
    
    unzip -o "$GODOTNET_ZIP" -d "$TMP_DIR/godotnet" || {
        echo "⚠️ Godot .NET unzip failed"
        return 1
    }
    
    GODOTNET_BIN=$(find "$TMP_DIR/godotnet" -type f -executable -name "*x86_64*" | head -n 1)
    
    if [ -z "$GODOTNET_BIN" ]; then
        echo "⚠️ Godot .NET binary not found"
        return 1
    fi

    GODOTNET_DIR=$(dirname "$GODOTNET_BIN")
    
    rm -rf /opt/gamedev/engines/godotnet
    mkdir -p /opt/gamedev/engines

    cp -a "$GODOTNET_DIR" /opt/gamedev/engines/godotnet
    
    sudo install -Dm755 "$GODOTNET_BIN" /opt/gamedev/engines/godotnet/godotnet

    # Download application icon
    safe_wget \
        "https://godotengine.org/assets/press/icon_monochrome_light.png" \
        "/opt/gamedev/engines/godotnet/icon.png" || {
        echo "⚠️ Failed to download icon"
    }

    
    register_bin godotnet /opt/gamedev/engines/godotnet/godotnet "Godot .NET"
    '    

    run_step "godot3" "Godot3" "is_installed godot3" '
    mkdir -p "$TMP_DIR"

    local GODOT3_URL="https://github.com/godotengine/godot/releases/download/${GODOT3_VERSION}-stable/Godot_v${GODOT3_VERSION}-stable_x11.64.zip"

    if [ -z "$GODOT3_URL" ]; then
        echo "⚠️ Godot3 download URL not found"
        return 1
    fi
    
    GODOT3_ZIP="$TMP_DIR/godot3.zip"
    
    safe_wget "$GODOT3_URL" "$GODOT3_ZIP" || {
        echo "⚠️ Godot3 download failed"
        return 1
    }
    
    rm -rf "$TMP_DIR/godot3"
    mkdir -p "$TMP_DIR/godot3"
    
    unzip -o "$GODOT3_ZIP" -d "$TMP_DIR/godot3" || {
        echo "⚠️ Godot3 unzip failed"
        return 1
    }
    
    GODOT3_BIN=$(find "$TMP_DIR/godot3" -type f -executable -name "*x11.64*" | head -n 1)
    
    if [ -z "$GODOT3_BIN" ]; then
        echo "⚠️ Godot3 binary not found"
        return 1
    fi

    GODOT3_DIR=$(dirname "$GODOT3_BIN")
    
    
    rm -rf /opt/gamedev/engines/godot3
    mkdir -p /opt/gamedev/engines

    cp -a "$GODOT3_DIR" /opt/gamedev/engines/godot3
    
    sudo install -Dm755 "$GODOT3_BIN" /opt/gamedev/engines/godot3/godot3

    # Download application icon
    safe_wget \
        "https://godotengine.org/assets/press/icon_monochrome_dark.png" \
        "/opt/gamedev/engines/godot3/icon.png" || {
        echo "⚠️ Failed to download icon"
    }

    
    register_bin godot3 /opt/gamedev/engines/godot3/godot3 "Godot 3"
    '    
    
    run_step "godot-templates" "Godot Export Templates" "false" '
        godot_export_templates_latest
    '

    run_step "godot3-templates" "Godot 3.x Export Templates" "false" '
        godot_export_templates_v3
    '

    run_step "godotnet-templates" "Godot Mono Export Templates" "false" '
        godot_export_templates_mono
    '

    run_step "redot" "Redot" "is_installed redot" '
        mkdir -p "$TMP_DIR"
    
        REDOT_URL=$(
          curl -fsSL https://api.github.com/repos/Redot-Engine/redot-engine/releases/latest |
          jq -r ".assets[]
            | select(
                (.name | test(\"linux\"; \"i\")) and
                (.name | test(\"x64\"; \"i\")) and
                (.name | test(\"mono\"; \"i\") | not) and
                (.name | test(\"arm\"; \"i\") | not) and
                (.name | endswith(\".zip\"))
              )
            | .browser_download_url" |
          head -n 1
        )
    
        if [ -z "$REDOT_URL" ]; then
            echo "⚠️ Redot download URL not found"
            return 1
        fi
    
        REDOT_ZIP="$TMP_DIR/redot.zip"
    
        safe_wget "$REDOT_URL" "$REDOT_ZIP" || {
            echo "⚠️ Redot download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR/redot"
        mkdir -p "$TMP_DIR/redot"
    
        unzip -o "$REDOT_ZIP" -d "$TMP_DIR/redot" || {
            echo "⚠️ Redot unzip failed"
            return 1
        }
    
        REDOT_BIN=$(
            find "$TMP_DIR/redot" \
                -type f \
                -executable \
                -print -quit
        )
    
        if [ -z "$REDOT_BIN" ]; then
            echo "⚠️ Redot binary not found"
            return 1
        fi
    
        REDOT_DIR=$(dirname "$REDOT_BIN")
    
        rm -rf /opt/gamedev/engines/redot
        mkdir -p /opt/gamedev/engines
    
        cp -a "$REDOT_DIR" /opt/gamedev/engines/redot
    
        sudo install -Dm755 "$REDOT_BIN" /opt/gamedev/engines/redot/redot

        # Install Redot icon
        REDOT_ICON_DATA="data:image/png;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wCEAAkGBwgHBgkIBwgKCgkLDRYPDQwMDRsUFRAWIB0iIiAdHx8kKDQsJCYxJx8fLT0tMTU3Ojo6Iys/RD84QzQ5OjcBCgoKDQwNGg8PGjclHyU3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3Nzc3N//AABEIAFwAXAMBEQACEQEDEQH/xAAbAAABBQEBAAAAAAAAAAAAAAAAAgQFBgcDAf/EAD4QAAEDAwEEBwQGCQUAAAAAAAECAwQABREGEiExgRMUIkFRYXEHkaHBFSNCQ1PRFiQyUlVylLHwNGKCktL/xAAbAQACAwEBAQAAAAAAAAAAAAAABQIEBgMBB//EADgRAAEDAgMDCgMIAwEAAAAAAAEAAgMEEQUSIRMxUSJBYXGBkbHR4fAUMsEGFTNSU5Kh8TRC0iP/2gAMAwEAAhEDEQA/ANxoQihCKEIoQms25QLfsdfmxo23nY6d1KNrHHGTv4ioue1vzGy7Q00099kwutwBPgmv6R2L+NW3+rb/ADqO2j/MO9d/u6t/Rd+0+S9/SKx/xm3f1SPzrzbxfmHevPu6s/Sd+0+SkW1ocQlxtQWhQylSTkEeIrqDdVCC02O9KoXiKEIoQihCKEIoQms65Qbf0fXpbEcOHCC64E7R8s1Fz2t+Y2XaGnmmvsml1uAuucq8W2JF61InR0MHgsuDB9PHlXjpGNFyVKOknlfs2MJPCyyHXV8Zv16S9DUtURlsNtlSSnJzlRweQ5UjrJxK/k7lvMFoXUdOWyDlE3P099Kr4FU7pqUsCo3UStS0Nqq3/REW3T5SWZTI6MdJ2UqSD2cK4ZxgU8o6uMxhjjYrFYxhc/xDpom3addOPPp1q1y7rb4YzLmx2e/6x1I+dXXSxs+YgJJFSzy/hsJ6gU7SoKSFJIIO8Ed9dFw3L2hCKEIoQub7zcdlbzy0obQkqWpRwEgcSa8JAFyvWtLnBrRclYXq2+uahvDkrtCMjsR0HuR448TxPId1IKmfavvzL6VhdCKGnEf+x1PX6KHShIOQkDlVUlMSSugFRUSlgV4olLAqJUSV0AqN1FepSBwGOVeEqJK0v2dX3rEb6JlK+uYGWVH7SPD1H9vSn2G1WduzdvHgsdjtBs3/ABDBod/X6+PWrtTRZ5FCEUIVC9rNxlxrbHhMpUmNKUQ86O/GCEc+PL1qhXvc1gaNxWl+zVPFJO6Vx5Tdw6+fs+qy0Ckl1t0sCoqJKWBXiilgVG6iSlgVFRSwK8USUsCoqKcw5DsKU1Kjq2XmlBSD5/5uqccjo3hzd4XCaJkzDG/cVt0N1b0Rl11otOLQFKbPFBI3itewktBIsvnMjQ15a03AO/iu1SUEUITW6GOm3yHJbKHWW21LWhaQQQBngai+2Uk7l1gDzK0RmxJss26rom/b4r7lnlK4IX2UZ7txynkCKV5aSfccpWu2uMUXzt2jR2nz7wUzuOgLvFT0kMtT2u4snZUR47J+RNcJMPkGrdQrFP8AaClkOWS7D07u/wBAq49HejOlqS04y6OKHElJ9xpe9jmGzhZOGSskbmYbjoXgFc16lgeNeKJKkrZZblc8dRhuOpP3mNlH/Y7q7RU0svyhU6iup6f8R4HRz9ysjWi2YSA9f7qzGR+42d55n5A1fbhrYxmnfYJO/G3zHLSRFx6fIeamNNP6a+lEw7TDK3dgq6y6jOceBVv+A4VZpH0m0yRDXil+IMxDY7SofYcB6aeKuVNEhRQhFCFDaxWpvS10Kc5MZad3dkY+dcag2id1K/hbQ6tiB4hY/p60rvd1ZgIcDfSBRU4RnZAGc47/AA51n6eEzSZAt7X1YpIDMReysitOar02pS7W846yN/6qvIPq2e/0Bq46nqoNYzce+ZJxiOGV+k4sen/oeiW1rZx5JiajtTEtKTvyjZWn1Sd2fdXgxD/Wdl1F2CNadpRylp67jvHqunUNG3T62NPdtquKmnTgctrIz6E0bKim1a7Ko/EYtTcl7BJ0j0+oSk3DSdm3W+A5cpA4PPjdn/lw5Jrzb0cHyNzH373KJpsUq/xX5G8B6fUrw6i1JfFlq2Mqab4YjI4eqzw+FQNXVzm0QsOjzUhh2H0YzTG56fL+15I0bc02+TcbhJQXm2y50e0XFKxvOVemfGoyYdNkdJI7UdqI8ZpzK2GJuhNr7h3f0muiVlGpoWM9orSfTYVVfDTapb2+CsYwAaN/Z4haxWpWHRQheHhQhUuyX5zVE692uU2GWCyUMtH9oDJSoq896fT4mhFPt3PjOif1dAMPjgqGG5vcnm5iLdG9ULT052wX5iRIaWhTKtl9ojCgkjB3H38qUwyGnmBcFqa6BtbSuYw79x6vdlssO6wJ0cSIsplxojO0Fjd6+HOtCyVjxdp0Xz6Wmmifke0gqge0O9QbgtiJBDTy2lbTkhIBxuwEhXf5+gpPiVRG+zG69K1GBUU0IMslwDuH1t4KnAeNKFoV0R2VBQCSQc4IyOdeA2N1A6iy2GwXq3XKE31ZTTSwntR8hJQfTw861dPUxSs5J7FgK2ingkOcEjjxUdrK/wAWNbXoUd1Dkp9JRsoVnYSeJPhu7qrYhVsjjLAdSrWFUEkkzZXCzRr1qA9n0MrurkxaCGmGlYWRu2ju4+maX4TETIZCNAE0x2YCARA6k/wrLpK/u3hcpt5ve0raQscNgk4B86ZUNYaguBG5KMSoG0uUtO/m6RvVjpglS8PChCyHU3WtO6ylv290sLdPTIUkA5C96gQe7aB91IKpz6eoLmG11u8O2ddh7GTC4Gndu/iykmdWWy8NJj6otqFHgJLIPZ88ftJ5E11FdFKMs7e1U3YRU0ji+hk7D7se0BIl6IZmMmXpye1MZ/DcUNoeW0O/yIFePw8PGaB1wvY8cdE7Z1jC08R5eV0uPolERnrGoLkxDa/cQoZPlk7s+gNRbhoYM0zrIfjhldkpIy4++Yei6fTOmrT9Va7T1w8FvP8A2h342gT8AKDVUkOkbL9Kh8FiNTyp5cvQPS3iUpMXSl7/ANM6u1yVfYXuST6HdyBFeZKKp+U5SomXE6P5xtG8efz7wVyd0Jc0yEoacjusq+92sYHmPyzXJ2EzB1gRbiujcepyy7gQeHv0Tz6L07p/fc5HX5afuEDcD/L/AOjyrsYKOk1lOY8Pf1Vf4qvrvwW5G8fXyCZ3PVkyW0Y8NtEONjZ2GxlRHhnu5VVqMUkeMkYyhWKfCIYznkOZ3T78VZPZ/E6CzqfIwqQ4SP5RuHxzTPCY8sGY85SjG5s9Rk/KPHXyVopok6KELP8A2qQQUwbgkbwSws47j2k/2V76U4rHyWv7FqPs3PYvhPX9D9Fn4FI1qirBoZxTWp4QSopCypKgDgK7CsZq5h7iKho97kpxlodRPuN1vEJGrAr9JJ4WpStl042jnAIBwKhXk/EOBUsLt8HHYcyiwKolXksCvLqJVz08643oq7r6RY2VKSjCj2eynh4cadUbyKGQ33X8Fna9jXYlCLe7lVMCkROqfJaEFRCUjKicADvNABJsFBxAFythtsUQoEeMn7ptKc+JA3mtvDHs42s4BYGaXayOkPOU5rouSKELhNhxp7BYmMoeaO8oWMiovY14s4XC6RSyROzxmx6FT7t7PYrmV2p9UdX4bmVo9/EfGlk+FsdrGbJ9TfaGVmk7c3SND5eCg7VYbpZ9R29cuKoNh8DpW+0jfu4jhx78VTgpZoKhpcNLpjU4hT1VHI2N2ttx0PvqTXWSNnVFwHipJ96E1XxH/Jd75l3wk3oo+3xKiAKoJgSlgVG6irfa0LOg5yG0KWtyRgJSnJO9HAU6gB+7ngDUnySCpc370jLjYAea42zR1ylYVJCYrX+/er3D54rhDhM0mr+SF0qMZgj0Zyj/AB3q2WvS9tt+yvoi+8kghx3fg+Q4CnNPh0EOtrniUiqMTqJ9L2HAe7qcq8l6KEIoQihCKELzAoQoW86Xtt2cU862puQri80rBPr3HhVOoooZzdw14phS4nUUwytN28CqjP0NcY7n6mtuU2Tu37Ch6g7vjSibCZWnkG47k9gx2B4/9AWnvCk7XoNIAXc5O0fwmNw5qPyAqxBg7RrKb9SqVGPE6QN7T5K2wYMeBHEeI0ltsHOyPHxpvHEyJuVgsEimmkmfnkNynNdFyRQhFCEUIRQhFCEUIRQhFCEUIRQhFCEUIRQhFCEUIX//2Q=="
    
        echo "$REDOT_ICON_DATA" |
            sed "s|^data:image/png;base64,||" |
            base64 -d > /opt/gamedev/engines/redot/icon.png || {
            echo "⚠️ Failed to save Redot icon"
        }
    
        register_bin redot /opt/gamedev/engines/redot/redot "Redot"
    '    

    run_step "redot-templates" "Redot Export Templates" "false" '
        redot_export_templates_latest
    '
    
    run_step "blazium" "Blazium" "is_installed blazium" '
        mkdir -p "$TMP_DIR"
    
        BLAZIUM_URL=$(
          curl -fsSL https://api.github.com/repos/blazium-games/blazium/releases/latest |
          jq -r ".assets[]
            | select(
                (.name | test(\"linux\"; \"i\")) and
                (.name | test(\"x86_64\"; \"i\")) and
                (.name | test(\"mono\"; \"i\") | not) and
                (.name | test(\"arm\"; \"i\") | not) and
                (.name | endswith(\".zip\"))
              )
            | .browser_download_url" |
          head -n 1
        )
    
        if [ -z "$BLAZIUM_URL" ]; then
            echo "⚠️ Blazium download URL not found"
            return 1
        fi
    
        BLAZIUM_ZIP="$TMP_DIR/blazium.zip"
    
        safe_wget "$BLAZIUM_URL" "$BLAZIUM_ZIP" || {
            echo "⚠️ Blazium download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR/blazium"
        mkdir -p "$TMP_DIR/blazium"
    
        unzip -o "$BLAZIUM_ZIP" -d "$TMP_DIR/blazium" || {
            echo "⚠️ Blazium unzip failed"
            return 1
        }
    
        BLAZIUM_BIN=$(
            find "$TMP_DIR/blazium" \
                -type f \
                -executable \
                -print -quit
        )
    
        if [ -z "$BLAZIUM_BIN" ]; then
            echo "⚠️ Blazium binary not found"
            return 1
        fi
    
        BLAZIUM_DIR=$(dirname "$BLAZIUM_BIN")
    
        rm -rf /opt/gamedev/engines/blazium
        mkdir -p /opt/gamedev/engines
    
        cp -a "$BLAZIUM_DIR" /opt/gamedev/engines/blazium
    
        sudo install -Dm755 "$BLAZIUM_BIN" /opt/gamedev/engines/blazium/blazium

        # Install Blazium icon
        safe_wget \
            "https://raw.githubusercontent.com/blazium-games/blazium.app-v2/refs/heads/master/public/images/Brand%20Kit/Logo/PNG/Blazium_Logo.png" \
            "/opt/gamedev/engines/blazium/icon.png" || {
            echo "⚠️ Failed to download Blazium icon"
        }
    
        register_bin blazium /opt/gamedev/engines/blazium/blazium "Blazium"
    '

    run_step "blazium-templates" "Blazium Export Templates" "false" '
        blazium_export_templates_latest
    '

    # run_step "faster-godot" "Faster-Godot" "is_installed faster-godot" '
    #     mkdir -p "$TMP_DIR"
    
    #     FASTER_GODOT_URL=$(
    #       curl -fsSL https://api.github.com/repos/vorvek/faster-godot/releases/latest |
    #       jq -r ".assets[]
    #         | select(
    #             (.name | test(\"linux\"; \"i\")) and
    #             (.name | test(\"x86_64\"; \"i\")) and
    #             (.name | test(\"mono\"; \"i\") | not) and
    #             (.name | test(\"arm\"; \"i\") | not) and
    #             (.name | endswith(\".zip\"))
    #           )
    #         | .browser_download_url" |
    #       head -n 1
    #     )
    
    #     if [ -z "$FASTER_GODOT_URL" ]; then
    #         echo "⚠️ Faster-Godot download URL not found"
    #         return 1
    #     fi
    
    #     FASTER_GODOT_ZIP="$TMP_DIR/faster-godot.zip"
    
    #     safe_wget "$FASTER_GODOT_URL" "$FASTER_GODOT_ZIP" || {
    #         echo "⚠️ Faster-Godot download failed"
    #         return 1
    #     }
    
    #     rm -rf "$TMP_DIR/faster-godot"
    #     mkdir -p "$TMP_DIR/faster-godot"
    
    #     unzip -o "$FASTER_GODOT_ZIP" -d "$TMP_DIR/faster-godot" || {
    #         echo "⚠️ Faster-Godot unzip failed"
    #         return 1
    #     }
    
    #     FASTER_GODOT_BIN=$(
    #         find "$TMP_DIR/faster-godot" \
    #             -type f \
    #             -executable \
    #             -print -quit
    #     )
    
    #     if [ -z "$FASTER_GODOT_BIN" ]; then
    #         echo "⚠️ Faster-Godot binary not found"
    #         return 1
    #     fi
    
    #     FASTER_GODOT_DIR=$(dirname "$FASTER_GODOT_BIN")
    
    #     rm -rf /opt/gamedev/engines/faster-godot
    #     mkdir -p /opt/gamedev/engines
    
    #     cp -a "$FASTER_GODOT_DIR" /opt/gamedev/engines/faster-godot
    
    #     sudo install -Dm755 "$FASTER_GODOT_BIN" /opt/gamedev/engines/faster-godot/faster-godot

    #     # Install Faster-Godot icon
    #     safe_wget \
    #         "https://raw.githubusercontent.com/vorvek/Faster-Godot/master/fast-godot.svg" \
    #         "/opt/gamedev/engines/faster-godot/icon.png" || {
    #         echo "⚠️ Failed to download Faster-Godot icon"
    #     }
    
    #     register_bin faster-godot /opt/gamedev/engines/faster-godot/faster-godot "Faster Godot"
    # '
    
    # run_step "faster-godot-templates" "Faster Godot Export Templates" "false" '
    #     faster_godot_export_templates_latest
    # '    
    
    run_step "gdevelop" "GDevelop" "is_installed gdevelop" '
    GDEV_URL=$(
      curl -s https://api.github.com/repos/4ian/GDevelop/releases/latest |
      jq -r "
        .assets[]
        | select(.name | endswith(\".AppImage\"))
        | select(.name | contains(\"arm64\") | not)
        | .browser_download_url
      " | head -n1
    )
    
    if [ -z "$GDEV_URL" ]; then
        echo "⚠️ Could not find x86_64 AppImage"
        return 1
    fi

    GDEV_BASE="/opt/gamedev/engines/gdevelop"
    GDEV_PATH="$GDEV_BASE/gdevelop.AppImage"

    safe_exists "$GDEV_PATH" || {
        rm -rf "$GDEV_BASE"
        mkdir -p "$GDEV_BASE"    
    }
    
    safe_wget "$GDEV_URL" "$GDEV_PATH" || {
        echo "⚠️ GDevelop download failed"
        return 1
    }
    
    extract_appimage_icon /opt/gamedev/engines/gdevelop/gdevelop.AppImage
    register_bin gdevelop /opt/gamedev/engines/gdevelop/gdevelop.AppImage "GDevelop" "" "--no-sandbox" "GDevelop 5"
    '
    
    run_step "ctjs" "Ct.js" "is_installed ctjs" '
    mkdir -p "$TMP_DIR"
    
    CT_URL=$(
      curl -s https://api.github.com/repos/ct-js/ct-js/releases/latest |
      jq -r "
        .assets[]
        | select(.name | test(\"linux.*64.*zip$\"; \"i\"))
        | .browser_download_url
      " | head -n1
    )
    
    if [ -z "$CT_URL" ]; then
      echo "⚠️ Could not find ct.js Linux x64 ZIP"
      return 1
    fi
    
    CT_ZIP="$TMP_DIR/ctjs.zip"
    CT_TMP="$TMP_DIR/ctjs"
    CT_INSTALL="/opt/gamedev/engines/ctjs"
    
    safe_wget "$CT_URL" "$CT_ZIP" || {
      echo "⚠️ ct.js download failed"
      return 1
    }
    
    rm -rf "$CT_TMP"
    mkdir -p "$CT_TMP"
    
    unzip -o "$CT_ZIP" -d "$CT_TMP" || {
      echo "⚠️ Failed to extract ct.js"
      return 1
    }
    
    # Find binary in temp
    CT_BIN=$(find "$CT_TMP" -type f -name "ctjs" -executable | head -n 1)
    
    if [ -z "$CT_BIN" ]; then
      echo "⚠️ ct.js executable not found"
      return 1
    fi
    
    # Move full extracted folder into /opt
    rm -rf "$CT_INSTALL"
    mv "$CT_TMP" "$CT_INSTALL"
    
    # Update binary path after move
    CT_BIN_FINAL=$(find "$CT_INSTALL" -type f -name "ctjs" -executable | head -n 1)
    
    if [ -z "$CT_BIN_FINAL" ]; then
      echo "⚠️ ct.js binary missing after install move"
      return 1
    fi
    
    copy_ctjs_icon "$CT_INSTALL"
    register_bin ctjs "$CT_BIN_FINAL" "Ct.js"
    '
    
    run_step "renpy" "RenPy" "is_installed renpy" '
    
    mkdir -p "$TMP_DIR"
    
    API="https://api.github.com/repos/renpy/renpy/releases/latest"
    
    DATA=$(curl -s "$API")
    
    # Prefer SDK tar.bz2
    RENPY_URL=$(echo "$DATA" | jq -r "
      .assets[]
      | select(.name | endswith(\"sdk.tar.bz2\"))
      | .browser_download_url
    " | head -n1)
    
    EXT="tar.bz2"
    
    # Fallback to zip if tar.bz2 not found
    if [ -z "$RENPY_URL" ]; then
        RENPY_URL=$(echo "$DATA" | jq -r "
          .assets[]
          | select(.name | endswith(\"sdk.zip\"))
          | .browser_download_url
        " | head -n1)
    
        EXT="zip"
    fi
    
    if [ -z "$RENPY_URL" ]; then
        echo "⚠️ Could not find RenPy SDK"
        return 1
    fi
    
    echo "⬇️ RenPy URL: $RENPY_URL"
    
    OUT="$TMP_DIR/renpy.$EXT"
    
    safe_wget "$RENPY_URL" "$OUT" || {
        echo "⚠️ RenPy download failed"
        return 1
    }
    
    rm -rf /opt/gamedev/engines/renpy
    mkdir -p /opt/gamedev/engines/renpy
    
    if [ "$EXT" = "tar.bz2" ]; then
        tar -xvjf "$OUT" -C /opt/gamedev/engines/renpy || {
            echo "⚠️ Extraction failed (tar.bz2)"
            return 1
        }
    else
        unzip -o "$OUT" -d /opt/gamedev/engines/renpy || {
            echo "⚠️ Extraction failed (zip)"
            return 1
        }
    fi
    
    RENPY_LAUNCHER=$(find /opt/gamedev/engines/renpy -type f -name "renpy.sh" | head -n 1)
    
    if [ -z "$RENPY_LAUNCHER" ]; then
        echo "⚠️ renpy.sh not found"
        return 1
    fi
    
    register_bin renpy "$RENPY_LAUNCHER" "RenPy"
    '

    run_step "twine" "Twine" "is_installed twine" '
        echo "⚠️ Twine desktop is not available via APT, trying Flatpak..."
    
        if ! command -v flatpak >/dev/null 2>&1; then
            sudo apt install -y flatpak || {
                echo "❌ Flatpak installation failed"
                return 0
            }
        fi
    
        flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
        if flatpak install -y flathub org.twinery.Twine; then
            echo "✅ Twine installed via Flathub"
        else
            echo "⚠️ Flatpak install failed, trying Snap..."
    
            if ! command -v snap >/dev/null 2>&1; then
                sudo apt install -y snapd || {
                    echo "❌ Snapd installation failed"
                    return 0
                }
            fi
    
            sudo snap install twinejs || {
                echo "⚠️ Twine Snap install failed"
                return 1
            }
    
            echo "✅ Twine installed via Snap"
        fi
    '

    run_step "inky" "Inky" "is_installed inky" '
        mkdir -p "$TMP_DIR"
    
        INKY_ZIP="$TMP_DIR/Inky.zip"
    
        safe_wget \
            "https://github.com/inkle/inky/releases/latest/download/Inky_linux.zip" \
            "$INKY_ZIP" || {
            echo "⚠️ Inky download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR"/Inky
        mkdir -p "$TMP_DIR"/Inky
    
        unzip -o "$INKY_ZIP" -d "$TMP_DIR"/Inky || {
            echo "⚠️ Inky unzip failed"
            return 1
        }
    
        INKY_DIR="$TMP_DIR"/Inky
    
        if [ ! -d "$INKY_DIR" ]; then
            echo "⚠️ Inky directory not found"
            return 1
        fi
    
        rm -rf /opt/gamedev/engines/Inky
        mkdir -p /opt/gamedev/engines
    
        sudo mv "$INKY_DIR" /opt/gamedev/engines/Inky

        # Download application icon
        safe_wget \
            "https://www.inklestudios.com/ink/img/inky-icon.png" \
            "/opt/gamedev/engines/Inky/icon.png" || {
            echo "⚠️ Failed to download Inky icon"
        }

    
        INKY_BIN=/opt/gamedev/engines/Inky/Inky
    
        register_bin inky "$INKY_BIN" "Inky"  "" "--no-sandbox"
    '

    run_step "tuesdayjs" "TuesdayJS" "is_installed tuesdayjs" '
        TMP_DEB="$TMP_DIR/TuesdayJS.deb"
        TMP_APPIMAGE="$TMP_DIR/TuesdayJS.AppImage"
        INSTALL_DIR="/opt/gamedev/engines/TuesdayJS"
    
        API="https://api.github.com/repos/Kirilllive/tuesday-js/releases/latest"
    
        DEB_URL=$(
            curl -s "$API" |
            jq -r "
                .assets[]
                | select(
                    (.name | ascii_downcase | endswith(\".deb\")) and
                    (.name | contains(\"linux\"))
                )
                | .browser_download_url
            " | head -n1
        )
    
        APPIMAGE_URL=$(
            curl -s "$API" |
            jq -r "
                .assets[]
                | select(
                    (.name | ascii_downcase | endswith(\".appimage\"))
                )
                | .browser_download_url
            " | head -n1
        )
    
        USE_APPIMAGE=1

        
        # if [ -n "$DEB_URL" ] && curl -fL "$DEB_URL" -o "$TMP_DEB"; then
    
        #     if sudo dpkg -i "$TMP_DEB"; then
        #         echo "✅ TuesdayJS installed via DEB"
        #         rm -f "$TMP_DEB"
        #         return 0
        #     else
        #         echo "⚠️ DEB install failed, trying dependency fix..."
        #         sudo apt -f install -y || {
        #             echo "⚠️ dependency fix failed"
        #         }
    
        #         USE_APPIMAGE=1
        #     fi
    
        #     rm -f "$TMP_DEB"
        # else
        #     echo "⚠️ DEB download failed, trying AppImage..."
        #     USE_APPIMAGE=1
        # fi
    
        if [ "$USE_APPIMAGE" -eq 1 ]; then
    
            if [ -z "$APPIMAGE_URL" ]; then
                echo "⚠️ No AppImage found in latest release of TuesdayJS"
                return 1
            fi
    
            safe_wget "$APPIMAGE_URL" "$TMP_APPIMAGE" || {
                echo "⚠️ TuesdayJS AppImage download failed"
                return 1
            }
    
            sudo mkdir -p "$INSTALL_DIR"
            sudo cp "$TMP_APPIMAGE" "$INSTALL_DIR/TuesdayJS.AppImage"
    
            extract_appimage_icon "$INSTALL_DIR/TuesdayJS.AppImage"
    
            register_bin tuesdayjs \
                "$INSTALL_DIR/TuesdayJS.AppImage" \
                "TuesdayJS" "" "--no-sandbox" "Tuesday JS"
        fi
    '
    
    run_step "love" "LOVE2D" "is_installed love" '
        sudo apt install -y love || echo "⚠️ Love2D install failed"
    '
    
    run_step "microstudio" "microStudio" "is_installed microstudio" '
    API="https://api.github.com/repos/pmgl/microstudio/releases/latest"
    
    echo "🌐 Fetching microStudio latest release..."
    
    DEB_URL=$(curl -s "$API" | jq -r "
      .assets[]
      | select(.name != null)
      | select(.name | contains(\"linux\") and endswith(\".deb\"))
      | .browser_download_url
    " | head -n 1)
    
    if [ -z "$DEB_URL" ]; then
        echo "⚠️ microStudio Linux DEB not found"
        curl -s "$API" | jq -r ".assets[].name"
        return 1
    fi
    
    echo "⬇️ Downloading: $DEB_URL"
    
    safe_wget "$DEB_URL" "$TMP_DIR/microstudio.deb" || {
        echo "⚠️ Download failed"
        return 1
    }
    
    echo "📦 Installing microStudio..."
    
    sudo dpkg -i "$TMP_DIR/microstudio.deb" || {
        echo "⚠️ dpkg failed, fixing dependencies..."
        sudo apt install -f -y || {
            echo "⚠️ dependency fix failed"
            return 1
        }
    }
    
    echo "✅ microStudio installed successfully"
    '
    
    run_step "defold" "Defold" "is_installed defold" '
    mkdir -p "$TMP_DIR"
    
    DEFOLD_ZIP="$TMP_DIR/defold.zip"
    
    safe_wget \
        "https://github.com/defold/defold/releases/latest/download/Defold-x86_64-linux.zip" \
        "$DEFOLD_ZIP" || {
        echo "⚠️ Defold download failed"
        return 1
    }
    
    rm -rf "$TMP_DIR/defold"
    mkdir -p "$TMP_DIR/defold"
    
    unzip -o "$DEFOLD_ZIP" -d "$TMP_DIR/defold" || {
        echo "⚠️ Defold unzip failed"
        return 1
    }
    
    DEFOLD_DIR=$(find "$TMP_DIR/defold" -maxdepth 1 -type d -name "Defold" | head -n 1)
    
    if [ -z "$DEFOLD_DIR" ]; then
        echo "⚠️ Defold directory not found"
        return 1
    fi
    
    rm -rf /opt/gamedev/engines/Defold
    mkdir -p /opt/gamedev/engines
    
    sudo mv "$DEFOLD_DIR" /opt/gamedev/engines/Defold
    
    sudo chmod +x /opt/gamedev/engines/Defold/Defold
    
    sudo tee /usr/local/bin/defold << 'EOF'
#!/bin/bash
cd /opt/gamedev/engines/Defold/ && ./Defold "\$@"
EOF
    
    sudo chmod +x /usr/local/bin/defold
    
    create_desktop_entry defold "Defold" "/opt/gamedev/engines/Defold" "" "" "" "com.defold.editor.Start"
    '

    run_step "whimtale" "Whimtale" "is_installed whimtale" '
        whimtale_download
    '
    
    # -----------------------------
    # ADDITIONAL GAME ENGINES
    # -----------------------------
    
    run_step "gideros" "Gideros Studio" "is_installed giderosstudio" '
    mkdir -p "$TMP_DIR"
    
    GIDEROS_ARCHIVE="$TMP_DIR/gideros.tar.xz"
    
    safe_wget \
        "https://github.com/gideros/gideros/releases/latest/download/Gideros.tar.xz" \
        "$GIDEROS_ARCHIVE" || {
        echo "⚠️ Gideros download failed"
        return 1
    }
    
    rm -rf "$TMP_DIR/gideros"
    mkdir -p "$TMP_DIR/gideros"
    
    tar -xvJf "$GIDEROS_ARCHIVE" -C "$TMP_DIR/gideros" || {
        echo "⚠️ Gideros extraction failed"
        return 1
    }
    
    GIDEROS_DIR=$(find "$TMP_DIR/gideros" -maxdepth 1 -type d -name "Gideros Studio" | head -n 1)
    
    if [ -z "$GIDEROS_DIR" ]; then
        echo "⚠️ Gideros Studio directory not found"
        return 1
    fi
    
    rm -rf /opt/gamedev/engines/Gideros
    mkdir -p /opt/gamedev/engines
    
    sudo mv "$GIDEROS_DIR" /opt/gamedev/engines/Gideros
    
    sudo chmod +x /opt/gamedev/engines/Gideros/GiderosStudio
    sudo chmod +x /opt/gamedev/engines/Gideros/GiderosPlayer
    sudo chmod +x /opt/gamedev/engines/Gideros/GiderosFontCreator
    sudo chmod +x /opt/gamedev/engines/Gideros/GiderosTexturePacker
    
    sudo tee /usr/local/bin/giderosstudio > /dev/null << "EOF"
#!/bin/bash
cd /opt/gamedev/engines/Gideros && LD_LIBRARY_PATH=/opt/gamedev/engines/Gideros ./GiderosStudio "\$@"
EOF
    
    sudo tee /usr/local/bin/giderosplayer > /dev/null << "EOF"
#!/bin/bash
cd /opt/gamedev/engines/Gideros && LD_LIBRARY_PATH=/opt/gamedev/engines/Gideros ./GiderosPlayer "\$@"
EOF
    
    sudo tee /usr/local/bin/giderosfontcreator > /dev/null << "EOF"
#!/bin/bash
cd /opt/gamedev/engines/Gideros && LD_LIBRARY_PATH=/opt/gamedev/engines/Gideros ./GiderosFontCreator "\$@"
EOF
    
    sudo tee /usr/local/bin/giderostexturepacker > /dev/null << "EOF"
#!/bin/bash
cd /opt/gamedev/engines/Gideros && LD_LIBRARY_PATH=/opt/gamedev/engines/Gideros ./GiderosTexturePacker "\$@"
EOF
    
    sudo chmod +x /usr/local/bin/giderosstudio
    sudo chmod +x /usr/local/bin/giderosplayer
    sudo chmod +x /usr/local/bin/giderosfontcreator
    sudo chmod +x /usr/local/bin/giderostexturepacker
    
    create_desktop_entry giderosstudio "Gideros Studio" "/opt/gamedev/engines/Gideros"
    create_desktop_entry giderosplayer "Gideros Player" "/opt/gamedev/engines/Gideros"
    create_desktop_entry giderosfontcreator "Gideros Font Creator" "/opt/gamedev/engines/Gideros"
    create_desktop_entry giderostexturepacker "Gideros Texture Packer" "/opt/gamedev/engines/Gideros"
    '
    
    run_step "solarus" "Solarus RPG Engine" "is_installed solarus-editor" '
    SOLARUS_VERSION="2.0.4"
    
    EDITOR_URL="https://gitlab.com/api/v4/projects/solarus-games%2Fsolarus/packages/generic/solarus/${SOLARUS_VERSION}/solarus-v2.0.4-linux-x64.tar.gz"
    LAUNCHER_URL="https://gitlab.com/api/v4/projects/solarus-games%2Fsolarus/packages/generic/solarus/${SOLARUS_VERSION}/solarus-launcher-v2.0.4-linux-x64.tar.gz"
    
    EDITOR_TAR="$TMP_DIR/solarus-editor.tar.gz"
    LAUNCHER_TAR="$TMP_DIR/solarus-launcher.tar.gz"
    
    APP_DIR="/opt/gamedev/engines/solarus"
    
    safe_wget "$EDITOR_URL" "$EDITOR_TAR" || {
      echo "⚠️ Solarus Editor download failed"
      return 1
    }
    
    safe_wget "$LAUNCHER_URL" "$LAUNCHER_TAR" || {
      echo "⚠️ Solarus Launcher download failed"
      return 1
    }
    
    rm -rf "$APP_DIR"
    mkdir -p "$APP_DIR/editor" "$APP_DIR/launcher"
    
    tar -xzf "$EDITOR_TAR" -C "$APP_DIR/editor" || {
      echo "⚠️ Solarus Editor extraction failed"
      return 1
    }
    
    tar -xzf "$LAUNCHER_TAR" -C "$APP_DIR/launcher" || {
      echo "⚠️ Solarus Launcher extraction failed"
      return 1
    }
    
    EDITOR_BIN=$(find "$APP_DIR/editor" -type f -name "*.AppImage" | head -n1)
    LAUNCHER_BIN=$(find "$APP_DIR/launcher" -type f -name "*.AppImage" | head -n1)
    
    if [ -z "$EDITOR_BIN" ]; then
      echo "⚠️ Could not locate Solarus Editor AppImage"
      find "$APP_DIR/editor" -type f | head -50
      return 1
    fi
    
    if [ -z "$LAUNCHER_BIN" ]; then
      echo "⚠️ Could not locate Solarus Launcher AppImage"
      find "$APP_DIR/launcher" -type f | head -50
      return 1
    fi
    
    chmod +x "$EDITOR_BIN" "$LAUNCHER_BIN"
    
    extract_appimage_icon "$EDITOR_BIN"
    register_bin solarus-editor "$EDITOR_BIN" "Solarus Editor"
    
    extract_appimage_icon "$LAUNCHER_BIN"
    register_bin solarus-launcher "$LAUNCHER_BIN" "Solarus Launcher"
    '
    
    run_step "eldiron" "Eldiron RPG Engine" "is_installed eldiron-creator" '
    API="https://api.github.com/repos/markusmoenig/Eldiron/releases"
    
    echo "🌐 Fetching latest available Eldiron release..."
    
    RELEASES=$(curl -s "$API")
    
    DEB_URL=$(echo "$RELEASES" | jq -r "
      .[]
      | select(.assets? != null)
      | .assets[]
      | select(.name? != null)
      | select(.name | endswith(\".deb\"))
      | .browser_download_url
    " | head -n 1)
    
    if [ -z "$DEB_URL" ]; then
        echo "⚠️ No Eldiron .deb found in releases"
        return 1
    fi
    
    echo "⬇️ Downloading: $DEB_URL"
    
    safe_wget "$DEB_URL" "$TMP_DIR/eldiron.deb" || {
        echo "⚠️ Download failed"
        return 1
    }
    
    echo "📦 Installing Eldiron..."
    
    sudo dpkg -i "$TMP_DIR/eldiron.deb" || {
        echo "⚠️ dpkg failed, fixing dependencies..."
        sudo apt install -f -y || {
            echo "⚠️ dependency fix failed"
            return 1
        }
    
        sudo dpkg -i "$TMP_DIR/eldiron.deb" || {
            echo "⚠️ installation failed"
            return 1
        }
    }
    '
    
    run_step "gb-studio" "GB Studio" "is_installed gb-studio" '
    API="https://api.github.com/repos/chrismaltby/gb-studio/releases/latest"
    
    echo "🌐 Fetching GB Studio latest release..."
    
    DEB_URL=$(curl -s "$API" | jq -r "
      .assets[]
      | select(.name != null)
      | select(.name | endswith(\".deb\"))
      | select(.name | contains(\"arm64\") | not)
      | .browser_download_url
    " | head -n1)
    
    if [ -z "$DEB_URL" ]; then
        echo "⚠️ GB Studio Linux DEB not found"
        curl -s "$API" | jq -r ".assets[].name"
        return 1
    fi
    
    echo "⬇️ Downloading: $DEB_URL"
    
    safe_wget "$DEB_URL" "$TMP_DIR/gbstudio.deb" || {
        echo "⚠️ Download failed"
        return 1
    }
    
    echo "📦 Installing GB Studio..."
    
    sudo dpkg -i "$TMP_DIR/gbstudio.deb" || {
        echo "⚠️ dpkg failed, fixing dependencies..."
        sudo apt install -f -y || {
            echo "⚠️ dependency fix failed"
            return 1
        }
    
        sudo dpkg -i "$TMP_DIR/gbstudio.deb" || {
            echo "⚠️ installation failed"
            return 1
        }
    }
    '

    run_step "ags" "Adventure Game Studio Runtime" "is_installed ags" '
        API="https://api.github.com/repos/adventuregamestudio/ags/releases/latest"
        
        echo "🌐 Fetching Adventure Game Studio latest release..."
        
        DEB_URL=$(curl -s "$API" | jq -r "
          .assets[]
          | select(.name != null)
          | select(.name | contains(\"amd64\") and endswith(\".deb\"))
          | .browser_download_url
        " | head -n 1)
        
        if [ -z "$DEB_URL" ]; then
            echo "⚠️ Adventure Game Studio Runtime AMD64 DEB not found"
            curl -s "$API" | jq -r ".assets[].name"
            return 1
        fi
        
        echo "⬇️ Downloading: $DEB_URL"
        
        safe_wget "$DEB_URL" "$TMP_DIR/ags.deb" || {
            echo "⚠️ Download failed"
            return 1
        }
        
        echo "📦 Installing Adventure Game Studio Runtime..."
        
        sudo dpkg -i "$TMP_DIR/ags.deb" || {
            echo "⚠️ dpkg failed, fixing dependencies..."
            sudo apt install -f -y || {
                echo "⚠️ dependency fix failed"
                return 1
            }
        }
        
        echo "✅ Adventure Game Studio Runtime installed successfully"
    '

    run_step "babylonjs-editor" "Babylon.JS Editor" "is_installed babylonjs-editor" '
        BABYLON_URL=https://babylonjs-editor.fra1.cdn.digitaloceanspaces.com/updates/BabylonJS%20Editor-5.4.2.AppImage
        BABYLON_BASE="/opt/gamedev/engines/babylonjs-editor"
        BABYLON_PATH="$BABYLON_BASE/babylonjs-editor.AppImage"
        
        if [ -z "$BABYLON_URL" ]; then
            echo "⚠️ Could not find x86_64 AppImage"
            return 1
        fi
    
        safe_exists "$BABYLON_PATH" || {
            rm -rf "$BABYLON_BASE"
            mkdir -p "$BABYLON_BASE"
        }
        
        safe_wget "$BABYLON_URL" "$BABYLON_PATH" || {
            echo "⚠️ Download failed"
            return 1
        }
        
        extract_appimage_icon "$BABYLON_PATH"
        register_bin babylonjs-editor "$BABYLON_PATH" "Babylon.JS Editor" "" "--no-sandbox" "Babylon.js Editor"
    '
    
    
    # -----------------------------
    # EXTRA GAME ENGINES
    # -----------------------------

    run_step "snapd" "Snap Support" "command -v snap >/dev/null 2>&1" '
        if ! command -v snap >/dev/null 2>&1; then
            echo "Installing snapd..."
    
            if ! sudo apt install -y snapd; then
                echo "Standard snapd install failed, attempting Linux Mint workaround..."
    
                NOSNAP="/etc/apt/preferences.d/nosnap.pref"
                BACKUP="$TMP_DIR/nosnap.pref.bak"
    
                if [ -f "$NOSNAP" ]; then
                    sudo mv "$NOSNAP" "$BACKUP"
                fi
    
                sudo apt update
                sudo apt install -y snapd
    
                if [ -f "$BACKUP" ]; then
                    sudo mv "$BACKUP" "$NOSNAP"
                fi
            fi
        fi
    
        command -v snap >/dev/null 2>&1
    '
    
    run_step "solar2d" "Solar2D" "command -v solar2d >/dev/null 2>&1 || snap list solar2d >/dev/null 2>&1" '
    
        if ! command -v snap >/dev/null 2>&1; then
            echo "Snap is required for Solar2D."
            exit 1
        fi
    
        sudo snap install solar2d

        create_desktop_entry "solar2d" "Solar2D" "/snap/solar2d/current/meta/gui" "" "" "" "Solar2DSimulator"
    '

    run_step "go" "GoLang" "command -v go >/dev/null 2>&1" '
    
        if ! command -v snap >/dev/null 2>&1; then
            echo "Snap is required for Solar2D."
            exit 1
        fi
    
        sudo snap install go --classic
    '

    run_step "gamemaker" "GameMaker" "find /opt -maxdepth 2 -type f -path '/opt/GameMaker*/GameMaker'  | grep -q . 2>&1" '
        TMP_DEB="$TMP_DIR/GameMaker.deb"
    
        curl -fL "https://gamemaker.io/en/download/ubuntu/lts/GameMaker.zip" -o "$TMP_DEB"
        sudo apt install -y "$TMP_DEB"
    
        rm -f "$TMP_DEB"
    '

    run_step "flare" "Flare RPG Game Engine" "command -v flare >/dev/null 2>&1"'
        sudo apt install -y flare flare-game flare-engine
    '

    run_step "intersect" "Intersect Engine" "is_installed intersect-client intersect-server" '
        mkdir -p "$TMP_DIR"
    
        INTERSECT_ZIP="$TMP_DIR/intersect.zip"
    
        RELEASES=$(safe_wget -qO- "https://api.github.com/repos/AscensionGameDev/Intersect-Engine/releases")
    
        ZIP_URL=$(echo "$RELEASES" | jq -r "
          .[]
          | select(.assets? != null)
          | .assets[]
          | select(.name? != null)
          | select(
              (.name | ascii_downcase | endswith(\".zip\")) and
              (.name | ascii_downcase | contains(\"linux\")) and
              (.name | ascii_downcase | contains(\"x64\")) and
              (.name | ascii_downcase | contains(\"full\"))
          )
          | .browser_download_url
        " | head -n 1)
    
        if [ -z "$ZIP_URL" ] || [ "$ZIP_URL" = "null" ]; then
            ZIP_URL="https://github.com/AscensionGameDev/Intersect-Engine/releases/download/v0.8.0-beta.580/intersect-linux-x64-full-0.8.0-beta.580+build.f1bde62dc3fb12654a4a636d32441d62418a3a9c.zip"
        fi
    
        safe_wget "$ZIP_URL" "$INTERSECT_ZIP" || {
            echo "⚠️ Intersect Engine download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR/intersect"
        mkdir -p "$TMP_DIR/intersect"
    
        unzip -o "$INTERSECT_ZIP" -d "$TMP_DIR/intersect" || {
            echo "⚠️ Intersect Engine unzip failed"
            return 1
        }
    
        rm -rf /opt/gamedev/engines/Intersect
        mkdir -p /opt/gamedev/engines
    
        sudo mv "$TMP_DIR/intersect" /opt/gamedev/engines/Intersect
    
        sudo chmod +x \
            "/opt/gamedev/engines/Intersect/Client and Editor/Intersect Client" \
            "/opt/gamedev/engines/Intersect/Server/Intersect Server"

        sudo tee /usr/local/bin/intersect-client > /dev/null << "EOF"
#!/bin/bash
cd "/opt/gamedev/engines/Intersect/Client and Editor" && ./Intersect\ Client "\$@"
EOF

        sudo chmod +x /usr/local/bin/intersect-client

        sudo tee /usr/local/bin/intersect-server > /dev/null << "EOF"
#!/bin/bash
cd "/opt/gamedev/engines/Intersect/Server" && ./Intersect\ Server "\$@"
EOF

        sudo chmod +x /usr/local/bin/intersect-server

        # Download application icon
        safe_wget \
            "https://www.ascensiongamedev.com/uploads/monthly_2023_03/intersect-logo-qu.thumb.png.a5bec9d7eccb1650d14a20bc20b4d978.png" \
            "/opt/gamedev/engines/Intersect/icon.png" || {
            echo "⚠️ Failed to download icon"
        }
        
        create_desktop_entry intersect-client "Intersect Client" "/opt/gamedev/engines/Intersect"
        create_desktop_entry intersect-server "Intersect Server" "/opt/gamedev/engines/Intersect" "" "" "true"
    '

    run_step "tic80" "TIC-80" "is_installed tic80" '
        API="https://api.github.com/repos/nesbox/TIC-80/releases/latest"
        FALLBACK_URL="https://github.com/nesbox/TIC-80/releases/download/v1.1.2837/tic80-v1.1-linux.deb"
    
        echo "🌐 Fetching TIC-80 latest release..."
    
        DEB_URL=$(curl -fsSL "$API" 2>/dev/null | jq -r "
          .assets[]
          | select(.name != null)
          | select(.name | contains(\"linux\") and endswith(\".deb\"))
          | .browser_download_url
        " | head -n 1)
    
        if [ -z "$DEB_URL" ] || [ "$DEB_URL" = "null" ]; then
            echo "⚠️ TIC-80 latest DEB not found, using fallback"
            DEB_URL="$FALLBACK_URL"
        fi
    
        echo "⬇️ Downloading: $DEB_URL"
    
        safe_wget "$DEB_URL" "$TMP_DIR/tic80.deb" || {
            echo "⚠️ Download failed"
            return 1
        }
    
        echo "📦 Installing TIC-80..."
    
        sudo dpkg -i "$TMP_DIR/tic80.deb" || {
            echo "⚠️ dpkg failed, fixing dependencies..."
            sudo apt install -f -y || {
                echo "⚠️ dependency fix failed"
                return 1
            }
        }
    
        echo "✅ TIC-80 installed successfully"
    '
    
    # -----------------------------
    # Python Libraries TOOLS
    # -----------------------------
    
    run_step  "python-env" "Python Game Dev Env" "test -d /opt/gamedev/python-env" '
    python3 -m venv /opt/gamedev/python-env
    '
    
    run_step "pygame" "Python Game Dev Packages" "test -f /opt/gamedev/python-env/bin/python" '
        PYTHON=/opt/gamedev/python-env/bin/python
    
        for pkg in \
            pygame pyglet kivy arcade moderngl pymunk pillow numpy \
            noise pyinstaller pyxel panda3d ursina raylib pygbag
        do
            "$PYTHON" -m pip install -U "$pkg" || echo "Failed to install $pkg"
        done
    '

    run_step "pipx-packages" "Python CLI Packages" "is_ok pygbag pyinstaller" '
        for pkg in pyinstaller pygbag; do
            pipx install ${FORCE_UPDATE:+--force} "$pkg" || echo "Failed to install $pkg"
        done
        pipx ensurepath
    '

    # Add python libraries in path
    # grep -qxF 'export PATH="/opt/gamedev/python-env/bin:$PATH"' ~/.profile || \
    #     echo 'export PATH="/opt/gamedev/python-env/bin:$PATH"' >> ~/.profile
    
    # source ~/.profile

    # grep -qxF 'export PATH="/opt/gamedev/python-env/bin:$PATH"' ~/.bashrc || \
    #     echo 'export PATH="/opt/gamedev/python-env/bin:$PATH"' >> ~/.bashrc

    # source ~/.bashrc

    add_path_entry_all "/opt/gamedev/python-env/bin"

    export PATH="/opt/gamedev/python-env/bin:$PATH"

    run_step "uv" "uv Python package manager" "command -v uv" '
        curl -LsSf https://astral.sh/uv/install.sh | sh
    '    
    
    # -----------------------------
    # CREATIVE TOOLS
    # -----------------------------
    
    run_step "blender" "Blender" "is_installed blender" '
    sudo apt install -y blender
    '
    
    run_step "gimp" "GIMP" "is_installed gimp" '
    sudo apt install -y gimp
    '
    
    run_step "krita" "Krita" "is_installed krita" '
    sudo apt install -y krita
    '
    
    run_step "inkscape" "Inkscape" "is_installed inkscape" '
    sudo apt install -y inkscape
    '
    
    run_step "pikopixel" "Piko Pixel" "is_installed PikoPixel" '
    sudo apt install -y pikopixel.app
    '

    run_step "pixelorama" "Pixelorama" "is_installed pixelorama" '
    API="https://api.github.com/repos/Orama-Interactive/Pixelorama/releases/latest"
    
    PIXEL_URL=$(
      curl -s "$API" |
      jq -r "
        .assets[]
        | select(.name | test(\"Linux\"; \"i\"))
        | select(.name | test(\"64bit\"; \"i\"))
        | select(.name | endswith(\".tar.gz\"))
        | .browser_download_url
      " | head -n1
    )
    
    if [ -z "$PIXEL_URL" ]; then
        echo "⚠️ Could not find Pixelorama Linux 64bit tar.gz"
        return 1
    fi
    
    echo "⬇️ Pixelorama URL: $PIXEL_URL"
    
    PIXEL_ARCHIVE="$TMP_DIR/pixelorama.tar.gz"
    PIXEL_DIR="/opt/gamedev/tools/pixelorama"
    
    safe_wget "$PIXEL_URL" "$PIXEL_ARCHIVE" || {
        echo "⚠️ Pixelorama download failed"
        return 1
    }
    
    rm -rf "$PIXEL_DIR"
    mkdir -p "$PIXEL_DIR"
    
    tar -xzf "$PIXEL_ARCHIVE" -C "$PIXEL_DIR" || {
        echo "⚠️ Extraction failed"
        return 1
    }
    
    PIXEL_BIN=$(find "$PIXEL_DIR" -type f -name "Pixelorama*" -executable | head -n1)
    
    if [ -z "$PIXEL_BIN" ]; then
        echo "⚠️ Pixelorama binary not found"
        return 1
    fi
    
    register_bin pixelorama "$PIXEL_BIN" "Pixelorama" "Graphics;"
    '
    
    run_step "libresprite" "LibreSprite" "is_installed libresprite" '
    API="https://api.github.com/repos/LibreSprite/LibreSprite/releases/latest"
    
    ZIP_URL=$(
      curl -s "$API" |
      jq -r "
        .assets[]
        | select(.name | test(\"linux.*x86_64.*zip$\"; \"i\"))
        | .browser_download_url
      " | head -n1
    )
    
    if [ -z "$ZIP_URL" ]; then
        echo "⚠️ Could not find LibreSprite Linux x86_64 zip"
        return 0
    fi
    
    echo "⬇️ LibreSprite URL: $ZIP_URL"
    
    LIBRE_ZIP="$TMP_DIR/libresprite.zip"
    LIBRE_DIR="/opt/gamedev/tools/libresprite"
    
    safe_wget "$ZIP_URL" "$LIBRE_ZIP" || {
        echo "⚠️ LibreSprite download failed"
        return 1
    }
    
    rm -rf "$LIBRE_DIR"
    mkdir -p "$LIBRE_DIR"
    
    unzip -o "$LIBRE_ZIP" -d "$LIBRE_DIR" || {
        echo "⚠️ Extraction failed"
        return 1
    }
    
    # Find actual AppImage inside extracted folder
    LS_BIN=$(find "$LIBRE_DIR" -type f -name "*.AppImage" | head -n 1)
    
    if [ -z "$LS_BIN" ]; then
        echo "⚠️ LibreSprite AppImage not found after extraction"
        return 1
    fi
    
    register_bin libresprite "$LS_BIN" "LibreSprite" "Graphics;"
    '

    run_step "effekseer" "Effekseer" "is_installed effekseer" '
        mkdir -p "$TMP_DIR"
    
        EFK_ZIP="$TMP_DIR/Effekseer.zip"
    
        API="https://api.github.com/repos/effekseer/Effekseer/releases/latest"
    
        EFK_URL=$(
          curl -s "$API" |
          jq -r "
              .assets[]
              | select(
                  (.name | ascii_downcase | contains(\"linux\")) and
                  (.name | endswith(\".zip\"))
                )
              | .browser_download_url
            " | head -n1
        )
    
        if [ -z "$EFK_URL" ]; then
          echo "⚠️ Could not find Effekseer Linux build"
          return 1
        fi
    
        safe_wget \
            "$EFK_URL" \
            "$EFK_ZIP" || {
            echo "⚠️ Effekseer download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR"/Effekseer
        mkdir -p "$TMP_DIR"/Effekseer
    
        unzip -o "$EFK_ZIP" -d "$TMP_DIR"/Effekseer || {
            echo "⚠️ Effekseer unzip failed"
            return 1
        }
    
        EFK_BASE_DIR="$TMP_DIR"/Effekseer
        EFK_DIR=$(find "$EFK_BASE_DIR" -mindepth 1 -maxdepth 1 -type d -iname "*effekseer*" | head -n1)
    
        if [ ! -d "$EFK_DIR" ]; then
            echo "⚠️ Effekseer directory not found"
            return 1
        fi
    
        rm -rf /opt/gamedev/tools/Effekseer
        mkdir -p /opt/gamedev/tools
    
        sudo mv "$EFK_DIR" /opt/gamedev/tools/Effekseer

        # Download application icon
        safe_wget \
            "https://avatars.githubusercontent.com/u/5723431" \
            "/opt/gamedev/tools/Effekseer/Tool/icon.png" || {
            echo "⚠️ Failed to download Effekseer icon"
        }

    
        EFK_BIN=/opt/gamedev/tools/Effekseer/Tool/Effekseer
    
        register_bin effekseer "$EFK_BIN" "Effekseer" "Graphics;"
    '

    run_step "freetexturepacker" "FreeTexturePacker" "is_installed freetexturepacker" '
        TMP_DEB="$TMP_DIR/FreeTexturePacker-amd64.deb"
        TMP_APPIMAGE="$TMP_DIR/FreeTexturePacker-x86_64.AppImage"
        INSTALL_DIR="/opt/gamedev/tools/FreeTexturePacker"
    
        USE_APPIMAGE=0
    
        if safe_wget
            "https://github.com/odrick/free-tex-packer/releases/download/v0.6.7/FreeTexturePacker-amd64.deb" \
            "$TMP_DEB"; then
    
            if sudo dpkg -i "$TMP_DEB"; then
                echo "✅ FreeTexturePacker installed via DEB"
                rm -f "$TMP_DEB"
                return 0
            else
                echo "⚠️ DEB install failed, trying dependency fix..."
                sudo apt -f install -y || {
                    echo "⚠️ dependency fix failed"
                }
    
                USE_APPIMAGE=1
            fi
    
            rm -f "$TMP_DEB"
        else
            echo "⚠️ DEB download failed, trying AppImage..."
            USE_APPIMAGE=1
        fi
    
        if [ "$USE_APPIMAGE" -eq 1 ]; then
            safe_wget \
                "https://github.com/odrick/free-tex-packer/releases/download/v0.6.7/FreeTexturePacker-x86_64.AppImage" \
                "$TMP_APPIMAGE" || {
                echo "⚠️ AppImage download failed"
                return 1
            }
    
            sudo mkdir -p "$INSTALL_DIR"
            sudo cp "$TMP_APPIMAGE" "$INSTALL_DIR/FreeTexturePacker.AppImage"
    
            extract_appimage_icon "$INSTALL_DIR/FreeTexturePacker.AppImage"
    
            register_bin freetexturepacker \
                "$INSTALL_DIR/FreeTexturePacker.AppImage" \
                "Free texture packer" "Graphics;" "" "free-tex-packer"
        fi
    '

    run_step "synfig" "Synfig Studio" "is_installed synfig" '
        if sudo apt install -y synfigstudio; then
            echo "✅ Synfig Studio installed via APT"
        else
            echo "⚠️ APT install failed, trying Flatpak (Flathub)..."
    
            if ! command -v flatpak >/dev/null 2>&1; then
                sudo apt install -y flatpak || {
                    echo "❌ Flatpak installation failed"
                    return 0
                }
            fi
    
            flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
            flatpak install -y flathub org.synfig.SynfigStudio || {
                echo "⚠️ Synfig Studio Flatpak install failed"
                return 1
            }
    
            echo "✅ Synfig Studio installed via Flathub"
        fi
    '

    run_step "pencil2d" "Pencil2D" "is_installed pencil2d" '
        sudo apt install -y pencil2d || echo "⚠️ Pencil2D install failed"
    '

    
    run_step "opentoonz" "OpenToonz" "is_installed opentoonz" '
        if sudo apt install -y opentoonz; then
            echo "✅ OpenToonz installed via APT"
        else
            echo "⚠️ APT install failed, trying Flatpak (Flathub)..."
    
            if ! command -v flatpak >/dev/null 2>&1; then
                sudo apt install -y flatpak || {
                    echo "❌ Flatpak installation failed"
                    return 0
                }
            fi
    
            flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
            if flatpak install -y flathub io.github.OpenToonz.OpenToonz; then
                echo "✅ OpenToonz installed via Flathub"
            else
                echo "⚠️ Flatpak install failed, trying Snap..."
    
                if ! command -v snap >/dev/null 2>&1; then
                    sudo apt install -y snapd || {
                        echo "❌ Snapd installation failed"
                        return 0
                    }
                fi
    
                sudo snap install opentoonz || {
                    echo "⚠️ OpenToonz Snap install failed"
                    return 1
                }
    
                echo "✅ OpenToonz installed via Snap"
            fi
        fi
    '

    run_step "makehuman" "MakeHuman" "is_installed makehuman-community" '
        sudo add-apt-repository -y ppa:makehuman-official/makehuman-community
        sudo apt update
    
        # Main application
        sudo apt install -y makehuman-community
    
        # Included automatically with makehuman-community or no longer packaged separately
        # sudo apt install -y makehuman-community-plugins-assetdownloader
        # sudo apt install -y makehuman-community-plugins-socket
        # sudo apt install -y mhx2-makehuman-exchange
        # sudo apt install -y makehuman-blendertools

        # These are from documentation but their package names have been changed
        # sudo apt install -y makehuman-targets-dev
        # sudo apt install -y makehuman-clothes-dev
        # sudo apt install -y makehuman-hair-dev
        # sudo apt install -y makehuman-bodyparts-dev

    
        # Development assets
        sudo apt install -y makehuman-community-targets-dev
        sudo apt install -y makehuman-community-clothes-dev
        sudo apt install -y makehuman-community-hair-dev
        sudo apt install -y makehuman-community-bodyparts-dev
    '

    run_step "armorpaint" "ArmorPaint" "is_installed armorpaint" '
        ARMORPAINT_DIR="$BASE/tools/armorpaint"
    
        if [[ ! -d "$ARMORPAINT_DIR" ]]; then
            echo "Cloning ArmorPaint..."
            git clone --recursive https://github.com/armory3d/armorpaint.git "$ARMORPAINT_DIR"
        else
            echo "ArmorPaint repository already exists..."
            cd "$ARMORPAINT_DIR"
            git pull --rebase
            git submodule update --init --recursive
        fi
    
        cd "$ARMORPAINT_DIR"
    
        echo "Building ArmorPaint..."
    
        if [[ -f "./base/make" ]]; then
            chmod +x ./base/make
            cd paint && ../base/make --run
        else
            echo "❌ ArmorPaint build script not found"
            return 0
        fi
    
        ARMORPAINT_BIN=$(find "$ARMORPAINT_DIR" -type f -name "ArmorPaint" -executable | head -n 1)
    
        if [[ -z "$ARMORPAINT_BIN" ]]; then
            echo "❌ ArmorPaint binary not found after build"
            
            echo "Finding manually ..."
            ARMORPAINT_BIN_BASE="$ARMORPAINT_DIR"/paint/build/out
            ARMORPAINT_BIN="$ARMORPAINT_BIN_BASE"/ArmorPaint
            if [[ -z "$ARMORPAINT_BIN" ]]; then
                echo "❌ ArmorPaint binary not found at all"
                return 1
            fi
            
        fi
        
    
        echo "Downloading ArmorPaint icon..."
    
        ARMORPAINT_ICON="$ARMORPAINT_BIN_BASE/icon.png"
    
        # if ! safe_wget \
        #     "https://dn710809.ca.archive.org/0/items/github.com-armory3d-armorpaint_-_2019-11-03_09-06-40/cover.jpg" \
        #     "$ARMORPAINT_ICON"; then
    
        #     echo "⚠️ Archive icon failed, trying official ArmorPaint icon..."
    
        #     if ! safe_wget \
        #         "https://armorpaint.org/img/Logo.png" \
        #         "$ARMORPAINT_ICON"; then
    
        #         echo "⚠️ Failed to download ArmorPaint icon"
        #     fi
        # fi
    
        register_bin \
            "armorpaint" \
            "$ARMORPAINT_BIN" \
            "ArmorPaint" \
            "Graphics;"
    '
    
    # -----------------------------
    # AUDIO / VIDEO
    # -----------------------------
    
    run_step "vlc" "VLC Media Player" "is_installed vlc" '
    sudo apt install -y vlc || echo "⚠️ VLC install failed"
    '
    
    run_step "kdenlive" "Kdenlive Video Editor" "is_installed kdenlive" '
    sudo apt install -y kdenlive || echo "⚠️ Kdenlive install failed"
    '
    
    run_step "obs" "OBS Studio" "is_installed obs" '
    sudo apt install -y obs-studio || echo "⚠️ OBS Studio install failed"
    '
    
    # run_step "lmms" "LMMS Digital Audio Workstation" "is_installed lmms" '
    # sudo apt install -y lmms || echo "⚠️ LMMS install failed"
    # '

    run_step "lmms" "LMMS Digital Audio Workstation" "is_installed lmms" '
        API="https://api.github.com/repos/LMMS/lmms/releases/latest"
    
        echo "🌐 Fetching LMMS latest release..."
    
        LMMS_URL=$(curl -s "$API" | jq -r "
          .assets[]
          | select(.name != null)
          | select(
              (.name | ascii_downcase | contains(\"linux\")) and
              (.name | ascii_downcase | endswith(\".appimage\"))
            )
          | .browser_download_url
        " | head -n1)
    
        if [ -z "$LMMS_URL" ]; then
            echo "⚠️ LMMS Linux AppImage not found"
            echo "Available assets:"
            curl -s "$API" | jq -r ".assets[].name"
            return 1
        fi
    
        echo "⬇️ Downloading: $LMMS_URL"
    
        safe_wget "$LMMS_URL" "$TMP_DIR/lmms.AppImage" || {
            echo "⚠️ LMMS download failed"
            return 1
        }
    
        mkdir -p "$BASE/tools/lmms"
    
        LMMS_BIN="$BASE/tools/lmms/lmms"
    
        cp "$TMP_DIR/lmms.AppImage" "$LMMS_BIN"
    
        register_bin lmms "$LMMS_BIN" "LMMS" "AudioVideo;Audio;"
    
        echo "✅ LMMS installed successfully"
    '
    
    run_step "audacity" "Audacity Audio Editor" "is_installed audacity" '
    sudo apt install -y audacity || echo "⚠️ Audacity install failed"
    '
    
    run_step "ardour" "Ardour Digital Audio Workstation" "is_installed ardour" '
    sudo apt install -y ardour || echo "⚠️ Ardour install failed"
    '
    
    run_step "hydrogen" "Hydrogen Drum Machine" "is_installed hydrogen" '
    sudo apt install -y hydrogen hydrogen-drumkits || echo "⚠️ Hydrogen install failed"
    '
    
    run_step "carla" "Carla" "is_installed carla" '
        # Core Application & Shared Data
        sudo apt install -y carla || echo "⚠️ Carla standalone install failed"
        sudo apt install -y carla-data || echo "⚠️ Carla data install failed"
        
        # DAW Plugin Versions (Run Carla inside other DAWs)
        sudo apt install -y carla-lv2 || echo "⚠️ Carla LV2 plugin install failed"
        sudo apt install -y carla-vst || echo "⚠️ Carla VST plugin install failed"        
    '
    
    run_step "carla-ext" "Carla Extended Setup" "is_installed carla-dev" '
        # Linux Plugin Bridges (Sandboxing & 32-bit support)
        sudo apt install -y carla-bridge-linux64 || echo "⚠️ Carla Linux 64-bit bridge install failed"
        sudo apt install -y carla-bridge-linux32 || echo "⚠️ Carla Linux 32-bit bridge install failed"
        
        # Windows Plugin Bridges (64-bit & 32-bit via Wine)
        sudo apt install -y carla-bridge-win64 || echo "⚠️ Carla Windows 64-bit bridge install failed"
        sudo apt install -y carla-bridge-wine64 || echo "⚠️ Carla Wine 64-bit bridge install failed"
        sudo apt install -y carla-bridge-win32 || echo "⚠️ Carla Windows 32-bit bridge install failed"
        sudo apt install -y carla-bridge-wine32 || echo "⚠️ Carla Wine 32-bit bridge install failed"
        
        # Optional Development Headers
        sudo apt install -y carla-dev || echo "⚠️ Carla dev headers install failed"
    '
        
    run_step "dexed" "Dexed" "is_installed dexed" '
        API="https://api.github.com/repos/asb2m10/dexed/releases/latest"
    
        echo "🌐 Fetching Dexed latest release..."
    
        DEXED_URL=$(curl -s "$API" | jq -r "
          .assets[]
          | select(.name != null)
          | select(
              (.name | ascii_downcase | contains(\"lnx\")) and
              (.name | endswith(\".zip\"))
            )
          | .browser_download_url
        " | head -n1)
    
        if [ -z "$DEXED_URL" ]; then
            echo "⚠️ Dexed Linux build not found"
            echo "Available assets:"
            curl -s "$API" | jq -r ".assets[].name"
            return 1
        fi
    
        echo "⬇️ Downloading: $DEXED_URL"
    
        safe_wget "$DEXED_URL" "$TMP_DIR/dexed.zip" || {
            echo "⚠️ Dexed download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR/dexed"
        mkdir -p "$TMP_DIR/dexed"
    
        unzip -q "$TMP_DIR/dexed.zip" -d "$TMP_DIR/dexed" || {
            echo "⚠️ Dexed extraction failed"
            return 1
        }

        register_vst_bin dexed Dexed
    
        echo "✅ Dexed installed successfully"
    '
    
   run_step "surge-xt" "Surge XT" "is_deb_installed surge-xt" '
        API="https://api.github.com/repos/surge-synthesizer/releases-xt/releases/latest"
    
        echo "🌐 Fetching Surge XT latest release..."
    
        URL=$(curl -s "$API" | jq -r "
          .assets[]
          | select(.name | test(\"^surge-xt-linux-x64-.*\\\\.deb$\"))
          | .browser_download_url
        " | head -n1)
    
        if [ -z "$URL" ]; then
            echo "⚠️ Surge XT Linux package not found"
            return 1
        fi
    
        safe_wget "$URL" "$TMP_DIR/surge-xt.deb" || {
            echo "⚠️ Surge XT download failed"
            return 1
        }
    
        sudo apt install -y "$TMP_DIR/surge-xt.deb"
    
        echo "✅ Surge XT installed"
    '

    run_step "helm" "Helm" "is_installed helm" '
        URL="https://tytel.org/static/dist/helm_0.9.0_amd64_r.deb"
    
        echo "⬇️ Downloading Helm..."
    
        safe_wget "$URL" "$TMP_DIR/helm.deb" || {
            echo "⚠️ Helm download failed"
            return 1
        }
    
        echo "📦 Installing Helm..."
    
        sudo dpkg -i "$TMP_DIR/helm.deb" || {
            echo "⚠️ Fixing dependencies..."
            sudo apt install -f -y || {
                echo "⚠️ Dependency fix failed"
                return 0
            }
        }
    
        echo "✅ Helm installed successfully"
    '
    
    run_step "tal-noisemaker" "TAL-NoiseMaker" "is_vst3_installed TAL-NoiseMaker" '
        URL="https://tal-software.com/downloads/plugins/TAL-NoiseMaker_64_linux.zip"
    
        echo "⬇️ Downloading TAL-NoiseMaker..."
    
        safe_wget "$URL" "$TMP_DIR/tal-noisemaker.zip" || {
            echo "⚠️ Download failed"
            return 1
        }
    
        mkdir -p "$TMP_DIR/"
    
        unzip -q "$TMP_DIR/tal-noisemaker.zip" -d "$TMP_DIR/" || {
            echo "⚠️ Extraction failed"
            return 1
        }
    
        # sudo mkdir -p /usr/lib/vst3
    
        # find "$TMP_DIR/tal" -name "*.vst3" -exec cp -r {} /usr/lib/vst3/ \;

        register_vst "$TMP_DIR"/TAL-NoiseMaker
        
        echo "✅ TAL-NoiseMaker installed"
    '

    run_step "tal-bitcrusher" "TAL-Bitcrusher" "is_vst3_installed TAL-Bitcrusher" '
        install_tal_vst_from_name TAL-Bitcrusher
    '
    
    run_step "tal-reverb-4" "TAL-Reverb-4" "is_vst3_installed TAL-Reverb-4" '
        install_tal_vst_from_name TAL-Reverb-4
    '
    
    run_step "tal-filter-2" "TAL-Filter-2" "is_vst3_installed TAL-Filter-2" '
        install_tal_vst_from_name TAL-Filter-2
    '
    
    run_step "tal-chorus-lx" "TAL-Chorus-LX" "is_vst3_installed TAL-Chorus-LX" '
        install_tal_vst_from_name TAL-Chorus-LX
    '
    
    run_step "tal-vocoder-2" "TAL-Vocoder-2" "is_vst3_installed TAL-Vocoder-2" '
        install_tal_vst_from_name TAL-Vocoder-2
    '    

    run_step "sitala" "Sitala" "is_installed sitala" '
        URL="https://decomposer.de/sitala/releases/sitala-1.0_amd64.deb"
    
        echo "⬇️ Downloading Sitala..."
    
        safe_wget "$URL" "$TMP_DIR/sitala.deb" || {
            echo "⚠️ Download failed"
            return 1
        }
    
        echo "📦 Installing Sitala..."
    
        sudo dpkg -i "$TMP_DIR/sitala.deb" || {
            echo "⚠️ Fixing dependencies..."
            sudo apt install -f -y || {
                echo "⚠️ Dependency fix failed"
                return 0
            }
        }
    
        echo "✅ Sitala installed"
    '

    run_step "odin2" "Odin 2" "command -v Odin2 || test -d /usr/lib/vst3/Odin2.vst3 || test -d /usr/lib/lv2/Odin2.lv2" '
        URL="https://github.com/TheWaveWarden/odin2/releases/download/NightlyDevel/Odin2-synth_2.4-1.deb"

        echo "⬇️ Downloading Odin 2..."

        safe_wget "$URL" "$TMP_DIR/odin2.deb" || {
            echo "⚠️ Odin 2 download failed"
            return 1
        }

        echo "📦 Installing Odin 2..."

        sudo dpkg -i "$TMP_DIR/odin2.deb" || {
            echo "⚠️ Fixing dependencies..."
            sudo apt install -f -y || {
                echo "⚠️ Dependency fix failed"
                return 0
            }
        }

        echo "✅ Odin 2 installed successfully"
    '
    

    run_step "zynaddsubfx" "zynaddsubfx" "is_installed zynaddsubfx" '
        sudo apt install -y zynaddsubfx || {
            echo "⚠️ zynaddsubfx install failed"
            return 1
        }
    '
    
    run_step "drumgizmo" "DrumGizmo" "is_installed drumgizmo" '
        sudo apt install -y drumgizmo || {
            echo "⚠️ DrumGizmo install failed"
            return 1
        }
    '
    
    run_step "geonkick" "Geonkick" "is_installed geonkick" '
        sudo apt install -y geonkick || {
            echo "⚠️ Geonkick install failed"
            return 1
        }            
    '

    run_step "calf-plugins" "Calf Plugins" "is_installed calfjackhost" '
        sudo apt install -y calf-plugins || {
            echo "⚠️ Calf Plugins install failed"
            return 1
        }
    '

    run_step "drum-machine" "Revisto Drum Machine" "is_ok drum-machine" '
        flatpak install -y flathub io.github.revisto.drum-machine || true
    '

    run_step "lsp" "Linux Studio Plugins (LSP)" "is_installed lsp" '
    # sudo apt install -y lsp-plugins-lv2 || echo "⚠️ lsp install failed"
    # sudo apt install -y lsp-plugins-vst || echo "⚠️ lsp install failed"
    # sudo apt install -y lsp-plugins-jack|| echo "⚠️ lsp install failed"
    sudo apt install -y lsp-plugins* || echo "⚠️ lsp install failed"
    '
    
    run_step "fluidsynth" "FluidSynth" "is_installed fluidsynth" '
        sudo apt install -y fluidsynth || {
            echo "⚠️ FluidSynth install failed"
            return 1
        }
    '

    run_step "qsynth" "QSynth" "is_installed qsynth" '
        sudo apt install -y qsynth || {
            echo "⚠️ QSynth install failed"
            return 1
        }
    '    

    run_step "fluid-soundfont-gm" "Fluid GM SoundFont" "dpkg -s fluid-soundfont-gm >/dev/null 2>&1" '
        sudo apt install -y fluid-soundfont-gm || {
            echo "⚠️ Fluid GM SoundFont install failed"
            return 1
        }
'

    run_step "yoshimi" "Yoshimi" "is_installed yoshimi" '
        sudo apt install -y yoshimi || {
            echo "⚠️ Yoshimi install failed"
            return 1
        }
    '
    

    run_step "famistudio" "FamiStudio" "is_installed famistudio" '
    mkdir -p "$TMP_DIR"
    
    FAMI_ZIP="$TMP_DIR/FamiStudio.zip"

    API="https://api.github.com/repos/BleuBleu/FamiStudio/releases/latest"
    
    FAMI_URL=$(
      curl -s "$API" |
      jq -r "
          .assets[]
          | select(
              (.name | ascii_downcase | contains(\"linux\")) and
              (.name | ascii_downcase | contains(\"amd64\")) and
              (.name | endswith(\".zip\"))
            )
          | .browser_download_url
        " | head -n1
    )
    
    if [ -z "$FAMI_URL" ]; then
      echo "⚠️ Could not find FamiStudio Linux build"
      return 1
    fi
    
    safe_wget \
        "$FAMI_URL" \
        "$FAMI_ZIP" || {
        echo "⚠️ FamiStudio download failed"
        return 1
    }
    
    rm -rf "$TMP_DIR"/FamiStudio
    mkdir -p "$TMP_DIR"/FamiStudio
    
    unzip -o "$FAMI_ZIP" -d "$TMP_DIR"/FamiStudio || {
        echo "⚠️ FamiStudio unzip failed"
        return 1
    }
    
    FAMI_DIR="$TMP_DIR"/FamiStudio
    
    if [ ! -d "$FAMI_DIR" ]; then
        echo "⚠️ FamiStudio directory not found"
        return 1
    fi
    
    rm -rf /opt/gamedev/tools/FamiStudio
    mkdir -p /opt/gamedev/tools
    
    sudo mv "$FAMI_DIR" /opt/gamedev/tools/FamiStudio
    
    FAMI_BIN=/opt/gamedev/tools/FamiStudio/FamiStudio
    
    register_bin famistudio "$FAMI_BIN" "FamiStudio" "AudioVideo;Audio;"
    '

    run_step "yadaw" "YADAW" "is_installed yadaw" '
        mkdir -p "$TMP_DIR"
    
        YADAW_TAR="$TMP_DIR/yadaw.tar.gz"
    
        API="https://api.github.com/repos/mlm-games/yadaw/releases/latest"
    
        YADAW_URL=$(
          curl -s "$API" |
          jq -r "
            .assets[]
            | select(
                (.name | ascii_downcase | contains(\"linux\")) and
                (.name | ascii_downcase | contains(\"x86_64\")) and
                (.name | endswith(\".tar.gz\"))
              )
            | .browser_download_url
          " | head -n1
        )
    
        if [ -z "$YADAW_URL" ]; then
          echo "⚠️ Could not find YADAW Linux x86_64 build"
          return 1
        fi
    
        safe_wget \
            "$YADAW_URL" \
            "$YADAW_TAR" || {
            echo "⚠️ YADAW download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR"/yadaw
        mkdir -p "$TMP_DIR"/yadaw
    
        tar -xzf "$YADAW_TAR" -C "$TMP_DIR"/yadaw || {
            echo "⚠️ YADAW extraction failed"
            return 1
        }
    
        YADAW_DIR="$TMP_DIR"/yadaw
    
        rm -rf /opt/gamedev/tools/YADAW
        mkdir -p /opt/gamedev/tools
    
        sudo mv "$YADAW_DIR" /opt/gamedev/tools/YADAW
    
        YADAW_BIN=$(find /opt/gamedev/tools/YADAW -type f -name yadaw | head -n1)
    
        if [ ! -x "$YADAW_BIN" ]; then
            echo "⚠️ YADAW binary not found"
            return 1
        fi
    
        register_bin yadaw "$YADAW_BIN" "YADAW" "AudioVideo;Audio;"
    '

    run_step "reaper" "REAPER" "is_installed reaper" '
        URL="https://www.reaper.fm/files/7.x/reaper778_linux_x86_64.tar.xz"
    
        echo "🌐 Downloading REAPER..."
    
        safe_wget "$URL" "$TMP_DIR/reaper.tar.xz" || {
            echo "⚠️ REAPER download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR/reaper-extract"
        mkdir -p "$TMP_DIR/reaper-extract"
    
        tar -xJf "$TMP_DIR/reaper.tar.xz" -C "$TMP_DIR/reaper-extract"
    
        SRC=$(find "$TMP_DIR/reaper-extract" -maxdepth 1 -type d -name "reaper_linux_x86_64*" | head -n1)
    
        if [ -z "$SRC" ]; then
            echo "⚠️ Could not locate extracted REAPER directory"
            return 1
        fi
    
        rm -rf "$BASE/tools/reaper"
        mkdir -p "$BASE/tools"
    
        mv "$SRC" "$BASE/tools/reaper"
    
        chmod +x "$BASE/tools/reaper/install-reaper.sh"
    
        (
            cd "$BASE/tools/reaper"
            ./install-reaper.sh
        )
    
        echo "✅ REAPER installed"
    '

    run_step "rfxgen" "rFXGen" "is_installed rfxgen" '
        mkdir -p "$TMP_DIR"
    
        RFX_ZIP="$TMP_DIR/rFXGen.zip"
    
        API="https://api.github.com/repos/raysan5/rfxgen/releases/latest"
    
        RFX_URL=$(
          curl -s "$API" |
          jq -r "
              .assets[]
              | select(
                  (.name | ascii_downcase | contains(\"linux\")) and
                  (.name | ascii_downcase | contains(\"x64\")) and
                  (.name | endswith(\".zip\"))
                )
              | .browser_download_url
            " | head -n1
        )
    
        if [ -z "$RFX_URL" ]; then
          echo "⚠️ Could not find rFXGen Linux build"
          return 1
        fi
    
        safe_wget \
            "$RFX_URL" \
            "$RFX_ZIP" || {
            echo "⚠️ rFXGen download failed"
            return 1
        }
    
        rm -rf "$TMP_DIR"/rFXGen
        mkdir -p "$TMP_DIR"/rFXGen
    
        unzip -o "$RFX_ZIP" -d "$TMP_DIR"/rFXGen || {
            echo "⚠️ rFXGen unzip failed"
            return 1
        }
    
        RFX_BASE_DIR="$TMP_DIR"/rFXGen
        RFX_DIR=$(find "$RFX_BASE_DIR" -mindepth 1 -maxdepth 1 -type d -iname "*rfxgen*" | head -n1)
    
        if [ ! -d "$RFX_DIR" ]; then
            echo "⚠️ rFXGen directory not found"
            return 1
        fi
    
        rm -rf /opt/gamedev/tools/rFXGen
        mkdir -p /opt/gamedev/tools
    
        sudo mv "$RFX_DIR" /opt/gamedev/tools/rFXGen

        # Download application icon
        safe_wget \
            "https://www.raylibtech.com/rfxgen/rfxgen.png" \
            "/opt/gamedev/tools/rFXGen/icon.png" || {
            echo "⚠️ Failed to download rFXGen icon"
        }
    
        RFX_BIN=/opt/gamedev/tools/rFXGen/rfxgen
    
        register_bin rfxgen "$RFX_BIN" "rFXGen" "AudioVideo;Audio;" "" "rFXGen v5.0 | A simple and easy-to-use fx sounds generator"
    '

    # run_step "ntrack" "n-Track" "is_ok n-trackstudio" '
    #     echo "deb [arch=amd64] https://ntrack.com/apt stable main" | sudo tee /etc/apt/sources.list.d/n-Track.list
    #     wget -qO - https://ntrack.com/apt/public.key | sudo tee /etc/apt/trusted.gpg.d/ntrack.asc
    #     sudo apt update && sudo apt install n-trackstudio
    # '


    run_step "natron" "Natron" "is_installed natron" '
        if sudo apt install -y natron; then
            echo "✅ Natron installed via APT"
        else
            echo "⚠️ APT install failed, trying Flatpak (Flathub)..."
    
            if ! command -v flatpak >/dev/null 2>&1; then
                sudo apt install -y flatpak || {
                    echo "❌ Flatpak installation failed"
                    return 0
                }
            fi
    
            flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    
            flatpak install -y flathub fr.natron.Natron || {
                echo "⚠️ Natron Flatpak install failed"
                return 1
            }
    
            echo "✅ Natron installed via Flathub"
        fi
    '

    
    # -----------------------------
    # LEVEL EDITORS
    # -----------------------------
    
    run_step "tiled" "Tiled Map Editor" "is_installed tiled" '
    echo "📦 Installing Tiled Map Editor..."
    
    sudo apt install -y tiled || {
        echo "⚠️ Failed to install Tiled via apt"
        return 1
    }
    
    echo "🧭 Verifying installation..."
    if command -v tiled >/dev/null 2>&1; then
        echo "✅ Tiled installed successfully"
    else
        echo "⚠️ Tiled installed but binary not found"
        return 1
    fi
    '
    
    run_step "ldtk" "LDtk (Level Designers Toolkit)" "is_installed ldtk" '
    API="https://api.github.com/repos/deepnight/ldtk/releases/latest"
    
    LDTK_URL=$(
      curl -s "$API" |
      jq -r "
        .assets[]
        | select(.name == \"ubuntu-distribution.zip\")
        | .browser_download_url
      " | head -n1
    )
    
    if [ -z "$LDTK_URL" ]; then
      echo "⚠️ Could not find LDtk Linux build"
      return 1
    fi
    
    echo "⬇️ LDtk URL: $LDTK_URL"
    
    LDTK_ZIP="$TMP_DIR/ldtk.zip"
    LDTK_DIR="/opt/gamedev/tools/ldtk"
    
    safe_wget "$LDTK_URL" "$LDTK_ZIP" || {
      echo "⚠️ LDtk download failed"
      return 1
    }
    
    rm -rf "$LDTK_DIR"
    mkdir -p "$LDTK_DIR"
    
    unzip -o "$LDTK_ZIP" -d "$LDTK_DIR" || {
      echo "⚠️ LDtk unzip failed"
      return 1
    }
    
    # First try obvious executable names
    LDTK_BIN=$(find "$LDTK_DIR" -type f \( -name "ldtk*" -o -name "LDtk*" \) -executable | head -n1)
    
    # If not found, look for any AppImage
    if [ -z "$LDTK_BIN" ]; then
      LDTK_BIN=$(find "$LDTK_DIR" -type f -name "*.AppImage" | head -n1)
    
      if [ -n "$LDTK_BIN" ]; then
        echo "🔧 Found AppImage without executable bit: $LDTK_BIN"
        chmod +x "$LDTK_BIN"
      fi
    fi
    
    if [ -z "$LDTK_BIN" ]; then
      echo "⚠️ Could not locate LDtk executable"
      echo "Contents of extracted folder:"
      find "$LDTK_DIR" -type f | head -50
      return 1
    fi
    
    extract_appimage_icon "$LDTK_BIN" 
    register_bin ldtk "$LDTK_BIN" "LDtk" "Graphics;"
    '
    
    
    run_step "ldtk-sync" "LDtk Sync Pipeline" "is_installed ldtk-sync" '
    sudo tee /usr/local/bin/ldtk-sync >/dev/null <<EOF
#!/usr/bin/env bash

WATCH_DIR="\${1:-\$PWD}"

echo "👀 Watching LDtk files in: \$WATCH_DIR"

inotifywait -m "\$WATCH_DIR" -e close_write |
while read path action file; do
    if [[ "\$file" == *.ldtk ]]; then
        echo "Exporting: \$file"
        cp "\$path\$file" "\$WATCH_DIR/export_\$file.json"
    fi
done
EOF
    
    sudo chmod +x /usr/local/bin/ldtk-sync
    '

    run_step "ogmoeditor" "Ogmo Editor" "is_installed ogmoeditor" '
        ogmo_download
    '
    
    # -----------------------------
    # PRODUCTIVITY
    # -----------------------------
    
    run_step "obsidian" "Obsidian Markdown Editor" "is_installed obsidian" '
    mkdir -p /opt/gamedev/tools
    
    OBSIDIAN_URL=$(
      curl -s https://api.github.com/repos/obsidianmd/obsidian-releases/releases?per_page=30 |
      jq -r "
        .[]
        | select(.draft == false and .prerelease == false)
        | .assets[]
        | select(.name | endswith(\".AppImage\"))
        | select(.name | ascii_downcase | contains(\"arm64\") | not)
        | .browser_download_url
      " | head -n1
    )
    

    
    if [ -z "$OBSIDIAN_URL" ]; then
      echo "⚠️ Could not find Obsidian AppImage"
      return 1
    fi
    
    mkdir -p /opt/gamedev/tools/obsidian
    
    safe_wget "$OBSIDIAN_URL" /opt/gamedev/tools/obsidian/obsidian.AppImage || {
      echo "⚠️ Obsidian download failed"
      return 1
    }
    
    register_bin obsidian /opt/gamedev/tools/obsidian/obsidian.AppImage "Obsidian" "Office;"
    '
    
    # -----------------------------
    # DEPLOYMENT
    # -----------------------------
    
    run_step "butler" "itch.io Butler" "is_installed butler" '
    mkdir -p "$TMP_DIR"
    
    BUTLER_URLS=(
      "https://broth.itch.ovh/butler/linux-amd64/LATEST/archive/default"
      "https://broth.itch.zone/butler/linux-amd64/LATEST/archive/default"
    )
    
    BUTLER_ZIP="$TMP_DIR/butler.zip"
    BUTLER_TMP="$TMP_DIR/butler_unpack"
    INSTALL_DIR="/opt/gamedev/tools/butler"
    
    BUTLER_SOURCE=""
    
    for url in "${BUTLER_URLS[@]}"; do
      echo "⬇️ Trying: $url"
      if safe_wget "$url" "$BUTLER_ZIP"; then
        BUTLER_SOURCE="$url"
        break
      fi
    done
    
    if [ -z "$BUTLER_SOURCE" ]; then
      echo "⚠️ Failed to download Butler from all mirrors"
      return 1
    fi
    
    rm -rf "$BUTLER_TMP"
    mkdir -p "$BUTLER_TMP"
    
    unzip -o "$BUTLER_ZIP" -d "$BUTLER_TMP" || {
      echo "⚠️ Failed to extract Butler"
      return 1
    }
    
    BUTLER_BIN=$(find "$BUTLER_TMP" -type f -name "butler" -executable | head -n1)
    
    if [ -z "$BUTLER_BIN" ]; then
      echo "⚠️ Could not locate Butler executable"
      return 1
    fi
    
    mkdir -p "$INSTALL_DIR"
    cp "$BUTLER_BIN" "$INSTALL_DIR/butler"
    chmod +x "$INSTALL_DIR/butler"
    sudo ln -sf "$$INSTALL_DIR/butler" /usr/local/bin/butler
    
    #register_bin butler "$INSTALL_DIR/butler" "Butler"
    '
}

finalize(){
    # -----------------------------
    # OWNERSHIP
    # -----------------------------
    
    ownership
    
    # -----------------------------
    # SUMMARY
    # -----------------------------
    
    echo
    echo "========================================="
    echo "INSTALLATION SUMMARY"
    echo "========================================="
    
    echo
    echo "INSTALLED:"
    printf '  ✓ %s\n' "${INSTALLED[@]}"
    
    echo
    echo "FAILED:"
    printf '  ✗ %s\n' "${FAILED[@]}"
    
    echo
    echo "MANUAL INSTALL REQUIRED:"
    printf '  • %s\n' "${MANUAL[@]}"
    
    echo
    echo "========================================="
    echo "Done."
    echo "========================================="
}

init
list_header
prep
execute
if [[ "$LIST_STEPS" -ne 1 && -z "$REMOVE_LIST" ]]; then
    finalize
fi
