"""What tools/standin does with --record: it makes a recording of a stand-in session, in the form the Room's tests read.

  A copy of the plugin, with a function `tee` and a call of it in its `take()`, hands each event the mod takes to a stand-in app
  (this file's server) at /v1/tee, one line for each event, in order: events.jsonl. The mod's own posts to
  /v1/session are the other file, posts.jsonl, one line for each post: when it was made, a pid, and its body.
  The tracked plugin does not change, and the copy is made new for every recording.
  The server answers as the app does when it is given a hub (tools/hub): it forwards each post to it and gives
  back its answer, so that the hub takes every post of the recording while it is made. With no hub, it answers
  every post with a seat that is not new.
  When the session has ended, the recording is made fit to keep: the session's id becomes `session-1`, and the
  working folder becomes /private/tmp/qf-room-mod/work, as in the recordings that exist. The recording is
  refused if a path of this Mac is left in it.
  `cut` is not written here. checks/room.test.mjs and checks/room-recordings.test.mjs find each post's cut when they run with QF_RECORD_CUTS=1.
"""
import http.client, json, os, re, shutil, socket, socketserver, threading, time
from http.server import BaseHTTPRequestHandler

TEE = """
let teed: Promise<void> = Promise.resolve()
function tee($: any, h: Hub, e: Event): void {
  teed = teed.then(async () => {
    const s: any = await h.socket
    if ('refused' in s) return
    await $.http.fetch('http://qotafolio/v1/tee', { method: 'POST', socketPath: s.path, headers: { 'content-type': 'application/json' }, body: JSON.stringify(e), timeoutMs: 2000 })
  }).catch(() => {})
}
"""
FIXED_CWD = "/private/tmp/qf-room-mod/work"


def plugin_copy(src, dst):
    """A copy of the plugin whose take() hands every event to the stand-in app."""
    shutil.copytree(src, dst, symlinks=True)
    path = f"{dst}/mod/register.ts"
    text = open(path).read()
    anchor = "/** Takes one event into the Room and posts what changed."
    call = "  if (!hub) return []\n"
    if text.count(anchor) != 1 or text.count(call) != 1:
        raise SystemExit("standin: register.ts has changed: --record does not know where to put its tee. See tools/standin-record.py.")
    text = text.replace(anchor, TEE.lstrip("\n") + "\n" + anchor).replace(call, call + "  tee($, hub, e)\n")
    open(path, "w").write(text)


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
            if not hub:
                return self.reply(200, b'{"seat":"known"}')
            c = Unix(hub)
            c.request(self.command, self.path, body=body, headers={"content-type": "application/json"} if body else {})
            r = c.getresponse()
            self.reply(r.status, r.read(), r.getheader("content-type") or "text/plain")

        def do_GET(self):
            self.forward()

        def do_POST(self):
            raw = self.rfile.read(int(self.headers.get("content-length") or 0))
            if self.path.endswith("/tee"):
                with lock:
                    events.write(raw.decode() + "\n")
                    events.flush()
                return self.reply(200, b"{}")
            if self.path.endswith("/session"):
                with lock:
                    posts.write(json.dumps({"at": int(time.time() * 1000), "pid": 1000, "body": json.loads(raw)}) + "\n")
                    posts.flush()
            self.forward(raw)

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
    ids = set()
    for name in ("events.jsonl", "posts.jsonl"):
        path = f"{folder}/{name}"
        text = open(path).read()
        if name == "posts.jsonl":
            ids |= {json.loads(l)["body"]["session"]["id"] for l in text.splitlines()}
        for real in sorted({work, os.path.realpath(work), re.sub(r"^/private", "", os.path.realpath(work))}, key=len, reverse=True):
            text = text.replace(real, FIXED_CWD)
        # Claude Code's own folder for a session's output names the working folder with its dashes.
        text = re.sub(r"-private-tmp-qf-standin-[\w-]*?-work", "-private-tmp-qf-room-mod-work", text)
        open(path, "w").write(text)
    for name in ("events.jsonl", "posts.jsonl"):
        path = f"{folder}/{name}"
        text = open(path).read()
        for sid in ids:
            text = text.replace(sid, "session-1")
        open(path, "w").write(text)
    if len(ids) != 1:
        raise SystemExit(f"standin: the recording holds {len(ids)} sessions, not one.")
    left = [m for name in ("events.jsonl", "posts.jsonl") for m in re.findall(r"/(?:Users|home|private/var|var/folders)/[\w./-]*|qf-standin-[\w.-]*", open(f"{folder}/{name}").read())]
    if left:
        raise SystemExit(f"standin: the recording still holds {left[0]}.")
