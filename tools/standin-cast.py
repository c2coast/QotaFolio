"""The words a cast is written in, and what a cast says about its own end. A cast is a Python file in
tools/standin-casts/ that sets CAST; tools/standin runs one as `tools/standin cast <name>`. The stand-in model
plays it: standin-play.py says how, and tools/standin's head says how a recording is made from it.

A cast is {"main": key, "agents": {key: agent}, "files": {path: text}}. `files` are written into the session's
working folder before it starts. An agent is `agent(prompt, turn, turn, ...)`. Its prompt is what it is asked, and
the first user text that holds it picks the agent's script, so every prompt in a cast is different, and no prompt
is inside another. The main loop's prompt is typed as the person's. A turn is one model answer: a list of blocks,
and every tool block in it runs at once. The answer after the last tool block is the next turn. The last turn of
an agent holds only `say` blocks: that is its final answer. It may hold one `fail` block instead.

  say(text, pace)        a text block. With a pace, the text comes in pieces of 70 characters, `pace` seconds apart.
  think(text, pace)      a thinking block, in the same way.
  wait(seconds, desc)    a Bash call that takes that long.
  bash(command, desc)    a Bash call. Without desc the command is its caption. bg=True runs it in the background.
  read(path) edit(path, old, new) write(path, text)   the file tools. A path is relative to the working folder.
  mcp(op, **input)       a call of the stand-in's own MCP server, "docs": mcp__docs__<op>. Its answer is made up.
  launch(key, desc, model=, effort=, name=, bg=)   an Agent call, with the prompt of agent `key`.
  stop(key)              TaskStop of the background agent that `launch(key, ..., bg=True)` started.
  send(to, text)         SendMessage to a named agent.
  send_id(key, text)     SendMessage to the background agent that `launch(key, ..., bg=True)` started, by its id: a resume.
  workflow(name, key, ...)   a Workflow call, whose script runs the agents of those keys at once, each with its prompt.
  ctx(tokens)            the whole context of this request, in tokens: 10 000 is 1 % of the window.
  at(tokens, turn, ...)  the turns, each with that context: agent(prompt, *at(490000, turn, turn)).
  fail(kind)             the request fails: "400" for a plain refusal, "limit" for a plan's usage limit.
  pause(seconds)         the model is slow to answer.

An agent may carry `resume=[turn, ...]`: what it does after its context was compacted (a ctx of 100 %).
"""


def say(text, pace=0.0):
    return {"k": "say", "text": text, "pace": pace}


def think(text, pace=0.0):
    return {"k": "think", "text": text, "pace": pace}


def tool(name, **input):
    return {"k": "tool", "name": name, "input": input}


def bash(command, desc=None, bg=False):
    return tool("Bash", command=command, **({"description": desc} if desc else {}), **({"run_in_background": True} if bg else {}))


def wait(seconds, desc=None, bg=False):
    """A Bash call that takes that long. Claude Code refuses a long `sleep` of its own, so a long wait is Python's."""
    return bash(f"sleep {seconds}" if seconds <= 4 else f"python3 -c 'import time; time.sleep({seconds})'", desc, bg)


def read(path):
    return tool("Read", file_path=path)


def edit(path, old, new):
    return tool("Edit", file_path=path, old_string=old, new_string=new)


def write(path, text):
    return tool("Write", file_path=path, content=text)


def mcp(op, **input):
    return tool(f"mcp__docs__{op}", **input)


def launch(key, desc, model=None, effort=None, name=None, bg=False):
    return {"k": "launch", "key": key, "desc": desc, "model": model, "effort": effort, "name": name, "bg": bg}


def stop(key):
    return {"k": "stop", "key": key}


def send(to, text):
    return tool("SendMessage", to=to, message=text, summary=text[:40])


def send_id(key, text):
    return {"k": "sendid", "key": key, "text": text}


def workflow(name, *keys):
    return {"k": "workflow", "name": name, "keys": keys}


def ctx(tokens):
    return {"k": "ctx", "tokens": tokens}


def fail(kind="400"):
    return {"k": "fail", "kind": kind}


def pause(seconds):
    return {"k": "pause", "seconds": seconds}


def at(tokens, *turns):
    """The turns, each with its context set to `tokens`: the agent's context stays there as it works."""
    return [(t if isinstance(t, list) else [t]) + [ctx(tokens)] for t in turns]


def agent(prompt, *turns, resume=None):
    return {"prompt": prompt, "turns": [t if isinstance(t, list) else [t] for t in turns],
            "resume": [t if isinstance(t, list) else [t] for t in resume] if resume else None}


def check(cast):
    """Says what is wrong with a cast: a prompt that is another's, or a launch of an agent it does not have."""
    agents = cast["agents"]
    prompts = {k: a["prompt"] for k, a in agents.items()}
    for a, pa in prompts.items():
        for b, pb in prompts.items():
            if a != b and pa in pb:
                raise SystemExit(f"cast: the prompt of {a} is inside the prompt of {b}")
    for k, a in agents.items():
        for turn in a["turns"] + (a["resume"] or []):
            for block in turn:
                if block["k"] in ("launch", "stop", "sendid") and block["key"] not in agents:
                    raise SystemExit(f"cast: {k} names {block['key']}, which is no agent")
                for key in block["keys"] if block["k"] == "workflow" else ():
                    if key not in agents:
                        raise SystemExit(f"cast: {k} names {key}, which is no agent")
    if cast["main"] not in agents:
        raise SystemExit("cast: the main loop is no agent")


def ends(cast):
    """The first words of the final answers a cast gives when it ends as written, with their counts: what
    dump/finals.log must hold. A failing agent counts REFUSED. A stopped agent gives no answer."""
    words = {}
    for a in cast["agents"].values():
        last = [b for b in (a["resume"] or a["turns"])[-1] if b["k"] != "ctx"]
        word = "REFUSED" if last[0]["k"] == "fail" else last[0]["text"].split()[0] if all(b["k"] == "say" for b in last) else None
        if word:
            words[word] = words.get(word, 0) + 1
    return words
