#!/usr/bin/env python3
"""
Assembly Foundations - Interactive Terminal TUI Launcher
Usage:
  ./scripts/tui_launcher.py            # Interactive menu
  ./scripts/tui_launcher.py --list     # Non-interactive inventory
  ./scripts/tui_launcher.py --test <dir_name>
"""
import argparse
import glob
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def discover():
    tutorials = sorted(glob.glob(os.path.join(ROOT, "tutorials/[0-9][0-9]_*")))
    projects = sorted(glob.glob(os.path.join(ROOT, "projects/[0-9][0-9]_*")))
    return tutorials, projects


def run_make(target_dir, goal):
    subprocess.run(["make", "-C", target_dir, goal])


def interactive_menu():
    tutorials, projects = discover()
    items = [("Project", p) for p in projects] + [("Tutorial", t) for t in tutorials]
    while True:
        print("\033[1;36m=== ASSEMBLY FOUNDATIONS :: INTERACTIVE TUI LAUNCHER ===\033[0m")
        for idx, (kind, path) in enumerate(items, 1):
            print(f"  {idx:2d}. [{kind:8s}] {os.path.basename(path)}")
        print("   q. Quit")
        choice = input("\nSelect # to test/bench (or 'q'): ").strip()
        if choice.lower() == "q":
            break
        if not choice.isdigit() or not (1 <= int(choice) <= len(items)):
            print("Invalid selection.")
            continue
        _, sel = items[int(choice) - 1]
        action = input("Action [t=test, b=bench, k=kata]: ").strip().lower() or "t"
        if action == "t":
            run_make(sel, "test")
        elif action == "b":
            run_make(sel, "bench")
        elif action == "k" and os.path.exists(os.path.join(sel, "kata_test.sh")):
            subprocess.run(["bash", "kata_test.sh"], cwd=sel)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", action="store_true", help="List all modules and projects")
    ap.add_argument("--test", help="Run make test for a specific directory basename")
    args = ap.parse_args()
    tutorials, projects = discover()
    if args.list:
        print(f"Tutorials: {len(tutorials)}, Projects: {len(projects)}")
        return
    if args.test:
        for d in projects + tutorials:
            if os.path.basename(d) == args.test:
                sys.exit(subprocess.run(["make", "-C", d, "test"]).returncode)
        print(f"Not found: {args.test}", file=sys.stderr)
        sys.exit(1)
    interactive_menu()


if __name__ == "__main__":
    main()
