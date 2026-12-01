#!/usr/bin/env python3
"""Remove the markers Claude leaves in the source.

Two kinds of marker.

1. Open items of docs-private/KinFert-Checklist.md, one bracket per code site:

    // ==> Claude level 2  KF-019 OPEN-MEDIUM
    //   KF-019 (was ...): title
    //   description ...
    ...the code concerned...
    // <== Claude end

   Removing an item deletes the start line, the description lines that follow it (those
   beginning with '//   ') and the matching end line. The code is left untouched.

    python3 tools/strip-claude-marks.py --list               list every open item marker
    python3 tools/strip-claude-marks.py --item KF-019        remove the markers of one item
    python3 tools/strip-claude-marks.py --item KF-019 KF-020 several items
    python3 tools/strip-claude-marks.py --level 8            every item of one level

2. Review markers around a change Claude made:

    // >>> Claude 2026-09-02 start  KF-022 FIXED-HIGH
    ...the changed lines...
    // <<< Claude 2026-09-02 end

    python3 tools/strip-claude-marks.py --review             all dates
    python3 tools/strip-claude-marks.py --review 2026-09-02  one date only
    python3 tools/strip-claude-marks.py --review --list      show them, change nothing

3. Labels (12 November 2026). The first line of each bracket carries the item and a label,
   STATUS-PRIORITY, the same as on the title line of the item in the checklist:

    STATUS    FIXED     changed and checked, needs your review only
              DECISION  a choice of yours, nothing changed or a provisional choice
              OPEN      a known fault, not fixed yet, no choice needed
              CHECK     a run or a test to make
              DOC       comment, message or manual only
              CLOSED    closed with no change; the bracket was left behind
    PRIORITY  CRITICAL, HIGH, MEDIUM, LOW

    python3 tools/strip-claude-marks.py --labels             every label, most urgent first
    python3 tools/strip-claude-marks.py --labels FIXED HIGH  only lines with all the words given

Run from the repository root. Only .pas, .lpr and .inc files are touched; line endings are kept.
"""
import io, os, re, sys

EXTENSIONS = ('.pas', '.lpr', '.inc')
REVIEW = re.compile(r'^[ \t]*//[ \t]*(>>>|<<<)[ \t]*Claude[ \t]+(\d{4}-\d{2}-\d{2})[ \t]+(start|end)(?:[ \t]+.*)?$')
START = re.compile(r'^// ==> Claude level (\d+)(?:[ \t]+.*)?$')
LABEL = re.compile(r'(KF-\d{3}) ((FIXED|DECISION|OPEN|CHECK|DOC|CLOSED)-(CRITICAL|HIGH|MEDIUM|LOW))')
PRIORITY_ORDER = {'CRITICAL': 0, 'HIGH': 1, 'MEDIUM': 2, 'LOW': 3}
END = re.compile(r'^// <== Claude end\s*$')
IDLINE = re.compile(r'^//   (KF-\d{3}) ')

def sources(root):
    for base, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in ('.git', 'lib', 'backup', '_to_delete', 'docs', 'docs-private')]
        for name in sorted(files):
            if name.endswith(EXTENSIONS):
                yield os.path.join(base, name)

def read(path):
    raw = io.open(path, encoding='utf-8', errors='surrogateescape', newline='').read()
    eol = '\r\n' if '\r\n' in raw else '\n'
    return raw.split(eol), eol

def write(path, lines, eol):
    io.open(path, 'w', encoding='utf-8', errors='surrogateescape', newline='').write(eol.join(lines))

def items_in(lines):
    """Yield (start, ndesc, end, level, id) for every item bracket, nested or not."""
    stack = []
    for i, l in enumerate(lines):
        m = START.match(l)
        if m:
            j = i + 1
            while j < len(lines) and lines[j].startswith('//   '):
                j += 1
            idm = IDLINE.match(lines[i + 1]) if i + 1 < len(lines) else None
            stack.append((i, j - i - 1, int(m.group(1)), idm.group(1) if idm else '?'))
        elif END.match(l) and stack:
            s, nd, lv, kid = stack.pop()
            yield s, nd, i, lv, kid

def do_items(args):
    listing = '--list' in args
    ids = set(a for a in args if a.startswith('KF-'))
    levels = set()
    if '--level' in args:
        k = args.index('--level')
        levels = set(int(a) for a in args[k + 1:] if a.isdigit())
    if not (listing or ids or levels):
        print(__doc__); return
    total = 0
    for path in sources('.'):
        lines, eol = read(path)
        found = list(items_in(lines))
        drop = set()
        for s, nd, e, lv, kid in found:
            if listing:
                print('%-26s %5d  level %d  %s' % (path[2:], s + 1, lv, kid))
                continue
            if kid in ids or lv in levels:
                drop.update(range(s, s + nd + 1))
                drop.add(e)
                total += 1
        if drop:
            write(path, [l for i, l in enumerate(lines) if i not in drop], eol)
            print('%-26s %3d bracket(s) removed' % (path[2:], len([1 for s, nd, e, lv, kid in found if kid in ids or lv in levels])))
        n_start = sum(1 for l in lines if START.match(l))
        n_end = sum(1 for l in lines if END.match(l))
        if n_start != n_end:
            print('WARNING %s: %d start lines and %d end lines' % (path, n_start, n_end))
    if not listing:
        print('%d bracket(s) removed' % total if total else 'nothing matched')

def do_review(args):
    listing = '--list' in args
    rest = [a for a in args if a not in ('--list', '--review')]
    wanted = rest[0] if rest else None
    total = 0
    for path in sources('.'):
        lines, eol = read(path)
        keep, hits = [], 0
        for line in lines:
            m = REVIEW.match(line)
            if m and (wanted is None or m.group(2) == wanted):
                hits += 1
                if listing:
                    keep.append(line)
                continue
            keep.append(line)
        if hits:
            total += hits
            print('%-28s %3d marker lines%s' % (path, hits, ' (not removed)' if listing else ''))
            if not listing:
                write(path, keep, eol)
    print('%d review marker lines %s' % (total, 'found' if listing else 'removed') if total else 'no review markers found')

def do_labels(args):
    words = [a for a in args if a != '--labels']
    rows = []
    for path in sources('.'):
        lines, eol = read(path)
        for i, l in enumerate(lines):
            if not (START.match(l) or (REVIEW.match(l) and '>>>' in l)):
                continue
            kind = 'review' if '>>>' in l else 'open'
            for m in LABEL.finditer(l):
                if all(w in m.group(2) for w in words):
                    rows.append((PRIORITY_ORDER[m.group(4)], m.group(3), m.group(1), path[2:], i + 1, kind, m.group(2)))
    for pr, st, kid, path, line, kind, lab in sorted(rows):
        print('%-17s %s  %-26s %5d  %s' % (lab, kid, path, line, kind))
    print('%d label(s)' % len(rows))

def main():
    args = sys.argv[1:]
    if '--labels' in args:
        do_labels(args)
    elif '--review' in args:
        do_review(args)
    else:
        do_items(args)

if __name__ == '__main__':
    main()
