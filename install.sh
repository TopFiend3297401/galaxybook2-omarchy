#!/bin/bash
# Install the Galaxy Book2 Pro Omarchy fixes. No root required.
#
# Installs three scripts, one systemd user service, and one Quickshell plugin.
# It deliberately does NOT edit your Hyprland config -- the keybindings are
# yours to merge. It prints what to add at the end.
set -euo pipefail

cd "$(dirname "$(readlink -f "$0")")"

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
ok() { printf '  \033[32m*\033[0m %s\n' "$*"; }

# --- sanity ------------------------------------------------------------------
if ! command -v omarchy-osd >/dev/null; then
  echo "omarchy-osd not found. This needs Omarchy 4 ('Quattro') or newer:"
  echo "Omarchy 3.x used SwayOSD, which these scripts no longer call."
  exit 1
fi
command -v hyprctl >/dev/null || { echo "hyprctl not found. Is Hyprland running?"; exit 1; }
command -v jq >/dev/null || { echo "jq is required."; exit 1; }

say "Checking this is the hardware these fixes are for"

if [[ -r /sys/class/dmi/id/product_name ]]; then
  product="$(cat /sys/class/dmi/id/product_name)"
  echo "  Machine: $product"
  case "$product" in
    *950X*|*955X*|*960X*|*750X*|*Galaxy*) ok "Samsung Galaxy Book family" ;;
    *) warn "Not a recognised Galaxy Book. The pieces are independent -- install anyway if a symptom matches." ;;
  esac
fi

# The touchpad dual-node fault is the one thing that is genuinely checkable here.
nodes=$(hyprctl devices -j | jq -r '[.mice[].name] | length')
tp=$(hyprctl devices -j | jq -r '[.mice[].name] | map(select(test("touchpad|trackpad";"i"))) | first // empty')
if [[ -n $tp ]]; then
  base="${tp%-touchpad}"; base="${base%-trackpad}"
  siblings=$(hyprctl devices -j | jq -r --arg b "$base" '[.mice[].name] | map(select(startswith($b))) | length')
  if (( siblings > 1 )); then
    ok "Touchpad presents $siblings nodes -- the dual-node bug applies here."
  else
    warn "Touchpad presents one node; you may not need orcale-toggle-touchpad."
  fi
fi

if [[ -r /sys/class/drm/card1-eDP-1/edid ]] && command -v strings >/dev/null; then
  panel="$(strings /sys/class/drm/card*-eDP-1/edid 2>/dev/null | grep -oE 'ATNA[0-9A-Z]+' | head -1 || true)"
  [[ -n $panel ]] && ok "Panel $panel -- Samsung AMOLED, so the gamma brightness path applies."
fi

# --- install -----------------------------------------------------------------
say "Installing"

install -Dm755 bin/orcale-brightness       "$HOME/.local/bin/orcale-brightness"
install -Dm755 bin/orcale-toggle-touchpad  "$HOME/.local/bin/orcale-toggle-touchpad"
install -Dm755 bin/orcale-fnkeys           "$HOME/.local/bin/orcale-fnkeys"
ok "scripts -> ~/.local/bin"

install -Dm644 systemd/orcale-fnkeys.service \
  "$HOME/.config/systemd/user/orcale-fnkeys.service"
systemctl --user daemon-reload
systemctl --user enable --now orcale-fnkeys.service
ok "orcale-fnkeys.service enabled ($(systemctl --user is-active orcale-fnkeys.service))"

if ! id -nG "$USER" | grep -qw input; then
  warn "You are NOT in the 'input' group. orcale-fnkeys reads /dev/input/event*"
  warn "directly and will do nothing without it. Fix with:"
  warn "    sudo usermod -aG input $USER      # then log out and back in"
fi

plugdir="$HOME/.config/omarchy/plugins/jamie.displays"
mkdir -p "$plugdir"
cp plugins/jamie.displays/manifest.json plugins/jamie.displays/Displays.qml "$plugdir/"
omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
sleep 2
omarchy plugin enable jamie.displays >/dev/null 2>&1 || \
  warn "could not auto-enable jamie.displays; run: omarchy plugin enable jamie.displays"
ok "jamie.displays plugin installed"

# --- what is left for you ----------------------------------------------------
say "Now merge the keybindings yourself"
cat <<'NOTE'
  These are NOT applied automatically -- your Hyprland config is yours.

    hypr/bindings.lua   Fn+F1, Fn+F4, the six brightness binds, the touchpad unbinds
    hypr/input.lua      macOS trackpad + gestures
    hypr/autostart.lua  re-apply saved brightness at login

  Merge the fragments into the matching files in ~/.config/hypr/, then:

    hyprctl reload && hyprctl configerrors

  Fn+F9 (keyboard backlight) has no key event, so its on-screen display needs
  a separate service that samples the LED value; it is not included here.

  Mission Control on a three-finger swipe up:
    https://github.com/TopFiend3297401/omarchy-spaces
NOTE
echo
