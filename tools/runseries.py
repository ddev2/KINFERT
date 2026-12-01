#!/usr/bin/env python3
# >>> Claude 2026-11-23 start  new file
"""Run several KinFert settings files with kinfertcli, each in its own process, on macOS, Windows
and Linux alike.

    python3 tools/runseries.py LIST [-o FOLDER] [-q]
    python3 tools/runseries.py FILE1 FILE2 ... [-o FOLDER] [-q]

LIST is a settings file made of COMMANDFILE lines, as the main window reads it; a line that starts
with #, !, * or / is left out. The files it names are looked for beside it. FILE1 FILE2 ... are
settings files named on the command line instead.

Each file is run by kinfertcli (kinfertcli.exe on Windows, in the folder above tools), one process
per file: a process gives all its memory back when it ends, and a run that stops does not stop the
ones after it, unlike a list given to kinfertcli itself. The results go to FOLDER with -o (each run
in its <name>_results folder); without -o, to the folder of the list, or of each file, so that the
OUTPUT_DIRECTORY written in a settings file on another computer does not matter. -q is passed on to
kinfertcli: only the main steps of each run on the terminal, with the time (since 23 November 2026;
kinfertcli -s shows nothing); the log of each run is still saved as <name>_LOG.TXT beside its results.

At the end, one line per file: finished, stopped (with kinfertcli's exit code) or not found, and the
time it took. The exit code is 0 when every run finished, 1 otherwise.
"""
import os, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..'))
CLI = os.path.join(ROOT, 'kinfertcli' + ('.exe' if os.name == 'nt' else ''))


def commandfiles(listfile):
    """the files a list names, in its order, looked for beside it"""
    folder = os.path.dirname(os.path.abspath(listfile))
    names = []
    with open(listfile, encoding='utf-8', errors='replace') as f:
        for line in f:
            line = line.strip()
            if not line or line[0] in '#!*/' or '=' not in line:
                continue
            key, value = line.split('=', 1)
            if key.strip().upper() == 'COMMANDFILE' and value.strip():
                names.append(os.path.join(folder, value.strip()))
    return names


def main(args):
    if not args or args[0] in ('-h', '--help'):
        print(__doc__)
        return 0 if args else 2
    out, quiet, files = None, False, []
    i = 0
    while i < len(args):
        if args[i] == '-o' and i + 1 < len(args):
            out = os.path.abspath(args[i + 1])
            i += 2
            continue
        if args[i] == '-q':
            quiet = True
        else:
            files.append(args[i])
        i += 1
    if not os.path.exists(CLI):
        sys.exit('kinfertcli not found: ' + CLI + '\nbuild it first: python3 tools/regression.py build')
    if len(files) == 1 and os.path.isfile(files[0]) and commandfiles(files[0]):
        listfolder = os.path.dirname(os.path.abspath(files[0]))
        files = commandfiles(files[0])
        if out is None:
            out = listfolder
    results = []
    for n, f in enumerate(files, 1):
        name = os.path.basename(f)
        if not os.path.isfile(f):
            print('[%d/%d] %s: not found' % (n, len(files), name), flush=True)
            results.append((name, 'not found', 0.0))
            continue
        folder = out if out else os.path.dirname(os.path.abspath(f))
        cmd = [CLI, os.path.abspath(f), '-o', folder] + (['-q'] if quiet else [])
        print('[%d/%d] %s: running, results in %s' % (n, len(files), name, folder), flush=True)
        t0 = time.time()
        code = subprocess.call(cmd)
        dt = time.time() - t0
        state = 'finished' if code == 0 else 'stopped (exit code %d)' % code
        print('[%d/%d] %s: %s, %.0f s' % (n, len(files), name, state, dt), flush=True)
        results.append((name, state, dt))
    print('\nSummary')
    for name, state, dt in results:
        print('  %-40s %-24s %8.0f s' % (name, state, dt))
    return 0 if all(s == 'finished' for _, s, _ in results) else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
# <<< Claude 2026-11-23 end
