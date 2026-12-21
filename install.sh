#!/usr/bin/env bash
set -euo pipefail

# ─── Zen Sidebar Installer ──────────────────────────────────────
# Installs Zen Sidebar web panels and fx-autoconfig into Zen Browser.
# Usage: ./install.sh [profile-path]
# ─────────────────────────────────────────────────────────────────

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_CHROME="$SCRIPT_DIR/chrome"
FX_AUTOCONFIG_REPO="https://raw.githubusercontent.com/MrOtherGuy/fx-autoconfig/master"

# ── Detect OS and default profile root ───────────────────────────

detect_profile_root() {
  case "$(uname -s)" in
    Darwin)
      echo "$HOME/Library/Application Support/zen"
      ;;
    Linux)
      if [ -d "$HOME/.zen" ]; then
        echo "$HOME/.zen"
      elif [ -d "$HOME/.var/app/app.zen_browser.zen/zen" ]; then
        echo "$HOME/.var/app/app.zen_browser.zen/zen"
      else
        echo "$HOME/.zen"
      fi
      ;;
    MINGW*|MSYS*|CYGWIN*)
      echo "$APPDATA/zen"
      ;;
    *)
      echo ""
      ;;
  esac
}

# ── Find the active/default profile ─────────────────────────────

find_default_profile() {
  local root="$1"
  local profiles_ini="$root/profiles.ini"

  if [ ! -f "$profiles_ini" ]; then
    local first_profile
    first_profile=$(find "$root" -maxdepth 1 -type d -name "*.default*" 2>/dev/null | head -1)
    if [ -n "$first_profile" ]; then
      echo "$first_profile"
      return 0
    fi
    first_profile=$(find "$root/Profiles" -maxdepth 1 -type d 2>/dev/null | head -1)
    if [ -n "$first_profile" ]; then
      echo "$first_profile"
      return 0
    fi
    return 1
  fi

  local install_path=""
  local marked_default_path=""
  local marked_default_relative="1"
  local first_profile_path=""
  local first_profile_relative="1"

  local in_install=0
  local in_profile=0
  local profile_path=""
  local profile_relative="1"
  local profile_is_default=""

  flush_profile() {
    if [ -z "$profile_path" ]; then
      return
    fi
    if [ -z "$first_profile_path" ]; then
      first_profile_path="$profile_path"
      first_profile_relative="$profile_relative"
    fi
    if [ "$profile_is_default" = "1" ]; then
      marked_default_path="$profile_path"
      marked_default_relative="$profile_relative"
    fi
  }

  while IFS='=' read -r key value || [ -n "${key:-}" ]; do
    key=$(echo "$key" | tr -d '[:space:]')
    value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr -d $'\r')

    case "$key" in
      \[Install*)
        flush_profile
        in_install=1
        in_profile=0
        profile_path=""
        profile_relative="1"
        profile_is_default=""
        ;;
      \[Profile*)
        flush_profile
        in_install=0
        in_profile=1
        profile_path=""
        profile_relative="1"
        profile_is_default=""
        ;;
      Default)
        if [ "$in_install" = 1 ]; then
          install_path="$value"
        elif [ "$in_profile" = 1 ]; then
          profile_is_default="$value"
        fi
        ;;
      Path)
        if [ "$in_profile" = 1 ]; then
          profile_path="$value"
        fi
        ;;
      IsRelative)
        if [ "$in_profile" = 1 ]; then
          profile_relative="$value"
        fi
        ;;
    esac
  done < "$profiles_ini"

  flush_profile

  local rel_path=""
  local rel_relative="1"

  if [ -n "$install_path" ]; then
    rel_path="$install_path"
  elif [ -n "$marked_default_path" ]; then
    rel_path="$marked_default_path"
    rel_relative="$marked_default_relative"
  elif [ -n "$first_profile_path" ]; then
    rel_path="$first_profile_path"
    rel_relative="$first_profile_relative"
  fi

  if [ -z "$rel_path" ]; then
    return 1
  fi

  if [ "$rel_relative" = "1" ] || [ -z "$rel_relative" ]; then
    echo "$root/$rel_path"
  else
    echo "$rel_path"
  fi
}

# ── Detect Zen Browser application directory ─────────────────────

detect_zen_app_dir() {
  case "$(uname -s)" in
    Darwin)
      local app
      for app in "/Applications/Zen.app" "/Applications/Zen Browser.app"; do
        if [ -d "$app/Contents/Resources" ]; then
          echo "$app/Contents/Resources"
          return 0
        fi
      done
      ;;
    Linux)
      local dir
      for dir in \
        /usr/lib/zen \
        /usr/lib64/zen \
        /usr/lib/zen-browser \
        /usr/lib64/zen-browser \
        /opt/zen \
        "$HOME/.local/zen"; do
        if [ -f "$dir/zen" ] || [ -f "$dir/zen-browser" ] || [ -f "$dir/defaults/pref/config-prefs.js" ]; then
          echo "$dir"
          return 0
        fi
      done
      ;;
    MINGW*|MSYS*|CYGWIN*)
      local dir
      for dir in \
        "${PROGRAMFILES:-/c/Program Files}/Zen Browser" \
        "${LOCALAPPDATA:-$HOME/AppData/Local}/Programs/Zen Browser"; do
        if [ -f "$dir/zen.exe" ]; then
          echo "$dir"
          return 0
        fi
      done
      ;;
  esac
  return 1
}

# ── Copy with sudo when app directory is not writable ─────────────

write_with_elevation() {
  local dest="$1"
  local src="$2"

  if cp "$src" "$dest" 2>/dev/null; then
    return 0
  fi

  echo "  Elevated permissions required for: $dest"
  case "$(uname -s)" in
    Darwin|Linux)
      if sudo cp "$src" "$dest"; then
        return 0
      fi
      echo "  ⚠ Could not write $dest (sudo failed or was denied)."
      return 1
      ;;
    *)
      cp "$src" "$dest"
      ;;
  esac
}

mkdir_with_elevation() {
  local dir="$1"
  if mkdir -p "$dir" 2>/dev/null; then
    return 0
  fi
  case "$(uname -s)" in
    Darwin|Linux)
      sudo mkdir -p "$dir"
      ;;
    *)
      mkdir -p "$dir"
      ;;
  esac
}

# ── Download fx-autoconfig files ─────────────────────────────────

fetch_fx_file() {
  local remote_path="$1"
  local dest="$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$FX_AUTOCONFIG_REPO/$remote_path" -o "$dest"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$dest" "$FX_AUTOCONFIG_REPO/$remote_path"
  else
    echo "Error: curl or wget is required to download fx-autoconfig."
    exit 1
  fi
}

# ── Install/merge fx-autoconfig program files ────────────────────

install_program_files() {
  local zen_app="$1"
  local fx_temp="$2"
  local config_js="$zen_app/config.js"
  local prefs_dir="$zen_app/defaults/pref"
  local prefs_file="$prefs_dir/config-prefs.js"

  fetch_fx_file "program/config.js" "$fx_temp/fx-config.js"
  fetch_fx_file "program/defaults/pref/config-prefs.js" "$fx_temp/config-prefs.js"

  local program_ok=1

  if [ ! -f "$config_js" ]; then
    echo "  Installing fx-autoconfig program files to $zen_app"
    if write_with_elevation "$config_js" "$fx_temp/fx-config.js"; then
      mkdir_with_elevation "$prefs_dir"
      if write_with_elevation "$prefs_file" "$fx_temp/config-prefs.js"; then
        echo "  ✓ Installed config.js and defaults/pref/config-prefs.js"
        return 0
      fi
    fi
    program_ok=0
  elif grep -q "boot.sys.mjs" "$config_js" 2>/dev/null; then
    echo "  ⊘ config.js already loads boot.sys.mjs"
  else
    local merged
    merged=$(mktemp)
    cat "$config_js" > "$merged"
    cat >> "$merged" <<'EOF'

// Zen Sidebar installer: enable fx-autoconfig script loader (alongside existing loaders)
if (!Services.appinfo.inSafeMode) {
  try {
    const bootManifest = Services.dirsvc.get("UChrm", Ci.nsIFile);
    bootManifest.append("utils");
    bootManifest.append("chrome.manifest");
    if (bootManifest.exists()) {
      Components.manager.QueryInterface(Ci.nsIComponentRegistrar).autoRegister(bootManifest);
      ChromeUtils.importESModule("chrome://userchromejs/content/boot.sys.mjs");
    }
  } catch (err) {}
}
EOF
    if write_with_elevation "$config_js" "$merged"; then
      echo "  ✓ Merged boot.sys.mjs loader into config.js"
    else
      program_ok=0
      echo "  ⚠ Could not update config.js automatically."
      echo "    Merge the boot.sys.mjs block from the README into:"
      echo "    $config_js"
    fi
    rm -f "$merged"
  fi

  if [ ! -f "$prefs_file" ]; then
    mkdir_with_elevation "$prefs_dir"
    if write_with_elevation "$prefs_file" "$fx_temp/config-prefs.js"; then
      echo "  ✓ Installed defaults/pref/config-prefs.js"
    else
      program_ok=0
    fi
  elif ! grep -q "general.config.filename" "$prefs_file" 2>/dev/null; then
    local merged_prefs
    merged_prefs=$(mktemp)
    cat "$prefs_file" > "$merged_prefs"
    echo "" >> "$merged_prefs"
    cat "$fx_temp/config-prefs.js" >> "$merged_prefs"
    if write_with_elevation "$prefs_file" "$merged_prefs"; then
      echo "  ✓ Merged fx-autoconfig prefs into config-prefs.js"
    else
      program_ok=0
    fi
    rm -f "$merged_prefs"
  else
    echo "  ⊘ config-prefs.js already configured"
  fi

  if [ "$program_ok" = 0 ]; then
    echo "  ⚠ Program-folder setup incomplete. Re-run with sudo or update Zen's config.js manually."
  fi
}

# ── Install/merge fx-autoconfig profile files ────────────────────

install_fx_autoconfig() {
  local profile_dir="$1"
  local chrome_utils="$profile_dir/chrome/utils"
  local fx_temp
  fx_temp=$(mktemp -d)

  echo "Setting up fx-autoconfig..."

  local utils_files=(
    boot.sys.mjs
    chrome.manifest
    fs.sys.mjs
    module_loader.mjs
    uc_api.sys.mjs
    utils.sys.mjs
  )

  for file in "${utils_files[@]}"; do
    fetch_fx_file "profile/chrome/utils/$file" "$fx_temp/$file"
  done

  mkdir -p "$profile_dir/chrome/JS"
  mkdir -p "$profile_dir/chrome/resources"
  mkdir -p "$chrome_utils"

  if [ ! -f "$chrome_utils/boot.sys.mjs" ]; then
    for file in boot.sys.mjs fs.sys.mjs module_loader.mjs uc_api.sys.mjs utils.sys.mjs; do
      cp "$fx_temp/$file" "$chrome_utils/$file"
      echo "  ✓ chrome/utils/$file"
    done
  else
    echo "  ⊘ chrome/utils/boot.sys.mjs already present"
  fi

  local manifest="$chrome_utils/chrome.manifest"
  touch "$manifest"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    if ! grep -qF "$line" "$manifest" 2>/dev/null; then
      echo "$line" >> "$manifest"
      echo "  ✓ Added manifest line: $line"
    fi
  done <<'EOF'
content userchromejs ./
content userscripts ../JS/
skin userstyles classic/1.0 ../CSS/
content userchrome ../resources/
EOF

  local zen_app=""
  if zen_app=$(detect_zen_app_dir); then
    echo "  Detected Zen application directory: $zen_app"
    install_program_files "$zen_app" "$fx_temp"
  else
    echo "  ⚠ Could not find Zen Browser application directory."
    echo "    Copy fx-autoconfig program files manually (see README)."
  fi

  rm -rf "$fx_temp"
}

# ── Ensure stylesheet pref in user.js ────────────────────────────

ensure_stylesheet_pref() {
  local profile_dir="$1"
  local userjs="$profile_dir/user.js"

  if [ -f "$userjs" ] && grep -q "toolkit.legacyUserProfileCustomizations.stylesheets" "$userjs" 2>/dev/null; then
    echo "  ⊘ stylesheet pref already in user.js"
    return 0
  fi

  {
    echo ""
    echo "// Added by Zen Sidebar installer"
    echo 'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);'
  } >> "$userjs"
  echo "  ✓ Enabled toolkit.legacyUserProfileCustomizations.stylesheets in user.js"
}

# ── Resolve bundled script source ────────────────────────────────

resolve_script_source() {
  if [ -f "$SCRIPT_DIR/zen_sidebar.uc.js" ]; then
    echo "$SCRIPT_DIR/zen_sidebar.uc.js"
  elif [ -f "$SRC_CHROME/JS/zen_sidebar.uc.js" ]; then
    echo "$SRC_CHROME/JS/zen_sidebar.uc.js"
  else
    echo ""
  fi
}

# ── Main ─────────────────────────────────────────────────────────

echo "╔══════════════════════════════════════╗"
echo "║     Zen Sidebar - Web Panels         ║"
echo "║     Installer                        ║"
echo "╚══════════════════════════════════════╝"
echo ""

PROFILE_DIR=""

if [ -n "${1:-}" ]; then
  PROFILE_DIR="$1"
else
  PROFILE_ROOT=$(detect_profile_root)
  if [ -z "$PROFILE_ROOT" ]; then
    echo "Error: Could not detect Zen Browser profile location."
    echo "Please provide the profile path manually:"
    echo "  ./install.sh /path/to/zen/profile"
    echo ""
    echo "You can find it via about:profiles in Zen Browser."
    exit 1
  fi

  echo "Detected Zen profile root: $PROFILE_ROOT"

  if [ ! -d "$PROFILE_ROOT" ]; then
    echo "Error: Profile root not found at $PROFILE_ROOT"
    echo "Please provide the profile path manually:"
    echo "  ./install.sh /path/to/zen/profile"
    exit 1
  fi

  PROFILE_DIR=$(find_default_profile "$PROFILE_ROOT") || true
  if [ -z "$PROFILE_DIR" ] || [ ! -d "$PROFILE_DIR" ]; then
    echo "Error: Could not find a default profile in $PROFILE_ROOT"
    echo ""
    echo "Available profiles:"
    find "$PROFILE_ROOT" -maxdepth 2 -type d -name "*.default*" 2>/dev/null || true
    ls -d "$PROFILE_ROOT/Profiles"/*/ 2>/dev/null || true
    echo ""
    echo "Please provide the profile path manually:"
    echo "  ./install.sh /path/to/zen/profile"
    exit 1
  fi
fi

echo "Target profile: $PROFILE_DIR"
echo ""

SRC_SCRIPT=$(resolve_script_source)
if [ -z "$SRC_SCRIPT" ]; then
  echo "Error: zen_sidebar.uc.js not found. Run this script from the Zen-Sidebar directory."
  exit 1
fi

install_fx_autoconfig "$PROFILE_DIR"
echo ""

CHROME_DIR="$PROFILE_DIR/chrome"
JS_DIR="$CHROME_DIR/JS"
mkdir -p "$JS_DIR"

echo "Installing Zen Sidebar files..."

cp "$SRC_SCRIPT" "$JS_DIR/zen_sidebar.uc.js"
if [ "$SRC_SCRIPT" != "$SCRIPT_DIR/zen_sidebar.uc.js" ]; then
  cp "$SRC_SCRIPT" "$SCRIPT_DIR/zen_sidebar.uc.js"
fi
if [ "$SRC_SCRIPT" != "$SRC_CHROME/JS/zen_sidebar.uc.js" ]; then
  cp "$SRC_SCRIPT" "$SRC_CHROME/JS/zen_sidebar.uc.js"
fi
echo "  ✓ JS/zen_sidebar.uc.js"

if [ -f "$SRC_CHROME/userChrome.css" ]; then
  if [ -f "$CHROME_DIR/userChrome.css" ]; then
    if ! grep -q "zen-sidebar-box" "$CHROME_DIR/userChrome.css" 2>/dev/null; then
      echo "" >> "$CHROME_DIR/userChrome.css"
      cat "$SRC_CHROME/userChrome.css" >> "$CHROME_DIR/userChrome.css"
      echo "  ✓ Appended to existing userChrome.css"
    else
      echo "  ⊘ userChrome.css already contains Zen Sidebar rules"
    fi
  else
    cp "$SRC_CHROME/userChrome.css" "$CHROME_DIR/userChrome.css"
    echo "  ✓ userChrome.css"
  fi
fi

ensure_stylesheet_pref "$PROFILE_DIR"

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Installation complete!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "Next steps:"
echo "  1. Open about:support in Zen Browser"
echo "  2. Click \"Clear startup cache…\" and confirm"
echo "  3. Restart Zen Browser"
echo "  4. Press Ctrl+Shift+E (Cmd+Shift+E on Mac) to toggle the sidebar"
echo ""
echo "To uninstall: ./uninstall.sh"
echo ""
