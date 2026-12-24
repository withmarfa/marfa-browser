#!/usr/bin/env python3
"""Measures how fast a Debug build of the app shows Home, and what it costs while nothing changes.

    MARFA_API_URL=... MARFA_API_KEY=... Scripts/measure-app.py <path to Marfa Browser.app> [launch] [rest]

`launch` opens the app three times and gives the median time from the start of the process to the first row Home draws,
with the time of each step before it. It is over budget past 1 second. `rest` waits until the copy has caught up with its
Marfa, then gives the average CPU of the next 5 minutes, over budget at 2% of one core, and how much the memory grew.
With neither named, it measures both.

The two variables name a throwaway Marfa, never a person's: the app fills a local copy from it and may write to it. Fill
it with as many items as you want to measure against, and leave it alone meanwhile. The app opens once first, which is
not measured, so that its copy is full.

The app opens in the background and stops as soon as it is measured, or when Control-C or a SIGTERM stops the script.
The script stops only the copy it opened, and opens none while another copy of the same build runs, because the two
share their settings and local copies.

It exits 1 when a figure is over budget, and 2 when it cannot measure.
"""

import ctypes
import datetime
import json
import os
import plistlib
import signal
import statistics
import struct
import subprocess
import sys
import threading
import time

LAUNCHES = 3
LAUNCH_BUDGET = 1.0
REST_SECONDS = 5 * 60
REST_BUDGET = 2.0
FILL_LIMIT = 5 * 60
OPEN_LIMIT = 30
FIND_LIMIT = 5

# The names are those of `LaunchSignposts` in BrowserCore, in the order of a launch.
STEPS = ["Open copy", "Open copy end", "Home asked", "Home read", "Home drawn"]
DRAWN = STEPS[-1]
CAUGHT_UP = "Caught up"

NOT_CAUGHT_UP = f"""the app did not catch up with its Marfa within {FILL_LIMIT // 60} minutes. Check that:
  - the Marfa at MARFA_API_URL answers
  - MARFA_API_KEY is a key of that Marfa with the owner's access
  - that Marfa is not too old for the marfa-swift release the app is built with
If all three hold, the Marfa may be too large to copy in that time. Run this again: the copy goes on where it stopped."""


class CannotMeasure(Exception):
    pass


class Signposts:
    """The launch signposts of every process of one app, from when it is made until it is closed."""

    def __init__(self, bundle_id):
        predicate = f"subsystem == '{bundle_id}' AND category == 'Launch'"
        self.log = subprocess.Popen(
            ["/usr/bin/log", "stream", "--signpost", "--style", "ndjson", "--predicate", predicate],
            stdout=subprocess.PIPE, text=True)
        # The first line says that the stream has started.
        self.log.stdout.readline()
        self.seen = {}
        self.changed = threading.Condition()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        for line in self.log.stdout:
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if "signpostName" not in entry:
                continue
            name = entry["signpostName"] + (" end" if entry["signpostType"] == "end" else "")
            when = datetime.datetime.strptime(entry["timestamp"], "%Y-%m-%d %H:%M:%S.%f%z").timestamp()
            with self.changed:
                self.seen.setdefault(entry["processID"], {})[name] = when
                self.changed.notify_all()

    def wait(self, pid, name, limit, late):
        """The time each step of `pid` was marked, once `name` is among them, or `late` as the error past the limit."""
        end = time.monotonic() + limit
        with self.changed:
            while name not in self.seen.get(pid, {}):
                if not self.changed.wait(timeout=min(1, max(0, end - time.monotonic()))):
                    if not is_running(pid):
                        raise CannotMeasure(f"the app quit before '{name}'")
                    if time.monotonic() >= end:
                        raise CannotMeasure(late)
            return dict(self.seen[pid])

    def close(self):
        self.log.terminate()
        self.log.wait()


class App:
    def __init__(self, path):
        self.path = os.path.realpath(path)
        try:
            with open(f"{self.path}/Contents/Info.plist", "rb") as handle:
                info = plistlib.load(handle)
        except OSError as error:
            raise CannotMeasure(f"{path} is not an app: {error.strerror}") from error
        self.bundle_id = info["CFBundleIdentifier"]
        self.executable = info["CFBundleExecutable"]
        # A Release build takes no key from its environment, so it would open the person's own Marfa.
        if not self.bundle_id.endswith(".debug"):
            raise CannotMeasure(f"{path} is not a Debug build")
        self.is_open = False
        self.pid = None

    def running(self):
        """The process ID and path of each running copy of this build, wherever it is."""
        found = {}
        inside = f"/Contents/MacOS/{self.executable}"
        listed = subprocess.run(["ps", "-axo", "pid=,comm="], capture_output=True, text=True, check=True).stdout
        for line in listed.splitlines():
            pid, command = line.strip().split(maxsplit=1)
            if not command.endswith(inside):
                continue
            path = command.removesuffix(inside)
            try:
                with open(f"{path}/Contents/Info.plist", "rb") as handle:
                    if plistlib.load(handle)["CFBundleIdentifier"] == self.bundle_id:
                        found[int(pid)] = path
            except OSError:
                continue
        return found

    def open(self):
        """Opens the app behind the other windows, and returns its process ID."""
        for pid, path in self.running().items():
            raise CannotMeasure(f"quit the copy that is already open first: process {pid}, {path}")
        self.is_open = True
        # `open` hands its own environment on, so the key is in no command line.
        subprocess.run(["open", "-g", "-n", self.path], check=True)
        self.pid = self.find(OPEN_LIMIT)
        if self.pid is None:
            raise CannotMeasure("the app did not open")
        return self.pid

    def find(self, limit):
        """The process ID of the copy at this path, which appears a moment after `open` returns."""
        end = time.monotonic() + limit
        while time.monotonic() < end:
            for pid, path in self.running().items():
                if os.path.realpath(path) == self.path:
                    return pid
            time.sleep(0.05)
        return None

    def stop(self):
        """Stops the copy that `open` opened, even when a signal ended `open` before it knew the process ID."""
        if self.is_open:
            pid = self.pid or self.find(FIND_LIMIT)
            if pid is not None:
                stop(pid)
        self.is_open = False
        self.pid = None


def is_running(pid):
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return True


def stop(pid):
    for number in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.kill(pid, number)
        except ProcessLookupError:
            return
        end = time.monotonic() + 10
        while time.monotonic() < end:
            if not is_running(pid):
                return
            time.sleep(0.1)


def started(pid):
    """When the process started, to the microsecond, which `ps` gives only to the second."""
    info = ctypes.create_string_buffer(136)  # struct proc_bsdinfo
    libproc = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
    if libproc.proc_pidinfo(pid, 3, ctypes.c_uint64(0), info, len(info)) != len(info):
        raise CannotMeasure(f"cannot read when the app started: {os.strerror(ctypes.get_errno())}")
    seconds, microseconds = struct.unpack_from("QQ", info, 120)
    return seconds + microseconds / 1_000_000


def usage(pid):
    """The CPU time in seconds the process has used, and its memory in megabytes."""
    fields = subprocess.run(
        ["ps", "-o", "time=,rss=", "-p", str(pid)], capture_output=True, text=True, check=False).stdout.split()
    if not fields:
        raise CannotMeasure("the app quit while it was measured")
    seconds = 0.0
    for part in fields[0].split(":"):
        seconds = seconds * 60 + float(part)
    return seconds, int(fields[1]) / 1024


def fill(app, signposts):
    print("opening the app once, so that its copy is full")
    signposts.wait(app.open(), CAUGHT_UP, FILL_LIMIT, NOT_CAUGHT_UP)
    app.stop()


def measure_launch(app, signposts):
    runs = []
    for number in range(1, LAUNCHES + 1):
        pid = app.open()
        start = started(pid)
        marked = signposts.wait(pid, DRAWN, OPEN_LIMIT, f"Home drew no row within {OPEN_LIMIT} seconds")
        app.stop()
        runs.append({step: marked[step] - start for step in STEPS if step in marked})
        print(f"launch {number}: " + steps(runs[-1]))
    middle = {
        step: statistics.median(run[step] for run in runs) for step in STEPS if all(step in run for run in runs)}
    print("launch median: " + steps(middle))
    return verdict("launch", middle[DRAWN] <= LAUNCH_BUDGET, f"{middle[DRAWN]:.2f} s", f"{LAUNCH_BUDGET:g} s")


def steps(run):
    return ", ".join(f"{step} {seconds:.2f} s" for step, seconds in run.items())


def measure_rest(app, signposts):
    pid = app.open()
    signposts.wait(pid, CAUGHT_UP, FILL_LIMIT, NOT_CAUGHT_UP)
    before, memory_before = usage(pid)
    began = time.monotonic()
    time.sleep(REST_SECONDS)
    after, memory_after = usage(pid)
    share = (after - before) / (time.monotonic() - began) * 100
    app.stop()
    print(f"rest: memory {memory_after:.0f} MB, {memory_after - memory_before:+.0f} MB over {REST_SECONDS // 60} minutes")
    return verdict("rest", share < REST_BUDGET, f"{share:.1f}% of a core", f"{REST_BUDGET:g}%")


def verdict(name, within, figure, budget):
    print(f"{name}: {figure}, {'within' if within else 'OVER'} the budget of {budget}")
    return within


def end_on_signal(number, _):
    """Ends the script through its `finally`, which stops the app. A second signal does not cut that short."""
    for each in (signal.SIGINT, signal.SIGTERM):
        signal.signal(each, signal.SIG_IGN)
    sys.exit(128 + number)


def main(arguments):
    measures = {"launch": measure_launch, "rest": measure_rest}
    if not arguments or any(name not in measures for name in arguments[1:]):
        print(f"usage: {sys.argv[0]} <path to Marfa Browser.app> [launch] [rest]", file=sys.stderr)
        return 2
    try:
        for name in ("MARFA_API_URL", "MARFA_API_KEY"):
            if not os.environ.get(name):
                raise CannotMeasure(f"{name} is not set; name a throwaway Marfa")
        app = App(arguments[0])
        for number in (signal.SIGINT, signal.SIGTERM):
            signal.signal(number, end_on_signal)
        signposts = Signposts(app.bundle_id)
        try:
            fill(app, signposts)
            within = [measures[name](app, signposts) for name in arguments[1:] or measures]
        finally:
            app.stop()
            signposts.close()
    except CannotMeasure as problem:
        print(f"{sys.argv[0]}: {problem}", file=sys.stderr)
        return 2
    return 0 if all(within) else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(line_buffering=True)
    sys.exit(main(sys.argv[1:]))
