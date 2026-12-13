#!/usr/bin/env python3
"""mkruns.py RUNS_DIR OUT.jsonl

Turns the runs TLC wrote (run-tlc.sh ... RUNS DEPTH SEED) into the file
cell-replay.pl plays: one JSON object per line, {"run": name} at the start
of a run, then {"a": step, "o": answers} per state. Prints what the runs
hold: how often each step, and each answer, appears.
"""
import collections
import json
import os
import re
import sys

TOKEN = re.compile(r'\s*(<<|>>|\{|\}|,|"[^"]*"|-?\d+|TRUE|FALSE)')


def parse(text):
    pos = 0

    def value():
        nonlocal pos
        m = TOKEN.match(text, pos)
        if not m:
            raise ValueError("cannot read %r" % text[pos:pos + 40])
        tok = m.group(1)
        pos = m.end()
        if tok in ("<<", "{"):
            close = ">>" if tok == "<<" else "}"
            items = []
            while True:
                m = TOKEN.match(text, pos)
                if m and m.group(1) == close:
                    pos = m.end()
                    return items
                if m and m.group(1) == ",":
                    pos = m.end()
                    continue
                items.append(value())
        if tok.startswith('"'):
            return tok[1:-1]
        if tok in ("TRUE", "FALSE"):
            return tok == "TRUE"
        return int(tok)

    v = value()
    if text[pos:].strip():
        raise ValueError("left over: %r" % text[pos:pos + 40])
    return v


def states(path):
    block = None
    for line in open(path):
        if line.startswith("STATE_"):
            if block is not None:
                yield block
            block = {}
            var = None
        elif block is None:
            continue
        elif line.startswith("/\\ "):
            var, _, rest = line[3:].partition(" = ")
            block[var] = rest
        elif var and line.strip():
            block[var] += line
    if block:
        yield block


def main():
    src, out = sys.argv[1:3]
    steps = collections.Counter()
    answers = collections.Counter()
    fields = ("fork", "thread", "exec", "newcell", "setsid", "setgroups")
    runs = nstates = quiet = 0
    with open(out, "w") as f:
        for name in sorted(os.listdir(src), key=lambda n: [int(x) for x in re.findall(r"\d+", n)]):
            seq = [(parse(s["act"]), parse(s["obs"])) for s in states(os.path.join(src, name))]
            # A run cut off in the middle of a system call, or before a
            # process that must die has died, ends at its last quiet state.
            while seq and not seq[-1][1][0]:
                seq.pop()
            if len(seq) < 2:
                continue
            runs += 1
            f.write(json.dumps({"run": name}) + "\n")
            for act, obs in seq:
                nstates += 1
                steps[act[0]] += 1
                if obs[0]:
                    quiet += 1
                    for p in obs[3]:
                        if p[1] != "alive":
                            continue
                        for k, v in zip(fields, p[8]):
                            answers["%s: %s" % (k, v)] += 1
                        for k, i in (("cellkill", 9), ("signal", 12), ("attach", 13),
                                     ("ktrace", 14), ("setown", 15)):
                            for v in p[i]:
                                answers["%s: %s" % (k, v)] += 1
                        for v in p[16]:
                            answers["parent: %s" % ("a process" if re.fullmatch(r"p\d+", v) else v)] += 1
                        answers["in a cell" if p[2] else "in the host"] += 1
                f.write(json.dumps({"a": act, "o": obs if obs[0] else None}, separators=(",", ":")) + "\n")
    print("runs: %d; states: %d, of them looked at: %d" % (runs, nstates, quiet))
    print("steps: " + ", ".join("%s %d" % kv for kv in sorted(steps.items())))
    print("answers asked for:")
    for k, v in sorted(answers.items()):
        print("  %-28s %d" % (k, v))


main()
