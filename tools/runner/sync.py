#!/usr/bin/env python3
"""Copy the sources of the project into tools/runner/src for the regression runner.

In the copy only, memoWriteLn also writes every log line to stderr, so that the log of a run
survives a crash. If the place in Utilities.pas is not found (the source changed), the copy is
left as it is and the runner still works; only that echo is missing. Nothing in the project
folder is changed. (15 November 2026, KF-199: myHalt raises an exception and no longer halts, so
the patch that printed where a halt came from was removed.)

    python3 tools/runner/sync.py [project folder]
"""
import os, shutil, sys

here = os.path.dirname(os.path.abspath(__file__))
project = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.abspath(os.path.join(here, '..', '..'))
src = os.path.join(here, 'src')
shutil.rmtree(src, ignore_errors=True)
os.makedirs(src)
n = 0
for name in sorted(os.listdir(project)):
    if '#' in name:
        continue
    if name.lower().endswith(('.pas', '.lfm', '.lrs', '.res', '.ico', '.inc')):
        shutil.copy2(os.path.join(project, name), os.path.join(src, name))
        n += 1
print('sync: %d files copied from %s' % (n, project))

p = os.path.join(src, 'Utilities.pas')
s = open(p, encoding='utf-8', errors='surrogateescape').read()
patches = [
    ("\t\tKinFertForm.doMemoWriteLn(cStringOf(Args));\n{$ELSE}",
     "\t\tKinFertForm.doMemoWriteLn(cStringOf(Args));\n"
     "\t\t{$I-} writeln (stderr, cStringOf(Args)); flush (stderr); {$I+}\t// runner only\n{$ELSE}"),
]
if all(s.count(a) == 1 for a, b in patches):
    for a, b in patches:
        s = s.replace(a, b)
    open(p, 'w', encoding='utf-8', errors='surrogateescape').write(s)
    print('sync: log echo to stderr added to the copy of Utilities.pas')
else:
    print('sync: WARNING, Utilities.pas has changed; the copy has no echo of the log to stderr')
