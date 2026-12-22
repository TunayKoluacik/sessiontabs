# tp [dir] : open, or jump back to, the tmux project for a folder (named after the folder).
# tp       : outside tmux, reattach to what is running. After a restart it first rebuilds every project tab from
#            the snapshot, with `claude -r <session>` typed into each tab, ready for Enter (nothing starts until
#            you press it, so a restore does not launch every session and its MCP servers at once).
#            What is typed is always plain `claude -r <id>`: launch flags and wrappers (--mcp-config,
#            --add-dir ...) are not remembered, so edit the line before pressing Enter if a session needs them.
zmodload zsh/system
tp() {
  (( $+commands[tmux] )) || { print -u2 "tp: tmux is not installed"; return 1 }
  local auto=$TP_AUTO; unset TP_AUTO      # must not reach the tmux server's environment: every tab would inherit it
  local f=${TP_STATE:-$HOME/.tmux-projects.tsv}
  local line pane target dir name base ready seen have fd i src tab title typed uuid n=0 locked=0 ok=0; local -a p cmd
  # @tp_ready marks a server whose tabs have been rebuilt. Until it is set the snapshot is not rewritten, so a
  # server started some other way, or a restore cut short, can never replace it with a partial list.
  ready=$(tmux show -gv @tp_ready 2>/dev/null)

  # Windows that open at the same moment (macOS reopening Terminal): exactly one may restore and, when tp was
  # started automatically, exactly one may attach. The kernel drops the lock when its owner exits, so a window
  # that dies can never leave one behind.
  if [[ -n $auto || $ready != 1 ]]; then
    : >> "$f.lock"
    if zsystem flock -t 0 -f fd "$f.lock" 2>/dev/null; then locked=1
    elif [[ -n $auto ]]; then return 0                         # another window has it: this one stays a plain shell
    else
      # another window is restoring. It keeps the lock for as long as it stays attached, so wait for the restore
      # to be finished (@tp_ready), not for the lock.
      for i in {1..150}; do
        zsystem flock -t 0 -f fd "$f.lock" 2>/dev/null && { locked=1; break }
        ready=$(tmux show -gv @tp_ready 2>/dev/null); [[ $ready != 1 ]] || break
        sleep 0.2
      done
      (( ! locked )) || ready=$(tmux show -gv @tp_ready 2>/dev/null)
      (( locked )) || [[ $ready == 1 ]] || { print -u2 "tp: another window is still restoring the projects; run tp again in a moment"; return 1 }
    fi
  fi
  {
    # a window that was quicker may have attached while this one was getting here
    [[ -z $auto ]] || ! tmux list-clients 2>/dev/null | grep -q . || return 0

    if (( locked )) && [[ $ready != 1 ]]; then
      rm -f "$f".<->(N)                            # temp files left by a snapshot that was cut off mid-write
      src=$f; [[ -s $src ]] || src=$f.prev         # a hard power cut can leave the newest snapshot empty
      if [[ -s $src ]]; then
        print "tp: restoring projects..."
        seen=$(tmux show -gv @tp_n 2>/dev/null)    # lines an earlier, interrupted restore already rebuilt
        have=$'\n'$(tmux list-panes -a -F '#{@claude_sid}' 2>/dev/null)$'\n'   # sessions that restore already placed
        while IFS= read -r line; do
          (( ++n > ${seen:-0} )) || continue
          p=("${(@ps:\t:)line}")                   # project, project folder, claude session id, title, tab folder
          [[ -n $p[1] ]] && (( $#p >= 5 )) || continue                 # a broken line (a folder name with a line break) is skipped
          [[ -z $p[3] || $p[3] == cmd:* || $have != *$'\n'$p[3]$'\n'* ]] || continue     # never one session in two tabs
          # progress is recorded only once the previous line is completely rebuilt, so an interruption can
          # repeat a tab but never lose a session
          (( n == 1 )) || tmux set -g @tp_n $((n-1)) 2>/dev/null
          tab=${(pj:\t:)p[5,-1]}                   # last field, because it alone may itself contain a tab
          dir=$tab; [[ -d $dir ]] || dir=$HOME     # folder missing (unmounted drive): keep the tab, parked in ~
          # tmux reads # in -c as a format and a trailing ; as the end of a command, so # is doubled and a
          # trailing ; escaped wherever a folder is handed to it.
          # A project and its folder record are created in one command: there is no moment between the two.
          # (A session of that name made by hand, outside tp, gets the folder record if it has none.)
          if tmux has-session -t "=$p[1]" 2>/dev/null
          then pane=$(tmux new-window  -d -P -F '#{pane_id}' -t "=$p[1]:" -c "${${dir//\#/##}/%;/\\;}" \; set -o -q -t "=$p[1]:" @dir "${p[2]/%;/\\;}")
          else pane=$(tmux new-session -d -P -F '#{pane_id}' -s "$p[1]"   -c "${${dir//\#/##}/%;/\\;}" \; set -t "=$p[1]:" @dir "${p[2]/%;/\\;}")
          fi
          [[ -n $pane ]] || continue
          [[ -z $p[3] ]] || have+=$p[3]$'\n'       # a second line with the same session gets no second tab
          # Everything a tab carries is then set in one command too, so it is never left half set up.
          cmd=()
          [[ $dir == "$tab" ]] || cmd+=(set -p -t "$pane" @claude_dir "${tab/%;/\\;}" \;)   # so the snapshot keeps the real folder
          # only a well-formed session id is ever typed into a shell
          uuid='[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}' typed=
          if   [[ $p[3] =~ "^$uuid\$" ]];                    then typed="claude -r $p[3]"
          elif [[ $p[3] =~ "^agy:$uuid\$" ]];                then typed="agy --conversation ${p[3]#*:}"
          elif [[ $p[3] =~ '^opencode:ses_[0-9A-Za-z]+$' ]]; then typed="opencode -s ${p[3]#*:}"
          elif [[ $p[3] == cmd:?* && $p[3] != *[[:cntrl:]]* ]]; then
            # any other program: the command you had typed. A control character (Enter!) in it would run it, so
            # such a line is never typed.
            typed=${p[3]#cmd:}
            cmd+=(set -p -t "$pane" @cmd "${typed/%;/\\;}" \; send-keys -t "$pane" -l -- "${typed/%;/\\;}" \;)
            typed=
          fi
          if [[ -n $typed ]]; then
            title=${p[4]%;}                        # a trailing ; would end the tmux command early
            [[ $dir == "$tab" ]] || typed="cd ${(q)tab} && $typed"     # fails harmlessly until the folder is back
            # the title is kept on the pane, which is where the tab bar reads a waiting session's name from
            cmd+=(set -p -t "$pane" @claude_sid "$p[3]" \; set -p -t "$pane" @claude_title "${title:-${typed%% *}}" \;
                  send-keys -t "$pane" -l "$typed" \;)
          fi
          (( $#cmd == 0 )) || tmux "${(@)cmd[1,-2]}"
        done < "$src"
      fi
      tmux set -g @tp_ready 1 2>/dev/null && { ready=1; tmux run-shell '#{@hook} snapshot' }
    fi

    if [[ -n $1 || -n $TMUX ]] || ! tmux has-session 2>/dev/null; then
      dir=${${1:-$PWD}:A}
      [[ -d $dir ]] || { print -u2 "tp: no such folder: $dir"; return 1 }
      [[ $dir != *[$'\t\n']* ]] || { print -u2 "tp: a folder name with a tab or line break cannot be saved for restart; rename it"; return 1 }
      # a project is its folder: reuse the one already open for this folder, whatever it is called
      for line in ${(f)"$(tmux list-sessions -F '#{@dir}	#{session_name}' 2>/dev/null)"}; do
        [[ ${line%%$'\t'*} == "$dir" ]] && name=${line#*$'\t'}
      done
      if [[ -z $name ]]; then
        # named after the folder (letters composed first, as macOS can store ş as s plus a mark); if that name
        # is taken, the parent folder goes in front, then a number
        name=$(print -rn -- "${dir:h:t}/${dir:t}" | iconv -f UTF-8-MAC -t UTF-8 2>/dev/null) || name=${dir:h:t}/${dir:t}
        base=${${name%%/*}//[^[:alnum:]_-]/_}; name=${${name##*/}//[^[:alnum:]_-]/_}; name=${name:-root}
        tmux has-session -t "=$name" 2>/dev/null && name=${base}_$name
        base=$name; i=2
        while tmux has-session -t "=$name" 2>/dev/null; do name=${base}_$((i++)); done
        tmux new-session -d -s "$name" -c "${${dir//\#/##}/%;/\\;}" \; set -t "=$name:" @dir "${dir/%;/\\;}" || return 1
        [[ $ready == 1 ]] || tmux set -g @tp_ready 1       # a brand-new server with nothing to restore
        tmux run-shell '#{@hook} snapshot'                 # the tab opened before its folder was recorded; write it again
      fi
      target="=$name"
    fi
    ok=1
  } always {
    (( ok || ! locked )) || zsystem flock -u $fd           # leaving early: let the next window in
  }
  # the lock is held while this window is attached: any window opening meanwhile sees a client and stays a shell
  if [[ -n $TMUX ]]; then tmux switch-client -t "$target"; else tmux attach ${target:+-t} ${target:+"$target"}; fi
  (( ! locked )) || zsystem flock -u $fd
}
# Any other program (codex, vim, npm run dev ...) that has been running in a tab for 2 seconds: remember the command
# as you typed it, so that it is typed again after a restart. Forgotten when the program ends, unless it was
# terminated from outside, as at a shutdown. A command starting with a space is never remembered.
if [[ -n $TMUX_PANE && -o interactive ]]; then
  _tp_run() {
    _tp_job=; [[ $1 != ' '* && $1 != *[[:cntrl:]]* && ${#1} -lt 2000 ]] || return 0
    _tp_t=$SECONDS
    ( sleep 2; tmux set -p -t $TMUX_PANE @cmd "${1/%;/\\;}" \; run-shell -b '#{@hook} snapshot' ) >/dev/null 2>&1 &!
    _tp_job=$!
  }
  _tp_end() {
    local rc=$?
    [[ -n $_tp_job ]] || return 0
    kill $_tp_job 2>/dev/null; _tp_job=
    (( SECONDS - _tp_t >= 1 && rc != 129 && rc != 137 && rc != 143 )) || return 0
    # the delay keeps a shutdown, where every program ends at once, from being saved as "nothing was running"
    ( tmux set -pu -t $TMUX_PANE @cmd; sleep 3; tmux run-shell -b '#{@hook} snapshot' ) >/dev/null 2>&1 &!
  }
  autoload -Uz add-zsh-hook && add-zsh-hook preexec _tp_run && add-zsh-hook precmd _tp_end
fi
# opening Terminal lands in the projects window, unless a window is already showing it
if [[ -o interactive && -t 0 && -t 1 && -z $TMUX && -z $ZSH_EXECUTION_STRING && $TERM_PROGRAM == Apple_Terminal ]] \
   && (( $+commands[tmux] )) && ! tmux list-clients 2>/dev/null | grep -q .; then
  TP_AUTO=1 tp
fi
