"""Time the isolated SwiftUI test app and sample only its own Kokoro process."""

import json
import os
from pathlib import Path
import subprocess
from threading import Timer
import time


def trial(source, early=False):
    """Time one fresh dashboard, including the test player's progress check."""
    result = dict(source=source, early=early, input_ms=[], queue_ms=[], play_ms=[], worker_ms=[], pids=[])
    started = time.monotonic()
    with subprocess.Popen(
        [".SampleUI.app/Contents/MacOS/SkydiveReader"],
        env=dict(os.environ, TIMED_INPUT=source, EARLY_READ="1" if early else "0"),
        stdout=subprocess.PIPE, text=True
    ) as app:
        timer = Timer(30, app.kill)
        timer.start()
        try:
            for line in app.stdout:
                if not line.startswith("EVENT "):
                    if "FAIL" in line:
                        raise RuntimeError(line)
                    continue
                _, event, uptime, pid = line.split()
                if event == "dashboard":
                    result["launch_ms"] = round((time.monotonic() - started) * 1000)
                    dashboard = float(uptime)
                    continue
                ms = round((float(uptime) - dashboard) * 1000)
                if event == "worker":
                    result["pids"].append(int(pid))
                if event in ("worker", "input", "queue", "play"):
                    result[event + "_ms"].append(ms)
                else:
                    result[event + "_ms"] = ms
                if (event == "ready" or (event == "play" and len(result["play_ms"]) == 1)
                        or (event == "input" and not early and len(result["input_ms"]) == 1)):
                    rss, cpu = subprocess.check_output(
                        ["ps", "-p", str(result["pids"][-1]), "-o", "rss=,time="], text=True).split()
                    result[event + "_rss_kib"] = int(rss)
                    result[event + "_cpu"] = cpu
                if event == "stopped":
                    for worker in result["pids"]:
                        if subprocess.run(["ps", "-p", str(worker), "-o", "pid="],
                                          stdout=subprocess.DEVNULL).returncode != 1:
                            raise RuntimeError("Worker still running after Stop")
            if app.wait() != 0 or "stopped_ms" not in result:
                raise RuntimeError(f"App failed or exceeded 30 seconds: {result}")
            if (len(result["pids"]) != 1 or not 0 <= result["worker_ms"][0] < result["input_ms"][0]
                    or result["ready_ms"] >= result["play_ms"][0]):
                raise RuntimeError(f"Expected a single preloaded worker: {result}")
            if early and result["queue_ms"][0] >= result["ready_ms"]:
                raise RuntimeError("Expected a read queued before readiness")
        finally:
            if app.poll() is None:
                app.kill()
            timer.cancel()
    return result


if __name__ == "__main__":
    with Path(".build/app-latency.jsonl").open("w") as output:
        for _ in range(3):
            for source, early in (("Short", False), ("Regular", False), ("Short", True)):
                record = json.dumps(trial(source, early))
                print(record, flush=True)
                print(record, file=output, flush=True)
