"""Splits the main thread's busy time in a `sample` of filter keys into its parts, and says each key's busy time from
the stall log of the same run.

    python3 -I split-filter-key.py <view> <sample.txt> <stalls.jsonl>

A part is the samples under a function of the app's, counted once where it calls itself; "rest" is what is under none
of them (Core Animation's commit, the window's own layout pass, animations, previews coming in).
"""

import collections
import json
import re
import sys

IDLE = "mach_msg2_trap"


def main_thread(path):
    """The main thread's call tree: (depth, samples, symbol, module) for each line, and its samples in all."""
    lines = open(path).read().split("\n")
    start = next(i for i, line in enumerate(lines) if "Thread_" in line)
    total = int(re.match(r"\s+(\d+) Thread_", lines[start]).group(1))
    base = len(lines[start]) - len(lines[start].lstrip())
    nodes = []
    for line in lines[start + 1 :]:
        found = re.match(r"^([ +!:|]*)(\d+) (.*?)  \(in ([^)]*)\)", line) or re.match(r"^([ +!:|]*)(\d+) (.*)()$", line)
        if not found or len(found.group(1)) <= base:
            break
        nodes.append((len(found.group(1)), int(found.group(2)), found.group(3).strip(), found.group(4)))
    return nodes, total


def own_functions(nodes):
    """Each of the app's functions' samples, counted once where it calls itself."""
    counts = collections.Counter()
    stack = []
    for depth, samples, symbol, module in nodes:
        while stack and stack[-1][0] >= depth:
            stack.pop()
        if module.startswith("Browsey") and symbol not in (s for _, s in stack):
            counts[symbol] += samples
        stack.append((depth, symbol))
    return counts


def per_key(path):
    """The average busy time of a typed key and of a Backspace, from the blocks of 8 ms or more the run logged."""
    events = [json.loads(line) for line in open(path) if line.strip()]
    keys = [e for e in events if e.get("ev") == "step" and e.get("kind") in ("type", "key")]
    stalls = [e for e in events if e.get("ev") == "stall"]
    busy = {"type": [], "key": []}
    for n, key in enumerate(keys):
        end = keys[n + 1]["t"] if n + 1 < len(keys) else float("inf")
        busy[key["kind"]].append(sum(e["ms"] for e in stalls if key["t"] <= e["t"] < end))
    return {kind: sum(v) / len(v) for kind, v in busy.items() if v}


view, sample, log = sys.argv[1:4]
nodes, total = main_thread(sample)
idle = sum(samples for _, samples, symbol, _ in nodes if symbol.startswith(IDLE))
busy = total - idle
own = own_functions(nodes)
get = lambda *names: sum(own[name] for name in names)
changed = get("ContentPaneController.filterChanged(_:coalescing:)")
reload = get("ItemGridPane.reload(scrollToTop:)")
items = get("ItemGridPane.collectionView(_:itemForRepresentedObjectAt:)")
lookups = get("PreviewItem.loadThumbnail(_:key:index:pane:)", "IconItem.loadThumbnail(_:key:index:pane:)")
layout = get("PreviewItem.layoutParts()", "IconItem.layoutParts()")
captions = get("PictureLabel.updateLayer()")
automation = get("AutomationRunner.settle()")
parts = {
    "list (filter, order)": changed - reload,
    "item views made, configured": items,
    "of which preview lookups": lookups,
    "of which item layout": layout,
    "collection layout": reload - items,
    "captions drawn": captions,
    "rest": busy - changed - captions - automation,
    "automation's own checks": automation,
}
keys = per_key(log)
print(f"{view}: a typed key {keys.get('type', 0):.0f} ms busy, a Backspace {keys.get('key', 0):.0f} ms")
print("  " + ", ".join(f"{name} {100 * value / busy:.0f}%" for name, value in parts.items()))
