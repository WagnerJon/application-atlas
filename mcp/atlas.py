"""Application Atlas local MCP server. Python 3.8+, standard library only."""
import datetime as dt
import json
import os
from pathlib import Path
import sys
import tempfile
import uuid

ROOT = Path.home() / "Library/Application Support/ApplicationAtlas"
STATUSES = ["Draft", "Awaiting response", "Response received", "Interview", "Offer", "Rejected", "Withdrawn"]
DEFAULTS = [{"id": name, "name": name} for name in ("Job", "PhD")]
EPOCH = dt.datetime(2001, 1, 1, tzinfo=dt.timezone.utc)


def snapshot():
    path = ROOT / "applications.json"
    if not path.exists():
        return [], DEFAULTS
    data = json.loads(path.read_text())
    if isinstance(data, list):
        categories = DEFAULTS + [{"id": k, "name": k} for k in sorted({a["kind"] for a in data} - {"Job", "PhD"})]
        return data, categories
    if data["version"] not in (2, 3):
        raise ValueError("Unsupported Atlas database version")
    return data["applications"], [{"id": c["id"], "name": c["name"]} for c in data["categories"]]


def day(value):
    if value is not None:
        return (EPOCH + dt.timedelta(seconds=value)).astimezone().date().isoformat()


def tool(name, description, properties, required=()):
    return dict(name=name, description=description, inputSchema=dict(type="object", properties=properties,
                required=list(required), additionalProperties=False))


STRING = {"type": "string"}
FIELDS = {k: STRING for k in ("organization", "role", "location", "url", "category", "sentDate")}
FIELDS["status"] = {"type": "string", "enum": STATUSES}
TOOLS = [
    tool("list_applications", "List saved applications with current status and dated journey. Optionally search organization, role or location.", {"query": STRING}),
    tool("list_categories", "List category IDs and display names.", {}),
    tool("add_application", "Queue a new Atlas tracker record. Use a category ID from list_categories. Default status is Draft. Supply sentDate as YYYY-MM-DD when known.", FIELDS, ("role", "organization")),
]


def call(name, args):
    records, categories = snapshot()
    spec = next((t["inputSchema"] for t in TOOLS if t["name"] == name), None)
    if not spec or not isinstance(args, dict) or set(args) - spec["properties"].keys() or any(not isinstance(v, str) for v in args.values()):
        raise ValueError("Unknown tool or invalid arguments")
    if name == "list_categories":
        return categories
    if name == "list_applications":
        query = args.get("query", "").casefold()
        result = []
        for record in records:
            row = {k: record.get(k) for k in ("id", "organization", "role", "location", "kind", "status", "url")}
            if not any(query in (row[k] or "").casefold() for k in ("organization", "role", "location")):
                continue
            row.update(sentDate=day(record.get("sentDate")), deadline=day(record.get("deadline")),
                       history=[{"status": e["status"], "date": day(e.get("date"))} for e in
                                record.get("statusHistory") or [{"status": row["status"]}]])
            result.append(row)
        return result
    args = {k: v.strip() for k, v in args.items()}
    if not all(args.get(k) for k in spec["required"]):
        raise ValueError("Role and organization are required")
    args.setdefault("category", categories[0]["id"])
    args.setdefault("status", "Draft")
    if args["category"] not in {c["id"] for c in categories} or args["status"] not in STATUSES:
        raise ValueError("Unknown status or category")
    if "sentDate" in args:
        date = dt.date.fromisoformat(args["sentDate"])
        if date.isoformat() != args["sentDate"]:
            raise ValueError("Use YYYY-MM-DD for sentDate")
        args["sentDate"] = (dt.datetime.combine(date, dt.time(12)).astimezone() - EPOCH).total_seconds()
    inbox = ROOT / "MCP Inbox"
    inbox.mkdir(parents=True, exist_ok=True, mode=0o700)
    identifier = str(uuid.uuid4())
    with tempfile.NamedTemporaryFile(mode="w", dir=inbox, delete=False) as pending:
        json.dump(dict(args, id=identifier), pending)
    os.replace(pending.name, inbox / (identifier + ".json"))
    return {"id": identifier, "result": "Queued for import when Application Atlas is open."}


def serve():
    for line in sys.stdin:
        ident = None
        try:
            request = json.loads(line)
            if not isinstance(request, dict):
                raise ValueError("Expected a JSON-RPC object")
            if "id" not in request:
                continue
            ident = request["id"]
            method = request.get("method")
            if method == "initialize":
                result = dict(protocolVersion="2024-11-05", capabilities={"tools": {}}, serverInfo={"name": "application-atlas", "version": "1.0"})
            elif method == "ping":
                result = {}
            elif method == "tools/list":
                result = {"tools": TOOLS}
            elif method == "tools/call":
                try:
                    params = request["params"]
                    value = call(params["name"], params.get("arguments", {}))
                    result = {"content": [{"type": "text", "text": json.dumps(value, ensure_ascii=False)}]}
                except (ValueError, KeyError, TypeError, OSError, IndexError) as error:
                    result = {"isError": True, "content": [{"type": "text", "text": str(error)}]}
            else:
                raise LookupError("Method not found")
            response = {"result": result}
        except (ValueError, LookupError) as error:
            response = {"error": {"code": -32601 if isinstance(error, LookupError) else -32600, "message": str(error)}}
        print(json.dumps(dict(response, jsonrpc="2.0", id=ident)), flush=True)


if __name__ == "__main__":
    serve()
