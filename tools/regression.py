#!/usr/bin/env python3
"""The regression test of KinFert: build kinfertcli, run the reference settings, compare.

    python3 tools/regression.py build              build kinfertcli, the program without windows
    python3 tools/regression.py run [R1 R3 ...]    run settings files of tools/verif (default R1 R3 R5 R6)
    python3 tools/regression.py baseline [...]     run, and keep the results as the reference
    python3 tools/regression.py check [...]        run, and compare with the reference
    python3 tools/regression.py compare A B        compare two results folders
    python3 tools/regression.py same [...]         run with kinfertcli and with the windowed program
                                                   (the runner), and compare the two: needed once,
                                                   and after a change to the code that differs
                                                   between them (LAZARUS_GUI)

Options: --all (R1 to R7; R2 takes about twenty minutes), --no-build (use the programs as built),
--release (build in the Release mode: optimised, same checks, as kinfert.lpi's),
--out DIR (default KINFERT_runs/regression-<machine>), --ref DIR (default
KINFERT_runs/regression-reference-<machine>), where <machine> names the system and the processor,
for instance mac-arm64 or windows-amd64 (22 November 2026: KINFERT_runs is shared by the computers
that sync the project folder, and a baseline made on one replaced the reference of the other).

The reference must come from the same machine and the same kind of build as the run compared.
Every file of a results folder is compared except the logs; the line with the date and time
of the run is left out, and a zip file is compared by the content of its members.
The exit code is 0 when everything agrees, 1 otherwise.

Environment: LAZBUILD (path of lazbuild, when it is not on the PATH nor in
~/fpcupdeluxe/lazarus), LAZBUILD_ARGS (extra arguments, for instance --lazarusdir=...).
kinfertcli needs no display. The runner of "same" does: on Linux, when DISPLAY is not set,
Xvfb is started on :77.

19 November 2026 (KF-153): the runs are made with kinfertcli instead of the runner, which is kept
for "same" only. R5 no longer has inheritance; R6 (Spanish rules, with the cross-check) and R7
(Catalan rules) are new.
"""
import os, shutil, subprocess, sys, time, zipfile
# >>> Claude 2026-11-22 start
import platform

def machine_tag():
    """mac, windows or linux, and the processor: the default folders of each computer are kept
    apart, since the computers that sync the project folder share KINFERT_runs"""
    system = 'mac' if sys.platform == 'darwin' else ('windows' if os.name == 'nt' else sys.platform)
    return system + '-' + (platform.machine().lower() or 'unknown')
# <<< Claude 2026-11-22 end

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, '..'))
RUNNER_DIR = os.path.join(HERE, 'runner')
VERIF = os.path.join(HERE, 'verif')
RUNNER = os.path.join(RUNNER_DIR, 'KinFertRun' + ('.exe' if os.name == 'nt' else ''))
CLI = os.path.join(ROOT, 'kinfertcli' + ('.exe' if os.name == 'nt' else ''))
DEFAULT = ['R1', 'R3', 'R5', 'R6']
ALL = ['R1', 'R2', 'R3', 'R4', 'R5', 'R6', 'R7']
DATE_MARK = 'The date (DD/MM/YY)'
SKIP = ('.log', '_log.txt')

def lazbuild():
    c = os.environ.get('LAZBUILD') or shutil.which('lazbuild')
    if not c:
        guess = os.path.expanduser('~/fpcupdeluxe/lazarus/lazbuild')
        if os.path.exists(guess):
            c = guess
    if not c:
        sys.exit('lazbuild not found: set the environment variable LAZBUILD to its path')
    return c

def build_cli(release=False):
    """kinfertcli is built in the project folder, from kinfertcli.lpi, into lib-cli/"""
    cmd = [lazbuild(), '-B']
    if release:
        cmd.append('--build-mode=Release')
    cmd += os.environ.get('LAZBUILD_ARGS', '').split()
    cmd.append(os.path.join(ROOT, 'kinfertcli.lpi'))
    log = os.path.join(ROOT, 'lib-cli', 'build.log')
    os.makedirs(os.path.dirname(log), exist_ok=True)
    with open(log, 'w') as f:
        rc = subprocess.call(cmd, stdout=f, stderr=subprocess.STDOUT)
    if rc != 0 or not os.path.exists(CLI):
        sys.exit('kinfertcli did not build: see ' + log)
    print('kinfertcli built (%s mode): %s' % ('Release' if release else 'Default', CLI))

def build(release=False):
    subprocess.check_call([sys.executable, os.path.join(RUNNER_DIR, 'sync.py'), ROOT])
    cmd = [lazbuild(), '-B']
    if sys.platform.startswith('linux'):
        cmd.append('--ws=gtk2')
    if release:
        cmd.append('--build-mode=Release')
    cmd += os.environ.get('LAZBUILD_ARGS', '').split()
    cmd.append(os.path.join(RUNNER_DIR, 'kinfertrun.lpi'))
    log = os.path.join(RUNNER_DIR, 'build.log')
    with open(log, 'w') as f:
        rc = subprocess.call(cmd, stdout=f, stderr=subprocess.STDOUT)
    if rc != 0 or not os.path.exists(RUNNER):
        sys.exit('the runner did not build: see ' + log)
    print('runner built (%s mode): %s' % ('Release' if release else 'Default', RUNNER))

def display_env():
    env = dict(os.environ)
    if sys.platform.startswith('linux') and not env.get('DISPLAY'):
        if subprocess.call(['pgrep', '-f', 'Xvfb :77'], stdout=subprocess.DEVNULL) != 0:
            subprocess.Popen(['Xvfb', ':77', '-screen', '0', '1280x1024x24'],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            time.sleep(2)
        env['DISPLAY'] = ':77'
    return env

def run(name, out, gui=False):
    """one settings file of tools/verif, with kinfertcli, or with the runner when gui is true"""
    cfg = os.path.join(VERIF, name + '.txt')
    if not os.path.exists(cfg):
        sys.exit('no settings file ' + cfg)
    dest = os.path.join(out, name)
    shutil.rmtree(dest, ignore_errors=True)
    os.makedirs(dest)
    t0 = time.time()
    with open(os.path.join(dest, 'run.stderr.log'), 'w') as f:
        if gui:
            rc = subprocess.call([RUNNER, VERIF, name + '.txt', dest, os.path.join(dest, 'run.log')],
                                 stdout=f, stderr=subprocess.STDOUT, env=display_env())
        else:
            rc = subprocess.call([CLI, cfg, '-o', dest, '-q'], stdout=f, stderr=subprocess.STDOUT)
    print('%s%s: exit code %d, %.0f s' % (name, ' (windowed program)' if gui else '', rc, time.time() - t0))
    return rc == 0

def results_folder(d):
    """the folder <name>_results inside d, or d itself"""
    subs = [x for x in os.listdir(d) if x.endswith('_results') and os.path.isdir(os.path.join(d, x))]
    return os.path.join(d, subs[0]) if len(subs) == 1 else d

def content(path):
    """what is compared for one file: text without the date line, or the members of a zip"""
    if path.lower().endswith('.zip'):
        with zipfile.ZipFile(path) as z:
            return {n: z.read(n) for n in sorted(z.namelist())}
    with open(path, 'rb') as f:
        lines = f.read().split(b'\n')
    return [l for l in lines if DATE_MARK.encode() not in l]

def compare(a, b):
    a, b = results_folder(a), results_folder(b)
    fa = {x for x in os.listdir(a) if not x.lower().endswith(SKIP) and os.path.isfile(os.path.join(a, x))}
    fb = {x for x in os.listdir(b) if not x.lower().endswith(SKIP) and os.path.isfile(os.path.join(b, x))}
    same = True
    for x in sorted(fa | fb):
        if x not in fa or x not in fb:
            print('   only in %s: %s' % ('the first' if x in fa else 'the second', x))
            same = False
            continue
        ca, cb = content(os.path.join(a, x)), content(os.path.join(b, x))
        if ca == cb:
            print('   same      ' + x)
        else:
            same = False
            where = ''
            if isinstance(ca, list) and isinstance(cb, list):
                n = next((i for i, (u, v) in enumerate(zip(ca, cb)) if u != v), min(len(ca), len(cb)))
                where = ' (first difference at line %d, the date line not counted)' % (n + 1)
            print('   DIFFERENT ' + x + where)
    return same

def main():
    args = sys.argv[1:]
    if not args or args[0] in ('-h', '--help'):
        print(__doc__)
        return 0
    cmd, rest = args[0], args[1:]
    def opt(flag, default):
        if flag in rest:
            i = rest.index(flag)
            v = rest[i + 1]
            del rest[i:i + 2]
            return v
        return default
# >>> Claude 2026-11-22 start
#    out = os.path.abspath(opt('--out', os.path.join(ROOT, 'KINFERT_runs', 'regression')))
#    ref = os.path.abspath(opt('--ref', os.path.join(ROOT, 'KINFERT_runs', 'regression-reference')))
    out = os.path.abspath(opt('--out', os.path.join(ROOT, 'KINFERT_runs', 'regression-' + machine_tag())))
    ref = os.path.abspath(opt('--ref', os.path.join(ROOT, 'KINFERT_runs', 'regression-reference-' + machine_tag())))
# <<< Claude 2026-11-22 end
    no_build = '--no-build' in rest
    everything = '--all' in rest
    release = '--release' in rest
    rest = [r for r in rest if not r.startswith('--')]
    if cmd == 'build':
        build_cli(release)
        return 0
    if cmd == 'compare':
        if len(rest) != 2:
            sys.exit('compare needs two folders')
        return 0 if compare(rest[0], rest[1]) else 1
    if cmd not in ('run', 'baseline', 'check', 'same'):
        sys.exit('unknown command ' + cmd + '; see --help')
    names = rest or (ALL if everything else DEFAULT)
    if cmd == 'same':
        if not no_build:
            build_cli(release)
            build(release)
        ok = True
        for name in names:
            a = run(name, os.path.join(out, 'cli'))
            b = run(name, os.path.join(out, 'gui'), gui=True)
            ok = ok and a and b and compare(os.path.join(out, 'cli', name), os.path.join(out, 'gui', name))
        print('SAME: ' + ('kinfertcli and the windowed program give the same results' if ok
                          else 'DIFFERENCES OR FAILURES, see above'))
        return 0 if ok else 1
    if not no_build:
        build_cli(release)
    if not os.path.exists(CLI):
        sys.exit('kinfertcli is not built: python3 tools/regression.py build')
    dest = ref if cmd == 'baseline' else out
    ok = True
    for name in names:
        finished = run(name, dest)
        ok = ok and finished
        if cmd == 'check':
            r = os.path.join(ref, name)
            if not os.path.isdir(r):
                print('   no reference for %s: run "baseline %s" with a build you trust' % (name, name))
                ok = False
            elif not compare(os.path.join(dest, name), r):
                ok = False
    if cmd == 'baseline':
        print('reference kept in ' + ref)
    if cmd == 'check':
        print('REGRESSION: ' + ('all the same' if ok else 'DIFFERENCES OR FAILURES, see above'))
    return 0 if ok else 1

if __name__ == '__main__':
    sys.exit(main())
