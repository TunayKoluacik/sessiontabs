# Install

Needs macOS with zsh, Apple Terminal, `jq` at `/usr/bin/jq`, and tmux (`brew install tmux`). Built and tested on one
Intel Mac with tmux 3.8 and Claude Code 2.1.354 (December 2026); other versions are untested.

Run these from the folder you cloned. They stop if you already have a `~/.tmux.conf`, and back up the two files they change.

```sh
[ ! -e ~/.tmux.conf ] || { echo "You already have ~/.tmux.conf: merge tmux.conf into it by hand"; false; } &&
cp tmux.conf ~/.tmux.conf &&
mkdir -p ~/.claude/hooks &&
cp tmux-state.sh ~/.claude/hooks/ && chmod +x ~/.claude/hooks/tmux-state.sh &&
{ [ -e ~/.claude/settings.json ] || echo '{}' > ~/.claude/settings.json; } &&
cp ~/.claude/settings.json ~/.claude/settings.json.before-tmux &&
jq -s '.[1].hooks as $n | .[0] | .hooks = (reduce ($n | keys_unsorted[]) as $k (.hooks // {}; .[$k] = ((.[$k] // []) + $n[$k])))' \
  ~/.claude/settings.json.before-tmux hooks.json > ~/.claude/settings.json &&
touch ~/.zshrc && cp ~/.zshrc ~/.zshrc.before-tmux &&
cat tp.zsh >> ~/.zshrc && echo "Installed. Open a new Terminal window."
```

From then on, a new Terminal window opens straight into tmux. To turn that off, delete the last block of `tp.zsh` from
your `~/.zshrc` and start it yourself with `tp`.

# opencode (optional)

```sh
mkdir -p ~/.config/opencode/plugins && cp opencode-sessiontabs.js ~/.config/opencode/plugins/sessiontabs.js
```

Restart opencode afterwards. Tested with opencode 1.18.34.

# agy, the Antigravity CLI (optional)

Finish agy's first-run screens, then add this to `~/.gemini/antigravity-cli/settings.json`. If you already have a custom
status line, this replaces it.

```json
"statusLine": { "type": "command", "command": "~/.claude/hooks/tmux-state.sh agy", "enabled": true, "stack_with_default": true }
```

Written from agy's documentation and tested with simulated data, not a live session.

# Uninstall

```sh
mv ~/.claude/settings.json.before-tmux ~/.claude/settings.json
mv ~/.zshrc.before-tmux ~/.zshrc
rm -f ~/.tmux.conf ~/.claude/hooks/tmux-state.sh ~/.config/opencode/plugins/sessiontabs.js ~/.tmux-words
```

This puts both files back as they were at install, so any change you made to them since is lost.
