#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/module-cache
source scripts/toolchain.sh
swiftc -parse-as-library "${SWIFT_FLAGS[@]}" Sources/{Models,Categories,Backup,MapLocations}.swift Tests/MCPImportTests.swift -o build/mcp-import-tests
python3 - <<'PY'
import os, json, tempfile, subprocess
from pathlib import Path
with tempfile.TemporaryDirectory() as root:
    env = dict(os.environ, HOME=root)
    def rpc(method, params=None):
        msg = dict(jsonrpc="2.0", id=1, method=method, params=params or {})
        reply = subprocess.check_output(["python3", "mcp/atlas.py"], input=json.dumps(msg)+"\n", text=True, env=env)
        return json.loads(reply)["result"]
    def tool(name, args):
        result = rpc("tools/call", {"name": name, "arguments": args})
        return json.loads(result["content"][0]["text"])
    assert "tools" in rpc("initialize")["capabilities"]
    assert len(rpc("tools/list")["tools"]) == 3
    assert tool("list_applications", {}) == []
    record = tool("add_application", dict(role="Researcher", organization="Example University", category="PhD", status="Interview", sentDate="2026-11-20"))
    subprocess.run(["build/mcp-import-tests", str(Path(root)/"Library/Application Support/ApplicationAtlas")], check=True)
    rows = tool("list_applications", {"query":"example"})
    assert len(rows)==1 and rows[0]["id"].lower()==record["id"] and rows[0]["sentDate"]=="2026-11-20"
    print("PASS: MCP initialization, tool discovery, creation, native import and status lookup")
PY
