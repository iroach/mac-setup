#!/bin/zsh
# setup.sh: set up a new Mac.
#
#   Homebrew  -> command-line tools and apps (Brewfile)
#   uv        -> Python
#   mise      -> Ruby (+ Rails) and Node
#   rustup    -> Rust
#   Oh My Zsh -> shell
#   Claude Code (native installer, updates itself)
#   dotfiles/ -> Git settings (included), gitignore, Ghostty config, zsh aliases,
#               Claude Code status line (linked)
#   Finally pins Ghostty to the Dock and opens it with the new shell loaded.
#
# Safe to run again, also on a Mac that's already set up: each step skips what is
# already done, and installed Homebrew packages are not upgraded. See README.md.
#
# On a new Mac (needs nothing but the built-in curl):
#   curl -fsSL https://raw.githubusercontent.com/iroach/mac-setup/main/setup.sh | zsh
# From an existing copy:
#   zsh ~/mac-setup/setup.sh
#
# Everything runs inside main(), which is only called on the last line. So when the
# script is piped into zsh, nothing runs until the whole file has downloaded.

set -euo pipefail

SCRIPT_DIR="${0:A:h}"   # where this file is (meaningless when piped; checked below)
SCRIPT_NAME="${0:t}"    # "setup.sh" when run as a file, "zsh" when piped (captured here: inside main, $0 is "main")
REPO="iroach/mac-setup"
PYTHON_VERSION="3.14"
RUBY_VERSION="4.0"
NODE_VERSION="lts"

step() { print -P "\n%F{blue}==>%f %B$1%b"; }
have() { command -v "$1" >/dev/null 2>&1; }

# Add a line to a file once.
add_line() {
  local line="$1" file="$2"
  touch "$file"
  grep -qxF "$line" "$file" || print -r -- "$line" >> "$file"
}

# Download an installer script to a file, retrying if the server has a brief problem, and
# stop if it can't be downloaded. (With `sh -c "$(curl …)"` a failed download runs an empty
# script, which counts as success.)
fetch_installer() {
  local url="$1" file="$2"
  if ! curl -fsSL --retry 4 --retry-all-errors "$url" -o "$file"; then
    print -P "%F{red}Couldn't download $url. Check your network, then run setup.sh again; it carries on where it stopped.%f"
    return 1
  fi
}

main() {

# Find the rest of the repo (Brewfile, dotfiles). If this script was run straight
# from the web, download the repo into ~/mac-setup with curl (git isn't installed yet).
# When piped, SCRIPT_DIR is just the current directory, so don't trust it even if it
# happens to hold a Brewfile (e.g. your own ~/Brewfile when run from your home folder).
SETUP_DIR="$SCRIPT_DIR"
if [[ "$SCRIPT_NAME" != setup.sh || ! -f "$SETUP_DIR/Brewfile" ]]; then
  # Run from the web: use ~/mac-setup, and make sure it matches the latest version on GitHub.
  SETUP_DIR="$HOME/mac-setup"
  if [[ -d "$SETUP_DIR/.git" ]]; then
    step "Updating $SETUP_DIR"
    git -C "$SETUP_DIR" pull --ff-only \
      || print -P "  %F{yellow}Couldn't update $SETUP_DIR (local changes?). Using it as it is.%f"
  else
    step "Downloading $REPO to $SETUP_DIR"
    mkdir -p "$SETUP_DIR"
    curl -fsSL "https://github.com/$REPO/archive/refs/heads/main.tar.gz" | tar -xz --strip-components=1 -C "$SETUP_DIR"
  fi
fi

# Ask for the password once and keep sudo alive until the script ends.
step "Checking administrator access"
if ! sudo -n true 2>/dev/null; then   # skip the prompt if sudo already works without a password
  sudo -v
  while true; do sudo -n true; sleep 50; kill -0 "$$" || exit; done 2>/dev/null &
fi

# --- 1. Xcode Command Line Tools (which include git) and Homebrew ---
step "Homebrew"
# Homebrew lives in /opt/homebrew on Apple Silicon and /usr/local on Intel.
# (sysctl, not uname -m: under Rosetta, uname -m says x86_64 on Apple Silicon too.)
if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]]; then
  BREW=/opt/homebrew/bin/brew
else
  BREW=/usr/local/bin/brew
fi

# The Command Line Tools first, so Homebrew finds them (same check as Homebrew's installer).
# Like Homebrew, ask Software Update for them. If it doesn't offer them, which happens,
# Homebrew opens Apple's dialog and waits for a key press; instead, open the dialog
# here and carry on by itself once they're installed.
CLT_GIT=/Library/Developer/CommandLineTools/usr/bin/git
if [[ ! -e $CLT_GIT ]]; then
  print "  Installing the Xcode Command Line Tools"
  clt_placeholder=/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress
  sudo touch $clt_placeholder   # makes Software Update list the Command Line Tools
  # A new Mac often doesn't list them at first, so keep asking for up to two minutes.
  clt_deadline=$(( SECONDS + 120 ))
  while true; do
    clt_label=$(softwareupdate -l 2>/dev/null | grep -B 1 -E 'Command Line Tools' \
      | awk -F'*' '/^ *\*/ {print $2}' | sed -e 's/^ *Label: //' -e 's/^ *//' | sort -V | tail -n1) || clt_label=""
    [[ -z $clt_label ]] && (( SECONDS < clt_deadline )) || break
    print "  Software Update doesn't list them yet; asking again in 10 seconds"
    sleep 10
  done
  if [[ -n $clt_label ]]; then
    sudo softwareupdate -i "$clt_label" || true
  fi
  sudo rm -f $clt_placeholder
  if [[ ! -e $CLT_GIT ]]; then
    xcode-select --install 2>/dev/null || true
    print -P "  %F{yellow}A dialog asks to install the Command Line Tools: click Install. This continues by itself when they're installed (Ctrl+C to stop).%f"
    # The receipt is written when the install has finished, not when the first files land.
    until [[ -e $CLT_GIT ]] && pkgutil --pkg-info com.apple.pkg.CLTools_Executables >/dev/null 2>&1; do sleep 5; done
  fi
  sudo xcode-select --switch /Library/Developer/CommandLineTools
fi

if [[ ! -x "$BREW" ]]; then
  installer=$(mktemp)
  fetch_installer https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh "$installer"
  NONINTERACTIVE=1 /bin/bash "$installer"
  rm -f "$installer"
fi
eval "$("$BREW" shellenv)"
add_line "eval \"\$($BREW shellenv)\"" ~/.zprofile

# --- 2. Tools and apps from the Brewfile ---
step "Brewfile"
# Homebrew only installs from third-party taps you have marked as trusted.
brew tap openai/tools
brew trust --formula openai/tools/tart openai/tools/softnet
# These casks' installers run with sudo, and Homebrew clears sudo's cached password
# before its first sudo command (sudo --reset-timestamp), so they ask for the password
# again. Install them first, in one brew command so that's one prompt, and now rather
# than well into the Brewfile. Their Brewfile lines then find them installed.
sudo_casks=()
for cask in git-credential-manager cloudflare-warp tailscale-app; do
  brew list --cask $cask >/dev/null 2>&1 || sudo_casks+=($cask)
done
if (( ${#sudo_casks} )); then
  brew install --cask $sudo_casks \
    || print -P "  %F{yellow}Couldn't install all of: $sudo_casks; brew bundle tries again.%f"
fi
# --no-upgrade: install what's missing, but leave already-installed packages at their versions.
# --verbose: without it, brew bundle prints an "Installing …" line for every missing item up
# front, then installs them all silently, so the Brewfile's last item looks stuck for minutes
# (much longer on Intel, where more is built from source). This shows each item as it goes.
# Not fatal: on a Mac that's already set up, an app installed outside Homebrew
# (e.g. Ghostty downloaded from its website) makes its cask fail. Everything else still installs.
if ! brew bundle --no-upgrade --verbose --file="$SETUP_DIR/Brewfile"; then
  print -P "  %F{yellow}Some Brewfile items didn't install (see above). Often an app already in /Applications; continuing.%f"
fi

# --- 3. Oh My Zsh (before editing ~/.zshrc, since its installer replaces that file) ---
step "Oh My Zsh"
if [[ ! -d ~/.oh-my-zsh ]]; then
  installer=$(mktemp)
  fetch_installer https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh "$installer"
  RUNZSH=no CHSH=no sh "$installer" --unattended
  rm -f "$installer"
fi

# Oh My Zsh plugins: add ours to the plugins=(...) list, keeping any already there.
# The list may span several lines; it is rewritten on one line.
perl -0pi -e 's{^plugins=\(([^)]*)\)}{
  my @have = split " ", $1; my %seen = map { $_ => 1 } @have;
  "plugins=(" . join(" ", @have, grep { !$seen{$_} } qw(git gh aws rails aliases alias-finder)) . ")"
}me' ~/.zshrc

# Shell setup for the tools below, kept in one marked block.
if ! grep -q '# >>> mac-setup >>>' ~/.zshrc 2>/dev/null; then
  cat >> ~/.zshrc <<'EOF'

# >>> mac-setup >>>
export PATH="$HOME/.local/bin:$PATH"          # uv tools, uv's python, Claude Code
eval "$(mise activate zsh)"                    # Ruby, Node
eval "$(zoxide init zsh)"
source <(fzf --zsh)
# <<< mac-setup <<<
EOF
fi
# No duplicate PATH entries (otherwise each nested shell adds ~/.local/bin again).
# Both names: `typeset -U path` alone doesn't dedupe `export PATH=...` assignments.
# Added separately so ~/.zshrc files that already have the block get it too; this
# also replaces the `typeset -U path` line written by an earlier version.
if ! grep -q '^typeset -U PATH path' ~/.zshrc; then
  perl -ni -e 'print unless /^typeset -U path\b/;
    print "typeset -U PATH path                           # no duplicate PATH entries\n" if $_ eq "# >>> mac-setup >>>\n"' ~/.zshrc
fi
export PATH="$HOME/.local/bin:$PATH"

# --- 4. Python with uv ---
step "Python $PYTHON_VERSION (uv)"
uv python install "$PYTHON_VERSION" --default   # adds `python` and `python3` to ~/.local/bin

# --- 5. Rust with rustup ---
step "Rust (rustup)"
if [[ ! -x ~/.cargo/bin/rustup ]]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --no-modify-path
fi
add_line '. "$HOME/.cargo/env"' ~/.zprofile
source ~/.cargo/env
rustup update stable

# --- 6. Ruby, Rails and Node with mise ---
step "Ruby $RUBY_VERSION, Node $NODE_VERSION (mise)"
# Point Ruby's build at Homebrew's libraries.
export RUBY_CONFIGURE_OPTS="--with-openssl-dir=$(brew --prefix openssl@3) --with-libyaml-dir=$(brew --prefix libyaml) --with-gmp-dir=$(brew --prefix gmp) --enable-yjit"
# Also honour projects' .ruby-version, .nvmrc and .node-version files (mise ignores them by default).
mise settings set idiomatic_version_file_enable_tools ruby,node
mise use -g "ruby@$RUBY_VERSION" "node@$NODE_VERSION"
# --conservative: skip if Rails is already installed (plain `gem install` reinstalls it every run).
mise exec -- gem install rails --no-document --conservative
# Cloudflare: cf = Cloudflare API (beta), wrangler = Workers/Pages development
mise exec -- npm install -g yarn cf wrangler
mise reshim
# Tab completion for cf. Written to Oh My Zsh's completions folder (already on fpath,
# like gh's) rather than generated in ~/.zshrc, so new shells don't run cf at startup.
# Rewritten on every run, so it stays in step with cf updates.
mkdir -p ~/.oh-my-zsh/cache/completions
mise exec -- cf complete zsh >| ~/.oh-my-zsh/cache/completions/_cf \
  || { rm -f ~/.oh-my-zsh/cache/completions/_cf
       print -P "  %F{yellow}Couldn't write cf completions; continuing.%f"; }

# --- 7. Claude Code ---
step "Claude Code"
if ! have claude; then
  curl -fsSL https://claude.ai/install.sh | bash
fi

# --- 8. Dotfiles ---
step "Dotfiles"

# Git: ~/.gitconfig stays your own file (name, email, credentials; tools like gh and
# Git Credential Manager write to it). It just includes the shared settings from this repo.
GIT_SHARED="$SETUP_DIR/dotfiles/gitconfig"
if [[ -L ~/.gitconfig ]]; then   # undo the symlink made by earlier versions of this script
  rm ~/.gitconfig
  [[ -f ~/.gitconfig.backup ]] && mv ~/.gitconfig.backup ~/.gitconfig
fi
if [[ ! -f "$GIT_SHARED" ]]; then   # Git silently ignores an include that doesn't exist
  print -P "  %F{yellow}Skipping the Git include: $GIT_SHARED is missing%f"
else
  if ! git config --global --get-all include.path 2>/dev/null | grep -qxF "$GIT_SHARED"; then
    git config --global --add include.path "$GIT_SHARED"
  fi
  print "  ~/.gitconfig includes $GIT_SHARED"
fi
if [[ -z "$(git config --global user.email 2>/dev/null)" ]]; then
  print -P "  %F{yellow}Set your Git name and email:%f"
  print '    git config --global user.name  "Your Name"'
  print '    git config --global user.email "you@example.com"'
fi

# Other dotfiles are linked (an existing file is kept as <name>.backup).
link() {
  local src="$SETUP_DIR/dotfiles/$1" dest="$2"
  if [[ ! -e "$src" ]]; then
    print -P "  %F{yellow}Skipping $dest: $src is missing%f"
    return 0
  fi
  mkdir -p "${dest:h}"
  [[ -e "$dest" && ! -L "$dest" ]] && mv "$dest" "$dest.backup"
  ln -sfn "$src" "$dest"
  print "  $dest -> $src"
}
link gitignore_global ~/.gitignore_global
link ghostty/config   ~/.config/ghostty/config
link zsh/aliases.zsh  ~/.oh-my-zsh/custom/aliases.zsh
link claude/statusline-command.sh ~/.claude/statusline-command.sh

# Claude Code status line: ~/.claude/settings.json stays your own file (Claude Code
# writes to it), so just add a statusLine entry, and only if it has none yet.
CLAUDE_SETTINGS=~/.claude/settings.json
mkdir -p ~/.claude
[[ -s "$CLAUDE_SETTINGS" ]] || print '{}' > "$CLAUDE_SETTINGS"
if ! jq -e 'has("statusLine")' "$CLAUDE_SETTINGS" >/dev/null 2>&1; then
  if jq '. + {statusLine: {type: "command", command: "bash ~/.claude/statusline-command.sh"}}' \
       "$CLAUDE_SETTINGS" > "$CLAUDE_SETTINGS.tmp" 2>/dev/null; then
    mv "$CLAUDE_SETTINGS.tmp" "$CLAUDE_SETTINGS"
    print "  $CLAUDE_SETTINGS: added the status line"
  else
    rm -f "$CLAUDE_SETTINGS.tmp"
    print -P "  %F{yellow}Couldn't read $CLAUDE_SETTINGS as JSON; add the status line by hand (see README).%f"
  fi
fi

# --- 9. Make ~/mac-setup a Git repo (if it was downloaded with curl) so `git pull` works ---
# Only ever ~/mac-setup: never turn some other folder (like your home folder) into this repo.
if [[ "$SETUP_DIR" == "$HOME/mac-setup" && ! -d "$SETUP_DIR/.git" ]]; then
  step "Connecting $SETUP_DIR to GitHub"
  git -C "$SETUP_DIR" init -q -b main
  git -C "$SETUP_DIR" remote add origin "https://github.com/$REPO.git"
  git -C "$SETUP_DIR" fetch -q origin main
  git -C "$SETUP_DIR" reset -q origin/main   # keeps the files, just records them as the repo's
  git -C "$SETUP_DIR" branch -q --set-upstream-to=origin/main main
fi

# --- Summary ---
step "Installed versions"
eval "$(mise activate zsh --shims)"
for cmd in brew git uv python ruby rails node yarn cf wrangler cloudflared aws rustc cargo claude; do
  printf "  %-11s %s\n" "$cmd" "$($cmd --version 2>&1 | head -1)"
done

print -P "\n%F{green}Done.%f"

# --- Save screenshots and screen recordings to Downloads (skipped if you've already chosen a folder) ---
# macOS 27 has a key for each; older versions use location for both.
if [[ "$(sw_vers -productVersion)" == (<27->)(|.*) ]]; then
  CAPTURE_KEYS=(location-screenshot location-screenrecording)
else
  CAPTURE_KEYS=(location)
fi
CAPTURE_CHANGED=
for key in $CAPTURE_KEYS; do
  if ! defaults read com.apple.screencapture "$key" >/dev/null 2>&1; then
    defaults write com.apple.screencapture "$key" -string "$HOME/Downloads"
    CAPTURE_CHANGED=1
  fi
done
if [[ -n "$CAPTURE_CHANGED" ]]; then
  killall SystemUIServer 2>/dev/null || true   # restart it so the setting is picked up
  print "Set screenshots and screen recordings to save to ~/Downloads (folders you'd already chosen are kept)."
fi

# --- Terminal: close the window when the shell exits cleanly (skipped if you've already chosen) ---
# Settings > Profiles > Shell > "When the shell exits", for the default profile only.
# shellExitAction: 0 = close, 1 = close if the shell exited cleanly, 2 = don't close.
TERMINAL_CHANGED=
TERMINAL_PROFILE=$(defaults read com.apple.Terminal "Default Window Settings" 2>/dev/null) || TERMINAL_PROFILE=""
if [[ -n "$TERMINAL_PROFILE" ]]; then
  profile_plist=$(mktemp)
  if defaults export com.apple.Terminal - 2>/dev/null \
       | plutil -extract "Window Settings.${TERMINAL_PROFILE//./\\.}" xml1 -o "$profile_plist" - >/dev/null 2>&1 \
     && ! plutil -extract shellExitAction raw -o - "$profile_plist" >/dev/null 2>&1 \
     && plutil -insert shellExitAction -integer 1 "$profile_plist" \
     && defaults write com.apple.Terminal "Window Settings" -dict-add "$TERMINAL_PROFILE" "$(<"$profile_plist")"; then
    print "Terminal windows will close when the shell exits cleanly."
    TERMINAL_CHANGED=1
  fi
  rm -f "$profile_plist"
fi

# --- Pin Ghostty to the Dock (skipped if it's already there) ---
if [[ -d /Applications/Ghostty.app ]] \
   && ! defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q 'file:///Applications/Ghostty.app/'; then
  defaults write com.apple.dock persistent-apps -array-add \
    '<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file:///Applications/Ghostty.app/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>'
  killall Dock   # restart the Dock so it shows up
  print "Added Ghostty to the Dock."
fi

# --- Last step: open Ghostty, which starts with the new shell setup loaded ---
if [[ -d /Applications/Ghostty.app ]] && open -a Ghostty 2>/dev/null; then
  print "Opened Ghostty with the new setup."
else
  print "Open a new terminal to load the new shell setup."
fi

# Terminal reads its settings only when it starts. Printed last so it isn't missed.
if [[ -n "$TERMINAL_CHANGED" ]] && pgrep -axq Terminal; then   # -a: count it even though this script runs in it
  print -P "\n%F{yellow}Quit Terminal (Cmd+Q) and reopen it to finish; closing its windows isn't enough.%f"
fi
}

# When piped (curl … | zsh), zsh's input is the download, so give main() the keyboard
# instead; otherwise a prompt inside the script would read lines of the script itself.
if { : </dev/tty } 2>/dev/null; then
  main "$@" </dev/tty
else
  main "$@"
fi
