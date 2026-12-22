// opencode plugin: tells the tmux tab when opencode is waiting for you, has finished, or is working again.
// Goes in ~/.config/opencode/plugins/. Does nothing outside tmux, or when opencode was started by Claude Code.
export const SessionTabs = async ({ client, $ }) => {
  if (!process.env.TMUX_PANE || process.env.CLAUDECODE) return {}
  const hook = `${process.env.HOME}/.claude/hooks/tmux-state.sh`
  const open = new Set() // questions and permission requests not answered yet, subagents' included
  let root = "" // the conversation you are in; subagents have conversations of their own, with a parent
  let last = ""
  let queue = Promise.resolve() // one at a time, so a late "working" cannot overtake a "finished"
  const mark = (state) => {
    if (state === last) return
    last = state
    const json = JSON.stringify({ session_id: root })
    queue = queue.then(() => $`echo ${json} | ${hook} ${state} opencode`.quiet().nothrow()).catch(() => {})
  }
  const isRoot = async (id) => {
    if (id === root) return true
    const s = (await client.session.get({ path: { id } }).catch(() => ({}))).data
    if (!s || s.parentID) return false
    root = id
    last = ""
    return true
  }
  return {
    event: async ({ event }) => {
      const p = event.properties ?? {}
      switch (event.type) {
        case "permission.asked":
        case "question.asked":
          open.add(p.id)
          await isRoot(p.sessionID)
          return mark("waiting")
        case "permission.replied":
        case "question.replied":
        case "question.rejected":
          open.delete(p.requestID)
          return open.size ? undefined : mark("clear")
        case "session.status":
          if (p.status?.type === "busy" && (await isRoot(p.sessionID)) && !open.size) mark("clear")
          return
        case "session.idle":
          if (!(await isRoot(p.sessionID))) return
          open.clear()
          return mark("done")
      }
    },
  }
}
