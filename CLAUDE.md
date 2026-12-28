# Working on mac-setup

A public repo that sets up a Mac with one command: `curl -fsSL https://raw.githubusercontent.com/iroach/mac-setup/main/setup.sh | zsh`. See README.md for what it installs and how to test it.

## Decisions already made (don't revisit without asking)

- One tool per language: **uv** for Python, **mise** for Ruby and Node, **rustup** for Rust. Homebrew is for command-line tools and apps only, never language versions. Don't add Python to mise or Node/Ruby/Python to the Brewfile.
- mise reads `.ruby-version`, `.nvmrc` and `.node-version` because `setup.sh` sets `idiomatic_version_file_enable_tools`; `.tool-versions` is read by default.
- `~/.gitconfig` stays the user's own file; `dotfiles/gitconfig` is added with `include.path`, never symlinked over it (tools like `gh` and Git Credential Manager write to `~/.gitconfig`, and those writes must not land in this public repo).
- Other dotfiles are symlinked by the `link` function in `setup.sh`; an existing file is kept as `<name>.backup`.
- Personal aliases and functions go in `dotfiles/zsh/aliases.zsh`.
- Cloudflare: `cf` (Cloudflare's new CLI, beta) and `wrangler` come from npm; `cloudflared` from Homebrew.
- Claude Code uses Anthropic's native installer (it updates itself), not the Homebrew cask.

## Rules for setup.sh

- It's zsh (`print -P`, `${0:A:h}`), not bash or sh.
- Every step must be safe to rerun, and safe on a Mac that's already set up by hand: check before installing, `brew bundle --no-upgrade`, don't replace user files without a `.backup`.
- The body stays inside `main()`, called on the last line with `</dev/tty`, so `curl … | zsh` never runs a partial download and prompts read the keyboard.
- Git isn't available until step 1 has installed the Command Line Tools, so nothing before it may use git.
- Third-party Homebrew taps need `brew trust --formula …` before `brew bundle`.

## Before pushing

- Check: `zsh -n setup.sh` and `zsh -n dotfiles/zsh/aliases.zsh`.
- Test real changes on a clean Tart VM (README → Testing). Don't run `setup.sh` on the user's own Mac to test it.

## Testing in a Tart VM (as an agent)

Follow README → Testing, "From your Mac". The user wants to watch: start `setup.sh` in the VM's Terminal window with `open -F ~/setup.command`, never hidden in an SSH session, and follow `~/setup.log` over SSH.

- Name each VM with the next unused number (`test1`, `test2`, …; see `tart list`) rather than replacing an old one, and set the same computer name inside it (README) as soon as SSH works, before starting another copy: the copies share one name, and macOS shows a dialog when two are on the network.
- Start `tart run` in the background with its window (no `--no-graphics`) and the README's options (`--dir=HostDownloads:…` and `--dir=HostApplications:…:ro`; every time a VM starts, since Tart doesn't save shares). If `tart ip` finds no address, the Mac's security software is likely blocking Tart's NAT network: stop the VM, run it with `--net-bridged=en0`, and use `tart ip --resolver arp <name>`.
- Without a terminal to type the VM password (`admin`), give it to `ssh` through a small script: `SSH_ASKPASS=<script that prints admin> SSH_ASKPASS_REQUIRE=force ssh -o PubkeyAuthentication=no …`. Keep that script in a scratch folder, not the repo.
- The password prompts in the VM's Terminal are answered by `expect` (README → Testing), so don't ask the user to type `admin`. This is only for the preconfigured VM's `admin` / `admin` login; never handle a real password this way. Don't bring back passwordless sudo: the prompts should still appear, as on a new Mac (`grep -c Password: ~/setup.log` counts them).
- If the Command Line Tools dialog appears, tell the user to click Install, and wait for them rather than working around it.
- Wait for the end by checking `pgrep -f setup.command` in the VM about once a minute, then run the README checks and report any `brew bundle` failure (none is expected; `swiftlint` is skipped without Xcode).
- Afterwards, stop and delete only VMs you created (`tart stop <name>; tart delete <name>`), and only when the user is done looking. Keep the `golden-gate-vanilla` template.
- This repo is **public**: no tokens, keys, email addresses or other personal details in files or commit messages. Scan before committing: `grep -rnIE 'ghp_|github_pat_|sk-|AKIA|token=|password=' . --exclude-dir=.git`.
- Commit with the GitHub noreply address for the `iroach` account, not a personal email.
- The repo belongs to the `iroach` GitHub account. If `gh` is logged in to several accounts, push with that one: `GH_TOKEN=$(gh auth token -u iroach) git push` or `gh auth switch -u iroach`.
