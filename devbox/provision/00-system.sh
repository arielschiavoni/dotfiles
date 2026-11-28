#!/bin/bash
# devbox system bootstrap - runs as root on EVERY boot, and on demand via
# scripts/upgrade.sh.
#
# Idempotent: every step re-converges to the state declared here rather than
# recording that it has run once, so editing this script and re-running it is
# enough to bring an existing VM up to date.
set -euo pipefail

# Holds .system-ready only - the signal the lima.yaml readiness probe waits on.
# This is not an "already done" marker: nothing in this script skips work
# because of it, and it is rewritten unconditionally at the end of every run.
MARKER_DIR=/var/lib/devbox
mkdir -p "$MARKER_DIR"

log() { echo "[devbox/system] $*"; }

# ---------------------------------------------------------------------------
# fstrim - return freed guest blocks to the sparse APFS host image
#
# The guest disk image is stored as a sparse file on the Mac.  Blocks are
# allocated on the host only as the guest writes to them, so the file starts
# small and grows organically.  The problem: when the guest deletes files,
# ext4 marks those blocks free internally but the hypervisor has no visibility
# into the guest filesystem — the sparse file on the host stays large.
#
# fstrim (TRIM/DISCARD) closes that gap.  It scans the mounted filesystem for
# free blocks and issues DISCARD commands to the virtual block device.  The
# hypervisor translates those into hole-punch calls on the sparse host file,
# physically reclaiming the unused space on the Mac.
#
# fstrim.timer runs the trim once a week (the systemd upstream default).
# That cadence is fine for normal use; run 'sudo fstrim -av' manually after
# deleting large build artefacts, node_modules, or Docker layers to reclaim
# space immediately without waiting for the timer.
# ---------------------------------------------------------------------------
if systemctl list-unit-files fstrim.timer >/dev/null 2>&1; then
  systemctl enable --now fstrim.timer >/dev/null 2>&1 || log "WARN fstrim.timer"
fi

# ---------------------------------------------------------------------------
# noatime - suppress access-time writes on every file read
#
# By default ext4 updates the atime timestamp whenever a file is read.
# In a filesystem-heavy workload (git, node_modules, compiler passes) this
# doubles I/O: one read + one metadata write per file touched.  Setting
# noatime eliminates that write completely.  It is safe for a dev VM because
# nothing here depends on atime semantics.
#
# Implementation: sed replaces the options field (column 4) of the / entry
# in /etc/fstab, inserting "noatime," before any existing options.  The
# change is picked up on the next boot; we also remount live so the current
# session benefits immediately.
# ---------------------------------------------------------------------------
if ! grep -qE '^[^#].*\s/\s.*noatime' /etc/fstab; then
  log "adding noatime to / in /etc/fstab"
  # Append noatime to the options column (field 4) of the root entry.
  sed -i -E 's|^([^#]\S+\s+/\s+\S+\s+)(\S+)(\s+.*)|\1noatime,\2\3|' /etc/fstab
  mount -o remount,noatime / || log "WARN: remount / noatime failed (will apply on next boot)"
else
  log "noatime already set on /"
fi

# ---------------------------------------------------------------------------
# sysctls - kernel tuning for developer workloads
#
# vm.vfs_cache_pressure=50
#   Default: 100.  Controls how aggressively the kernel reclaims memory used
#   for the VFS dentry/inode cache.  At 100 the kernel treats cache memory
#   the same as pagecache; at 50 it is half as eager to evict it.  Keeping
#   directory and inode entries in RAM means repeated traversals of large
#   trees (git, find, node_modules) hit memory instead of disk.  The cost is
#   slightly higher memory pressure under RAM contention, which is acceptable
#   on a 16 GiB VM dedicated to a single developer.
#
# fs.inotify.max_user_watches=524288
#   Default: 8192-131072 (distro-dependent).  Each inotify watch slot is
#   consumed by one watched file or directory.  Modern dev tools (Vite,
#   webpack, esbuild, Jest, language servers, editors) register watches
#   aggressively.  A large monorepo with node_modules can easily exhaust the
#   default limit, producing cryptic "ENOSPC" errors from inotify even when
#   disk space is plentiful.  524288 (512 K) is the recommended value for
#   developer machines and is consistent with the GitHub Codespaces default.
# ---------------------------------------------------------------------------
SYSCTL_CONF=/etc/sysctl.d/99-devbox.conf
if [ ! -f "$SYSCTL_CONF" ]; then
  log "writing $SYSCTL_CONF"
  cat > "$SYSCTL_CONF" << 'EOF'
# devbox kernel tuning - applied on every boot via sysctl.d(5)

# Keep dentry/inode caches in RAM twice as long as the default.
# Cuts repeated large-tree traversal cost (git, find, node_modules).
vm.vfs_cache_pressure = 50

# Allow up to 512 K inotify watches per user.
# Prevents ENOSPC errors from Vite, webpack, Jest, and language servers
# watching large repos with node_modules.
fs.inotify.max_user_watches = 524288
EOF
fi

# Apply immediately (idempotent - sysctl -p is safe to run on every boot).
sysctl --system >/dev/null 2>&1 || log "WARN: sysctl --system failed"

# ---------------------------------------------------------------------------
# Time sync - leave it to Lima, and keep guest NTP clients out of the way
#
# lima-guestagent already holds CLOCK_REALTIME in step with the Mac: it
# re-applies the host clock every few seconds and reverts any change made
# inside the guest.
#
# That makes a guest NTP client actively harmful rather than merely redundant.
# It measures a disagreement between the Mac's clock and public NTP, corrects
# it, gets reverted, and repeats forever. chrony corrects by *slewing*, and
# while lima-guestagent resets CLOCK_REALTIME it cannot undo a slew's effect on
# CLOCK_MONOTONIC - so every cycle permanently advances the monotonic clock.
# Measured: chrony +4100 ppm, systemd-timesyncd +17600 ppm.
#
# Nothing obvious looks wrong while this happens. `date` and `timedatectl` stay
# correct - `timedatectl` even reports "System clock synchronized: yes" - while
# every timer in the VM fires early. It broke all OAuth device-flow logins: a 5s
# poll landed at 4.77s, under GitHub's 5s floor, so the server answered
# slow_down to every poll and never returned the token.
# ---------------------------------------------------------------------------
for unit in chrony chronyd systemd-timesyncd ntp ntpsec; do
  if systemctl list-unit-files "${unit}.service" >/dev/null 2>&1; then
    systemctl disable --now "${unit}.service" >/dev/null 2>&1 || true
    systemctl mask "${unit}.service" >/dev/null 2>&1 \
      || log "WARN: could not mask ${unit}.service"
  fi
done

# ---------------------------------------------------------------------------
# apt - refresh, optional full upgrade, bootstrap packages
#
# Deliberately NOT behind a marker file. A marker pins the package list at the
# value it had on first boot, so adding a package below would never reach a VM
# that had already run once - which is exactly how `unzip` went missing before.
# apt-get install is idempotent and returns in well under a second when every
# package is already present, so the list simply re-converges on every run.
#
# DEVBOX_APT_UPGRADE gates `apt-get upgrade`, the one slow and genuinely risky
# step: it can take minutes and can pull a kernel that needs another reboot.
# Default off, so `limactl start` stays fast and predictable. It is an
# environment variable rather than a flag because Lima invokes provision
# scripts with no arguments; scripts/upgrade.sh sets it explicitly.
# ---------------------------------------------------------------------------
export DEBIAN_FRONTEND=noninteractive

# ---------------------------------------------------------------------------
# Background apt jobs - off; packages change only through this script
#
# The Ubuntu image enables unattended-upgrades: apt-daily.timer refreshes the
# lists and apt-daily-upgrade.timer installs upgrades every morning. It picks
# its own candidates from its Allowed-Origins and ignores the pins below, so it
# replaced Superlogical's rex with Ubuntu's unrelated Perl `rex`. The override
# file sorts after 20auto-upgrades, which the package owns.
# ---------------------------------------------------------------------------
cat > /etc/apt/apt.conf.d/99devbox-no-auto-upgrades << 'EOF'
APT::Periodic::Update-Package-Lists "0";
APT::Periodic::Download-Upgradeable-Packages "0";
APT::Periodic::Unattended-Upgrade "0";
EOF
for unit in apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service; do
  if systemctl list-unit-files "$unit" >/dev/null 2>&1; then
    systemctl disable --now "$unit" >/dev/null 2>&1 || true
    systemctl mask "$unit" >/dev/null 2>&1 || log "WARN: could not mask $unit"
  fi
done

# Ubuntu's universe has an unrelated `rex` (a Perl deployment tool) with a
# higher version than Superlogical's 0.0.x builds. Keep it out of apt entirely.
cat > /etc/apt/preferences.d/rex-ubuntu << 'EOF'
Package: rex
Pin: release o=Ubuntu
Pin-Priority: -1
EOF

# ---------------------------------------------------------------------------
# docker apt repo - official packages, matched to the running codename
#
# Ubuntu's own docker.io lags upstream Docker releases. Skipped (not just
# non-fatal) once the keyring exists, so a later offline boot can't wipe out
# a working repo config.
# ---------------------------------------------------------------------------
DOCKER_KEYRING=/etc/apt/keyrings/docker.asc
if [ ! -f "$DOCKER_KEYRING" ]; then
  log "adding Docker apt repo"
  install -m 0755 -d /etc/apt/keyrings
  if curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o "$DOCKER_KEYRING"; then
    chmod a+r "$DOCKER_KEYRING"
    . /etc/os-release
    cat > /etc/apt/sources.list.d/docker.sources << EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME}
Components: stable
Architectures: arm64
Signed-By: ${DOCKER_KEYRING}
EOF
  else
    rm -f "$DOCKER_KEYRING"
    log "WARN: could not fetch Docker apt key - skipping repo setup for now"
  fi
else
  log "Docker apt repo already configured"
fi

# ---------------------------------------------------------------------------
# xtradeb apt repo - Chromium as a real .deb, for agent-browser
#
# Ubuntu ships chromium only as a snap (the chromium-browser .deb just
# installs it), which does not run inside pi-safe's bubblewrap sandbox, and
# Chrome for Testing has no Linux arm64 build. This PPA rebuilds Debian's
# chromium for each Ubuntu release. Pinned so only chromium comes from it:
# the PPA carries many other apps that must not replace Ubuntu's packages.
# Skipped once the keyring exists, like the Docker repo above.
# ---------------------------------------------------------------------------
XTRADEB_KEYRING=/etc/apt/keyrings/xtradeb.asc
XTRADEB_FINGERPRINT=5301FA4FD93244FBC6F6149982BB6851C64F6880
if [ ! -f "$XTRADEB_KEYRING" ]; then
  log "adding xtradeb apt repo (chromium)"
  install -m 0755 -d /etc/apt/keyrings
  if curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&options=mr&search=0x${XTRADEB_FINGERPRINT}" -o "$XTRADEB_KEYRING"; then
    chmod a+r "$XTRADEB_KEYRING"
    . /etc/os-release
    cat > /etc/apt/sources.list.d/xtradeb.sources << EOF
Types: deb
URIs: https://ppa.launchpadcontent.net/xtradeb/apps/ubuntu
Suites: ${UBUNTU_CODENAME}
Components: main
Architectures: arm64
Signed-By: ${XTRADEB_KEYRING}
EOF
    cat > /etc/apt/preferences.d/xtradeb << 'EOF'
Package: *
Pin: release o=LP-PPA-xtradeb-apps
Pin-Priority: 1

Package: chromium chromium-common chromium-sandbox
Pin: release o=LP-PPA-xtradeb-apps
Pin-Priority: 500
EOF
  else
    rm -f "$XTRADEB_KEYRING"
    log "WARN: could not fetch xtradeb apt key - skipping repo setup for now"
  fi
else
  log "xtradeb apt repo already configured"
fi

# Non-fatal on purpose. Under `set -e` an offline boot would abort here, before
# the .system-ready touch at the end of this script, and `limactl start` would
# then block on its readiness probe for 300s before failing. Package lists a
# few days stale are a far smaller problem than a VM that will not start.
log "refreshing apt package lists"
apt-get update || log "WARN: apt-get update failed - continuing with cached lists"

if [ "${DEVBOX_APT_UPGRADE:-0}" = 1 ]; then
  log "upgrading installed apt packages"
  apt-get upgrade -y
else
  log "skipping apt upgrade (set DEVBOX_APT_UPGRADE=1 to enable)"
fi

log "installing bootstrap packages"
apt-get install -y --no-install-recommends \
  curl \
  git \
  ca-certificates \
  build-essential \
  libssl-dev \
  stow \
  unzip \
  ncurses-term \
  imagemagick \
  ffmpeg \
  bubblewrap \
  postgresql-client \
  passt \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

# Chromium for agent-browser (devbox/provision/mise.toml), from the xtradeb
# repo above; its dependencies bring the libraries. The image has no fonts at
# all, and a page needs one to render text: Liberation is metric-compatible
# with Arial, Times and Courier. Emoji and CJK text render as boxes.
if [ -f "$XTRADEB_KEYRING" ]; then
  log "installing chromium"
  apt-get install -y --no-install-recommends chromium fonts-liberation \
    || log "WARN: chromium install failed"
fi

if systemctl list-unit-files docker.service >/dev/null 2>&1; then
  systemctl enable --now docker.service >/dev/null 2>&1 || log "WARN: docker.service"
fi

# ---------------------------------------------------------------------------
# rex - personal terminal multiplexer server, reached over SSH or plain HTTP
#
# install.sh adds the signed pkgs.superlogical.com apt repo and installs rex
# from the preview channel. A later run keeps the channel in rex.sources unless
# --channel names another, so it is always passed. The script runs only while
# rex is missing, the repo follows another channel, or with
# DEVBOX_APT_UPGRADE=1, because an upgrade restarts the rex services and ends
# their sessions.
#
# The server is the personal one: it runs as the devbox user, and
# rex.socket (a systemd user unit) starts it on the first connection to
# $XDG_RUNTIME_DIR/rex/server.sock. `systemctl --global enable` turns the
# socket on for every user, and linger keeps the user manager - and so the
# socket - available when nobody is logged in. The Rex client connects via
# ssh://devbox-rex and finds the personal socket as the devbox user.
#
# The server also listens on plain HTTP at 127.0.0.1:7297, which Lima forwards
# to the same port on the Mac. Rex for Mac reaches http:// hosts in-process,
# while ssh:// hosts go through a helper app that a managed Mac may not be
# allowed to run. Plain HTTP can't identify callers, hence
# --allow-anonymous: anything on the Mac or in the guest that reaches the port
# gets full access as devbox. The drop-in lives in /etc so package upgrades
# keep it; a change takes effect on the next server start, as restarting here
# would end every session.
# ---------------------------------------------------------------------------
# Checks the package, not the command: Ubuntu's Perl rex also installs
# /usr/bin/rex.
rex_installed() {
  dpkg-query -W -f '${Status} ${Maintainer}' rex 2>/dev/null \
    | grep -q '^install ok installed Superlogical'
}

REX_CHANNEL=preview

rex_channel() {
  sed -n 's/^Suites: *//p' /etc/apt/sources.list.d/rex.sources 2>/dev/null
}

if ! rex_installed || [ "$(rex_channel)" != "$REX_CHANNEL" ] \
  || [ "${DEVBOX_APT_UPGRADE:-0}" = 1 ]; then
  log "installing rex ($REX_CHANNEL channel)"
  curl -fsSL https://pkgs.superlogical.com/rex/install.sh \
    | sh -s -- --channel "$REX_CHANNEL" \
    || log "WARN: rex install failed"
else
  log "rex already installed ($(rex --version 2>/dev/null || echo unknown))"
fi

if rex_installed; then
  systemctl --global enable rex.socket >/dev/null 2>&1 || log "WARN: rex.socket"
  loginctl enable-linger devbox >/dev/null 2>&1 || log "WARN: enable-linger devbox"

  mkdir -p /etc/systemd/user/rex.service.d
  cat > /etc/systemd/user/rex.service.d/http-listen.conf << 'EOF'
[Service]
ExecStart=
ExecStart=/usr/bin/rex server run --log-format text --extra-listen http://127.0.0.1:7297 --allow-anonymous
EOF
  # A user manager that is already up has rex.service loaded, so it only sees
  # the drop-in after a reload.
  systemctl --user -M devbox@ daemon-reload >/dev/null 2>&1 || true
fi

# ---------------------------------------------------------------------------
# xterm-ghostty terminfo - resolve the TERM that ssh forwards from the Mac
#
# Ghostty sends TERM=xterm-ghostty and ssh forwards it verbatim. Two separate
# things need that name to resolve on this side:
#
#   startup     ncurses bails out with "missing or unsuitable terminal" on an
#               unknown TERM, so tmux, fish and nvim refuse to start.
#   capability  programs read TERM to decide what the terminal can do.
#               snacks.nvim resolves the name through tmux
#               (#{client_termname}) and enables the kitty graphics protocol -
#               image previews - only when it recognises a terminal that
#               speaks it. Pinning a generic TERM=xterm-256color in the ssh
#               config silences the startup error but keeps images off, which
#               is why the real name has to work here instead.
#
# ncurses-term carries Ghostty's capabilities under the bare name `ghostty`,
# so xterm-ghostty needs an alias to resolve at all. use= inherits the whole
# entry, keeping the alias in step across ncurses-term upgrades.
#
# /etc/terminfo is the local-additions directory and comes first in
# `infocmp -D`, so this resolves without touching the dpkg-owned database.
# ---------------------------------------------------------------------------
log "compiling xterm-ghostty terminfo alias into /etc/terminfo"
tic -x -o /etc/terminfo - << 'EOF' || log "WARN: tic xterm-ghostty failed"
xterm-ghostty|Ghostty terminal emulator,
	use=ghostty,
EOF

# ---------------------------------------------------------------------------
# mise - install to /usr/local/bin so all users can run it
# ---------------------------------------------------------------------------
if [ ! -x /usr/local/bin/mise ]; then
  log "installing mise"
  curl -fsSL https://mise.run | MISE_INSTALL_PATH=/usr/local/bin/mise sh
else
  log "mise already installed ($(mise --version 2>/dev/null || echo unknown))"
fi

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------
touch "${MARKER_DIR}/.system-ready"
log "system provisioning complete"
