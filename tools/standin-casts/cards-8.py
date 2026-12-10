# Eight cards: moving the billing service to the new queue. Agents on every model and effort, two names that start alike,
# a run of file reads and edits, a context that reaches 100 % and is compacted, a long text that is still being written.
SCHEMA_TEXT = (
    "The old job payload is a flat object with the account id, the amount and a retry counter. The new queue wraps the same fields "
    "in an envelope with a topic, a version and a trace id, and moves the retry counter into the envelope's headers. That is the one "
    "change that matters, because the billing worker reads the counter from the payload today. If the worker is switched first, "
    "every job looks like a first attempt, and a job that failed twice would be tried three more times. The version field also "
    "needs a decision: the new queue refuses an envelope with no version, so every producer must send one before the switch. "
    "I checked the five producers. Three already send a version. The invoice producer sends none, and the refund producer sends "
    "the string \"1\" where the schema wants the number 1. Both are one-line changes, but both must land before the queue is turned on, "
    "or the first invoice of the day will be refused and go to the dead-letter topic. The trace id is optional and can wait."
)

CAST = {
    "main": "main",
    "files": {
        "src/queue/client.py": "import json\n\n\nclass QueueClient:\n    def __init__(self, url):\n        self.url = url\n\n    def send(self, topic, payload):\n        body = json.dumps({\"topic\": topic, \"payload\": payload})\n        return self._post(body)\n",
        "src/queue/retry.py": "def delay(attempt):\n    return 2 ** attempt\n",
        "src/queue/config.py": "URL = \"http://localhost:7070\"\nTIMEOUT = 5\n",
        "src/queue/topics.txt": "invoices\nrefunds\nreceipts\nreminders\nstatements\n",
        "docs/tickets.txt": "Q-101 Retries wait too long after the third failure\nQ-102 Ordering is not kept across two workers\nQ-103 Dead-letter topic has no owner\nQ-104 The trace id is dropped by the refund producer\nQ-105 Retry counter lives in the payload\nQ-106 A job can be delivered twice after a restart\n",
    },
    "agents": {
        "main": agent(
            "Move the billing service from the old job runner to the new queue. Have the pieces checked in parallel, and tell me what blocks the switch.",
            [say("Eight pieces, all independent of each other, so I will start all eight at once. "),
             launch("client", "Port the queue client", model="sonnet", effort="high"),
             launch("tests", "Review the queue client tests", model="haiku", effort="low"),
             launch("bench", "Review the queue client benchmarks", model="haiku", effort="low"),
             launch("tickets", "Summarise the open queue tickets"),
             launch("schema", "Check the message schema", model="sonnet", effort="medium"),
             launch("rollout", "Plan the rollout order", model="opus", effort="max"),
             launch("canary", "Check the canary health", model="haiku", effort="medium"),
             launch("owners", "Find the owner of each topic", model="sonnet", effort="low")],
            [say("All eight are back.\n\nTwo things block the switch:\n\n- the invoice and refund producers send no valid version, so the new queue would refuse their jobs\n- the retry counter has to move into the envelope's headers before the worker is switched\n\nThe rest is ready, and the rollout order is topics first, the worker last.")]),
        "client": agent(
            "Port src/queue/client.py to the new envelope: topic, version and trace id around the payload. Keep the retry delay in src/queue/retry.py as it is, and read the config first.",
            *at(300000,
                [say("I will read the client, the retry helper and the config before I change anything. "),
                 read("src/queue/client.py"), read("src/queue/retry.py"), read("src/queue/config.py")],
                [say("The client builds its body in one place, so the envelope is one edit. The URL moves to the new queue's address. "),
                 edit("src/queue/client.py", "{\"topic\": topic, \"payload\": payload}", "{\"topic\": topic, \"version\": 2, \"trace\": None, \"payload\": payload}"),
                 edit("src/queue/config.py", "7070", "7171")],
                [say("The client now sends the envelope and talks to the new queue. The retry helper is unchanged.")])),
        "tests": agent(
            "Review the tests for the queue client and list any that do not cover the envelope.",
            *at(2000,
                [say("Let me look at the tests folder first. "), bash("cd src/queue && ls")],
                [wait(3, "Run the client tests")],
                [say("None of the client tests covers the envelope yet. They only check the URL and the timeout, so they pass with the old body and the new one alike.")])),
        "bench": agent(
            "Review the benchmarks for the queue client and say whether the envelope makes sends slower.",
            *at(490000,
                [say("I will run the send benchmark with the envelope. "), wait(4, "Run the client benchmarks")],
                [say("The envelope adds about 40 bytes to each message and no measurable time. The benchmark shows 11,800 sends a second before and 11,750 after, which is inside the noise.")])),
        "tickets": agent(
            "Go through every open ticket about the queue in docs/tickets.txt and summarise them in a few lines.",
            [say("I will go through the open tickets one at a time. "), read("docs/tickets.txt"), ctx(999980)],
            [say("Unused: the context is compacted before this answer.")],
            resume=[[say("The tickets are summarised. Three are about retries (Q-101, Q-105, Q-106), two are about ordering and ownership (Q-102, Q-103), and one is about the trace id (Q-104). None of them blocks the switch by itself, but Q-105 is the retry counter that must move.")]]),
        "schema": agent(
            "Compare the old job payload with the new queue's envelope and say what the producers must change before the switch.",
            *at(600000,
                [think("The envelope has a version and the old payload has none. I should start with who sends what.", 0.2),
                 say(SCHEMA_TEXT, 0.25),
                 tool("ToolSearch", query="select:WebFetch,WebSearch", max_results=2)],
                [mcp("fetch", query="https://example.com/docs/queue-envelope")],
                [say("The invoice and refund producers must send a valid version before the switch. The other three are ready.")])),
        "rollout": agent(
            "Plan the order in which the topics and the worker move to the new queue, so that no job is lost.",
            *at(150000,
                [think("Topics can move one at a time. The worker reads all of them, so it has to move last. The counter has to be in the headers before that.", 0.2),
                 say("The order I would use: receipts first, because a lost receipt costs nothing, then reminders, statements, refunds, and invoices last. "),
                 wait(5, "Check the dependency order")],
                [say("The worker moves after the last topic, in one release, once the retry counter is in the headers.")])),
        "canary": agent(
            "Check that the canary on the new queue is healthy: ask its health address, then look at the queue folder.",
            *at(80000,
                [say("Asking the canary's health address. "), bash("echo https://example.com/health/queue")],
                [wait(5, "Poll the canary three times"), bash("cd src/queue && ls")],
                [say("The canary answered healthy each time, and the queue folder holds the four files I expected.")])),
        "owners": agent(
            "Find out who owns each topic in src/queue/topics.txt by searching the docs.",
            *at(50000,
                [say("Searching the docs for each topic's owner. "), mcp("search", query="topic owner invoices"), mcp("search", query="topic owner refunds")],
                [mcp("fetch", query="topic ownership table")],
                [say("Invoices, refunds and statements belong to the billing team. Receipts and reminders have no owner in the docs, which is ticket Q-103.")])),
    },
}
