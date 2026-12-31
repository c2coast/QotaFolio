"""What the stand-in model plays beyond its first scripts (standin-model.py runs this file and calls play()):
the verbs that the Deck's recordings are made of, and the casts of tools/standin-casts/. Each verb is the
first word of the first user text of a loop that holds `QF-`.

  QF-DECK               five agents at once: a leaf, a sleeper, a parent with an agent of its own, a failing one, a leaf.
  QF-PARENT             one agent of its own (QF-SLOW 2), then the answer.
  QF-KIDS <n> <script>  n agents at once, each running the script, then the answer.
  QF-LIST a | b | c     one agent for each script, all at once.
  QF-CTX <n>            one Bash call, in a request that says its input is n tokens. At the window, Claude Code compacts.
  QF-LIMIT              the request is refused as a plan's usage limit (429), and the agent fails at once.
  QF-PROSE              about 5 KB of markdown in one text block, streamed slowly, then a described Bash call.
  QF-HOLD               a Bash call that runs for 40 seconds, so that a person can stop the agent.
  QF-BG                 a background agent running QF-HOLD, then a stop by hand with TaskStop.
  QF-REPEAT             the same sentence said in three steps, a Bash call after each, then the answer.
  QF-LONG               a final answer of about 2 KB of markdown: a heading, a table, a list and a code block.

A cast is played when QF_CAST names its file (tools/standin-cast.py says what a cast is). Every request of a
loop whose first user text holds a cast agent's prompt gets that agent's next turn.
"""
import json, re, runpy, time

CAST = None


def load_cast(path, lib):
    global CAST
    CAST = runpy.run_path(path, init_globals=lib)["CAST"]
    lib["check"](CAST)


def first_user_text(body):
    for m in body.get("messages", []):
        if m.get("role") == "user":
            c = m.get("content")
            return c if isinstance(c, str) else "\n".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
    return ""


def user_texts(body):
    """The text of every user message, joined."""
    out = []
    for m in body.get("messages", []):
        if m.get("role") == "user":
            c = m.get("content")
            out.append(c if isinstance(c, str) else "\n".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text"))
    return "\n".join(out)


def asked_to_summarize(body):
    """The request that asks the agent to summarize its context, which Claude Code sends before it compacts."""
    users = [m for m in body.get("messages", []) if m.get("role") == "user"]
    return "Respond with TEXT ONLY" in json.dumps(users[-1].get("content")) if users else False


def play(h, line, body, turns, tools, agent):
    """Answers the request and returns True, or returns False when no script here is for it."""
    if CAST:
        found = cast_key(body)
        if found:
            cast_turn(h, found, body, turns, tools)
            return True
    parts = line.split()
    verb = parts[0] if parts else ""
    fn = VERBS.get(verb)
    if not fn:
        return False
    fn(h, parts, turns, tools, agent, body)
    return True


# ---- the verbs

def deck(h, parts, turns, tools, agent, body):
    if turns == 0:
        h.reply([("text", "Main launches five agents at once. ")] + [("tool", agent["name"], agent_input(agent, s, d)) for s, d in
                [("QF-LEAF", "deck reader"), ("QF-SLOW 4", "deck sleeper"), ("QF-PARENT", "deck parent"), ("QF-FAIL", "deck failing one"), ("QF-LEAF", "deck writer")]], "tool_use")
    else:
        h.reply([("text", "DECK-FINAL main is done.")], "end_turn")


def parent(h, parts, turns, tools, agent, body):
    if turns == 0:
        h.reply([("text", "Parent launches its own agent. "), ("tool", agent["name"], agent_input(agent, "QF-SLOW 2", "deck child"))], "tool_use")
    else:
        h.reply([("text", "PARENT-FINAL its child is back.")], "end_turn")


def kids(h, parts, turns, tools, agent, body):
    if turns == 0:
        n, rest = int(parts[1]), " ".join(parts[2:])
        h.reply([("text", f"Launching {n}. ")] + [("tool", agent["name"], agent_input(agent, rest, f"kid {i + 1} of {n}")) for i in range(n)], "tool_use")
    else:
        h.reply([("text", "KIDS-FINAL all back.")], "end_turn")


def listing(h, parts, turns, tools, agent, body):
    if turns == 0:
        items = [x.strip() for x in " ".join(parts[1:]).split("|")]
        h.reply([("text", f"Launching {len(items)}. ")] + [("tool", agent["name"], agent_input(agent, it, f"{it.split()[0][3:].lower()} {i + 1}")) for i, it in enumerate(items)], "tool_use")
    else:
        h.reply([("text", "LIST-FINAL all back.")], "end_turn")


def context(h, parts, turns, tools, agent, body):
    h.input_tokens = int(parts[1])
    if turns == 0:
        h.reply([("text", "Context set. "), ("tool", "Bash", {"command": "true", "description": "touch nothing"})], "tool_use")
    else:
        h.reply([("text", "CTX-FINAL done.")], "end_turn")


def limit(h, parts, turns, tools, agent, body):
    refuse_with_limit(h)


def refuse_with_limit(h):
    """A plan's usage limit. x-should-retry: false makes Claude Code give up at once, not after its retries."""
    final("REFUSED")
    data = json.dumps({"type": "error", "error": {"type": "rate_limit_error", "message": "You have hit your usage limit for this plan."}}).encode()
    h.send_response(429)
    h.send_header("content-type", "application/json")
    h.send_header("content-length", str(len(data)))
    reset = str(int(time.time()) + 7200)
    for k, v in {"anthropic-ratelimit-unified-status": "rejected", "anthropic-ratelimit-unified-5h-status": "rejected",
                 "anthropic-ratelimit-unified-5h-reset": reset, "anthropic-ratelimit-unified-reset": reset,
                 "anthropic-ratelimit-unified-representative-claim": "five_hour", "x-should-retry": "false"}.items():
        h.send_header(k, v)
    h.end_headers()
    h.wfile.write(data)


def stream(h, blocks, stop):
    """Streams blocks: ("text"|"think", text, pace), ("tool", name, input, id). A pace splits a text in pieces."""
    try:
        h.start_stream()
        h.message_start()
        for i, b in enumerate(blocks):
            if b[0] in ("text", "think"):
                text_kind = b[0] == "text"
                h.event("content_block_start", {"type": "content_block_start", "index": i, "content_block":
                        {"type": "text", "text": ""} if text_kind else {"type": "thinking", "thinking": "", "signature": ""}})
                pace = b[2]
                pieces = [b[1][j:j + 70] for j in range(0, len(b[1]), 70)] if pace else [b[1]]
                for piece in pieces:
                    h.event("content_block_delta", {"type": "content_block_delta", "index": i, "delta":
                            {"type": "text_delta", "text": piece} if text_kind else {"type": "thinking_delta", "thinking": piece}})
                    if pace:
                        time.sleep(pace)
                if not text_kind:
                    h.event("content_block_delta", {"type": "content_block_delta", "index": i, "delta": {"type": "signature_delta", "signature": "c2lnbmF0dXJl"}})
            else:
                h.event("content_block_start", {"type": "content_block_start", "index": i, "content_block": {"type": "tool_use", "id": b[3], "name": b[1], "input": {}}})
                h.event("content_block_delta", {"type": "content_block_delta", "index": i, "delta": {"type": "input_json_delta", "partial_json": json.dumps(b[2])}})
            h.event("content_block_stop", {"type": "content_block_stop", "index": i})
        h.finish(stop)
    except (BrokenPipeError, ConnectionResetError):
        pass


def prose(h, parts, turns, tools, agent, body):
    if turns > 0:
        return h.reply([("text", "PROSE-FINAL written.")], "end_turn")
    para = "The **parser** reads each `reading` and checks it against the *week*; see [the notes](https://example.com/notes) for why. "
    text = "## Findings\n\n" + "".join(f"{i + 1}. {para}\n" for i in range(30)) + "Same line again.\n" * 4 + "- a bullet\n- another bullet\n\n```\ncode block line\n```\n"
    stream(h, [("text", text, 0.1), ("tool", "Bash", {"command": "sleep 2", "description": "wait for the long thing"}, tid())], "tool_use")


def hold(h, parts, turns, tools, agent, body):
    if turns == 0:
        h.reply([("text", "Holding. "), ("tool", "Bash", {"command": "sleep 40", "description": "hold for forty seconds"})], "tool_use")
    else:
        h.reply([("text", "SLOW-FINAL held.")], "end_turn")


def background(h, parts, turns, tools, agent, body):
    if turns == 0:
        h.reply([("tool", agent["name"], agent_input(agent, "QF-HOLD", "agent to stop", bg=True), "toolu_qf_launch_hold")], "tool_use")
    elif turns == 1:
        h.reply([("tool", "Bash", {"command": "sleep 2", "description": "let it start"})], "tool_use")
    elif turns == 2:
        h.reply([("text", "Stopping it. "), ("tool", "TaskStop", {"task_id": agent_id_of(body, "toolu_qf_launch_hold")})], "tool_use")
    else:
        h.reply([("text", "BG-FINAL stopped it.")], "end_turn")


def repeat(h, parts, turns, tools, agent, body):
    if turns < 3:
        h.reply([("text", "Checking the same thing once more. "), ("tool", "Bash", {"command": "true", "description": f"check {turns + 1}"})], "tool_use")
    else:
        h.reply([("text", "REPEAT-FINAL the same thing, three times.")], "end_turn")


def long_answer(h, parts, turns, tools, agent, body):
    rows = "".join(f"| step {i} | {i * 3.5:.1f} s | {'yes' if i % 2 else 'no'} |\n" for i in range(1, 9))
    text = ("LONG-FINAL\n\n## Result\n\nThe run took **28 s** in all.\n\n| Step | Time | Cached |\n|---|---|---|\n" + rows +
            "\n- the first step is the slow one\n- the rest are cheap\n\n```\nmake test\n```\n\n" + "More detail follows in the notes. " * 30)
    h.reply([("text", text)], "end_turn")


VERBS = {"QF-DECK": deck, "QF-PARENT": parent, "QF-KIDS": kids, "QF-LIST": listing, "QF-CTX": context, "QF-LIMIT": limit,
         "QF-PROSE": prose, "QF-HOLD": hold, "QF-BG": background, "QF-REPEAT": repeat, "QF-LONG": long_answer}


# ---- the casts

def cast_key(body):
    """The key of the cast agent a request is for, or None when no cast is played or none is for it."""
    return (cast_agent(first_user_text(body)) or cast_agent(user_texts(body))) if CAST else None


def cast_agent(text):
    """The key of the agent whose prompt the text holds."""
    return next((k for k, a in CAST["agents"].items() if a["prompt"] in text), None)


def agent_id_of(body, call):
    """The id Claude Code gave the background agent that the call `call` started, from the call's result."""
    for m in body.get("messages", []):
        if m.get("role") == "user" and isinstance(m.get("content"), list):
            for b in m["content"]:
                if isinstance(b, dict) and b.get("type") == "tool_result" and b.get("tool_use_id") == call:
                    found = re.search(r"agentId: ?(\w+)", json.dumps(b.get("content")))
                    if found:
                        return found.group(1)
    return "none"


def cast_turn(h, key, body, turns, tools):
    agent = CAST["agents"][key]
    if asked_to_summarize(body):
        h.input_tokens = 2000
        # Claude Code keeps what is inside <summary>, and puts it first in the context that goes on.
        return h.reply([("text", f"<summary>Summary of the work so far. I was asked: {agent['prompt']} I have read what the task needs and kept my notes. Next I finish and answer.</summary>")], "end_turn")
    resumed = "continued from a previous conversation" in user_texts(body) and agent["resume"]
    seq = agent["resume"] if resumed else agent["turns"]
    turn = seq[min(turns, len(seq) - 1)]
    blocks = []
    for b in turn:
        k = b["k"]
        if k == "ctx":
            h.input_tokens = max(b["tokens"] - 20, 1)
        elif k == "pause":
            time.sleep(b["seconds"])
        elif k == "fail":
            if b["kind"] == "limit":
                return refuse_with_limit(h)
            final("REFUSED")
            return h.send_json(400, {"type": "error", "error": {"type": "invalid_request_error", "message": "QF stand-in refuses this request on purpose"}})
        elif k in ("say", "think"):
            blocks.append(("text" if k == "say" else "think", b["text"], b["pace"]))
        elif k == "tool":
            blocks.append(("tool", b["name"], b["input"], tid()))
        elif k == "launch":
            tool = find_tool(tools, "Agent") or find_tool(tools, "Task")
            extra = {"name": b["name"]} if b["name"] else {}
            inp = agent_input(tool, CAST["agents"][b["key"]]["prompt"], b["desc"], bg=b["bg"], extra=extra)
            inp.pop("model", None)
            inp.pop("effort", None)
            for dial in ("model", "effort"):
                if b[dial] and dial in tool.get("input_schema", {}).get("properties", {}):
                    inp[dial] = b[dial]
            blocks.append(("tool", tool["name"], inp, f"toolu_qf_launch_{b['key']}"))
        elif k == "stop":
            blocks.append(("tool", "TaskStop", {"task_id": agent_id_of(body, f"toolu_qf_launch_{b['key']}")}, tid()))
        elif k == "workflow":
            calls = ", ".join(f"() => agent({json.dumps(CAST['agents'][key]['prompt'])}, {{label: {json.dumps(key)}}})" for key in b["keys"])
            script = f"export const meta = {{name: {json.dumps(b['name'])}, description: {json.dumps(b['name'])}}}\nreturn await parallel([{calls}])"
            blocks.append(("tool", "Workflow", {"script": script}, tid()))
        elif k == "sendid":
            blocks.append(("tool", "SendMessage", {"to": agent_id_of(body, f"toolu_qf_launch_{b['key']}"), "message": b["text"], "summary": b["text"][:40]}, tid()))
    ended = not any(b[0] == "tool" for b in blocks)
    if ended and blocks and blocks[0][0] == "text":
        final(blocks[0][1].split()[0])
    stream(h, blocks, "end_turn" if ended else "tool_use")
