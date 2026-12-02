#!/usr/bin/env python3
# Copyright (C) 2026 The Labaz Authors
# SPDX-License-Identifier: Apache-2.0

"""Runs aws-sdk-cpp's S3 integration tests against Labaz's s3 facade. Every
test program gets a fresh server. See README.md."""

import argparse
import json
import os
import signal
import socket
import subprocess
import sys
import time
from pathlib import Path

READY_LINE = "labaz: ready"
# The key the server checks signatures against and the tests sign with.
ACCESS_KEY = "labaz-conformance"
SECRET_KEY = "labaz-conformance-secret"


def free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def read_exclusions(path: Path) -> dict[str, list[str]]:
    """{program: [gtest pattern]}, of lines `<program> <pattern>`; `#` starts
    a comment."""
    ret: dict[str, list[str]] = {}
    for n, line in enumerate(path.read_text().splitlines(), 1):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        try:
            program, pattern = line.split()
        except ValueError:
            sys.exit(f"{path}:{n}: expected '<program> <pattern>'")
        ret.setdefault(program, []).append(pattern)
    return ret


def count_tests(program: Path) -> int:
    out = subprocess.run([str(program), "--gtest_list_tests"], capture_output=True, text=True).stdout
    return sum(line.startswith("  ") for line in out.splitlines())


def start_labaz(binary: Path, workdir: Path, extra: list[str]) -> tuple[subprocess.Popen, str]:
    port = free_port()
    log_path = workdir / "labaz.log"
    with open(log_path, "w") as log:
        proc = subprocess.Popen([str(binary), "--smp", "1", "-m", "1G", "--overprovisioned",
                                 "--data-dir", str(workdir / "data"), "--facade", f"s3:http={port}",
                                 "--s3-key", f"{ACCESS_KEY}:{SECRET_KEY}", *extra],
                                stdout=log, stderr=subprocess.STDOUT)
    deadline = time.monotonic() + 30
    while READY_LINE not in log_path.read_text(errors="replace"):
        if proc.poll() is not None or time.monotonic() > deadline:
            proc.kill()
            raise RuntimeError(f"labaz did not start, see {log_path}")
        time.sleep(0.05)
    # An address, not a name: the SDK then addresses buckets by path, which
    # is what the facade serves.
    return proc, f"http://127.0.0.1:{port}"


def run_program(args, program: Path, excluded: list[str]) -> dict:
    """Runs one test program and returns
    {"program", "passed": [...], "failed": [...], "skipped": [...], "excluded", "error"}."""
    name = program.name
    workdir = args.output / name
    workdir.mkdir(parents=True)
    result = {"program": name, "passed": [], "failed": [], "skipped": [], "excluded": 0, "error": None, "seconds": 0.0}
    labaz, url = start_labaz(args.labaz, workdir, args.labaz_arg)
    try:
        env = {
            **os.environ,
            # The tests' clients have no endpoint of their own, so the SDK
            # takes this one.
            "AWS_ENDPOINT_URL_S3": url,
            "AWS_ACCESS_KEY_ID": ACCESS_KEY,
            "AWS_SECRET_ACCESS_KEY": SECRET_KEY,
            # Nothing of the machine's own AWS setup, and no metadata server.
            "AWS_CONFIG_FILE": os.devnull,
            "AWS_SHARED_CREDENTIALS_FILE": os.devnull,
            "AWS_EC2_METADATA_DISABLED": "true",
            # By default the SDK checksums every upload, and sends it
            # aws-chunked for that, which the facade does not take yet.
            "AWS_REQUEST_CHECKSUM_CALCULATION": "when_required",
        }
        for var in ("AWS_SESSION_TOKEN", "AWS_PROFILE", "AWS_ENDPOINT_URL"):
            env.pop(var, None)
        report = workdir / "report.json"
        cmd = [str(program), f"--gtest_output=json:{report}"]
        if excluded:
            cmd.append("--gtest_filter=-" + ":".join(excluded))
        start = time.monotonic()
        with open(workdir / "test.log", "w") as log:
            try:
                rc = subprocess.run(cmd, env=env, cwd=workdir, stdout=log, stderr=subprocess.STDOUT,
                                    timeout=args.timeout).returncode
            except subprocess.TimeoutExpired:
                rc = None
        result["seconds"] = time.monotonic() - start
        if report.exists():
            for suite in json.loads(report.read_text()).get("testsuites", []):
                for t in suite.get("testsuite", []):
                    test = f"{suite['name']}.{t['name']}"
                    if t.get("failures"):
                        result["failed"].append(test)
                    elif t.get("result") == "SKIPPED":
                        result["skipped"].append(test)
                    else:
                        result["passed"].append(test)
            result["excluded"] = count_tests(program) - sum(len(result[k]) for k in ("passed", "failed", "skipped"))
        if rc is None:
            result["error"] = f"timed out after {args.timeout}s"
        elif not report.exists():
            result["error"] = f"exited with {rc} and no report"
        elif rc != 0 and not result["failed"]:
            result["error"] = f"exited with {rc}"
    finally:
        if labaz.poll() is None:
            labaz.send_signal(signal.SIGTERM)
            try:
                labaz.wait(timeout=30)
            except subprocess.TimeoutExpired:
                labaz.kill()
                labaz.wait()
        if labaz.returncode != 0 and not result["error"]:
            result["error"] = f"labaz exited with {labaz.returncode}"
    return result


def main():
    here = Path(__file__).resolve().parent
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--labaz", type=Path, required=True, help="the labaz binary")
    p.add_argument("--tests", type=Path, required=True, help="the directory of built test programs")
    p.add_argument("--output", type=Path, required=True, help="a new directory for logs and reports")
    p.add_argument("--exclusions", type=Path, default=here / "exclusions.txt")
    p.add_argument("--timeout", type=int, default=900, help="seconds a test program may run")
    p.add_argument("--labaz-arg", action="append", default=[], help="an extra argument for labaz; can be repeated")
    args = p.parse_args()
    args.labaz = args.labaz.resolve()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True)

    exclusions = read_exclusions(args.exclusions)
    programs = sorted(f for f in args.tests.resolve().iterdir() if f.is_file() and os.access(f, os.X_OK))
    if not programs:
        sys.exit(f"no test programs in {args.tests}")
    if unknown := set(exclusions) - {f.name for f in programs}:
        sys.exit(f"no such test programs in {args.tests}: {', '.join(sorted(unknown))}")

    results = [run_program(args, f, exclusions.get(f.name, [])) for f in programs]

    (args.output / "results.json").write_text(json.dumps(results, indent=1))
    bad = False
    for r in results:
        line = (f"{r['program']}: {len(r['passed'])} passed, {len(r['failed'])} failed, "
                f"{len(r['skipped'])} skipped in {r['seconds']:.0f}s")
        if r["error"]:
            line += f"; {r['error']}"
        print(line)
        for t in r["failed"]:
            print(f"    FAILED {t}")
        bad = bad or bool(r["failed"] or r["error"])
    total = {k: sum(len(r[k]) for r in results) for k in ("passed", "failed", "skipped")}
    excluded = sum(r["excluded"] for r in results)
    print(f"\n{total['passed']} passed, {total['failed']} failed, {total['skipped']} skipped by the tests themselves; "
          f"{excluded} excluded by {args.exclusions.name}")
    print(f"logs: {args.output}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
