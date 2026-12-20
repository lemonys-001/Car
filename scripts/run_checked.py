"""Run a command with a timeout and expose its tail as a CI annotation on failure."""
import os
import re
import subprocess
import sys

if len(sys.argv) < 4 or sys.argv[2] != "--":
    raise SystemExit("usage: run_checked.py TIMEOUT_SECONDS -- COMMAND [ARGS...]")
timeout = int(sys.argv[1])
command = sys.argv[3:]
try:
    result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            timeout=timeout, check=False)
    output = result.stdout.decode("utf-8", errors="replace")
    code = result.returncode
except subprocess.TimeoutExpired as exc:
    raw = exc.stdout or b""
    output = raw.decode("utf-8", errors="replace") if isinstance(raw, bytes) else raw
    output += "\nCommand exceeded %d seconds.\n" % timeout
    code = 124
print(output, end="" if output.endswith("\n") else "\n", flush=True)
if not code and os.environ.get("RUN_CHECKED_STRICT") == "1":
    if re.search(r"(?m)^(?:SCRIPT ERROR|ERROR):", output):
        output += "\nRuntime error output detected despite zero exit status.\n"
        code = 1
if code:
    if os.environ.get("GITHUB_ACTIONS"):
        tail = output[-10000:].replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
        print("::error title=Game check failed::" + tail, flush=True)
    raise SystemExit(code if 0 < code < 256 else 1)
