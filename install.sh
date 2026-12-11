#!/usr/bin/env bash
# Symlink all dotfiles into place. Idempotent — safe to re-run.
set -euo pipefail
cd "$(dirname "$0")"

# Output helpers. Colour only on a terminal, and honour NO_COLOR / TERM=dumb —
# same guard as clone-bare.sh, so a piped or logged run stays plain text.
if [ -t 1 ] && [ -z "${NO_COLOR-}" ] && [ "${TERM-}" != dumb ]; then
  BLUE='\033[0;34m' GREEN='\033[0;32m' YELLOW='\033[1;33m' NOFORMAT='\033[0m'
else
  BLUE='' GREEN='' YELLOW='' NOFORMAT=''
fi
step() { printf "${BLUE}==>${NOFORMAT} %s\n" "$1"; }
ok()   { printf "${GREEN}==>${NOFORMAT} %s\n" "$1"; }
warn() { printf "${YELLOW}  ! %s${NOFORMAT}\n" "$1" >&2; }

# macOS gets the full Brewfile, the Mac-only apps and the sandbox; Linux gets
# Brewfile.linux and the rest.
OS=$(uname -s)

# Linuxbrew's installer doesn't touch the current shell's PATH, so a first run
# straight after it would otherwise see no brew.
if ! command -v brew >/dev/null && [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
  eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
fi

# Install Homebrew packages from the Brewfile (skip with NO_BREW=1); this also
# installs stow itself. Idempotent.
#
# --no-upgrade: install what is missing, leave installed versions where they are.
# A formula has one version stream, so an upgrade here can be a major bump nobody
# asked for as a side effect of stowing dotfiles — node especially, which srt is
# installed under globally. Upgrade deliberately: `brew bundle --file=...`.
#
# Non-fatal: set -e made a single cask that fails to upgrade veto everything
# below it — the stow and the sandbox deploy, which are the part that matters.
#
# A quiet bundle is indistinguishable from a hung one: a big cask downloads for
# minutes without a line of output, and a cask's .pkg installer stops at a sudo
# password prompt that the surrounding output buries. So say up front what is
# missing, take the password once before any cask runs (kept warm for the length
# of the bundle), and run --verbose so every download and install step shows.
bundle() {
  local file=$1 missing keepalive=''
  # check prints its list on stderr, one "→ Cask x needs to be installed." each.
  missing=$(brew bundle check --no-upgrade --verbose --file="$file" 2>&1 \
    | sed -n 's/^→ \(.*\) needs to be .*/\1/p' || true)
  if [ -z "$missing" ]; then
    ok "$(basename "$file"): everything already installed"
    return 0
  fi
  step "$(basename "$file"): $(printf '%s\n' "$missing" | wc -l | tr -d ' ') to install"
  printf '%s\n' "$missing" | sed 's/^/    /'
  if [ "$OS" = Darwin ] && printf '%s\n' "$missing" | grep -q '^Cask '; then
    step "Some casks run installers that need sudo — asking for your password once, now"
    if sudo -v; then
      ( while sleep 50; do kill -0 $$ 2>/dev/null && sudo -n -v 2>/dev/null || exit; done ) &
      keepalive=$!
    fi
  fi
  local start=$SECONDS rc=0
  brew bundle --no-upgrade --verbose --file="$file" || rc=$?
  [ -n "$keepalive" ] && kill "$keepalive" 2>/dev/null
  [ "$rc" -eq 0 ] && ok "$(basename "$file") done in $((SECONDS - start))s"
  return "$rc"
}

if [ "$OS" != Darwin ] && [ -z "${NO_BREW:-}" ] && command -v brew >/dev/null; then
  step "Homebrew packages"
  bundle "$PWD/Brewfile.linux" \
    || warn "brew bundle failed — continuing with stow"
elif [ -z "${NO_BREW:-}" ] && command -v brew >/dev/null; then
  step "Homebrew packages"
  bundle "$PWD/Brewfile" \
    || warn "brew bundle failed — continuing with stow + deploy"
  # Packages from private repos are not in the public Brewfile; see README,
  # "Not tracked". Absent on a machine that does not need them.
  if [ -f "$PWD/Brewfile.local" ]; then
    bundle "$PWD/Brewfile.local" \
      || warn "local brew bundle failed — continuing with stow + deploy"
  fi
fi

if ! command -v stow >/dev/null; then
  warn "stow not found — install Homebrew (README, \"Install\"), then re-run"
  exit 1
fi

step "Dotfiles"

# Pull in the nvim submodule on a fresh clone.
git submodule update --init --recursive

# Stow packages: each mirrors $HOME. -t "$HOME"; the repo itself lives under
# ~/.config, outside the share (see README, "Where this repo lives").
# Existing real dirs (e.g. ~/.claude) are descended into; missing dirs (e.g.
# ~/.config/nvim) are folded into a single dir symlink.
# A fresh Linux home carries /etc/skel copies (.profile on Debian), which stow
# won't replace. Drop only byte-identical ones; an edited file still conflicts.
if [ "$OS" != Darwin ] && [ -d /etc/skel ]; then
  for f in zsh/.[!.]*; do
    f=${f#zsh/}
    [ -f "$HOME/$f" ] && [ ! -L "$HOME/$f" ] && cmp -s "$HOME/$f" "/etc/skel/$f" \
      && rm "$HOME/$f"
  done
fi

# Pre-create ~/.ssh: a missing one is folded into a link into this repo, and
# ssh-keygen and known_hosts would then write into a public tree.
mkdir -p -m 700 "$HOME/.ssh"

# The Homebrew installer writes its own ~/.zprofile (just `brew shellenv`) on a
# fresh Mac, and stow refuses to replace a real file, so the whole stow aborts.
# Ours runs the same shellenv. Move it aside only when it holds nothing but
# that; a ~/.zprofile with anything else in it is the user's to merge.
zp="$HOME/.zprofile"
if [ -f "$zp" ] && [ ! -L "$zp" ] && ! grep -v -q -E '^[[:space:]]*$|brew shellenv' "$zp"; then
  mv "$zp" "$zp.pre-dotfiles"
  ok "moved Homebrew's ~/.zprofile to ~/.zprofile.pre-dotfiles (ours does the same)"
fi

stow -t "$HOME" \
  zsh git ssh harlequin ghostty tmux worktrunk nvim

# Per-OS git credential helpers, included by ~/.gitconfig.
case "$OS" in
  Darwin) ln -sfn "$HOME/.config/git/os/darwin" "$HOME/.gitconfig.os" ;;
  *)      ln -sfn "$HOME/.config/git/os/linux"  "$HOME/.gitconfig.os" ;;
esac

# GitHub login. A fresh machine has no gh token, and git over HTTPS goes through
# gh (see git/.config/git/os/*), so log in here: browser flow, ssh as git's
# protocol — gh then offers to generate an ssh key and upload it. Interactive,
# so only on a terminal; a piped or CI run just says what to do.
if command -v gh >/dev/null && ! gh auth status -h github.com >/dev/null 2>&1; then
  if [ -t 0 ] && [ -t 1 ]; then
    step "GitHub login (opens the browser)"
    gh auth login -h github.com --git-protocol ssh --web \
      || warn "gh auth login failed — run it yourself: gh auth login"
  else
    warn "not logged in to GitHub — run: gh auth login --git-protocol ssh --web"
  fi
fi
# A passphrase-protected key: unlock it once into the keychain (UseKeychain in
# ssh/.ssh/config), so git and tmux scripts never stop at a passphrase prompt.
if [ "$OS" = Darwin ] && [ -t 0 ] && [ -f "$HOME/.ssh/id_ed25519" ] \
   && ! ssh-add -l 2>/dev/null | grep -q ED25519; then
  ssh-add --apple-use-keychain "$HOME/.ssh/id_ed25519" \
    || warn "ssh key not added to the agent — run: ssh-add --apple-use-keychain ~/.ssh/id_ed25519"
fi

# macOS-only apps.
if [ "$OS" = Darwin ]; then
  stow -t "$HOME" karabiner

  # Sol separately. It rewrites config.json by atomic replace, so the stow symlink
  # becomes a real file within seconds of launch — which is why a plain stow here
  # aborts on a conflict. mkdir first: without an existing dir stow folds the whole
  # of ~/.config/sol, and Sol keeps real state there (mmkv, state.json) that has no
  # business in the repo. --adopt takes the app's file back and restores the link.
  # skip-worktree then keeps Sol's history/frequencies churn out of git status —
  # the committed copy is a settings seed for a fresh machine, not a live mirror.
  # To capture a setting change deliberately:
  #   git update-index --no-skip-worktree sol/.config/sol/config.json
  #   git add -p && git update-index --skip-worktree sol/.config/sol/config.json
  mkdir -p "$HOME/.config/sol"
  stow --adopt -t "$HOME" sol
  git update-index --skip-worktree sol/.config/sol/config.json

  # Sol replaces Spotlight on ⌘Space (config.json: "globalShortcut": "command"),
  # but Spotlight holds that shortcut first, so free it: symbolic hotkey 64 is
  # "Show Spotlight search" (⌘Space), 65 "Show Finder search window" (⌥⌘Space).
  # The dicts keep the stock key bindings, only disabled, so re-enabling in
  # System Settings → Keyboard → Keyboard Shortcuts → Spotlight restores them.
  # activateSettings applies it without a logout. Then start Sol, which
  # registers ⌘Space itself (and launches at login from then on).
  for hk in "64 32 49 1048576" "65 32 49 1572864"; do
    read -r id ch key mods <<<"$hk"
    defaults write com.apple.symbolichotkeys AppleSymbolicHotKeys -dict-add "$id" \
      "<dict><key>enabled</key><false/><key>value</key><dict><key>parameters</key><array><integer>$ch</integer><integer>$key</integer><integer>$mods</integer></array><key>type</key><string>standard</string></dict></dict>"
  done
  /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u \
    2>/dev/null || warn "Spotlight's ⌘Space is off from the next login"
  if [ -d /Applications/Sol.app ]; then
    open -g -a Sol
    ok "⌘Space → Sol (Spotlight's shortcut disabled)"
  fi

  # Brave as the default browser. macOS always asks to confirm the change in a
  # dialog ("Use Brave"), so only ask when it isn't already the default —
  # defaultbrowser marks the current one with a leading "*".
  if command -v defaultbrowser >/dev/null && [ -d "/Applications/Brave Browser.app" ] \
     && ! defaultbrowser | grep -q '^\* browser$'; then
    defaultbrowser browser >/dev/null
    step "Default browser: click \"Use Brave\" in the macOS dialog"
  fi
fi

# Agent configs live under agents/ so multiple agents (claude, opencode, ...)
# can be sibling packages. Stow with agents/ as the stow dir, so e.g.
# agents/claude/.claude-account1/ maps to ~/.claude-account1/.
# Pre-create the targets: stow folds a *missing* directory into one symlink, so
# on a fresh machine ~/.claude-account1 would become a link into this repo and
# Claude would write its sessions, history and credentials inside it.
mkdir -p "$HOME/.claude" "$HOME/.claude-account1" "$HOME/.claude-account2"
stow -d "$PWD/agents" -t "$HOME" claude

# Scripts are not a stow package — symlink the whole dir to ~/.scripts.
# Refuse a real dir rather than nesting the link inside it, same as the share
# links below: `ln -sfn` into an existing directory creates ~/.scripts/scripts.
if [ -d "$HOME/.scripts" ] && [ ! -L "$HOME/.scripts" ]; then
  warn "$HOME/.scripts is a real directory — move it aside, then re-run"
else
  ln -sfn "$PWD/scripts" "$HOME/.scripts"
fi

step "Shell"

# oh-my-zsh, powerlevel10k and nvm: cloned once, then left to their own
# updaters. Not oh-my-zsh's installer — it replaces ~/.zshrc and execs a shell.
# PROFILE=/dev/null keeps nvm's installer out of the rc files; .zshrc loads it.
# Non-fatal, like brew: a network hiccup shouldn't veto the agent and sandbox steps.
[ -d "$HOME/.oh-my-zsh" ] || \
  git clone --depth=1 https://github.com/ohmyzsh/ohmyzsh.git "$HOME/.oh-my-zsh" \
  || warn "oh-my-zsh clone failed"
P10K="$HOME/.oh-my-zsh/custom/themes/powerlevel10k"
[ -d "$P10K" ] || \
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$P10K" \
  || warn "powerlevel10k clone failed"
[ -d "$HOME/.nvm" ] || \
  curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/master/install.sh \
    | PROFILE=/dev/null bash \
  || warn "nvm install failed"
# Claude Code: a cask on the Mac; on Linux its own installer, into
# ~/.local/bin (on PATH via .zshrc). It updates itself from there.
if [ "$OS" != Darwin ] && ! command -v claude >/dev/null && [ ! -x "$HOME/.local/bin/claude" ]; then
  curl -fsSL https://claude.ai/install.sh | bash || warn "Claude Code install failed"
fi

step "Agent configs"

# Link shared agent commands + skills into each agent's config dirs.
# Not stow — targets live inside runtime dirs.
"$PWD/agents/install.sh"

# Commit identity. The tracked ~/.gitconfig defaults to the personal address, and
# ~/.gitconfig.local adds a rule per employer org, keyed off the repo's remote
# (README, "Not tracked"). It holds the org name, so it cannot live in this repo.
if [ ! -f "$HOME/.gitconfig.local" ]; then
  warn "no ~/.gitconfig.local — work repos will commit as the personal address (fine if this machine has none)"
else
  # An include pointing at a file that does not exist is a silent no-op in git:
  # the rules read as installed and route nothing. Worth one stat each.
  awk -F= '/^[[:space:]]*path[[:space:]]*=/ {gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}' \
    "$HOME/.gitconfig.local" | while IFS= read -r inc; do
    [ -f "${inc/#\~/$HOME}" ] || warn "~/.gitconfig.local includes $inc, which does not exist"
  done
fi

# --- sandbox ----------------------------------------------------------------
# sandvault + srt are macOS-only. On the Mac ~/git links into the share; here
# it is a plain dir, with the two roots the repo pickers and new-repo.sh use.
if [ "$OS" != Darwin ]; then
  mkdir -p "$HOME/git/personal" "$HOME/git/work"
  ok "dotfiles installed — restart your shell (or: exec zsh)"
  exit 0
fi

# One command for a new machine, and the same command afterwards: every step is
# guarded, so a re-run costs a couple of stats and changes nothing. Order is
# load-bearing — the share has to exist before the runtime is deployed into it,
# and the runtime before the sandbox home is wired to that copy.
step "Sandbox"

SHARE="/Users/Shared/sv-$USER"
SBHOME="/Users/sandvault-$USER"

# `sv build` creates the sandvault account and the share; it needs sudo, so say
# what is about to happen. Guarded on the share, not run every time.
if [ ! -d "$SHARE" ] && command -v sv >/dev/null; then
  warn "no $SHARE yet — running sv build (sudo; creates the sandvault-$USER account)"
  sv build
fi

# ~/git, ~/brain and ~/handoffs live in the share and are symlinked from $HOME on
# both sides. sandvault-sync.sh does the sandbox side (it needs `sv shell`); the
# host side is three symlinks. Without ~/git the workspace picker lists no repos
# and cannot say why — fzf repaints over anything written to stderr.
if [ -d "$SHARE" ]; then
  for d in git brain handoffs; do
    # A real dir here is someone's data, not ours to replace — and `ln -sfn`
    # would nest the link inside it rather than fail.
    if [ -d "$HOME/$d" ] && [ ! -L "$HOME/$d" ]; then
      warn "$HOME/$d is a real directory — move it into $SHARE, then re-run"
      continue
    fi
    mkdir -p "$SHARE/$d"
    ln -sfn "$SHARE/$d" "$HOME/$d"
  done
fi

# Screenshots save as files into the share, where a sandboxed agent can read
# them; prefix + i types the newest one's path into a pane.
if [ -d "$SHARE" ]; then
  mkdir -p "$SHARE/screenshots"
  defaults write com.apple.screencapture location "$SHARE/screenshots"
  defaults write com.apple.screencapture target file
  # The floating thumbnail holds the file back until it fades, so prefix + i
  # straight after a screenshot would pick the previous one.
  defaults write com.apple.screencapture show-thumbnail -bool false
fi

# Publish what the sandbox reads. Its own script so a skill or shared-script edit
# can be published without the brew + stow work above.
"$PWD/scripts/deploy-runtime.sh"

# Wire the sandbox home to that copy. Unconditional, not guarded on "does it
# look wired": the links are only half of it — a change to agents/install.sh or
# to DIRS also has to be re-applied inside the sandbox, and no cheap stat sees
# that. It costs ~2.4s of `sv shell` round-trips and is idempotent.
if [ -d "$SHARE" ]; then
  "$PWD/scripts/sandvault-sync.sh"
fi

# The things install.sh cannot do for you.
if [ -d "$SHARE" ]; then
  # Holds live PATs, so it is created by hand from inside sv shell (README,
  # "Not tracked").
  [ -f "$SHARE/user/.zshenv" ] || \
    warn "no $SHARE/user/.zshenv — gh is unauthenticated in the sandbox"
  # ~/brain is its own repo. The link above only makes the directory, so without
  # the clone the journal still works and is versioned by nothing.
  [ -d "$SHARE/brain/.git" ] || \
    warn "$SHARE/brain is not a checkout — clone your brain repo into it"
fi

ok "dotfiles installed — restart your shell (or: exec zsh)"
