#!/bin/bash

# buttersway installer (--only-config: the setup's files, and on Debian the
# packages added to the list since, never removing any)

set -e

ONLY_CONFIG=false
while [[ $# -gt 0 ]]; do
    case $1 in
        --only-config)
            ONLY_CONFIG=true
            shift
            ;;
        --help)
            echo "Usage: $0 [OPTIONS]"
            echo "  --only-config      Config files; on Debian also packages added since (never removes any)"
            echo "  --help            Show this help message"
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# Paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/sway"
KEPT_NEW=()
TEMP_DIR="/tmp/buttersway_$$"
LOG_FILE="$HOME/buttersway-install.log"

# Logging and cleanup
exec > >(tee -a "$LOG_FILE") 2>&1
trap 'rm -rf "$TEMP_DIR"' EXIT

# Colors
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

die() { echo -e "${RED}ERROR: $*${NC}" >&2; exit 1; }
warn() { echo -e "${YELLOW}WARNING: $*${NC}" >&2; }
msg() { echo -e "${CYAN}$*${NC}"; }


# Package names target Debian 13 (trixie); newer releases (forky/sid) and Ubuntu differ.
# butterrepo carries sway 1.11 (trixie has 1.10, which works too), quickshell,
# awww and the setup's own small tools.
if [ "$ONLY_CONFIG" = false ]; then
    # shellcheck source=/dev/null
    . /etc/os-release 2>/dev/null || die "Cannot read /etc/os-release to verify OS"
    case " $ID ${ID_LIKE:-} " in
        *" ubuntu "*) die "Unsupported OS: ${PRETTY_NAME:-unknown}. Ubuntu-based systems are not supported." ;;
    esac
    DEBIAN_BASE=$(cat /etc/debian_version 2>/dev/null || true)
    case "$DEBIAN_BASE" in
        13|13.*) ;;
        *) die "Unsupported OS: ${PRETTY_NAME:-unknown}. This installer requires a Debian 13 (trixie) base (found: ${DEBIAN_BASE:-no /etc/debian_version})." ;;
    esac
fi

# an update keeps what setup-update printed above it
[ "$ONLY_CONFIG" = true ] || clear 2>/dev/null || true
printf '\033[1mbuttersway\033[0m\n\033[2msway for Debian · justaguy.dev/butter/sway\033[0m\n\n'

# A machine with no login screen yet (a minimal Debian) needs a reboot at
# the end, not a logout: remembered now, before one gets installed
DM_AT_START=$(systemctl is-active display-manager 2>/dev/null || true)

if [ "$ONLY_CONFIG" = false ]; then
    msg "Updating package lists..."
    sudo apt-get update || true

    # Add butterrepo for sway 1.11, quickshell, awww and butterpal
    msg "Checking butterrepo..."
    wget -qO- "https://justaguy.dev/drew/butterscripts/raw/branch/main/setup/add_butterrepo.sh" | bash \
        || die "butterrepo could not be set up - see the messages above"

    # Fail here, with the reason, rather than at the first apt install with
    # "Unable to locate package quickshell" (the bar has no other source).
    if ! apt-cache policy quickshell 2>/dev/null | grep -q 'apt.justaguy.dev'; then
        die "apt can't see quickshell in butterrepo. Check /etc/apt/sources.list.d/butterrepo.list, then run 'sudo apt-get update' and look for errors mentioning justaguy.dev"
    fi
else
    msg "Skipping system update (--only-config mode)"
fi

# One apt run: a package it can't install is named in its error
PACKAGES=(
    # sway and the wallpaper daemon (butterrepo)
    sway xwayland awww
    build-essential
    # the bar; quickshell pulls its qml6 modules in through Recommends.
    # bluez, pulseaudio-utils, xdg-utils, pkexec and python3 back features
    # of the bar (Bluetooth rows, the timer chime, opening links, the
    # Tailscale grant, restoring a kept display layout); a full Debian
    # usually has them, a minimal one doesn't
    quickshell rofi dunst libnotify-bin btop
    pamixer playerctl brightnessctl wlsunset power-profiles-daemon
    network-manager-gnome network-manager-config-connectivity-debian qrencode
    bluez pulseaudio-utils xdg-utils pkexec python3
    # Wayland tools
    grim slurp swappy wl-clipboard cliphist
    wlr-randr swayidle wlopm qml6-module-qtquick-effects
    xdg-desktop-portal-wlr xdg-desktop-portal-gtk
    x11-xserver-utils
    # gtk + icon themes (butterrepo: prebuilt vinceliuice selections, see deb-builders)
    orchis-gtk-theme-butter colloid-icon-theme-butter
    # the wallpaper picker's palette (butterrepo: a small C program the setups share)
    butterpal
    xsettingsd lxpolkit
    # gsettings: GTK on Wayland takes its theme, icons and dark preference
    # from the settings it writes, not settings.ini (nwg-look used to pull it in)
    libglib2.0-bin
    # file manager
    thunar thunar-archive-plugin thunar-volman
    gvfs-backends gvfs-fuse dialog mtools smbclient cifs-utils unzip
    # audio
    pavucontrol pulsemixer pipewire-audio
    # utilities
    avahi-daemon acpi acpid upower
    fd-find xdg-user-dirs-gtk
    butterview buttertools fastfetch
    gawk curl wget
    # fonts
    fonts-recommended fonts-font-awesome fonts-noto-color-emoji
)

if [ "$ONLY_CONFIG" = false ]; then
    msg "Installing packages..."
    sudo apt-get install -y "${PACKAGES[@]}" || die "Failed to install packages - apt names the one it could not install above"

    # on its own, allowed to fail: nothing else needs it
    sudo apt-get install -y firefox-esr 2>/dev/null || msg "Note: firefox-esr not available, skipping..."

    # Enable services
    sudo systemctl enable avahi-daemon acpid

    # Seat management. sway's libseat prefers a running seatd over logind,
    # but with a display manager the seat belongs to logind, and with two
    # seat managers sway can't become DRM master (a blank session). Nothing
    # here needs seatd; make sure it isn't running.
    if systemctl is-active --quiet seatd 2>/dev/null; then
        warn "seatd is running alongside logind — disabling it (sway uses logind for the seat)"
        sudo systemctl disable --now seatd
    fi
else
    # --only-config: the setup's files, and on Debian the packages added to
    # the list since (the Update button runs this): one at a time and never
    # removing anything, so a system set up its own way (XLibre in place of
    # xorg, say) keeps what it has. Lists too old to know a new package are
    # refreshed once.
    if command -v apt-get >/dev/null 2>&1 && command -v dpkg-query >/dev/null 2>&1; then
        missing=()
        for p in "${PACKAGES[@]}"; do
            [ "$p" = quickshell ] && command -v qs >/dev/null 2>&1 && continue
            [ "$(dpkg-query -W -f='${db:Status-Status}' "$p" 2>/dev/null)" = installed ] || missing+=("$p")
        done
        if [ ${#missing[@]} -gt 0 ]; then
            msg "Installing packages added since your install: ${missing[*]}"
            refreshed=false
            for p in "${missing[@]}"; do
                sudo apt-get install -y --no-remove "$p" && continue
                if [ "$refreshed" = false ]; then
                    refreshed=true
                    sudo apt-get update && sudo apt-get install -y --no-remove "$p" && continue
                fi
                warn "$p not installed (apt can't find it, or it would remove a package) - sudo apt install $p"
            done
        fi
    fi
fi

# Three folders, by owner (see README, "Making it yours"):
#   $SHARE_DIR   the setup's files: bar, scripts, defaults, templates —
#                replaced wholesale on every update, nothing of yours lives here
#   $CONFIG_DIR  the user's: config, autostart.conf, keybinds.conf, rules.conf,
#                local.conf, env, wallpaper/ — never replaced; the files follow dpkg's
#                conffile rule (updated silently if never edited, otherwise
#                kept with ours beside as FILE.new, said once)
#   $STATE_DIR   generated files (palette, theme.conf, themed dunst, kitty
#                colors) and the settings the bar keeps — survive untouched
SHARE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/buttersway"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/buttersway"

# A sway config that isn't this setup's (sway-classic, or one of
# your own) has nothing these files can take over: move it aside whole,
# the wallpapers come along. Ours is known by the shipped record.
BACKUP_DIR=""
if [ -d "$CONFIG_DIR" ] && [ -n "$(ls -A "$CONFIG_DIR" 2>/dev/null)" ] && [ ! -f "$STATE_DIR/shipped/config" ]; then
    BACKUP_DIR="$CONFIG_DIR.bak.$(date +%Y%m%d-%H%M%S)"
    while [ -e "$BACKUP_DIR" ]; do BACKUP_DIR="$BACKUP_DIR-1"; done
    msg "A sway config of another setup found - moving it to $BACKUP_DIR"
    mv "$CONFIG_DIR" "$BACKUP_DIR"
    mkdir -p "$CONFIG_DIR"
    [ -d "$BACKUP_DIR/wallpaper" ] && mv "$BACKUP_DIR/wallpaper" "$CONFIG_DIR/wallpaper"
fi
mkdir -p "$SHARE_DIR" "$CONFIG_DIR" "$STATE_DIR/shipped"

# The setup's own files: replaced wholesale
msg "Setting up configuration..."
rm -rf "$SHARE_DIR"
mkdir -p "$SHARE_DIR"
cp -r "$SCRIPT_DIR"/share/* "$SHARE_DIR"/ || die "Failed to copy the setup's files"
chmod +x "$SHARE_DIR"/scripts/*

# The user's files, dpkg's way. "Never edited" is known from the copy of
# what was shipped last time, kept in the state folder.
for f in config autostart.conf keybinds.conf rules.conf local.conf env; do
    ours="$SCRIPT_DIR/config/$f"; theirs="$CONFIG_DIR/$f"; prev="$STATE_DIR/shipped/$f"
    if [ ! -f "$theirs" ]; then
        cp "$ours" "$theirs"                              # first time: ours
    elif cmp -s "$theirs" "$ours"; then
        :                                                 # identical already
    elif [ -f "$prev" ] && cmp -s "$theirs" "$prev"; then
        cp "$ours" "$theirs"                              # never edited: ours, silently
    elif [ -f "$prev" ] && cmp -s "$ours" "$prev"; then
        :                                                 # edited, ours unchanged: theirs
    elif [ -f "$theirs.new" ] && cmp -s "$theirs.new" "$ours"; then
        :                                                 # same .new as last time, said already
    else
        cp "$ours" "$theirs.new"                          # edited and ours changed: theirs stays
        KEPT_NEW+=("$f")
    fi
done
if [ ${#KEPT_NEW[@]} -gt 0 ]; then
    msg "Kept your ${KEPT_NEW[*]}; the new defaults are beside as .new"
fi
# the commit installed from last time, for generated() below
PREV_COMMIT=$(cat "$STATE_DIR/shipped/commit" 2>/dev/null || true)
# remember what was shipped this time (see above)
cp "$SCRIPT_DIR"/config/{config,autostart.conf,keybinds.conf,rules.conf,local.conf,env} "$STATE_DIR/shipped/"
# and where it came from, for scripts/setup-update (the command menu's
# "Update setup"); a zip download has no record and the entry says so
if git -C "$SCRIPT_DIR" rev-parse HEAD >/dev/null 2>&1; then
    remote=$(git -C "$SCRIPT_DIR" remote get-url origin 2>/dev/null || true)
    git -C "$SCRIPT_DIR" rev-parse HEAD > "$STATE_DIR/shipped/commit"
    git -C "$SCRIPT_DIR" rev-parse --abbrev-ref HEAD > "$STATE_DIR/shipped/branch"
    echo "$remote" > "$STATE_DIR/shipped/remote"
    echo "$SCRIPT_DIR" > "$STATE_DIR/shipped/source"
else
    rm -f "$STATE_DIR/shipped/commit" "$STATE_DIR/shipped/branch" "$STATE_DIR/shipped/remote" "$STATE_DIR/shipped/source"
fi
# a kept env may lack BUTTERSWAY_STATE_DIR
# shellcheck disable=SC2016  # written literally, expanded at login
grep -q '^BUTTERSWAY_STATE_DIR=' "$CONFIG_DIR/env" || printf '\nBUTTERSWAY_STATE_DIR=${XDG_STATE_HOME:-$HOME/.local/state}/buttersway\n' >> "$CONFIG_DIR/env"
# the bar's tweaks (gaps, border): sway's config includes the file, so it
# has to exist before the first login; the bar writes it from then on
[ -f "$STATE_DIR/tweaks.conf" ] || printf '# written by the bar'"'"'s Layout tab; defaults.conf includes it\n' > "$STATE_DIR/tweaks.conf"
# the Displays card's kept layout, the same way
[ -f "$STATE_DIR/outputs.conf" ] || printf '# written by the bar'"'"'s Displays card; defaults.conf includes it\n' > "$STATE_DIR/outputs.conf"

# Generated files: the default look, written from the default wallpaper.
# A pick rewrites them all, so they follow the conffile rule without the
# .new: replaced while they still equal what was shipped last time, left
# alone after a pick. An install with no shipped copies yet is judged
# against the commit it was installed from.
mkdir -p "$STATE_DIR/shipped/state"
generated() {        # <ours> <name> <path in the repo at the old commit>
    local ours="$1" theirs="$STATE_DIR/$2" prev="$STATE_DIR/shipped/state/$2"
    if [ ! -e "$theirs" ]; then
        cp "$ours" "$theirs"                              # first time: ours
    elif [ -f "$prev" ]; then
        cmp -s "$theirs" "$prev" && cp "$ours" "$theirs"  # no pick since: ours
    elif [ -n "$PREV_COMMIT" ] && git -C "$SCRIPT_DIR" show "$PREV_COMMIT:$3" 2>/dev/null | cmp -s - "$theirs"; then
        cp "$ours" "$theirs"                              # same, judged by the old commit
    fi
    cp "$ours" "$prev"
}
for f in "$SCRIPT_DIR"/state/*; do
    generated "$f" "$(basename "$f")" "state/$(basename "$f")"
done
generated "$SHARE_DIR/dunst/dunstrc" dunstrc share/dunst/dunstrc

# The login entry, named "Sway". buttersway-session reads $CONFIG_DIR/env,
# then starts sway, so what sway spawns inherits it (kitty's own config,
# the state folder). Debian's own entry would start the same config without
# env, so it is set aside as sway.desktop.distrib (kept across sway
# upgrades) and the login screen lists one Sway. Without an env file,
# buttersway-session is plain sway.
sudo dpkg-divert --quiet --local --rename --add /usr/share/wayland-sessions/sway.desktop
NEEDS_LOGOUT=false
if ! cmp -s "$SCRIPT_DIR/buttersway-session" /usr/local/bin/buttersway-session; then
    sudo install -m755 "$SCRIPT_DIR/buttersway-session" /usr/local/bin/buttersway-session
    NEEDS_LOGOUT=true
fi
if ! cmp -s "$SCRIPT_DIR/buttersway.desktop" /usr/share/wayland-sessions/buttersway.desktop; then
    sudo mkdir -p /usr/share/wayland-sessions
    sudo install -m644 "$SCRIPT_DIR/buttersway.desktop" /usr/share/wayland-sessions/buttersway.desktop
fi

# Inside a VM, virtio-gpu renders the hardware cursor upside down or not at
# all. Switch sway to a software cursor via the session env file (the line
# is shipped commented out). Not a supported target, just not broken.
if systemd-detect-virt -q 2>/dev/null; then
    msg "Virtual machine detected ($(systemd-detect-virt)) - enabling software cursor"
    sed -i 's|^#WLR_NO_HARDWARE_CURSORS=1$|WLR_NO_HARDWARE_CURSORS=1|' "$CONFIG_DIR/env"
fi

# dunst is started with -config from autostart.conf; the symlink covers the
# D-Bus-activated case (a notification arriving before autostart ran). A
# dunstrc of the user's own is left alone
if [ ! -e ~/.config/dunst/dunstrc ] || [ -L ~/.config/dunst/dunstrc ]; then
    mkdir -p ~/.config/dunst
    ln -sfn "$STATE_DIR/dunstrc" ~/.config/dunst/dunstrc
fi
# swappy (screenshot annotate) saves where the other screenshots go; a
# swappy config of the user's own is left alone
if [ ! -e ~/.config/swappy/config ] || [ -L ~/.config/swappy/config ]; then
    mkdir -p ~/.config/swappy
    ln -sfn "$SHARE_DIR/swappy/config" ~/.config/swappy/config
fi

# Setup directories
command -v xdg-user-dirs-update >/dev/null && xdg-user-dirs-update
# Default apps, set on a full install only: an update leaves the user's
# choices alone. thunar handles folders: the bar's wallpaper picker opens
# one via xdg-open, and with no default set it falls to whichever .desktop
# sorts first. butterview opens images (double-click in thunar, xdg-open
# from the scripts).
if [ "$ONLY_CONFIG" = false ] && command -v xdg-mime >/dev/null; then
    xdg-mime default thunar.desktop inode/directory
    xdg-mime default butterview.desktop \
        image/jpeg image/png image/gif image/webp image/avif image/jxl image/tiff image/bmp image/svg+xml
fi
# butterview no longer sets wallpapers: drop the hook earlier installs linked
if [ "$(readlink ~/.config/butterview/wallpaper)" = "$SHARE_DIR/butterview/wallpaper" ]; then
    rm -f ~/.config/butterview/wallpaper
fi
mkdir -p ~/Screenshots

# Drop quickstart cheatsheet in $HOME (user can delete once read); a full
# install only, so a deleted one stays deleted
if [ "$ONLY_CONFIG" = false ] && [ -f "$SCRIPT_DIR/QUICKSTART.md" ]; then
    cp "$SCRIPT_DIR/QUICKSTART.md" "$HOME/QUICKSTART-buttersway.md"
fi

# Copy nvidia-setup.sh to $HOME so NVIDIA users can re-run it after install
if [ "$ONLY_CONFIG" = false ] && [ -f "$SCRIPT_DIR/nvidia-setup.sh" ]; then
    cp "$SCRIPT_DIR/nvidia-setup.sh" "$HOME/nvidia-setup.sh"
    chmod +x "$HOME/nvidia-setup.sh"
fi

BUTTERSCRIPTS=https://justaguy.dev/drew/butterscripts/raw/branch/main
# get_script <path> [args]: run a butterscript from memory; fails when the
# download does, rather than running nothing
get_script() {
    local script
    script=$(wget -qO- "$BUTTERSCRIPTS/$1") || return
    bash -s -- "${@:2}" <<< "$script"
}
# fetch_script <path> <name> <hint>: save a butterscript to $TEMP_DIR, for
# one that asks questions (run from a file it can read the terminal); a
# failed download warns with the hint and returns 1
fetch_script() {
    msg "Downloading $2 installer..."
    if wget -O "$TEMP_DIR/${1##*/}" "$BUTTERSCRIPTS/$1"; then
        msg "Running $2 installer..."
    else
        warn "Could not download the $2 installer - $3"
        return 1
    fi
}

# The wallpapers: one folder all the setups share (~/.local/share/wallpapers),
# linked here as wallpaper/. An earlier install's own folder is moved into
# it; a full install downloads the collection when there is none yet.
if [ "$ONLY_CONFIG" = false ]; then
    msg "Setting up the wallpapers..."
    get_script "theming/install_wallpapers.sh" --clone "$CONFIG_DIR/wallpaper" || warn "Could not set up the wallpapers - the default one is fetched on its own below"
else
    get_script "theming/install_wallpapers.sh" "$CONFIG_DIR/wallpaper" || warn "Could not link the wallpapers to the shared folder - this setup keeps its own"
fi

# The themes the wallpaper picker offers beside "From wallpaper" (Nord,
# Everforest...): one file all the setups share, in ~/.local/share/butter-themes
get_script "theming/install_themes.sh" || warn "Could not fetch the picker's themes - it offers the wallpaper's own colors only"

# Install essential components
if [ "$ONLY_CONFIG" = false ]; then
    mkdir -p "$TEMP_DIR" && cd "$TEMP_DIR"

    # --no-config: the session's kitty config is $SHARE_DIR/kitty;
    # ~/.config/kitty is left alone
    msg "Installing kitty..."
    get_script "kitty/install_kitty.sh" --no-config \
        || warn "Kitty installation failed - you can install it manually later"

    # fonts before geany: its installer skips its own font step when
    # SauceCodePro is already there
    msg "Installing fonts..."
    get_script "theming/install_nerdfonts.sh" || warn "Font installation failed - you can install fonts manually later"

    # the editor Super+E and the keybinds viewer open (keybinds.conf, scripts/keybinds)
    msg "Installing geany..."
    get_script "geany/install_geany.sh" \
        || warn "Geany installation failed - Super+E and editing from the keybinds viewer need an editor called geany"

    msg "Installing themes..."
    get_script "theming/install_wallpaper_theme.sh" || warn "Theme installation failed - you can install themes manually later"

    if fetch_script system/install_lightdm.sh "display manager" "you can install a login screen later"; then
        bash "$TEMP_DIR/install_lightdm.sh" || warn "Display manager installer failed - you can run it again later"
    fi

    # NVIDIA setup (auto-detects GPU and drivers)
    # Skip in chroot (no GPU access) or if running as root (e.g., during butterknife install)
    if [ "$EUID" -ne 0 ] && [ ! -f /run/host/container-manager ] && [ -d /sys/class/drm ]; then
        msg "Checking for NVIDIA GPU configuration..."
        bash "$SCRIPT_DIR/nvidia-setup.sh" || warn "NVIDIA setup skipped"
    else
        msg "Skipping NVIDIA setup (chroot or root environment)"
    fi

    # Optional tools
    # a whole line read, so the Enter after y doesn't land in the next menu;
    # no answer (no terminal) is a no
    read -r -p "Install optional tools (browsers, editors, etc)? (y/n) " REPLY || REPLY=n
    if [[ $REPLY =~ ^[Yy] ]] && fetch_script setup/optional_tools.sh "optional tools" "you can run it later"; then
        if bash "$TEMP_DIR/optional_tools.sh"; then
            msg "Optional tools completed successfully"
        else
            msg "Optional tools exited (this is normal if canceled by user)"
        fi
    fi
else
    msg "Skipping external tool installation (--only-config mode)"
fi

# GTK from the palette in the state folder, as a pick would make it: the
# theme installer seeds the plain Orchis-Nord-Template, which matches
# nothing else on screen. Only while that seed (or nothing) is set: after a
# pick, or a GTK theme of the user's own, it's left alone.
cur_gtk=$(sed -n 's/^gtk-theme-name=//p' ~/.config/gtk-3.0/settings.ini 2>/dev/null)
if [ -z "$cur_gtk" ] || [ "$cur_gtk" = Orchis-Nord-Template ]; then
    ini() { sed -n "s/^$1 *= *//p" "$STATE_DIR/colors.ini"; }
    ansi() { awk -v k="color$1" '$1 == k {print $2}' "$STATE_DIR/kitty-theme.conf"; }
    msg "Coloring GTK to match the default wallpaper..."
    "$SHARE_DIR/scripts/gtk-theme" "$(ini background)" "$(ini background-alt)" \
        "$(ini border)" "$(ini primary)" "$(ini alert)" "$(ansi 2)" "$(ansi 3)" "$(ansi 5)" \
        || warn "GTK is not themed yet; picking a wallpaper themes it"
fi

# The default wallpaper has to exist for theme.conf's awww line: the
# wallpaper folder is cloned once, on the first install, so a default that
# changed since (or a config-only run on a bare machine) fetches that one file
DEFAULT_WALLPAPER=buttersway-twilight.png
if [ ! -f "$CONFIG_DIR/wallpaper/$DEFAULT_WALLPAPER" ]; then
    mkdir -p "$CONFIG_DIR/wallpaper"
    wget -qO "$CONFIG_DIR/wallpaper/$DEFAULT_WALLPAPER" "https://justaguy.dev/butter/wallpapers/raw/branch/main/$DEFAULT_WALLPAPER" \
        || { rm -f "$CONFIG_DIR/wallpaper/$DEFAULT_WALLPAPER"; warn "could not fetch the default wallpaper ($DEFAULT_WALLPAPER); pick one from the bar"; }
fi

# Run from inside the session (Update setup): finish the job here, so the
# new files are live without a logout. The terminal this runs in was
# started detached from the bar, so it outlives the restart. sway starts
# the new bar, so it lands in the login session (the network and power
# actions need that; this terminal runs in a scope of its own).
LIVE=false
if [ "$ONLY_CONFIG" = true ] && [ -n "${WAYLAND_DISPLAY:-}" ] && pgrep -x -u "$USER" sway >/dev/null 2>&1; then
    LIVE=true
    "$SHARE_DIR/scripts/sway-ipc" exec "$SHARE_DIR/scripts/bar restart" >/dev/null 2>&1 \
        || ("$SHARE_DIR/scripts/bar" restart >/dev/null 2>&1 &)
    "$SHARE_DIR/scripts/sway-ipc" reload >/dev/null 2>&1 || warn "sway did not reload its config; Super + Shift + r"
fi

# Done
echo -e "\n${GREEN}Installation complete!${NC}"
if [ "$LIVE" = true ] && { [ -n "$BACKUP_DIR" ] || [ "$NEEDS_LOGOUT" = true ]; }; then
    # the session's environment (env) is read at login
    echo "1. sway reloaded and the bar restarted; log out and back in once (choose 'Sway') so terminals find their colors"
elif [ "$LIVE" = true ]; then
    echo "1. sway reloaded and the bar restarted: the update is live"
elif [ "$DM_AT_START" = active ] || [ "$ONLY_CONFIG" = true ]; then
    echo "1. Log out and select 'Sway' from your display manager"
    echo "   (no sound or screen sharing afterwards? reboot once: services installed just now start with a fresh login)"
else
    echo "1. Reboot, then select 'Sway' at the login screen"
    echo "   (a reboot, not a logout: the login screen, sound and screen sharing all start with it)"
fi
echo "2. Press Super + / for keybindings"
echo "3. Super + Space for application launcher"
echo "4. Super + Shift + p for the wallpaper picker (re-themes the desktop from the image)"
echo "5. Super + Shift + m for the command menu"
[ -f "$HOME/QUICKSTART-buttersway.md" ] && echo "6. See ~/QUICKSTART-buttersway.md for a quick reference"
# a checkout in a temporary folder (wm-chooser's, the installer's) is gone
# once this returns; Update setup clones a new one, so it's the only way in
case "$SCRIPT_DIR" in
    "${TMPDIR:-/tmp}"/*) echo "To update later: 'Update setup' in the command menu" ;;
    *) echo "To update later: 'Update setup' in the command menu (or cd $SCRIPT_DIR && git pull && ./install.sh)" ;;
esac
echo "Installation log: $LOG_FILE"

# a connection NetworkManager leaves alone (Debian's netinst writes the wired
# one into /etc/network/interfaces): a DHCP one is offered over, a static one
# gets the fix (butterscripts' check_network_manager)
mkdir -p "$TEMP_DIR" && wget -qO "$TEMP_DIR/check_network_manager.sh" "https://justaguy.dev/drew/butterscripts/raw/branch/main/system/check_network_manager.sh" \
    && bash "$TEMP_DIR/check_network_manager.sh" "the bar's network icon will show offline and the network app will be empty" || true
