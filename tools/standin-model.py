"""The stand-in model that tools/standin runs: a Claude Messages API on 127.0.0.1 that answers from a
script. Nothing reaches Anthropic.

  standin-model.py <port> <folder> [<week reset, epoch seconds>]

With a week reset, every answer carries the account's limits as Anthropic's headers do: one weekly window
(21 % used) that resets at that time. It sends no five-hour window, because one that resets within hours
is a time that moves with the clock, and a recording holds none. Claude Code reads the headers into the
session's rate limits, so a plugin learns them. With none, no answer carries them.

Every request body is saved whole as <folder>/<k>.json, and one line per request goes to
<folder>/index.jsonl with its time, model, effort and script, and in a cast the key of the agent it plays. Each final answer, and each refusal, adds
its first word to <folder>/finals.log: that is how tools/standin knows a session ended as its script says.
Each answer that says its usage whole adds a line to <folder>/usage.jsonl: the request's number, the model it was
asked as, and the input and output tokens the answer said, with no cache tokens. That is the stand-in's own record of
what Claude Code was told it spent, which the proof of the record prices by hand.

With QF_FIRST_WAIT=<seconds> in its environment, a request that comes within that many seconds of the first is taken
only when they have passed, as a real model's first answer takes a moment. A headless session's plugin makes its first
post in that time, and the record counts from a session's first post, so nothing is spent before it.

The first user text of a loop that holds `QF-` picks the script:

  QF-ROOM               main: launch QF-DEPTH 2 (three levels of agents), then three agents at once
                        (QF-LEAF, QF-SLOW 3, QF-FAIL), then a final answer.
  QF-DEPTH <d>          d>0: say a line, launch one agent with QF-DEPTH d-1, then answer with the
                        child's answer. d=0: a leaf, as QF-LEAF.
  QF-LEAF               think, stream text for ~4 s, run one Bash call with a description, answer.
  QF-SLOW <s>           run Bash `sleep <s>` with a description, then answer.
  QF-FAIL               the request is refused with HTTP 400, so the agent fails.
  QF-SIX                six Bash calls one after another, then an answer.
  QF-ROOMTOOL           launch one agent in the background, wait a second, call the plugin's room tool, then
                        answer with its result.
  QF-USAGETOOL          one Bash call, then the plugin's usage tool, then an answer with its result. The call carries
                        the JSON object in QF_USAGE_INPUT, and none when it is not set.
  QF-TEAM               launch one teammate (name + team_name) with QF-LEAF, then answer.
  QF-TEAM-AFTER         the same after a /clear: launch the teammate latemate into the same team, then answer.
  QF-DECK, QF-PARENT, QF-KIDS, QF-LIST, QF-CTX, QF-LIMIT, QF-PROSE, QF-HOLD, QF-BG, QF-REPEAT, QF-LONG
                        and the casts (QF_CAST): standin-play.py says what each does.
Anything else gets a one-line answer.

Usage figures grow with the request (input = bytes / 4), so a context share means something.
"""
import itertools, json, os, runpy, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1])
DUMP = sys.argv[2]
WEEK = int(sys.argv[3]) if len(sys.argv) > 3 else None
os.makedirs(DUMP, exist_ok=True)
lock = threading.Lock()
counter = 0
FIRST_WAIT = float(os.environ.get("QF_FIRST_WAIT") or 0)
first_at = None

# The dials the stand-in asks for on each agent it launches, when the Agent tool takes them.
DIALS = {
    "QF-DEPTH 1": ("sonnet", "low"),
    "QF-DEPTH 0": ("haiku", None),
    "QF-LEAF": ("haiku", "high"),
    "QF-SLOW 3": ("sonnet", None),
}


def texts(msg):
    c = msg.get("content")
    if isinstance(c, str):
        return [c]
    return [b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text"]


def script_line(body):
    for m in body.get("messages", []):
        if m.get("role") != "user":
            continue
        for t in texts(m):
            i = t.find("QF-")
            if i >= 0:
                return t[i:].split("\n")[0].strip()
        break
    return ""


def assistant_turns(body):
    return sum(1 for m in body.get("messages", []) if m.get("role") == "assistant")


def last_tool_result(body):
    for m in reversed(body.get("messages", [])):
        if m.get("role") == "user" and isinstance(m.get("content"), list):
            for b in m["content"]:
                if isinstance(b, dict) and b.get("type") == "tool_result":
                    return json.dumps(b.get("content"))[:300]
        break
    return ""


def find_tool(tools, name):
    return next((t for t in tools if t.get("name") == name), None)


def agent_input(tool, prompt, description, bg=False, extra=None):
    schema = tool.get("input_schema", {})
    props = schema.get("properties", {})
    out = {}
    for name in schema.get("required", []):
        p = props.get(name, {})
        out[name] = p["enum"][0] if "enum" in p else False if p.get("type") == "boolean" else "x"
    out["description"] = description
    out["prompt"] = prompt
    if "subagent_type" in props:
        out["subagent_type"] = "general-purpose"
    if "run_in_background" in props:
        out["run_in_background"] = bg
    model, effort = DIALS.get(prompt, (None, None))
    if model and "model" in props:
        out["model"] = model
    if effort and "effort" in props:
        out["effort"] = effort
    for k, v in (extra or {}).items():
        if k in props:
            out[k] = v
    return out


def limit_headers():
    """The headers of an answer from an account with a weekly window, or none."""
    if WEEK is None:
        return {}
    return {"anthropic-ratelimit-unified-7d-reset": str(WEEK), "anthropic-ratelimit-unified-7d-status": "allowed",
            "anthropic-ratelimit-unified-7d-utilization": "0.21",
            "anthropic-ratelimit-unified-status": "allowed", "anthropic-ratelimit-unified-reset": str(WEEK),
            "anthropic-ratelimit-unified-representative-claim": "seven_day"}


def final(word):
    with lock, open(os.path.join(DUMP, "finals.log"), "a") as f:
        f.write(word + "\n")


serial = itertools.count(1)


def tid(k=0):
    return f"toolu_qf_{int(time.time()*1000)}_{k}_{next(serial)}"


# The verbs beyond these, and the casts: standin-play.py. A cast comes from QF_CAST, the file that tools/standin names.
HERE = os.path.dirname(os.path.realpath(__file__))
PLAY = runpy.run_path(f"{HERE}/standin-play.py", init_globals={"final": final, "tid": tid, "find_tool": find_tool, "agent_input": agent_input})
if os.environ.get("QF_CAST"):
    PLAY["load_cast"](os.environ["QF_CAST"], runpy.run_path(f"{HERE}/standin-cast.py"))


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def send_json(self, code, obj):
        data = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(data)))
        for name, value in limit_headers().items():
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.send_json(200, {"data": [], "has_more": False})

    def do_HEAD(self):
        self.send_response(200)
        self.send_header("content-length", "0")
        self.end_headers()

    def do_POST(self):
        global counter, first_at
        if FIRST_WAIT:
            with lock:
                first_at = first_at or time.time()
            time.sleep(max(0.0, first_at + FIRST_WAIT - time.time()))
        n = int(self.headers.get("content-length") or 0)
        raw = self.rfile.read(n) or b"{}"
        try:
            body = json.loads(raw)
        except ValueError:
            body = {}
        path = self.path.split("?")[0]
        if not path.endswith("/messages"):
            if path.endswith("/count_tokens"):
                return self.send_json(200, {"input_tokens": len(raw) // 4})
            return self.send_json(200, {})
        with lock:
            counter += 1
            k = counter
        line = script_line(body)
        turns = assistant_turns(body)
        tools = body.get("tools", []) or []
        self.k = k
        self.model = body.get("model") or "claude-opus-5-5"
        self.input_tokens = len(raw) // 4
        with open(os.path.join(DUMP, f"{k:03d}.json"), "wb") as f:
            f.write(raw)
        with open(os.path.join(DUMP, "index.jsonl"), "a") as f:
            f.write(json.dumps({"k": k, "t": time.time(), "script": line[:80], "assistant_turns": turns, "model": body.get("model"),
                                "effort": (body.get("output_config") or {}).get("effort"), "cast": PLAY["cast_key"](body)}) + "\n")
        if not body.get("stream", False):
            self.spent(1)
            return self.send_json(200, {"id": "msg_qf", "type": "message", "role": "assistant", "model": self.model,
                                        "content": [{"type": "text", "text": "ok"}], "stop_reason": "end_turn", "stop_sequence": None,
                                        "usage": {"input_tokens": self.input_tokens, "output_tokens": 1}})
        parts = line.split()
        verb = parts[0] if parts else ""
        agent = find_tool(tools, "Agent") or find_tool(tools, "Task")

        if verb == "QF-ROOM":
            if turns == 0:
                return self.reply([("text", "Main launches a chain three levels deep. "),
                                   ("tool", agent["name"], agent_input(agent, "QF-DEPTH 2", "chain level one"))], "tool_use")
            if turns == 1:
                return self.reply([("text", "Main launches three at once. "),
                                   ("tool", agent["name"], agent_input(agent, "QF-LEAF", "fan quick leaf")),
                                   ("tool", agent["name"], agent_input(agent, "QF-SLOW 3", "fan slow sleeper")),
                                   ("tool", agent["name"], agent_input(agent, "QF-FAIL", "fan failing one"))], "tool_use")
            return self.reply([("text", "ROOM-FINAL main is done.")], "end_turn")
        if verb == "QF-DEPTH":
            d = int(parts[1])
            if d == 0:
                return self.leaf(turns)
            if turns == 0:
                if not agent:
                    return self.reply([("text", f"NO-AGENT-TOOL at depth {d}.")], "end_turn")
                names = {2: "chain level two", 1: "chain level three"}
                return self.reply([("text", f"Level {3 - d} speaking before it launches. "),
                                   ("tool", agent["name"], agent_input(agent, f"QF-DEPTH {d-1}", names.get(d, f"chain depth {d-1}")))], "tool_use")
            return self.reply([("text", f"LEVEL-{3 - d}-FINAL child said: {last_tool_result(body)[:160]}")], "end_turn")
        if verb == "QF-LEAF":
            return self.leaf(turns)
        if verb == "QF-SLOW":
            if turns == 0:
                return self.reply([("text", "Sleeping. "), ("tool", "Bash", {"command": f"sleep {parts[1]}", "description": f"slow sleep {parts[1]} seconds"})], "tool_use")
            return self.reply([("text", "SLOW-FINAL slept.")], "end_turn")
        if verb == "QF-FAIL":
            final("REFUSED")
            return self.send_json(400, {"type": "error", "error": {"type": "invalid_request_error", "message": "QF stand-in refuses this request on purpose"}})
        if verb == "QF-SIX":
            if turns < 6:
                return self.reply([("tool", "Bash", {"command": "true", "description": f"call {turns + 1}"})], "tool_use")
            return self.reply([("text", "SIX-FINAL")], "end_turn")
        if verb == "QF-ROOMTOOL":
            if turns == 0:
                return self.reply([("tool", agent["name"], agent_input(agent, "QF-SLOW 5", "room tool sleeper", bg=True))], "tool_use")
            if turns == 1:  # the agent's launch reaches the app within a few hundred milliseconds
                return self.reply([("tool", "Bash", {"command": "sleep 1", "description": "let the room fill"})], "tool_use")
            if turns == 2:
                return self.reply([("tool", "mcp__qotafolio__room", {})], "tool_use")
            return self.reply([("text", "ROOMTOOL-FINAL the room tool answered.")], "end_turn")
        if verb == "QF-USAGETOOL":
            if turns == 0:
                return self.reply([("tool", "Bash", {"command": "true", "description": "an answer first"})], "tool_use")
            if turns == 1:
                return self.reply([("tool", "mcp__qotafolio__usage", json.loads(os.environ.get("QF_USAGE_INPUT", "{}")))], "tool_use")
            return self.reply([("text", "USAGETOOL-FINAL " + last_tool_result(body)[:200])], "end_turn")
        if verb == "QF-TEAM":
            if turns == 0:
                return self.reply([("tool", agent["name"], agent_input(agent, "QF-LEAF", "team leaf",
                                                                       extra={"name": "leafmate", "team_name": "qfteam"}))], "tool_use")
            return self.reply([("text", "TEAM-FINAL")], "end_turn")
        if verb == "QF-TEAM-AFTER":
            if turns == 0:
                return self.reply([("tool", agent["name"], agent_input(agent, "QF-LEAF", "team late leaf",
                                                                       extra={"name": "latemate", "team_name": "qfteam"}))], "tool_use")
            return self.reply([("text", "TEAM-AFTER-FINAL")], "end_turn")
        if PLAY["play"](self, line, body, turns, tools, agent):
            return
        return self.reply([("text", "Plain answer from the stand-in.")], "end_turn")

    def start_stream(self):
        self.send_response(200)
        self.send_header("content-type", "text/event-stream")
        self.send_header("cache-control", "no-cache")
        self.send_header("connection", "close")
        for name, value in limit_headers().items():
            self.send_header(name, value)
        self.end_headers()
        self.close_connection = True

    def event(self, kind, data):
        self.wfile.write(f"event: {kind}\ndata: {json.dumps(data)}\n\n".encode())
        self.wfile.flush()

    def message_start(self):
        self.event("message_start", {"type": "message_start", "message": {
            "id": f"msg_qf_{int(time.time()*1000)}", "type": "message", "role": "assistant", "model": self.model,
            "content": [], "stop_reason": None, "stop_sequence": None,
            "usage": {"input_tokens": self.input_tokens, "output_tokens": 1, "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0}}})

    def spent(self, out):
        with lock, open(os.path.join(DUMP, "usage.jsonl"), "a") as f:
            f.write(json.dumps({"k": self.k, "model": self.model, "input": self.input_tokens, "output": out}) + "\n")

    def finish(self, stop, out=20):
        self.spent(out)
        self.event("message_delta", {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": {"output_tokens": out}})
        self.event("message_stop", {"type": "message_stop"})

    def reply(self, blocks, stop):
        if stop == "end_turn" and blocks[0][0] == "text":
            final(blocks[0][1].split()[0])
        try:
            self.start_stream()
            self.message_start()
            for i, b in enumerate(blocks):
                if b[0] == "text":
                    self.event("content_block_start", {"type": "content_block_start", "index": i, "content_block": {"type": "text", "text": ""}})
                    self.event("content_block_delta", {"type": "content_block_delta", "index": i, "delta": {"type": "text_delta", "text": b[1]}})
                else:
                    self.event("content_block_start", {"type": "content_block_start", "index": i,
                                                       "content_block": {"type": "tool_use", "id": b[3] if len(b) > 3 else tid(i), "name": b[1], "input": {}}})
                    self.event("content_block_delta", {"type": "content_block_delta", "index": i,
                                                       "delta": {"type": "input_json_delta", "partial_json": json.dumps(b[2])}})
                self.event("content_block_stop", {"type": "content_block_stop", "index": i})
            self.finish(stop)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def leaf(self, turns):
        if turns > 0:
            return self.reply([("text", "LEAF-FINAL-ANSWER the leaf finished its tool call.")], "end_turn")
        try:
            self.start_stream()
            self.message_start()
            self.event("content_block_start", {"type": "content_block_start", "index": 0, "content_block": {"type": "thinking", "thinking": "", "signature": ""}})
            for j in range(3):
                self.event("content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "thinking_delta", "thinking": f"leaf thought {j}. "}})
                time.sleep(0.3)
            self.event("content_block_delta", {"type": "content_block_delta", "index": 0, "delta": {"type": "signature_delta", "signature": "c2lnbmF0dXJl"}})
            self.event("content_block_stop", {"type": "content_block_stop", "index": 0})
            self.event("content_block_start", {"type": "content_block_start", "index": 1, "content_block": {"type": "text", "text": ""}})
            for j in range(8):
                self.event("content_block_delta", {"type": "content_block_delta", "index": 1, "delta": {"type": "text_delta", "text": f"Leaf line {j}. "}})
                time.sleep(0.5)
            self.event("content_block_stop", {"type": "content_block_stop", "index": 1})
            self.event("content_block_start", {"type": "content_block_start", "index": 2,
                                               "content_block": {"type": "tool_use", "id": tid(), "name": "Bash", "input": {}}})
            for piece in ['{"command": "sleep 1; echo ', 'leaf-tool-ran', '", "description": "leaf echo after a second"}']:
                self.event("content_block_delta", {"type": "content_block_delta", "index": 2, "delta": {"type": "input_json_delta", "partial_json": piece}})
                time.sleep(0.2)
            self.event("content_block_stop", {"type": "content_block_stop", "index": 2})
            self.finish("tool_use")
        except (BrokenPipeError, ConnectionResetError):
            pass


if __name__ == "__main__":
    server = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    server.daemon_threads = True
    sys.stderr.write(f"mock listening on {PORT}\n")
    sys.stderr.flush()
    server.serve_forever()
