"""Live list of AI agents in Rex. Click an agent, or press its number, to jump to it. q closes."""
import ctypes, json, os, re, shutil, subprocess, sys, threading, time
from ctypes import wintypes

POLL_SECONDS = 2
PANE_WIDTH = 0.22  # fraction of the tab
GATHER = r'''
local out = {}
for _, s in ipairs(rex.call("session.list").sessions or {}) do
  local ok, v = pcall(rex.call, "session.view", { session_id = s.session_id })
  if ok and v then
    for _, w in ipairs(v.windows or {}) do
      for _, l in ipairs(w.layers or {}) do
        for _, b in ipairs(l.blocks or {}) do
          if b.creator_name == "com.superlogical.terminal" then
            local function m(name)
              local ok2, r = pcall(rex.call, "block.method", {
                session_id = s.session_id, block_id = b.block_id,
                method = name })
              if ok2 then return r end
            end
            out[#out + 1] = { session = s.session_id, session_label = s.label,
              block = b.block_id, status = m("program_status"), title = m("title") }
          end
        end
      end
    end
  end
end
return out
'''
# state: (sort order, heading, colour)
STATES = {"blocked": (0, "Needs you", 33), "error": (1, "Failed", 31), "working": (2, "Working", 36),
          "done": (3, "Done", 32), "idle": (4, "Idle", 90)}
rows, lock, error = [], threading.Lock(), ""
click_map, dirty = {}, threading.Event()


def rex(*args):
    return subprocess.run(["rex", *args], capture_output=True, text=True, encoding="utf-8",
                          errors="replace", timeout=15, stdin=subprocess.DEVNULL)


def clean(text):
    return re.sub(r"[\x00-\x1f\x7f-\x9f]", " ", str(text or "")).strip()


def find(obj, key):
    """Unwrap a value whether the method result is bare or nested in 'result'."""
    while isinstance(obj, dict):
        if key in obj:
            return obj[key]
        obj = obj.get("result")
    return None


def gather():
    r = rex("do", "-e", GATHER, "--json")
    if r.returncode:
        raise RuntimeError(clean(r.stderr) or "rex failed")
    found = []
    for b in json.loads(r.stdout or "[]") or []:
        for rec in find(b.get("status"), "records") or []:
            state = rec.get("state")
            if state in STATES:
                found.append(dict(state=state, session=b["session"], block=b["block"],
                                  name=clean(rec.get("title") or find(b.get("title"), "title")
                                             or rec.get("effective_app") or rec.get("app") or "agent"),
                                  msg=clean(rec.get("msg")), progress=rec.get("progress")))
    found.sort(key=lambda a: (STATES[a["state"]][0], a["name"].lower()))
    return found


def poller():
    global rows, error
    while True:
        try:
            new, err = gather(), ""
        except Exception as e:
            new, err = None, str(e)
        with lock:
            if new is not None:
                rows = new
            error = err
        dirty.set()
        time.sleep(POLL_SECONDS)


NARROW = r'''
local me = rex.args.block
local function first(n) while n.split do n = n.split.before end return n.block_id end
for _, s in ipairs(rex.call("session.list").sessions) do
  for _, w in ipairs(rex.call("session.view", { session_id = s.session_id }).windows) do
    for _, l in ipairs(w.layers) do
      local n = l.layout and l.layout.split
      if n and n.before.block_id == me then
        rex.call("session.resize_pane", { session_id = s.session_id, direction = "horizontal",
          before_block_id = me, after_block_id = first(n.after), ratio = tonumber(rex.args.ratio) })
      end
    end
  end
end
'''


def narrow():
    """Rex's Autobalance Splits evens out new splits, so set the width again just after opening."""
    block = os.environ.get("REX_BLOCK")
    if block:
        time.sleep(1)
        rex("do", "-e", NARROW, "block=" + block, f"ratio={PANE_WIDTH}")


def draw():
    width, height = shutil.get_terminal_size((28, 30))
    fit = lambda s, n: s if len(s) <= n else s[:max(n - 1, 0)] + "…"
    with lock:
        agents, err = list(rows), error
    lines, clicks, last = [f"\x1b[1m Agents\x1b[0m \x1b[90m{len(agents)}\x1b[0m"], {}, None
    for i, a in enumerate(agents, 1):
        _, heading, colour = STATES[a["state"]]
        if heading != last:
            lines += ["", f" \x1b[{colour}m{heading}\x1b[0m"]
            last = heading
        clicks[len(lines)] = a
        num = str(i) if i < 10 else " "
        lines.append(f" \x1b[{colour}m●\x1b[0m \x1b[90m{num}\x1b[0m {fit(a['name'], width - 6)}")
        detail = a["msg"]
        if a["progress"] is not None:
            detail = f"{a['progress']}% {detail}".strip()
        if detail:
            clicks[len(lines)] = a
            lines.append(f"     \x1b[90m{fit(detail, width - 6)}\x1b[0m")
    if not agents and not err:
        lines += ["", " \x1b[90mNo agents running\x1b[0m"]
    if err:
        lines += ["", f" \x1b[31m{fit(err, width - 2)}\x1b[0m"]
    global click_map
    click_map = clicks
    body = "\r\n".join(line + "\x1b[K" for line in lines[:height])
    sys.stdout.write("\x1b[?2026h\x1b[H" + body + "\x1b[J\x1b[?2026l")
    sys.stdout.flush()


def jump(agent):
    if agent:
        threading.Thread(target=rex, daemon=True, args=(
            "api", "call", "-s", agent["session"], "session.focus_block",
            json.dumps({"block_id": agent["block"]}))).start()


def reader(stop):
    buf = ""
    while True:
        data = os.read(0, 1024).decode("utf-8", "replace")
        if not data:
            break
        buf = (buf + data)[-256:]
        for m in re.finditer(r"\x1b\[<(\d+);(\d+);(\d+)M", buf):
            if m[1] == "0":
                jump(click_map.get(int(m[3]) - 1))
        keys = re.sub(r"\x1b\[[0-9;<?]*[A-Za-z~]", "", buf)
        buf = keys[keys.rfind("\x1b"):] if "\x1b" in keys else ""
        for k in keys.split("\x1b")[0]:
            if k in "q\x03":
                stop.set(); dirty.set(); return
            if k in "123456789":
                with lock:
                    agent = rows[int(k) - 1] if int(k) <= len(rows) else None
                jump(agent)


def main():
    if "--once" in sys.argv:
        print(json.dumps(gather(), indent=1)); return
    sys.stdout.reconfigure(encoding="utf-8", newline="")
    k = ctypes.WinDLL("kernel32")
    k.GetStdHandle.restype = wintypes.HANDLE
    k.SetConsoleMode.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    k.SetConsoleMode(k.GetStdHandle(-10), 0x0200 | 0x0080)        # raw VT input
    k.SetConsoleMode(k.GetStdHandle(-11), 0x0001 | 0x0004 | 0x0008)  # VT output
    sys.stdout.write("\x1b]0;Agents\x07\x1b[?1049h\x1b[?25l\x1b[?7l\x1b[?1000h\x1b[?1006h")
    stop = threading.Event()
    threading.Thread(target=poller, daemon=True).start()
    threading.Thread(target=narrow, daemon=True).start()
    threading.Thread(target=reader, args=(stop,), daemon=True).start()
    size = None
    try:
        while not stop.is_set():
            hit = dirty.wait(0.3)
            now = shutil.get_terminal_size()
            if hit or now != size:
                dirty.clear(); size = now; draw()
    finally:
        sys.stdout.write("\x1b[?1000l\x1b[?1006l\x1b[?7h\x1b[?25h\x1b[?1049l"); sys.stdout.flush()


main()
