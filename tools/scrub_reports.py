"""scrub_reports.py - strip this machine's hostname and absolute paths from the
checked-in Vivado reports, so a public clone does not carry someone's hostname,
home directory or scratch paths. Numbers, dates and everything else are left
untouched. Absolute paths outside the repo (the SAIF and DRC scratch files) are
rewritten to <scratch>/<basename>, which keeps the filename and drops the path.

Idempotent: running it twice changes nothing. It is safe to re-run after
regenerating reports with ./run_all.sh, ./saif_power.sh or
synth/reducer_baseline/run_baseline.sh.

Run: python3 tools/scrub_reports.py [--check]
     --check  report whether any file still needs scrubbing, change nothing
Exit: 0 = clean (or scrubbed), 1 = --check found files that need scrubbing.
"""

import glob
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPORT_GLOBS = [
    "synth/results/V*/util.rpt",
    "synth/results/V*/timing.rpt",
    "synth/results/V*/power_*.rpt",
    "synth/reducer_baseline/V*/*.rpt",
    "doc/*.rpt",
]

HOST_LINE = re.compile(r"(?m)^(\|\s*Host\s*:\s*).*?( running .*)$")
ABS_PATH = re.compile(re.escape(ROOT) + r"/?")
# Anything outside the repo: /tmp, /home, /var, /opt scratch paths.
SCRATCH_PATH = re.compile(r"(?<![\w<>])/(?:tmp|home|var|opt|scratch)/[\w.+-]+(?:/[\w.+-]+)*")


def scrub(text):
    text = HOST_LINE.sub(lambda m: m.group(1) + "<host>" + m.group(2), text)
    text = ABS_PATH.sub("<repo>/", text)
    text = SCRATCH_PATH.sub(lambda m: "<scratch>/" + os.path.basename(m.group(0)), text)
    return text


def main():
    check_only = "--check" in sys.argv[1:]
    files = []
    for pattern in REPORT_GLOBS:
        files.extend(sorted(glob.glob(os.path.join(ROOT, pattern))))
    dirty = []
    for path in files:
        with open(path) as f:
            before = f.read()
        after = scrub(before)
        if after == before:
            continue
        dirty.append(os.path.relpath(path, ROOT))
        if not check_only:
            with open(path, "w") as f:
                f.write(after)
    if check_only:
        if dirty:
            print("NEEDS SCRUBBING (%d):" % len(dirty))
            for d in dirty:
                print("  " + d)
            return 1
        print("SCRUB CHECK PASS: %d reports carry no hostname or absolute path" % len(files))
        return 0
    for d in dirty:
        print("scrubbed " + d)
    print("scrub done: %d files touched, %d reports scanned" % (len(dirty), len(files)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
