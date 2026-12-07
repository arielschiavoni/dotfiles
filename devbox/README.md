# devbox

Linux development VM on macOS, managed by [Lima](https://lima-vm.io/).

## Why

macOS APFS is already slower than Linux ext4 for filesystem-heavy workloads,
but the real cost comes from all the processes on a typical work machine that
intercept every filesystem event — antivirus scanners, corporate security
agents, backup daemons, cloud sync clients, and developer tools like Spotlight
and FSEvents consumers all get a slice of every `open`, `stat`, and `unlink`.
That overhead stacks up so badly that the cost of virtualization becomes
irrelevant by comparison: the VM is still orders of magnitude faster.

Benchmarked with [disk-perf-git-and-pnpm](https://github.com/NullVoxPopuli/disk-perf-git-and-pnpm)
(run `./scripts/benchmark.sh` to reproduce inside the VM):

| Operation             | macOS host (M1 Pro) | Guest VM (this machine) | Bare-metal Linux (Ryzen 5) |
| --------------------- | ------------------: | ----------------------: | -------------------------: |
| `git clean -Xfd`      |    2m34s (baseline) |   4.3s (**36× faster**) |        3s (**51× faster**) |
| `pnpm install` (warm) |    3m28s (baseline) |  19.4s (**11× faster**) |       15s (**14× faster**) |

## Layout

```
devbox/
├── lima.yaml              # Ubuntu 26.04 VM definition
├── provision/
│   ├── 00-system.sh       # root: apt upgrade, fstrim, noatime, sysctls, mise
│   ├── 20-user.sh         # user: dotfiles, mise install, fish login shell
│   └── mise.toml          # tool versions (source of truth)
└── scripts/
    ├── create.sh           # check host side + start VM + stream provisioning output
    ├── upgrade.sh          # in-guest: pull dotfiles + re-run provisioning
    ├── destroy.sh          # destroy VM
    ├── ssh-config.sh       # emit ~/.ssh/config block
    ├── benchmark.sh        # timed git clean + pnpm install
    ├── snapshot.sh         # APFS clonefile snapshot
    └── verify.sh           # verification checklist
```

`create.sh` runs on the Mac; `upgrade.sh` runs inside the VM. Everything else
runs on the Mac.

## VM

| Setting     | Value                                          |
| ----------- | ---------------------------------------------- |
| Base        | Ubuntu 26.04 LTS aarch64                       |
| VM type     | `vz` (Apple Virtualization.framework)          |
| CPUs / RAM  | 6 / 16GiB                                      |
| Disk        | 100GiB sparse                                  |
| Network     | `vzNAT` (stable guest IP, reachable from host) |
| Guest user  | `devbox` (`$HOME` = `/home/devbox.guest`)      |
| Shell       | fish (via mise)                                |
| Share mount | `~/share` (host) ↔ `~/share` (guest), virtiofs |

## Tools

Language runtimes, CLI tools, and dev utilities are managed by
[mise](https://mise.jdx.dev/). See `provision/mise.toml` for the current list.

Add or remove tools by editing `mise.toml` and running `mise install` inside
the VM, or `./scripts/upgrade.sh` to apply every pending change at once.

Docker is the exception: mise manages user-level CLIs, not a root daemon plus
systemd unit, so it's provisioned separately (below).

## Docker

Installed from Docker's official apt repo in `provision/00-system.sh`:
engine, cli, buildx and compose plugins, rootful daemon enabled via systemd.
The guest user is added to the `docker` group in `20-user.sh` — takes effect
on the next login (`ssh devbox` again, or `newgrp docker` in the current
shell). Use `docker compose`, not the removed `docker-compose` binary.

Published ports (`-p 3000:3000`) are reachable from the Mac at the guest's
vzNAT IP, same as any other dev server. `docker system prune` + `sudo fstrim
-av` reclaims host disk space after removing images/containers.

## Usage

### First run

```bash
./scripts/create.sh
```

Starts the VM and streams provisioning output. Takes several minutes on first
boot while mise downloads tool binaries.

### SSH config

```bash
./scripts/ssh-config.sh   # paste output into ~/.ssh/config
```

The SSH port is fixed at `60022` in `lima.yaml`, so these blocks survive
destroy + create cycles. `ssh devbox` attaches to tmux and opens the bridge
tunnel. `devbox-rex` uses the same Lima SSH key and port for non-interactive
Rex commands. If you have the old Unix-socket forward, replace your existing
`Host devbox` block with the generated blocks.

### Rex over SSH

Provisioning installs Rex and enables its personal user socket with linger,
so sessions can stay alive after you disconnect. On the Mac, verify SSH can
find the guest binary with `ssh devbox-rex rex version`. In Rex for Mac, choose
**Add Remote Host…** and enter `ssh://devbox-rex`. From the Rex CLI, use
`rex -S ssh://devbox-rex ls`.

The server reads its config, `~/.config/rex/init.lua`, on its own machine,
stowed from [`config/rex`](../config/rex/README.md). Rex for Mac takes
keybindings and custom actions from its local server, also for devbox
sessions, so it needs that server running; see the config's README. The
guest's file serves the `sh` action those actions call and clients without a
local server. The Mac app's Remote Hosts list is stored in the app.

The server also listens on plain HTTP at `127.0.0.1:7297` in the guest, and
Lima forwards that port to the Mac. On a Mac that won't run Rex's SSH helper
app (`Rex Server.app`), add `http://127.0.0.1:7297` as the remote host
instead. The listener runs with
`--allow-anonymous`: anything that reaches the port gets full access as
`devbox`. Provisioning writes it as the systemd drop-in
`/etc/systemd/user/rex.service.d/http-listen.conf`, and it applies from the
next server start.

### First boot: secrets setup

Secrets are managed with gopass, encrypted with your personal GPG key. This is
a one-time manual setup after every `create.sh` run. For stores encrypted to a
different key, see [Additional stores](#additional-stores).

**On the Mac (host):**

1. Export your personal GPG private key to the shared folder:
   ```bash
   gpg --export-secret-keys --armor arielschiavoni@gmail.com > ~/share/gpg-key.asc
   ```

**Inside the VM (`ssh devbox`):**

2. Import the GPG private key:

   ```bash
   gpg --import ~/share/gpg-key.asc
   ```

3. Set ultimate trust on the key:

   ```bash
   gpg --edit-key arielschiavoni@gmail.com
   # at the gpg> prompt:
   trust
   # choose 5 (ultimate)
   save
   ```

4. Verify the trust level is correct (should show `[ultimate]`):

   ```bash
   gpg --list-keys
   ```

5. Initialize gopass and clone the personal store (use your `GITHUB_PAT` as the password when prompted):

   ```bash
   gopass init
   gopass clone https://github.com/arielschiavoni/passwords.git personal
   ```

6. Verify decryption works:
   ```bash
   gopass show personal/dotfiles/shell-env
   ```

**Back on the Mac (host):**

7. Delete the exported key immediately:
   ```bash
   rm ~/share/gpg-key.asc
   ```

From now on, opening a new shell in the devbox will automatically load all secrets
from gopass into the environment.

The same first shell also writes `~/.aws/config` and `~/.aws/credentials` from
`personal/dotfiles/aws/*` (`conf.d/32-aws.fish`), which is what gives the VM's
`aws`, `aws-sam` and `terraform` something to authenticate with. It cannot
happen during provisioning: `20-user.sh` runs unattended on every boot, where
gopass would block on a GPG passphrase prompt with nobody to answer it. Verify
with:

```bash
aws sts get-caller-identity --profile <profile>
```

### Additional stores

Other stores are usually encrypted to a different key than the personal one, so
the private key matching one of the recipients in their `.gpg-id` has to be in
the guest keyring too. `gopass init` is not repeated — the root store already
exists.

1. On the Mac, export that key:

   ```bash
   gpg --export-secret-keys --armor <work-email> > ~/share/gpg-key-work.asc
   ```

2. In the VM, import it and set ultimate trust as in steps 2–4 above:

   ```bash
   gpg --import ~/share/gpg-key-work.asc
   gpg --edit-key <work-email>   # trust -> 5 (ultimate) -> save
   gpg -K                        # both private keys listed
   ```

3. Clone the store and verify decryption:

   ```bash
   gopass clone <repo-url> <mount>
   gopass show <mount>/<secret>
   ```

4. On the Mac, delete the export:

   ```bash
   rm ~/share/gpg-key-work.asc
   ```

### Daily

```bash
ssh devbox
```

### Upgrade

After changing `provision/00-system.sh`, `provision/20-user.sh`,
`provision/mise.toml`, the stow package list, or anything under `tools/`, apply
it to the running VM from inside the VM:

```bash
ssh devbox
~/repos/arielschiavoni/dotfiles/devbox/scripts/upgrade.sh
```

It pulls the dotfiles repo and re-runs both provision scripts against the
pulled copy, leaving the VM in the state a fresh `create.sh` would produce. It
is safe to run at any time; every step re-converges rather than recording that
it has run.

| Flag                 | Effect                                                     |
| -------------------- | ---------------------------------------------------------- |
| `--skip-apt-upgrade` | Skip `apt-get upgrade`. Everything else still converges.   |
| `--skip-pull`        | Provision from the working tree as it stands, without git. |

Note that **rebooting does not do this.** Lima inlines the provision scripts
into `~/.lima/devbox/lima.yaml` when the instance is created, so every later
boot re-runs that frozen snapshot rather than the files in this repo. Boot is
also the one path that skips `apt-get upgrade` by default, to keep
`limactl start` fast — `upgrade.sh` runs it unless told otherwise.

### Reaching the Mac: links and clipboard

The guest is headless and provides neither of the two commands terminal tools
reach for, so pressing `o` on a pull request in lazygit fails with
`fish: Unknown command: xdg-open` and `Ctrl+V` in opencode pastes nothing.

[`tools/crates/devbox-bridge`](../tools/crates/devbox-bridge/) supplies both
names in the guest, each forwarding to one small daemon on the Mac:

| In the guest | Talks to the Mac's | Fixes                                                              |
| ------------ | ------------------ | ------------------------------------------------------------------ |
| `xdg-open`   | `open`             | lazygit `o`, `nvim gx`, `gh browse`, anything honouring `$BROWSER` |
| `xclip`      | `pngpaste`         | `Ctrl+V` image paste in opencode and Claude Code                   |

Supplying the command names is the whole trick — no lazygit or agent
configuration anywhere.

Both ends bind loopback only; the guest reaches the Mac through a
`RemoteForward` in the `~/.ssh/config` block below, which exists only for the
lifetime of an `ssh devbox` session. A `limactl shell devbox` session has no
tunnel by design.

The Mac half is installed and loaded by `install/darwin/install.sh`, so it
exists before any VM does; `./scripts/create.sh` only checks it. The other half
is the SSH config block. To check it:

```bash
devbox-bridge --status           # on the Mac: loaded? listening? pngpaste found?
ssh devbox                       # then, inside the VM:
xdg-open https://example.com     # should open on the Mac
xclip -selection clipboard -t TARGETS -o   # prints image/png if you copied one
```

That last command is also the cheapest health check: exit `1` with no output
means the tunnel works and you simply have no image copied, while exit `2`
means the bridge is broken.

If something fails, both clients name every possible cause — though the agents
discard `xclip`'s stderr, so run it by hand to see why. After editing the crate,
reload the Mac side with `install/darwin/install.sh` (or just
`cargo install --path tools/crates/devbox-bridge --locked --force && devbox-bridge --install`)
and rebuild the guest side with
`./scripts/upgrade.sh` in the VM.

Two things to know. URLs must be pure ASCII: a raw umlaut or space is rejected
with a message telling you to percent-encode it. And anything running in the VM
can read your Mac clipboard while the SSH session is up — fine for a local
single-user VM, but it is a real capability. The crate's README covers both.

### Transfer files

`~/share` is mounted via virtiofs on both sides. Use it for occasional file
transfers (archives, build artifacts) only — not for development work (see
below).

### Destroy

```bash
./scripts/destroy.sh   # prompts for confirmation; ~/share on the host is untouched
```
