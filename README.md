# synobrew

Docker-wrapped [Homebrew](https://brew.sh) for Synology DSM, and other Linux hosts where the official installer can't run.

Package management runs *inside* a small Debian container via the `synobrew` command, but the prefix lives on a bind mount, so installed tools (`jq`, `ripgrep`, `git`, `nano`, …) execute **natively on the host**.

## Why

Homebrew's Linux installer needs a writable `/home/linuxbrew/.linuxbrew`, plus `git`, `gcc`, `curl`, and a normal glibc userspace on the host. DSM has none of these — `/home` doesn't even exist.

But DSM's kernel is happy to run binaries that brew bottles produce, because every bottle bundles its own glibc loader and links via RPATH back into the prefix. As long as `/home/linuxbrew/.linuxbrew` is a real path on the host, the binaries are runnable. So: container does the install plumbing, host does the running.

## Prerequisites

- DSM 7.x with **Container Manager** installed (or any Linux host with Docker)
- Your user is in the `docker` group — `id` should mention `docker`
- A user home directory on a data volume — DSM: *Control Panel → User & Group → Advanced → Enable home service*
- ~5 GB free for the prefix and Docker image

## Install

### 1. One-time host setup (sudo)

DSM has no `/home`, and `/home/linuxbrew/.linuxbrew` is the only path brew accepts. Create the path and a symlink to wherever the data should actually live:

```bash
sudo mkdir -p /home
sudo chmod 755 /home
sudo ln -s "$HOME/linuxbrew" /home/linuxbrew
```

If you'd rather store the prefix somewhere else (e.g. `/volume1/docker/linuxbrew`), point the symlink there instead — and pass the same path to `bootstrap.sh` via `SYNOBREW_PREFIX_HOST` in step 3.

### 2. Clone

```bash
git clone https://github.com/coos88/synobrew.git
cd synobrew
```

### 3. Bootstrap

```bash
./bootstrap.sh
```

The bootstrap will:

- Build the `synobrew` Docker image (Debian + git, curl, build-essential, ca-certificates, locales, file, procps)
- Clone Homebrew into `/home/linuxbrew/.linuxbrew/Homebrew`
- Run `brew update` inside the container
- Install the `synobrew` CLI to `~/.local/bin/synobrew`

To use a different prefix or image tag:

```bash
SYNOBREW_PREFIX_HOST=/volume1/docker/linuxbrew ./bootstrap.sh
```

### 4. PATH

Add to `~/.bashrc` (or your shell's equivalent):

```bash
export PATH="$HOME/.local/bin:/home/linuxbrew/.linuxbrew/bin:/home/linuxbrew/.linuxbrew/sbin:$PATH"
```

If you use `brew shellenv` (common in dotfiles), keep it pointed at the **real**
brew in the prefix — not `synobrew`:

```bash
eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
```

Open a new shell and verify:

```bash
synobrew --version
synobrew install jq
jq --version
```

## Usage

| Command | What it does |
| --- | --- |
| `synobrew install <pkg>` | Install a package (in Docker) |
| `synobrew upgrade` | Upgrade installed packages (in Docker) |
| `synobrew update` | Update Homebrew itself (in Docker) |
| `synobrew uninstall <pkg>` | Remove a package (in Docker) |
| `jq`, `git`, `nano`, … | Run installed tools **natively** on the host |

Do **not** alias `brew` to `synobrew` if your shell sources `brew shellenv` via
`BASH_ENV` — that can recurse and lock up the machine.

## How it works

```
~/.local/bin/synobrew                 ← CLI (this repo)
   └── docker run synobrew ... \
         Homebrew/bin/brew             ← real brew CLI inside container
                  ↓ mutates ↓
         /home/linuxbrew/.linuxbrew/   ← bind-mounted from host
            ├── Homebrew/              ← brew CLI (git clone)
            ├── Cellar/<formula>/<ver>/...
            └── bin/<binary>           ← symlinks; run natively on host

/home/linuxbrew/.linuxbrew/bin/brew   ← real brew symlink (host only)
                                       used by brew shellenv, never replaced
```

Containers always share the host kernel — the image only contains userspace. So a brew bottle built for `x86_64_linux` runs on DSM's kernel as long as the kernel is recent enough for the bottle's glibc (DSM 7.x is fine for current bottles).

## Troubleshooting

**`shell level (1000) too high` / bash won't start / server locked up**

This happens if `/home/linuxbrew/.linuxbrew/bin/brew` was replaced with a Docker
wrapper and your shell sources `brew shellenv` (e.g. via `BASH_ENV`). Recovery:

```bash
# python won't source BASH_ENV
python3 -c "
import os
p='/home/linuxbrew/.linuxbrew/bin/brew'
os.remove(p) if os.path.lexists(p) else None
os.symlink('../Homebrew/bin/brew', p)
print('restored:', os.readlink(p))
"

cd /path/to/synobrew
./recover.sh
rm -f ~/.local/bin/brew   # remove any legacy wrapper
```

**`Another brew vendor-install ruby process is already running`**

A previous `synobrew` run was interrupted. Make sure no container is running
(`docker ps`), then:

```bash
rm -f /home/linuxbrew/.linuxbrew/var/homebrew/locks/vendor-install-ruby
synobrew update
```

**`Failed to upgrade Homebrew Portable Ruby`**

Re-run bootstrap:

```bash
./bootstrap.sh
```

## Caveats

- **Source builds (`synobrew install --build-from-source`)** can fail because DSM's kernel/toolchain mix is unusual. Bottles work; source builds are best-effort.
- **DSM updates may wipe `/home`.** If brew breaks after an update, recreate the symlink from step 1.
- **The prefix path is not relocatable.** Don't move the directory after install — RPATHs and symlinks will break. `synobrew uninstall` and reinstall instead.
- **Modern x86_64-only.** No aarch64 / ARM Synology support yet (Dockerfile would need adjustment and bottles aren't always available).

## Uninstall

```bash
sudo rm /home/linuxbrew
rm -rf "$HOME/linuxbrew"           # adjust if you used a custom prefix
rm "$HOME/.local/bin/synobrew"
rm -f "$HOME/.local/bin/brew"      # legacy wrapper, if present
docker rmi synobrew
```

## Configuration

| Env var | Default | Purpose |
| --- | --- | --- |
| `SYNOBREW_PREFIX_HOST` | `$HOME/linuxbrew` | Where prefix data lives on the host filesystem |
| `SYNOBREW_IMAGE` | `synobrew` | Docker image tag |
| `SYNOBREW_CLI_DEST` | `$HOME/.local/bin/synobrew` | Where `bootstrap.sh` installs the CLI |

## License

MIT — see [LICENSE](LICENSE).