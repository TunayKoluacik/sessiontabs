# sessiontabs

Run many Claude Code (and opencode, and agy) sessions from one macOS Terminal window: project tabs, session tabs, live shortcuts, and a dot
when a session needs you.

I run a lot of Claude Code sessions at once, across a lot of projects. I had a Terminal window for each one, and I kept
getting lost going back and forth. So I made one window with three rows at the bottom: projects, the sessions inside
them, and the shortcuts that work right now. A dot means a session is waiting for you; one key takes you there. I use a
Turkish Q keyboard, so every shortcut is a letter, a digit or an arrow.

```
 blog ●  shop  website ✓                                                    ●
 1 Fix login page  2 Write tests ●
 Ctrl-b then:  h help  a go to blocked  N/P project  n/p tab  s list  c new  X close  v/b split  m explain marks
```

`●` waiting for you · `✓` finished while you were elsewhere. Press `Ctrl-b`, then `m`, to show them as
"● needs you" and "✓ finished" instead.

## Which tools

| | Dots and ticks | Comes back after a restart |
|---|---|---|
| Claude Code | yes | yes, the same conversation |
| opencode | yes, with the plugin | yes, the same conversation |
| agy (Antigravity CLI) | yes, with its status line; tested with simulated data only | yes, the same conversation |
| anything else (codex, vim, `npm run dev`...) | no | yes, the command you had typed |

Nothing starts by itself: the command is typed in the tab and waits for Enter. For "anything else" it is your original
command, so whether an earlier conversation continues is up to that program.

## What it doesn't do

- It doesn't make sessions lighter. They use the same memory as before; you just have fewer windows.
- macOS, zsh and Apple Terminal only. Built and used on one Mac.
- Commands you run in the tabs for more than 2 seconds are saved in `~/.tmux-projects.tsv`, readable only by you. Start a
  command with a space to keep it out, for example if it contains a password.
- After a restart, projects and tabs come back with the resume command typed, and you press Enter in the ones you
  want. Splits come back as separate tabs. Scrollback, dots and launch flags don't come back.
- I tested the restart by killing tmux, not by cutting the power.
- In Claude Code the dot shows up a few seconds after the question, and stays until the command you approved finishes.
- Background sessions (`claude agents`) don't get dots.

## Use it

Install steps are in [INSTALL.md](INSTALL.md). They add a block to your `~/.zshrc` that opens new Terminal windows in tmux.

- `tp ~/path/to/project` opens a project, or jumps to it.
- Press `Ctrl-b`, let go, then `h` for every shortcut. You can also click the tabs.
- Claude Code uses `Ctrl-b` too. Inside tmux, press it twice.

Not affiliated with Anthropic, opencode or Google.
