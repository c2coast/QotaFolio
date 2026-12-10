"""The stand-in's own MCP server, "docs", which tools/standin gives a cast's session: a stdio server with two
tools, search and fetch, that answer with made-up text. A recording holds MCP calls this way, with a result.
"""
import json, sys

TOOLS = [{"name": op, "description": f"{op} the project's documentation",
          "inputSchema": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]}} for op in ("search", "fetch")]
ANSWER = {"search": "3 pages match: Release checklist, Retry policy, Export format.", "fetch": "Retry policy. A failed request waits 2 s, then 4 s, then 8 s, and gives up."}

for line in sys.stdin:
    try:
        m = json.loads(line)
    except ValueError:
        continue
    method, id = m.get("method"), m.get("id")
    if id is None:
        continue
    if method == "initialize":
        result = {"protocolVersion": m["params"].get("protocolVersion", "2024-11-05"), "capabilities": {"tools": {}}, "serverInfo": {"name": "docs", "version": "1"}}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        result = {"content": [{"type": "text", "text": ANSWER.get(m["params"]["name"], "")}]}
    else:
        result = {}
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": id, "result": result}) + "\n")
    sys.stdout.flush()
