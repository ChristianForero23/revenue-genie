"""Databricks REST calls: with the CLI and a profile (local) or with databricks-sdk (job).

It does not handle tokens: authentication belongs to the CLI profile or to the job identity.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import time
from pathlib import Path


def find_cli() -> str:
    """Current Databricks CLI: DATABRICKS_CLI, the WinGet installation or the first in PATH.
    The legacy pip CLI has no "api" command."""
    if os.environ.get("DATABRICKS_CLI"):
        return os.environ["DATABRICKS_CLI"]
    winget = Path(os.environ.get("LOCALAPPDATA", "")) / "Microsoft" / "WinGet" / "Packages"
    candidates = sorted(winget.glob("Databricks.DatabricksCLI_*/databricks.exe"))
    if candidates:
        return str(candidates[-1])
    in_path = shutil.which("databricks")
    if not in_path:
        raise RuntimeError("Databricks CLI not found")
    return in_path


def add_auth_argument(parser) -> None:
    parser.add_argument("--profile", default=os.environ.get("DATABRICKS_CONFIG_PROFILE"),
                        help="CLI profile (default: DATABRICKS_CONFIG_PROFILE). Without it, uses databricks-sdk")


class Client:
    def __init__(self, profile: str | None = None):
        self.profile = profile
        self.sdk = None
        if profile is None:
            from databricks.sdk import WorkspaceClient
            self.sdk = WorkspaceClient()

    def call(self, method: str, path: str, body: dict | None = None, params: dict | None = None) -> dict:
        if self.sdk is not None:
            return self.sdk.api_client.do(method, path, body=body, query=params) or {}
        if params:
            path += "?" + "&".join(f"{k}={v}" for k, v in params.items())
        command = [find_cli(), "api", method.lower(), path, "--profile", self.profile]
        tmp = None
        try:
            if body is not None:
                # A file avoids the command line length limit.
                import tempfile
                with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as f:
                    json.dump(body, f, ensure_ascii=False)
                    tmp = f.name
                command += ["--json", f"@{tmp}"]
            r = subprocess.run(command, capture_output=True, text=True, encoding="utf-8")
        finally:
            if tmp:
                os.unlink(tmp)
        if r.returncode != 0:
            raise RuntimeError((r.stderr or r.stdout).strip()[:1500])
        return json.loads(r.stdout or "{}")

    def execute(self, warehouse_id: str, sql: str, timeout_s: int = 900) -> dict:
        """Runs a statement and waits for it. Returns columns, rows, truncated and seconds."""
        start = time.time()
        r = self.call("POST", "/api/2.0/sql/statements", {
            "warehouse_id": warehouse_id, "statement": sql, "wait_timeout": "50s",
            "on_wait_timeout": "CONTINUE", "disposition": "INLINE", "format": "JSON_ARRAY",
        })
        while r["status"]["state"] in ("PENDING", "RUNNING"):
            if time.time() - start > timeout_s:
                self.call("POST", f"/api/2.0/sql/statements/{r['statement_id']}/cancel")
                raise TimeoutError(f"Statement cancelled after {timeout_s} s")
            time.sleep(5)
            r = self.call("GET", f"/api/2.0/sql/statements/{r['statement_id']}")
        if r["status"]["state"] != "SUCCEEDED":
            raise RuntimeError(json.dumps(r["status"], ensure_ascii=False))
        manifest = r.get("manifest", {})
        return {"columns": [c["name"] for c in manifest.get("schema", {}).get("columns", [])],
                "rows": (r.get("result") or {}).get("data_array") or [],
                "truncated": manifest.get("truncated", False),
                "seconds": round(time.time() - start, 1)}
