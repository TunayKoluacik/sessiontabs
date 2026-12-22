#!/bin/sh
# usage: tmux-state.sh waiting|done|clear|tool|end   Claude Code hooks call it with the hook JSON on stdin
#        tmux-state.sh waiting|done|clear opencode    the opencode plugin calls it, with {"session_id": ...} on stdin
#        tmux-state.sh agy                            agy's status line calls it, with the status line JSON on stdin
#        tmux-state.sh snapshot                       tmux and `tp` call it when tabs open or close
# Always exits 0, so it can never block Claude.
# 1. marks this Claude session's tmux pane   2. rewrites the snapshot that `tp` rebuilds the tabs from after a restart

# The snapshot has one line per pane: project, project folder, claude session id, title, tab folder.
# The tab folder is last because it is the one field that can contain a tab character (a shell can cd anywhere).
# ponytail: a split comes back as its own tab; save layouts if splits become the norm.
# - Only the server `tp` has finished restoring lists anything (@tp_ready): a server that is mid-restore, and any
#   other tmux server that happens to read ~/.tmux.conf, produce no output and so never replace the snapshot.
# - List and rename happen under one lock, so two writers cannot save an older list over a newer one.
# - Temp file + rename: a power cut mid-write cannot leave a partial snapshot.
# - An unchanged list is not rewritten, so $f.prev (the snapshot before the last change) stays genuinely older;
#   `tp` falls back to it if a hard power cut leaves the newest file empty. Nothing is forced to disk.
f=${TP_STATE:-$HOME/.tmux-projects.tsv}
snapshot() {
  # @claude_dir is the real folder of a tab that had to be parked in ~ ; it counts only while the tab is still there
  /usr/bin/lockf -k -s -t 4 "$f.wlock" /bin/sh -c '
    f=$1; umask 077                              # it can hold commands you typed, so only you may read it
    tmux list-panes -a -f "#{@tp_ready}" -F "#{session_name}	#{@dir}	#{?@claude_sid,#{@claude_sid},#{?@cmd,cmd:#{@cmd},}}	#{@claude_title}	#{?#{&&:#{@claude_dir},#{==:#{pane_current_path},$HOME}},#{@claude_dir},#{pane_current_path}}" > "$f.$$" \
      && [ -s "$f.$$" ] && ! cmp -s "$f.$$" "$f" && { ln -f "$f" "$f.prev"; mv -f "$f.$$" "$f"; }
    rm -f "$f.$$"' sh "$f" 2>/dev/null
}
if [ "$1" = snapshot ]; then snapshot; exit 0; fi

# agy reruns its status line on every change of state, so only a change of kind is passed on: asking for approval is
# "waiting", going idle after work is "done", anything else clears. Prints nothing: agy keeps its own status line.
if [ "$1" = agy ]; then
  [ -n "$TMUX_PANE" ] || exit 0
  in=$(/usr/bin/jq -r '[(if .tool_confirmation_pending then "ask" elif .agent_state == "idle" then "idle"
    elif (.agent_state | IN("initializing", "authenticating")) then "start" else "busy" end), .conversation_id // ""] | @tsv' 2>/dev/null)
  was=$(tmux display -p -t "$TMUX_PANE" '#{@agy}' 2>/dev/null)
  [ -n "$in" ] && [ "$in" != "$was" ] || exit 0
  tmux set -p -t "$TMUX_PANE" @agy "$in" 2>/dev/null
  case $in in ask*) new=waiting ;; idle*) case $was in busy*|ask*) new=done ;; *) new=clear ;; esac ;; *) new=clear ;; esac
  printf '{"session_id":"%s"}' "${in#*	}" | "$0" "$new" agy
  exit 0
fi

# Only the interactive session that owns the pane counts. Background sessions inherit TMUX_PANE from whoever started
# the daemon, and nested `claude -p` runs inherit it from their parent (their entrypoint is sdk-cli, not cli).
# Another tool ($2) counts unless Claude Code started it: then the pane belongs to that Claude session.
tool=$2
if [ -n "$tool" ]; then [ -n "$TMUX_PANE" ] && [ -z "$CLAUDECODE" ] || exit 0
else [ -n "$TMUX_PANE" ] && [ "$CLAUDE_CODE_SESSION_KIND" != bg ] && [ "${CLAUDE_CODE_ENTRYPOINT:-cli}" = cli ] || exit 0
fi

# "tool" runs after every tool call, so it does the least possible: drop a stale mark, nothing else.
# Only a tool call of the main session clears a mark; a subagent's (its JSON carries agent_id) is ignored.
# Measured on Claude Code 2.1.354 (2026-12; verify in your version): the Notification for a permission prompt never
# says which subagent raised it, so a mark cannot know its owner, and letting subagent activity clear marks could
# hide a prompt that is still waiting. A new prompt, an interrupt or a session start also clear a mark.
# Known limits, because Claude Code reports no "permission granted" event:
#   - the mark stays until the approved command finishes; for a subagent's prompt, until the main session's next
#     tool call or the end of its turn
#   - a main-session tool finishing while another prompt is still open clears the mark early
# This path may exit without reading stdin; draining it would add a process to every tool call.
if [ "$1" = tool ]; then
  [ -n "$(tmux display -p -t "$TMUX_PANE" '#{@claude}' 2>/dev/null)" ] || exit 0
  /usr/bin/jq -e '.agent_id' >/dev/null 2>&1 && exit 0
  tmux set -pu -t "$TMUX_PANE" @claude 2>/dev/null
  exit 0
fi
{
  in=$(/usr/bin/jq -r '[(.session_id | strings) // "", .reason // ""] | @tsv')
  sid=${in%%	*}; reason=${in#*	}
  case $sid in *[!0-9A-Za-z_-]*) sid= ;; esac
  [ -z "$tool" ] || [ -z "$sid" ] || sid=$tool:$sid            # which tool to resume it with; no prefix means Claude

  U=$(printf '\037')
  IFS=$U read -r seen osid host otitle title <<QUERY
$(tmux display -p -t "$TMUX_PANE" "#{&&:#{pane_active},#{&&:#{window_active},#{&&:#{session_attached},#{m:*focused*,#{client_flags}}}}}$U#{@claude_sid}$U#{host}$U#{@claude_title}$U#{pane_title}")
QUERY
  [ -n "$host" ] || exit 0                                    # the pane is gone
  title=$(printf %s "$title" | sed 's/^[^[:alnum:]]* //; s/^OC | //; s/	/ /g; s/;*$//')   # drop Claude's spinner glyph and tabs; a trailing ; would split the tmux command
  # no real title yet: keep the last one, but only for the same session (a new session must not inherit the old name)
  case $title in "$host"|"Claude Code"|OpenCode|"") if [ "$sid" = "$osid" ]; then title=$otitle; else title=; fi ;; esac

  new=$1 drop=
  [ "$new" = "done" ] && [ "$seen" = 1 ] && new=clear          # finishing in the pane you are looking at needs no mark
  if [ "$new" = end ]; then
    [ -z "$osid" ] || [ "$sid" = "$osid" ] || exit 0           # some other session ended, not the one in this pane
    # only a deliberate exit forgets the session; a shutdown ("other"), /clear and /resume must stay restorable
    case $reason in prompt_input_exit|logout) drop=1 ;; esac
    new=clear sid=$osid
  fi

  if [ "$new" = clear ]; then set -- set -pu -t "$TMUX_PANE" @claude; else set -- set -p -t "$TMUX_PANE" @claude "$new"; fi
  if [ -n "$drop" ]; then
    set -- "$@" \; set -pu -t "$TMUX_PANE" @claude_sid \; set -pu -t "$TMUX_PANE" @claude_title \; set -pu -t "$TMUX_PANE" @claude_dir
  elif [ -n "$sid" ]; then   # a live session is in its real folder again, so the remembered one (@claude_dir) can go
    set -- "$@" \; set -p -t "$TMUX_PANE" @claude_sid "$sid" \; set -p -t "$TMUX_PANE" @claude_title "$title" \; set -pu -t "$TMUX_PANE" @claude_dir
  fi
  tmux "$@" >/dev/null
  snapshot
} 2>/dev/null
exit 0
