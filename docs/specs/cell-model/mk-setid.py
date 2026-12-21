#!/usr/bin/env python3
"""Writes cfg/S-NAME.cfg from cfg/NAME.cfg: the same check with set-ID
programs among those an exec may run. Every other check runs with
ExecFiles = {"plain"}, so without these no check execs a set-ID program.
"sgid2" is left out where group 2 is not among the check's GIDs.
    mk-setid.py NAME..."""
import re, sys
for name in sys.argv[1:]:
    s = open(f"cfg/{name}.cfg").read()
    gids = re.search(r"\n    GIDs = \{([^}]*)\}", s).group(1).replace(" ", "").split(",")
    uids = re.search(r"\n    UIDs = \{([^}]*)\}", s).group(1).replace(" ", "").split(",")
    files = ['"plain"']
    if "0" in uids: files.append('"suid0"')
    if "0" in gids: files.append('"sgid0"')
    if "2" in gids: files.append('"sgid2"')
    a = '    ExecFiles = {"plain"}\n'
    assert s.count(a) == 1 and s.startswith(f"\\* {name}: "), name
    s = s.replace(a, "    ExecFiles = {%s}\n" % ", ".join(files))
    s = s.replace(f"\\* {name}: ", f"\\* S-{name}: {name} with set-ID programs (mk-setid.py); ", 1)
    open(f"cfg/S-{name}.cfg", "w").write(s)
