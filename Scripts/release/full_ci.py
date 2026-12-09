#!/usr/bin/env python3
"""Waits for a commit's CI on `main` and passes only when its `Full CI` succeeded, so a release is built only from a green commit.

    full_ci.py <commit SHA>

reads, with `gh api` (which needs `GH_TOKEN` with `actions: read` and `GITHUB_REPOSITORY`), the `ci.yml` runs that a push
to `main` started for the commit, and judges the newest one's latest attempt. A pull request run never counts, even one
whose head is the commit: it tests a merge, and may skip jobs. While that attempt is queued or running, including a
rerun, or before a push run exists, it asks again every minute, for up to 100 minutes, longer than the macOS job's 70.
Once the attempt has completed, it exits with status 0 when the attempt's `Full CI` job succeeded and 1 otherwise,
including when the attempt has no `Full CI` job because it was cancelled before the roll-up. It also fails when the time
runs out, and after a few API errors in a row.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
from typing import Callable, NamedTuple

WORKFLOW = "ci.yml"
JOB_NAME = "Full CI"
INTERVAL = 60
TIMEOUT = 100 * 60
RETRIES = 3
RETRY_DELAY = 15
SHA = re.compile(r"^[0-9a-f]{40}$")


class ApiError(RuntimeError):
    pass


class Verdict(NamedTuple):
    state: str  # "pass", "fail" or "wait"
    reason: str


def runs_path(commit: str) -> str:
    return f"actions/workflows/{WORKFLOW}/runs?head_sha={commit}&event=push&branch=main&per_page=100"


def jobs_path(run_id: int, attempt: int) -> str:
    return f"actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100"


def listed(reply: object, key: str) -> list[dict]:
    items = reply.get(key) if isinstance(reply, dict) else None
    if not isinstance(items, list) or not all(isinstance(item, dict) for item in items):
        raise ApiError(f"gh api did not return {key}")
    return items


def judge(commit: str, get: Callable[[str], object]) -> Verdict:
    runs = [
        run for run in listed(get(runs_path(commit)), "workflow_runs")
        if run.get("event") == "push" and run.get("head_branch") == "main" and run.get("head_sha") == commit
    ]
    if not runs:
        return Verdict("wait", f"{commit} has no {WORKFLOW} run from a push to main yet.")
    run = max(runs, key=lambda run: run["id"])
    attempt = run.get("run_attempt") or 1
    where = f"{run.get('html_url') or 'run ' + str(run['id'])} (attempt {attempt})"
    if run.get("status") != "completed":
        return Verdict("wait", f"main's CI for {commit} is {run.get('status')}: {where}")
    jobs = [job for job in listed(get(jobs_path(run["id"], attempt)), "jobs") if job.get("name") == JOB_NAME]
    if not jobs:
        return Verdict(
            "fail", f"main's CI for {commit} ended {run.get('conclusion')} with no {JOB_NAME} job, so it stopped before "
            f"the roll-up: {where}. Rerun it."
        )
    job = max(jobs, key=lambda job: job["id"])
    if job.get("status") != "completed":
        return Verdict("wait", f"{JOB_NAME} for {commit} is {job.get('status')}: {where}")
    if job.get("conclusion") != "success":
        return Verdict("fail", f"{JOB_NAME} for {commit} ended {job.get('conclusion')}, not success: {where}")
    return Verdict("pass", f"{JOB_NAME} for {commit} succeeded in main's CI: {where}")


def get_with_gh(path: str) -> object:
    repository = os.environ.get("GITHUB_REPOSITORY", "")
    result = subprocess.run(["gh", "api", f"repos/{repository}/{path}"], capture_output=True, text=True)
    if result.returncode != 0:
        raise ApiError(result.stderr.strip() or f"gh api exited with status {result.returncode}")
    try:
        return json.loads(result.stdout)
    except ValueError as error:
        raise ApiError(f"gh api did not return JSON: {error}") from error


def wait(
    commit: str,
    get: Callable[[str], object] = get_with_gh,
    sleep: Callable[[float], None] = time.sleep,
    clock: Callable[[], float] = time.monotonic,
    interval: float = INTERVAL,
    timeout: float = TIMEOUT,
    retries: int = RETRIES,
    retry_delay: float = RETRY_DELAY,
    log: Callable[[str], None] = lambda line: print(line, flush=True),
) -> Verdict:
    deadline = clock() + timeout
    errors = 0
    while True:
        try:
            verdict = judge(commit, get)
            errors = 0
        except ApiError as error:
            errors += 1
            if errors > retries:
                return Verdict("fail", f"Could not read the CI of {commit} after {errors} tries: {error}")
            log(f"Reading the CI failed ({error}); trying again.")
            verdict, delay = None, retry_delay
        else:
            if verdict.state != "wait":
                return verdict
            log(verdict.reason)
            delay = interval
        if clock() + delay > deadline:
            waited = verdict.reason if verdict else "The CI could not be read."
            return Verdict("fail", f"Gave up after {timeout / 60:g} minutes. {waited}")
        sleep(delay)


def main(argv: list[str], get: Callable[[str], object] = get_with_gh, sleep: Callable[[float], None] = time.sleep) -> int:
    if len(argv) != 2:
        print("usage: full_ci.py <commit SHA>", file=sys.stderr)
        return 2
    commit = argv[1]
    if not SHA.match(commit):
        print(f"::error::{commit!r} is not a full commit SHA: give the 40 lowercase hexadecimal characters.")
        return 1
    verdict = wait(commit, get=get, sleep=sleep)
    if verdict.state == "pass":
        print(verdict.reason)
        return 0
    reason = verdict.reason if verdict.reason.endswith(".") else verdict.reason + "."
    print(
        f"::error::{reason} A release is built only from a commit whose {JOB_NAME} passed in the {WORKFLOW} run "
        "a push to main started. Once it has, rerun this workflow's failed jobs."
    )
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
