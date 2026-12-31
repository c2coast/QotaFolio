"""What tools/standin does with --record: it makes a recording of a stand-in session, in the form the Room's tests read.

  A copy of the plugin, fitted with a tee in its hub.ts, keeps each event the mod's Room takes, and each list of the
  session's limits the mod is given (`measure`), and sends those it kept since the last post inside the next post, as
  `tee`, with `want`, the agents whose lines the mod was asked for when it made the post. The Room's events include
  Claude Code's list of agents, the `roster` the mod reads just before each post, so a post carries the events up to
  its own roster. A stand-in app, this file's server, takes `tee` out of each post into events.jsonl, in order, and
  writes the post to posts.jsonl: when it came, a pid, `want`, its body, and the app's answer, or null when the answer
  was not 200. `want` is the last answer's, except after a post whose answer did not come within its wait. The events
  ride in the posts because a post in flight holds the session's exit, and a request of its own would not.
  The tracked plugin does not change, and the copy is made new for every recording.
  The server forwards each post to the app's real hub, tools/hub, and gives back its answer, so that the answers that
  want an agent's lines are the app's own.
  When the session has ended, the recording is made fit to keep: the session's id becomes `session-1`, each turn's
  id `turn-1`, `turn-2` and on, in the order in which the posts first say them, and the
  working folder becomes /private/tmp/qf-room-mod/work, as in the recordings that exist, with the session's own folder above it. The recording is refused if
  a path of this Mac is left in it.
"""
import http.client, json, os, re, shutil, socket, socketserver, threading, time
from http.server import BaseHTTPRequestHandler

FIXED_CWD = "/private/tmp/qf-room-mod/work"


def plugin_copy(src, dst):
    """A copy of the plugin whose posts carry every event its Room took, and every list of limits its hub was given,
    since the post before."""
    shutil.copytree(src, dst, symlinks=True)
    path = f"{dst}/mod/hub.ts"
    text = open(path).read()
    anchors = {
        "export function hubOf($: any, room: Room, work: Work, session: Promise<Session>): Hub {\n":
            "  const took = room.take.bind(room)\n  room.take = e => (TEED.push(JSON.parse(JSON.stringify(e))), took(e))\n",
        "export function noteLimits($: any, hub: Hub, rateLimits: unknown): void {\n":
            "  TEED.push({ t: Date.now(), ev: 'measure', rateLimits: JSON.parse(JSON.stringify(rateLimits ?? null)) })\n",
        "      body: bodyOf({ session: said, agents, ...(work.length > 0 && { work }) }),\n":
            "      body: bodyOf({ session: said, agents, ...(work.length > 0 && { work }), tee: TEED.splice(0), want: [...hub.want] } as any),\n",
    }
    if any(text.count(anchor) != 1 for anchor in anchors):
        raise SystemExit("standin: hub.ts has changed: --record does not know where to put its tee. See tools/standin-record.py.")
    for anchor, change in anchors.items():
        text = text.replace(anchor, change if "bodyOf" in anchor else anchor + change)
    open(path, "w").write(text + "\nconst TEED: unknown[] = [] // the recorder's tee: the events since the last post\n")


class Unix(http.client.HTTPConnection):
    def __init__(self, path):
        super().__init__("qotafolio")
        self.path = path

    def connect(self):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(5)
        self.sock.connect(self.path)


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True

    def get_request(self):
        request, _ = super().get_request()
        return request, ("local", 0)


def serve(folder, listen, hub):
    """Starts the stand-in app on `listen`, writing into `folder`. Returns a function that stops it."""
    os.makedirs(folder, exist_ok=True)
    events, posts, lock = open(f"{folder}/events.jsonl", "w"), open(f"{folder}/posts.jsonl", "w"), threading.Lock()

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):
            pass

        def reply(self, code, data, ctype="application/json"):
            self.send_response(code)
            self.send_header("content-type", ctype)
            self.send_header("content-length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def forward(self, body=None):
            c = Unix(hub)
            c.request(self.command, self.path, body=body, headers={"content-type": "application/json"} if body else {})
            r = c.getresponse()
            data = r.read()
            self.reply(r.status, data, r.getheader("content-type") or "text/plain")
            return r.status, data

        def do_GET(self):
            self.forward()

        def do_POST(self):
            raw = self.rfile.read(int(self.headers.get("content-length") or 0))
            if not self.path.endswith("/session"):
                return self.forward(raw)
            at = int(time.time() * 1000)
            body = json.loads(raw)
            teed, want = body.pop("tee", []), body.pop("want", [])
            status, data = self.forward(json.dumps(body).encode())
            with lock:
                events.write("".join(json.dumps(e, separators=(",", ":")) + "\n" for e in teed))
                events.flush()
                posts.write(json.dumps({"at": at, "pid": 1000, "want": want, "body": body, "answer": json.loads(data) if status == 200 else None}) + "\n")
                posts.flush()

    if os.path.exists(listen):
        os.remove(listen)
    server = Server(listen, Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()

    def stop():
        server.shutdown()
        events.close()
        posts.close()

    return stop


def fit_to_keep(folder, work):
    """Makes the recording of `folder` a recording to keep, or refuses it."""
    ids, turns = set(), {}
    for name in ("events.jsonl", "posts.jsonl"):
        path = f"{folder}/{name}"
        text = open(path).read()
        if name == "posts.jsonl":
            bodies = [json.loads(l)["body"] for l in text.splitlines()]
            ids |= {body["session"]["id"] for body in bodies}
            for turn in (turn["turn"] for body in bodies for turn in body.get("work", [])):
                turns.setdefault(turn, f"turn-{len(turns) + 1}")
        for real in sorted({work, os.path.realpath(work), re.sub(r"^/private", "", os.path.realpath(work))}, key=len, reverse=True):
            text = text.replace(real, FIXED_CWD).replace(os.path.dirname(real), os.path.dirname(FIXED_CWD))
        # Claude Code's own folder for a session's output names the working folder with its dashes.
        text = re.sub(r"-private-tmp-qf-run-standin-[\w-]*?-work", "-private-tmp-qf-room-mod-work", text)
        open(path, "w").write(text)
    for name in ("events.jsonl", "posts.jsonl"):
        path = f"{folder}/{name}"
        text = open(path).read()
        for sid in ids:
            text = text.replace(sid, "session-1")
        for turn, name in turns.items():
            text = text.replace(turn, name)
        open(path, "w").write(text)
    if len(ids) != 1:
        raise SystemExit(f"standin: the recording holds {len(ids)} sessions, not one.")
    left = [m for name in ("events.jsonl", "posts.jsonl") for m in re.findall(r"/(?:Users|home|private/var|var/folders)/[\w./-]*|qf-run[.-][\w.-]*", open(f"{folder}/{name}").read())]
    if left:
        raise SystemExit(f"standin: the recording still holds {left[0]}.")
