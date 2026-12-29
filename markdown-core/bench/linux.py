#!/usr/bin/env python3
"""Benchmark of the Linux app and of the core in it, with no window on the desktop.

    markdown-core/bench/linux.py [--base <folder>]... [--runs 4] [--cpus 6-10]
                                 [--documents short,long] [--case type]...
                                 [--fail-on-worse]

Builds linux.cpp with the app of this checkout, and with the app of each
--base folder (a checkout, such as a git worktree), and runs them in turns.
The app shows its window in a headless sway, or offscreen when there is
no sway; offscreen, frames go through memory and not through the GPU.
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

import corpus
from report import COUNTED, VALUE, Metric, add, in_turns, new_samples, note, one_at_a_time, tables

OUT = corpus.CORE / "build" / "bench" / "linux"
CASES = ("core", "idle", "scroll", "find", "select", "resize", "reload", "type", "sidebar", "tabs")
USE = "use"
SPANS = {
    "read": "No input",
    "scroll": "Scrolling",
    "caret": "Edit Mode, no input",
    "type": "Typing 10 characters a second",
}
MOMENTS = {
    "open": "after the first frame",
    "scrolled": "after 3 s of scrolling",
    "typed": "after 3 s of typing",
    "tabs": "with 5 more tabs",
    "closed": "after 5 more tabs were opened and closed two times",
    "resized": "after 20 new sizes of the window",
}
STEPS = {
    "scroll": "Scroll by 40 points",
    "find": "Find: a common word",
    "find_step": "Find: the next match",
    "select_all": "Select All",
    "copy": "Copy of all of the text",
    "resize": "A new width of the window",
    "reload": "The file changed on the disk",
    "type_middle": "A typed character in the middle",
    "compare": "Compare of the text with the file",
    "save": "Save",
    "jump_end": "Jump to the end",
    "type_end": "A typed character at the end",
    "outline": "First show of the outline",
    "folder": "First show of the files",
    "folder_change": "A change in the folder",
    "tab_switch": "Switch of the tab",
}
METRICS = [
    Metric("launch_process_ms", "Launch: from the start of the process to main (ms)"),
    Metric("launch_qt_ms", "Launch: the Qt application (ms)"),
    Metric("launch_load_ms", "Launch: the objects and the QML (ms)"),
    Metric("launch_frame_ms", "Launch: from there to the first frame of the document (ms)"),
    Metric("launch_ms", "Launch: all of it (ms)"),
    Metric("launch_cpu_ms", "Launch: all threads (CPU ms)"),
    Metric("opened_stall_ms", "Longest stall in the 0.6 s after the first frame (ms)"),
    Metric("private_mb", "Private memory (MB)", COUNTED),
    Metric("app_heap_mb", "Heap (MB)", COUNTED),
    Metric("tab_private_mb", "Private memory of one more tab (MB)", COUNTED),
    Metric("tab_heap_mb", "Heap of one more tab (MB)", COUNTED),
    Metric("idle_cpu_ms", "One idle second at the end of the document (CPU ms)", VALUE),
    Metric("idle_frames", "One idle second at the end of the document: frames", VALUE),
    *(Metric(f"{key}_app_{part}_ms", f"{title}: {unit}") for key, title in STEPS.items()
      for part, unit in (("cpu", "all threads (CPU ms)"), ("stall", "longest stall (ms)"), ("shown", "until it shows (ms)"))),
    *(Metric(f"use_{key}_{part}", f"{title}: {unit}", VALUE) for key, title in SPANS.items()
      for part, unit in (("share", "CPU, percent of one"), ("frames", "frames per second"))),
    *(Metric(f"use_{key}_{part}_mb", f"{title}, {when} (MB)", COUNTED) for key, when in MOMENTS.items()
      for part, title in (("private", "Private memory"), ("heap", "Heap"), ("graphics", "Graphics memory"))),
    Metric("use_closed_stall_ms", "Longest stall in the 1.2 s after the tabs closed (ms)"),
    Metric("startup_ms", "Core: first view of the process (CPU ms)"),
    Metric("parse_ms", "Core: a view with the text (CPU ms)"),
    Metric("first_view_ms", "Core: the first frame of the document (CPU ms)"),
    *(Metric(f"{key}_scroll_{part}", f"Core: scroll, {title}: {name}", kind)
      for key, title in (("first", "new glyphs"), ("second", "glyphs ready"))
      for part, name, kind in (("median_frame_cpu_ms", "median (CPU ms)", "time"),
                               ("p99_frame_cpu_ms", "99 of 100 are below (CPU ms)", "time"),
                               ("longest_frame_cpu_ms", "longest (CPU ms)", VALUE),
                               ("late_frames", "frames above 8.3 ms", VALUE))),
    Metric("end_frame_ms", "Core: to the end (CPU ms)"),
    Metric("resize_at_end_ms", "Core: a new width at the end (CPU ms)"),
    Metric("change_ms", "Core: a change in the middle (CPU ms)"),
    Metric("type_middle_cpu_ms", "Core: a typed character in the middle, with the end in view (CPU ms)"),
    Metric("select_all_ms", "Core: Select All (CPU ms)"),
    Metric("copy_all_ms", "Core: copy of all of the text (CPU ms)"),
    Metric("find_ms", "Core: Find (CPU ms)"),
    Metric("find_step_ms", "Core: Find, the next match (CPU ms)"),
]


def build(folder: Path) -> Path:
    out = OUT / hashlib.sha256(str(folder).encode()).hexdigest()[:8]
    for command in (["cmake", "-S", folder / "linux", "-B", out, "-DCMAKE_BUILD_TYPE=Release",
                     f"-DCMAKE_PROJECT_markdown-preview_INCLUDE={corpus.CORE / 'bench' / 'linux.cmake'}"],
                    ["cmake", "--build", out, "--target", "markdown-preview_bench", "-j3"]):
        subprocess.run(command, check=True, stdout=subprocess.DEVNULL)
    return out / "markdown-preview_bench"


@contextlib.contextmanager
def display(place: Path):
    if not shutil.which("sway"):
        note("no sway: the app runs offscreen, with no GPU in its frames")
        yield {"QT_QPA_PLATFORM": "offscreen"}
        return
    config, runtime = place / "sway", place / "run"
    config.write_text("output * mode --custom 3024x1890@120Hz scale 2\ndefault_border none\nxwayland disable\nfor_window [app_id=\".*\"] floating enable\n")
    runtime.mkdir(mode=0o700)
    outside = {key: value for key, value in os.environ.items()
               if key not in ("WAYLAND_DISPLAY", "DISPLAY", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE")}
    sway = subprocess.Popen(["sway", "-c", config], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            env=outside | {"XDG_RUNTIME_DIR": str(runtime), "WLR_BACKENDS": "headless",
                                           "WLR_LIBINPUT_NO_DEVICES": "1"})
    try:
        for _ in range(100):
            found = [path for path in runtime.glob("wayland-*") if path.suffix != ".lock"]
            if found or sway.poll() is not None:
                break
            time.sleep(0.05)
        if not found:
            raise SystemExit("the headless sway did not start")
        yield {"QT_QPA_PLATFORM": "wayland", "WAYLAND_DISPLAY": str(found[0])}
    finally:
        sway.terminate()
        sway.wait()


def run(command: list, environment: dict[str, str]) -> dict[str, float]:
    outside = {key: value for key, value in os.environ.items() if not key.startswith(("OMARCHY_LOOK_", "BENCH_"))}
    result = subprocess.run(command, env=outside | environment, capture_output=True, text=True, timeout=120)
    if result.returncode != 0:
        raise SystemExit(f"{command[-2]} stopped: {result.stderr[-2000:]}")
    return {name: float(value) for name, value in (line.split() for line in result.stdout.splitlines())}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--runs", type=int, default=4, help="processes for each document and build (default 4)")
    parser.add_argument("--base", action="append", default=[], type=Path, metavar="FOLDER", help="also measure the app of this checkout")
    parser.add_argument("--case", action="append", default=[], choices=(*CASES, USE, "launch"), help="only this case; launch is always there; use, for some time of use, runs only by name")
    parser.add_argument("--fail-on-worse", action="store_true", help="with one --base: end with an error when a difference that counts is a number that grew, also when all is measured again")
    parser.add_argument("--cpus", help="run on these CPUs only, such as 6-10: for a computer with slow and fast ones")
    corpus.add_argument(parser)
    args = parser.parse_args()
    cases = args.case or CASES
    documents = corpus.documents(args.documents)
    pin = ["taskset", "-c", args.cpus] if args.cpus else []
    bases = dict.fromkeys(folder.resolve() for folder in args.base)
    names = [folder.name for folder in bases]
    folders = {folder.name if names.count(folder.name) == 1 else str(folder): folder for folder in bases}
    folders["this checkout"] = corpus.CORE.parent
    if args.fail_on_worse and len(folders) != 2:
        parser.error("--fail-on-worse judges two builds: give one --base, with a folder name that is not \"this checkout\"")
    if args.fail_on_worse and args.runs < 4:
        parser.error("--fail-on-worse needs --runs 4 or more: fewer runs cannot show a difference that counts")

    with one_at_a_time(), tempfile.TemporaryDirectory() as name:
        place = Path(name)
        programs = {label: build(folder) for label, folder in folders.items()}
        with display(place) as shown:
            def measure(sitting: int) -> set[tuple[str, str]]:
                samples = new_samples(list(programs), [name for name, _ in documents])
                for turn in range(-1, args.runs):
                    note(f"run {turn + 1} of {args.runs}" if turn >= 0 else "one run to fill the caches")
                    for document, path in documents:
                        for number, label in in_turns(list(enumerate(programs)), turn):
                            files = place / f"{sitting}-{number}-{document}-{turn}"
                            files.mkdir()
                            copy = shutil.copy(path, files / "document.md")
                            if (path.parent / "pictures").exists():
                                (files / "pictures").symlink_to(path.parent / "pictures")
                            (place / f"config{number}" / "markdown-preview" / "window.conf").unlink(missing_ok=True)
                            values = run([*pin, programs[label], copy], shown | {
                                "BENCH_START": str(time.monotonic() * 1e3), "BENCH_CASES": ",".join(cases if turn >= 0 else ["launch"]),
                                "XDG_CONFIG_HOME": str(place / f"config{number}"), "XDG_CACHE_HOME": str(place / f"cache{number}")})
                            if turn < 0:
                                continue
                            add(samples[label][document], values)
                            if "core" in cases:
                                add(samples[label][document], run([*pin, programs[label], path], {}))
                return tables(samples, METRICS)

            worse = measure(0)
            if args.fail_on_worse and worse:
                note("a number grew: all of it again, to see if it grows again")
                print("## Measured again, because a number grew\n")
                worse &= measure(1)
    if args.fail_on_worse and worse:
        raise SystemExit(f"{len(worse)} of the differences that count are a number that grew, in two measures")


if __name__ == "__main__":
    main()
