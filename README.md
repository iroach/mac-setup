# mac-setup

Sets up a Mac for development with one command. The goal is the best setup for a developer: the right tools, set up the same way on every Mac. The [speed tests](speed-tests/README.md) support that by measuring what makes a Mac fast or slow to develop on, such as disk speed, build times and the cost of security software, so choices about hardware, VMs and setup rest on numbers.

| Area | Tool |
|---|---|
| Command-line tools and apps | [Homebrew](https://brew.sh), from the [`Brewfile`](Brewfile) |
| Python | [uv](https://docs.astral.sh/uv/) |
| Ruby (+ Rails) and Node | [mise](https://mise.jdx.dev) |
| Rust | [rustup](https://rustup.rs) |
| Shell | [Oh My Zsh](https://ohmyz.sh), zoxide, fzf |
| Terminal | [Ghostty](https://ghostty.org) (pinned to the Dock) |
| AI tools | Claude Code, Codex CLI, ChatGPT desktop app (includes Codex), Copilot CLI |
| Cloud | AWS CLI, Cloudflare (`cf` with zsh tab completion, `wrangler`, `cloudflared`, WARP client) |
| VPN | [Tailscale](https://tailscale.com) (menu bar app) |
| Passwords | Bitwarden CLI (`bw`) |

Each language version is managed by exactly one tool, so there is never any doubt about which `python`, `ruby` or `node` you get. Homebrew is not used for language versions.

## Set up a Mac

Open Terminal and run:

```sh
curl -fsSL https://raw.githubusercontent.com/iroach/mac-setup/main/setup.sh | zsh
```

That needs nothing but the built-in `curl`, and works on Apple Silicon and Intel Macs.

On an Intel Mac, the first run takes hours, not minutes: see [On an Intel Mac](#on-an-intel-mac).

The script:

1. downloads this repo to `~/mac-setup` (or updates it, if it's already there)
2. asks for your password, and once more soon after, for the git-credential-manager, Cloudflare WARP and Tailscale installers (Homebrew clears the saved password before it runs an installer that needs it)
3. installs the Xcode Command Line Tools (which include git), then Homebrew. If a dialog asks to install the Command Line Tools, click Install; the script carries on by itself when they're installed
4. installs everything in the `Brewfile`
5. installs Oh My Zsh, then Python (uv), Rust (rustup), Ruby, Rails and Node (mise), and Claude Code
6. sets up the dotfiles (see below)
7. turns `~/mac-setup` into a Git repo connected to GitHub
8. prints the installed versions, saves screenshots and screen recordings to Downloads (unless you've already chosen a folder), sets Terminal windows to close when the shell exits cleanly (unless you've already chosen; takes effect when Terminal is reopened), pins Ghostty to the Dock and opens it with the new shell loaded

Cloudflare WARP needs two steps by hand: open it and allow its VPN configuration (or network extension) when macOS asks, then sign in, to your Cloudflare Zero Trust team or with the free consumer WARP. Until then it does nothing.

Tailscale also needs two steps by hand: open it and allow its VPN configuration and system extension when macOS asks, then sign in. Tailscale and WARP can conflict over routes and DNS, so if one misbehaves, disconnect the other.

`swiftlint` needs the full Xcode app, not just the Command Line Tools. Without Xcode, the Brewfile skips it. Install Xcode, open it once, then run `brew install swiftlint` (or the script again). Xcode comes from the App Store, or from the [Apple Developer website](https://developer.apple.com/download/all/?q=xcode) (sign in with your Apple Account; no paid membership needed): download the `.xip`, open it to expand it, and move `Xcode.app` to `/Applications`. The website is also the way to get older Xcode versions, and to get Xcode in a VM, where the App Store doesn't work.

Then set your Git identity. It stays in `~/.gitconfig`, not in this repo:

```sh
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
```

### On a Mac that's already set up

The script is safe to run again, including on a Mac set up by hand:

- steps that are already done are skipped
- Homebrew packages and Rails that are already installed are **not** upgraded (`brew bundle --no-upgrade`, `gem install --conservative`). `update-mac` upgrades Homebrew packages later. To upgrade Rails: `gem update rails`
- an app already in `/Applications` but not installed by Homebrew (e.g. Ghostty from its website) makes its Brewfile line fail; the script warns and carries on
- your `~/.gitconfig` is kept; the shared settings are only *included* from it
- your `~/.claude/settings.json` is kept; the status line is only added if it has none
- a dotfile it replaces is kept as `<name>.backup`

Things worth checking first on an older Mac:

- A `~/.tool-versions` or `~/.ruby-version` in your **home folder** (e.g. left over from asdf) overrides mise's global Ruby and Node everywhere under your home folder. Delete it, or run `mise install` to install what it asks for.
- `python3` becomes uv's Python, ahead of any python.org or Homebrew Python on your PATH.
- Shared Git settings win where they overlap with yours (e.g. `core.editor = nvim`).

### On an Intel Mac

The script works, but the first run is slow. Homebrew supports Intel Macs only at its lowest tier and plans to stop running on them in or after September 2027 ([Support Tiers](https://docs.brew.sh/Support-Tiers)). Most packages have no prebuilt Intel version, so Homebrew compiles them.

- **Why it takes hours:** `uv`, `mise`, `zoxide` and `bitwarden-cli` are written in Rust (or need it to build). To build any of them, Homebrew first builds its own Rust, and Rust needs LLVM. `neovim` pulls in 29 dependencies, including a whole Python just to build documentation for one of them. Some things do come prebuilt (e.g. GHC for `pandoc`).
- **Times seen on a 16-thread Core i9:** LLVM 1 h 12 min, Rust 28 min, `uv` 15 min, `gettext` 10 min. Most of the rest take seconds to a few minutes each.
- **It looks stuck but isn't:** Homebrew shows little while compiling. `top -o cpu` shows `clang` or `rustc` working. A single `rustc` at 100% for a long time is the final optimization step of a Rust program, so it's nearly done. To see what's still to install: `brew bundle check --verbose --no-upgrade --file=~/mac-setup/Brewfile`.
- **Keep it awake:** run `caffeinate -dims` in another terminal (a sleeping Mac pauses the build), and keep a laptop plugged in.
- **Stopping is safe:** a rerun skips what's done. Only the package being built at that moment starts over.
- **Afterwards:** `brew autoremove` removes build-only packages such as LLVM and Rust (about 2 GB). Check what it lists first. A later `brew upgrade` of `uv`, `mise` or `zoxide` builds again from source, and `update-mac` runs `brew upgrade`, so an update can take a while when one of them has a new version.
- Tart and any app without an Intel build fail their Brewfile line; the script warns and carries on.

## Update

```sh
update-mac
```

This pulls the latest version of this repo, upgrades Homebrew packages (`brew upgrade`), reruns `setup.sh`, and restarts the shell. The long form is `cd ~/mac-setup && git pull && brew upgrade && zsh setup.sh`.

The repo doesn't have to be in `~/mac-setup`: if you cloned it somewhere else and ran `setup.sh` from there, `update-mac` uses that folder (it follows the link to `aliases.zsh` that `setup.sh` made). If you move the repo later, run `setup.sh` from its new place once, to update the links.

After pushing a change, `raw.githubusercontent.com` can serve the old `setup.sh` for up to about 5 minutes, so the curl one-liner may lag behind. `update-mac` doesn't have that delay.

## What is in here

- `setup.sh`: the setup script. Its body is a `main` function called on the last line, so a partial download runs nothing when piped into zsh.
- `Brewfile`: command-line tools and apps. To see what a Mac has that's not in here: `brew bundle dump --file=- | diff - Brewfile`.
- `dotfiles/`:
  - `gitconfig`: shared Git settings, included from your `~/.gitconfig` (`include.path`)
  - `gitignore_global` → linked to `~/.gitignore_global`
  - `ghostty/config` → linked to `~/.config/ghostty/config`
  - `zsh/aliases.zsh` → linked to `~/.oh-my-zsh/custom/aliases.zsh` (Oh My Zsh loads it automatically). It contains:
    - `update-mac`: pull the latest setup, upgrade Homebrew packages and rerun the setup
    - `bwls [search]`: a readable list of Bitwarden items, name and username only. Unlock first: `export BW_SESSION="$(bw unlock --raw)"`
    - `ghb`: open the current repo on github.com (`gh browse`); `ghb 46` opens an issue or PR
    - the `ghostty` command on your PATH (e.g. `ghostty +list-themes`)
  - `claude/statusline-command.sh` → linked to `~/.claude/statusline-command.sh`: the Claude Code status line, styled like the robbyrussell prompt plus model and context used (`➜  mac-setup git:(main) │ Opus 5.5 │ ctx 42%`). The setup adds it to `~/.claude/settings.json` only if that file has no `statusLine` yet; by hand: `"statusLine": {"type": "command", "command": "bash ~/.claude/statusline-command.sh"}`
- `speed-tests/`: disk and build speed tests and results
  - `disk-speed.sh`: measure disk speed with fio, like Blackmagic Disk Speed Test but from the command line (it also works in a VM, without the App Store). `zsh ~/mac-setup/speed-tests/disk-speed.sh` tests the disk your home folder is on; add a path such as `/Volumes/Ext` to test another disk, or `--quick` to skip the large uncached read. Uses the same settings everywhere, so results from different Macs can be compared.
  - `results.csv`: every run, with model, VM and FileVault columns. `disk-speed.sh --save` adds a run
  - `summary.sh`: rebuilds the summary in `README.md` from `results.csv`
  - `build-speed.sh`: measure build speed by building pinned open-source projects (OpenSSL, FFmpeg, SDL with the Command Line Tools; NetNewsWire and Ghostty with Xcode) the same way on every Mac. `--project openssl` builds just one; `--save` adds the results to `build-results.csv`; `--submit` opens a GitHub issue with them, for review
  - `build-results.csv` and `build-summary.sh`: every build run, and the script that rebuilds the build summary in `README.md`
  - `vm-build-speed.sh`: run `build-speed.sh` in a throwaway Tart VM on this Mac, to compare with the Mac itself (security software doesn't see inside the VM)
  - `import-results.py`: checks results submitted in a "Build speed results" issue and adds them to `build-results.csv`; used by `.github/workflows/import-build-results.yml` when an issue gets the `approved` label
  - `README.md`: one best-case run per model, and how to test another Mac
- `CLAUDE.md`: notes for working on this repo with Claude Code

Secrets (tokens, keys) do not belong here. Keep them in a password or secrets manager.

## Changing things

- **Add a tool or app:** add a line to the `Brewfile`. For a third-party tap, add the `tap` line and a `brew trust --formula …` line in `setup.sh` (Homebrew only installs from trusted taps).
- **Add a language tool:** Python tools with `uv tool install`, Node tools in the `npm install -g` line, Rust tools with `cargo install`.
- **Add an alias or shell function:** `dotfiles/zsh/aliases.zsh`.
- Keep every step safe to rerun, and test on a clean VM (below) before relying on it.

## Testing

Test on a clean macOS virtual machine made with [Tart](https://tart.run) (Apple Silicon only):

```sh
brew install openai/tools/tart     # may first need: brew trust --formula openai/tools/tart openai/tools/softnet

# once: download a clean macOS 27 image (~30 GB) to use as a template
tart clone ghcr.io/cirruslabs/macos-golden-gate-vanilla:latest golden-gate-vanilla

# each test: a fresh copy with a bigger disk
VM=test1                           # the next unused number: test1, test2, … (see tart list)
tart clone golden-gate-vanilla $VM
tart set $VM --disk-size 100
tart run $VM --dir=HostDownloads:~/Downloads --dir=HostApplications:/Applications:ro   # no network in the VM? see the notes below
```

Then start `setup.sh` in the VM, by hand or from your Mac.

**By hand:** in the VM (login `admin` / `admin`), open Terminal and run:

```sh
sudo scutil --set ComputerName test1             # the VM's own name: copies all start with the same one,
sudo scutil --set LocalHostName test1            # and macOS complains when two are on the network
sudo diskutil apfs resizeContainer disk0s2 0     # use the bigger disk ("too small" error = already done)
sudo rm -f /etc/sudoers.d/admin-nopasswd         # make sudo ask for the password, as on a new Mac
curl -fsSL https://raw.githubusercontent.com/iroach/mac-setup/main/setup.sh | zsh
```

**From your Mac** (over SSH, so it also suits an agent such as Claude Code). `setup.sh` still runs in a Terminal window in the VM, so you can watch it and type there if needed. `expect` enters the VM's password (`admin`) whenever `Password:` appears; the prompts still show, as on a new Mac. A copy of its output goes to `~/setup.log` in the VM:

```sh
VM=test1                                         # the VM you started
IP=$(tart ip --wait 120 $VM)                     # if the VM runs bridged, add --resolver arp
vm() { ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR admin@$IP "$@"; }   # password: admin

vm "sudo scutil --set ComputerName $VM; sudo scutil --set LocalHostName $VM"   # avoids "name already in use"
vm <<'EOF'
sudo diskutil apfs resizeContainer disk0s2 0
sudo rm -f /etc/sudoers.d/admin-nopasswd
cat > ~/setup.exp <<'EXP'
spawn -noecho zsh -c "curl -fsSL https://raw.githubusercontent.com/iroach/mac-setup/main/setup.sh | zsh"
interact -nobuffer -o "Password:" { send "admin\r" }
exit [lindex [wait] 3]
EXP
print -r -- "script -q -t 0 ~/setup.log expect ~/setup.exp" > ~/setup.command
chmod +x ~/setup.command && open -F ~/setup.command
EOF

vm 'tail -f ~/setup.log'                         # follow it (Ctrl+C stops following, not the script)
vm 'pgrep -f setup.command'                      # no output: it has finished
```

`open` starts the `.command` file in Terminal without the "allow control of Terminal" prompt that scripting Terminal would trigger. `-F` stops Terminal from also reopening an old window saved in the image, left from when it was built (its last commands include `defaults write NSGlobalDomain AppleKeyboardUIMode -int 3`). To stop typing the password, add your SSH key once: `vm 'mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys' < ~/.ssh/id_ed25519.pub`.

Then check, in the Ghostty window it opens:

```sh
which update-mac bwls ghostty
python --version; ruby --version; node --version; cf --version; claude --version
git config --global --get-all include.path       # → ~/mac-setup/dotfiles/gitconfig
git -C ~/mac-setup status                        # → up to date with origin/main
```

Or from your Mac (ignore `can't change option: zle`; it comes from running an interactive shell without a terminal):

```sh
vm 'zsh -ilc "which update-mac bwls ghostty; python --version; ruby --version; node --version; cf --version; claude --version; git config --global --get-all include.path; git -C ~/mac-setup status -sb | head -1"'
```

Notes on the VM:

- In the vanilla image, `sudo` needs no password (`/etc/sudoers.d/admin-nopasswd`). The commands above remove that, so `setup.sh` asks for the password in the VM's Terminal, as on a new Mac. Started from your Mac, it's entered for you; by hand, type `admin`. Only do this in a VM with the image's default login, never with a real password.
- Like a new Mac, the image has no Xcode or Command Line Tools, so `setup.sh` installs the Command Line Tools and skips `swiftlint` (see above). If Software Update doesn't offer them within two minutes, a dialog asks to install them: click Install, and the script carries on by itself. The `macos-golden-gate-xcode` image has Xcode, but it's a 70 GB download and comes with Homebrew and other tools already installed, so it's no test of a clean Mac.
- No network in the VM (System Settings → Network shows a self-assigned `169.254.x.x` address, and `tart ip $VM` finds none) means Tart's built-in network isn't handing out addresses, which security software or VPN clients on the Mac can cause. Stop the VM (`tart stop $VM`) and run it bridged instead, so it joins your Mac's own network: add `--net-bridged=en0` to the `tart run` command above (if your Mac doesn't connect through `en0`, `route get default | grep interface` shows the one it uses). Then `tart ip --resolver arp $VM` finds its address.
- Copy and paste between your Mac and the VM doesn't work with the vanilla image (that needs the Tart guest agent), so type the commands, or start them from your Mac as above.
- Your Mac's Downloads and Applications folders are shared with the VM, at `/Volumes/My Shared Files/HostDownloads` and `/Volumes/My Shared Files/HostApplications` (named so they aren't mistaken for the VM's own folders). Downloads goes both ways: get an installer or other file into the VM (such as Xcode's `.xip`; copy it to the VM's own disk before opening it), or save a file there in the VM to get it onto your Mac, where it belongs to you. Being writable, it also lets anything running in the VM change or delete your downloads; add `:ro` to make it read-only. Applications is read-only (`:ro`) and is for App Store apps, since the App Store can't be signed into in a VM: small ones, such as Blackmagic Disk Speed Test, run straight from the shared folder. Apps that install helpers or extensions, or need a sign-in, may not. Shares are set when the VM starts: to change them, stop it and run it again.
- Shut the VM down from inside it (Apple menu → Shut Down) when its files matter: `tart stop` asks it to shut down but forces it off after 30 seconds, and in one test files written just before it were lost.
- `tart list` shows your VMs; `tart delete test1` removes one; `tart prune --entries=caches --older-than=0` removes downloaded images (it needs a limit such as `--older-than`).

## Open ideas

- **Bitwarden without retyping the master password:** [`rbw`](https://github.com/doy/rbw) (unofficial, unlocks once and auto-locks after a timeout), or a `bwu` function that keeps the `bw` session in the macOS Keychain.
- **Developer secrets:** Bitwarden Secrets Manager (`bws run -- <command>`) instead of tokens in shell files.
- **Faster Intel setup:** on Intel, install `uv`, `mise` and `zoxide` with their official installers (`https://astral.sh/uv/install.sh`, `https://mise.run`, zoxide's `install.sh`), which download prebuilt Intel versions in seconds. Skip the optional Rust and Haskell tools (`bitwarden-cli`, `pandoc`) with `unless Hardware::CPU.intel?` in the Brewfile. Nothing would need LLVM or Rust built then. This goes against "Homebrew for command-line tools", so it's Intel only, and those three tools would update with `uv self update` and `mise self-update` instead of `brew upgrade`.
