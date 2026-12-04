"""Import a ChatGPT data export into Honcho.

Reads the export (the .zip ChatGPT emails, or a conversations.json) from stdin,
so it can be streamed from another machine:

    ssh greyhavens honcho-import-chatgpt < chatgpt-export.zip

Each conversation becomes a session `chatgpt-<conversation id>` holding the
visible branch (current_node back to the root) as messages from the user and
AI peers, with their original timestamps. The AI peer is created with
observe_me off, so Honcho models only the user. Sessions that already have
messages are skipped, so re-running with a newer export adds only new chats.

Runs through honcho-admin: in the Honcho source tree, as the honcho user, with
the service's environment (AUTH_JWT_SECRET mints an admin token).
"""

import argparse
import datetime
import io
import json
import os
import re
import sys
import urllib.error
import urllib.request
import zipfile

# The working directory is Honcho's source tree (see honcho-admin).
sys.path.insert(0, os.getcwd())
from src.security import create_admin_jwt  # noqa: E402

MAX_CHARS = 24_000  # Honcho rejects messages over 25,000 characters
BATCH = 100  # messages per request, Honcho's maximum


def load_conversations(data: bytes) -> list[dict]:
    if data[:2] == b"PK":
        with zipfile.ZipFile(io.BytesIO(data)) as z:
            # conversations.json, or conversations-000.json, ... in big exports
            names = sorted(
                n
                for n in z.namelist()
                if re.search(r"(^|/)conversations(-\d+)?\.json$", n)
            )
            if not names:
                sys.exit("no conversations*.json in the zip")
            return [c for n in names for c in json.loads(z.read(n))]
    return json.loads(data)


def text_of(message: dict) -> str:
    content = message.get("content") or {}
    if content.get("content_type") not in ("text", "multimodal_text"):
        return ""  # code, tool output, reasoning, ...
    parts = [p for p in content.get("parts") or [] if isinstance(p, str)]
    return "\n".join(parts).strip()


def visible_messages(conv: dict) -> list[dict]:
    """The branch that was on screen, oldest first: user and assistant text only."""
    mapping = conv.get("mapping") or {}
    node_id, path = conv.get("current_node"), []
    while node_id and node_id in mapping:
        node = mapping[node_id]
        message = node.get("message")
        if message:
            path.append(message)
        node_id = node.get("parent")
    out = []
    for m in reversed(path):
        role = (m.get("author") or {}).get("role")
        meta = m.get("metadata") or {}
        if role not in ("user", "assistant") or meta.get("is_visually_hidden_from_conversation"):
            continue
        if role == "assistant" and m.get("recipient", "all") != "all":
            continue  # tool calls
        text = text_of(m)
        if text:
            out.append({"role": role, "text": text, "time": m.get("create_time") or conv.get("create_time")})
    return out


def iso(ts) -> str | None:
    if not ts:
        return None
    return datetime.datetime.fromtimestamp(float(ts), datetime.timezone.utc).isoformat()


class Api:
    def __init__(self, base: str, workspace: str):
        self.base = f"{base}/v3/workspaces/{workspace}"
        self.token = create_admin_jwt()

    def call(self, method: str, path: str, body=None):
        req = urllib.request.Request(
            self.base + path,
            method=method,
            data=None if body is None else json.dumps(body).encode(),
            headers={"Authorization": f"Bearer {self.token}", "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(req, timeout=120) as r:
                raw = r.read()
                return json.loads(raw) if raw else None
        except urllib.error.HTTPError as e:
            sys.exit(f"{method} {path}: {e.code} {e.read().decode(errors='replace')[:500]}")


def main():
    p = argparse.ArgumentParser(description="Import a ChatGPT export (on stdin) into Honcho.")
    p.add_argument("--url", default="http://127.0.0.1:8000", help="Honcho API")
    p.add_argument("--workspace", default="personal")
    p.add_argument("--peer", default="polar", help="the user peer (you)")
    p.add_argument("--ai-peer", default="chatgpt")
    p.add_argument("--since", help="only conversations started on/after YYYY-MM-DD")
    p.add_argument("--limit", type=int, help="import at most N conversations (newest first)")
    p.add_argument("--dry-run", action="store_true", help="count what would be imported; upload nothing")
    args = p.parse_args()

    if sys.stdin.isatty():
        sys.exit("pipe the export in: honcho-import-chatgpt < chatgpt-export.zip")
    convs = load_conversations(sys.stdin.buffer.read())
    if args.since:
        cutoff = datetime.datetime.fromisoformat(args.since).replace(tzinfo=datetime.timezone.utc).timestamp()
        convs = [c for c in convs if (c.get("create_time") or 0) >= cutoff]
    convs.sort(key=lambda c: c.get("create_time") or 0, reverse=True)
    if args.limit:
        convs = convs[: args.limit]

    api = None if args.dry_run else Api(args.url, args.workspace)
    if api:
        # Honcho models only the user; the AI peer's messages are context.
        api.call("POST", "/peers", {"id": args.ai_peer})
        api.call("PUT", f"/peers/{args.ai_peer}", {"configuration": {"observe_me": False}})

    totals = {"sessions": 0, "messages": 0, "skipped": 0, "empty": 0}
    for conv in convs:
        cid = conv.get("conversation_id") or conv.get("id") or ""
        session = "chatgpt-" + re.sub(r"[^a-zA-Z0-9_-]", "-", cid)
        msgs = visible_messages(conv)
        if not msgs:
            totals["empty"] += 1
            continue
        title = conv.get("title") or "(untitled)"
        if api:
            api.call("POST", "/sessions", {
                "id": session,
                "metadata": {"source": "chatgpt", "title": title, "chatgpt_id": cid},
                "peer_names": {args.peer: {}, args.ai_peer: {}},
            })
            existing = api.call("POST", f"/sessions/{session}/messages/list?size=1", {})
            if existing and existing.get("total"):
                totals["skipped"] += 1
                continue
            payload = []
            for m in msgs:
                peer = args.peer if m["role"] == "user" else args.ai_peer
                for i in range(0, len(m["text"]), MAX_CHARS):
                    payload.append({"peer_id": peer, "content": m["text"][i : i + MAX_CHARS], "created_at": iso(m["time"])})
            for i in range(0, len(payload), BATCH):
                api.call("POST", f"/sessions/{session}/messages", {"messages": payload[i : i + BATCH]})
        totals["sessions"] += 1
        totals["messages"] += len(msgs)
        print(f"{'would import' if args.dry_run else 'imported'} {len(msgs):4d} msg  {title[:70]}", flush=True)

    print(
        f"\n{'Dry run: ' if args.dry_run else ''}{totals['sessions']} conversation(s), "
        f"{totals['messages']} message(s); {totals['skipped']} already imported, "
        f"{totals['empty']} with no text, into workspace {args.workspace}."
    )


if __name__ == "__main__":
    main()
