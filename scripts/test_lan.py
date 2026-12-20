"""Run three real Godot instances and check LAN discovery, sync and disconnects."""
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import time

if len(sys.argv) not in (2, 3) or (len(sys.argv) == 3 and sys.argv[2] != "--allow-no-renderer"):
    raise SystemExit("usage: test_lan.py GODOT_EXECUTABLE [--allow-no-renderer]")
godot = sys.argv[1]
# Custom Godot builds compiled without any renderer print this diagnostic even
# in --headless mode. Official builds must pass without this exception.
allow_no_renderer = len(sys.argv) == 3
common = [godot, "--headless", "--path", "game", "--script", "res://tests/network_smoke.gd", "--"]
processes = []
with tempfile.TemporaryDirectory(prefix="flexdrive-lan-") as tmp:
    def launch(name, args):
        path = pathlib.Path(tmp) / (name + ".log")
        stream = path.open("wb")
        proc = subprocess.Popen(common + args, stdout=stream, stderr=subprocess.STDOUT)
        processes.append((name, proc, stream, path))
        return proc

    try:
        host = launch("host", ["host"])
        time.sleep(2)  # Give the host a chance to bind the discovery/game ports.
        abrupt = launch("manual-abrupt-client", ["client", "manual", "abort"])
        client = launch("discovery-client", ["client"])
        client.wait(timeout=45)
        abrupt.wait(timeout=45)
        host.wait(timeout=45)
    except subprocess.TimeoutExpired:
        print("LAN test timed out", flush=True)
    finally:
        for _, proc, _, _ in processes:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
        for _, _, stream, _ in processes:
            stream.close()

    outputs = {}
    for name, proc, _, path in processes:
        text = path.read_text(encoding="utf-8", errors="replace")
        outputs[name] = text
        print("\n--- %s (exit %s) ---\n%s" % (name, proc.returncode, text), flush=True)
    expected = {"host": 0, "manual-abrupt-client": -9, "discovery-client": 0}
    failures = [name for name, proc, _, _ in processes if proc.returncode != expected[name]]
    for name, text in outputs.items():
        checked = text.replace("ERROR: No renderers available.", "") if allow_no_renderer else text
        if re.search(r"(?m)^(?:SCRIPT ERROR|ERROR):", checked):
            failures.append(name + " runtime error")
    if failures:
        message = ", ".join(failures) + "\n" + "\n".join(
            "--- %s ---\n%s" % (name, text[-4500:]) for name, text in outputs.items())
        if os.environ.get("GITHUB_ACTIONS"):
            message = message.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
            print("::error title=LAN integration test failed::" + message, flush=True)
        raise SystemExit(1)
    print("Three-instance LAN integration tests passed.", flush=True)
