#!/usr/bin/env bash
set -euo pipefail

# ─── Zen Sidebar Uninstaller ────────────────────────────────────
# Removes Zen Sidebar from your Zen Browser profile.
# Usage: ./uninstall.sh [profile-path]
# ─────────────────────────────────────────────────────────────────

detect_profile_root() {
  case "$(uname -s)" in
    Darwin)  echo "$HOME/Library/Application Support/zen" ;;
    Linux)
      if [ -d "$HOME/.zen" ]; then echo "$HOME/.zen"
      elif [ -d "$HOME/.var/app/app.zen_browser.zen/zen" ]; then echo "$HOME/.var/app/app.zen_browser.zen/zen"
      else echo "$HOME/.zen"; fi ;;
    MINGW*|MSYS*|CYGWIN*) echo "$APPDATA/zen" ;;
    *) echo "" ;;
  esac
}

find_default_profile() {
  local root="$1"
  local profiles_ini="$root/profiles.ini"

  if [ ! -f "$profiles_ini" ]; then
    find "$root" -maxdepth 1 -type d -name "*.default*" 2>/dev/null | head -1
    return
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

PROFILE_DIR="${1:-}"
if [ -z "$PROFILE_DIR" ]; then
  PROFILE_ROOT=$(detect_profile_root)
  PROFILE_DIR=$(find_default_profile "$PROFILE_ROOT") || true
fi

if [ -z "$PROFILE_DIR" ] || [ ! -d "$PROFILE_DIR" ]; then
  echo "Error: Could not find Zen profile. Provide path: ./uninstall.sh /path/to/profile"
  exit 1
fi

echo "Uninstalling Zen Sidebar from: $PROFILE_DIR"
echo ""

CHROME="$PROFILE_DIR/chrome"

[ -f "$CHROME/JS/zen_sidebar.uc.js" ] && rm "$CHROME/JS/zen_sidebar.uc.js" && echo "  Removed JS/zen_sidebar.uc.js"
[ -f "$CHROME/JS/zen_sidebar.uc.mjs" ] && rm "$CHROME/JS/zen_sidebar.uc.mjs" && echo "  Removed JS/zen_sidebar.uc.mjs"
[ -d "$CHROME/JS/zen_sidebar" ] && rm -rf "$CHROME/JS/zen_sidebar" && echo "  Removed JS/zen_sidebar/"

echo ""
echo "Done. Restart Zen Browser to complete uninstallation."
echo "fx-autoconfig/Sine were left in place (shared with other mods)."
echo "Your panel data is still in about:config (zen.sidebar.panels) if you want to clean that up."
