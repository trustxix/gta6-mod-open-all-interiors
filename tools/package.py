"""Builds dist/open-all-interiors-v<version>.zip and dist/SHA256SUMS.txt: checks, tests, then the zip.

usage: python -I tools/package.py --asi <open_access_doors.asi> (--vise <VISE source> [--runner <vise-mod-test.exe>] | --no-tests)

The version is VERSION in scripts/open_access.luau; README.md and the newest CHANGELOG.md entry must have it. The door
helper is built from native/ (see native/CMakeLists.txt); a new build of it needs its SHA-256 put in ASI_SHA256 here, so
a zip never carries a helper nobody looked at. The same input gives the same zip, byte for byte.
The layout (one folder, then scripts/, scripts/lib/, plugins/) is what the launcher's catalog expects: keep it.
"""
import argparse
import hashlib
import os
import re
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WHEN = (2026, 1, 1, 0, 0, 0)
ASI_SHA256 = '9f54ad4948ad72eec3fffcc633bad6db5f96973f21ce01a3a7cb8c602e0f4076'  # helper 1.1.0
LIBS = ['interiors', 'interiors2', 'interiors3', 'lockpick', 'places', 'sets']
PRIVATE = re.compile(rb'[A-Za-z]:[\\/](?:Users|The )|[\\/]Users[\\/]|\.pdb|[\w.]+@(?:gmail|outlook|hotmail)\.', re.I)


def stop(why):
    sys.exit('package: ' + why)


def read(*parts):
    with open(os.path.join(ROOT, *parts), 'rb') as f:
        return f.read()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--asi', required=True)
    ap.add_argument('--vise')
    ap.add_argument('--runner')
    ap.add_argument('--no-tests', action='store_true')
    a = ap.parse_args()

    script = read('scripts', 'open_access.luau')
    version = re.search(rb'\nlocal VERSION = "(\d+(?:\.\d+)+)"\n', script)[1].decode()
    if f'Version **{version}**' not in read('README.md').decode():
        stop(f'README.md does not say version {version}')
    newest = re.search(r'^## (\S+)', read('CHANGELOG.md').decode(), re.M)[1]
    if newest != version:
        stop(f'CHANGELOG.md starts with {newest}, the script is {version}')

    files = {name: read(name) for name in ('README.md', 'CHANGELOG.md', 'LICENSE.txt')}
    files['scripts/open_access.luau'] = script
    have = sorted(os.listdir(os.path.join(ROOT, 'scripts', 'lib')))
    if have != sorted(f'open_access_{n}.luau' for n in LIBS):
        stop(f'unexpected files in scripts/lib: {have}')
    for name in have:
        files['scripts/lib/' + name] = read('scripts', 'lib', name)
    with open(a.asi, 'rb') as f:
        asi = f.read()
    if hashlib.sha256(asi).hexdigest() != ASI_SHA256:
        stop('the .asi is not the build ASI_SHA256 names')
    files['plugins/open_access_doors.asi'] = asi
    for name, data in files.items():
        if PRIVATE.search(data):
            stop(f'a private path or address in {name}: {PRIVATE.search(data)[0]!r}')

    if a.no_tests:
        print('NOT TESTED (--no-tests)')
    elif not a.vise:
        stop('no VISE source for the tests: give --vise, or --no-tests')
    else:
        cmd = [sys.executable, '-I', os.path.join(ROOT, 'tests', 'run.py'), a.vise]
        r = subprocess.run(cmd + (['--runner', a.runner] if a.runner else []), capture_output=True, text=True, errors='replace')
        print('\n'.join(x for x in r.stdout.splitlines() if x and not x.startswith('PASS')))
        if r.returncode:
            stop('the tests failed\n' + r.stderr)

    out = os.path.join(ROOT, 'dist')
    os.makedirs(out, exist_ok=True)
    top = f'open-all-interiors-v{version}'
    path = os.path.join(out, top + '.zip')
    with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in sorted(files):
            info = zipfile.ZipInfo(f'{top}/{name}', WHEN)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 0
            z.writestr(info, files[name])
    with open(path, 'rb') as f:
        digest = hashlib.sha256(f.read()).hexdigest()
    with open(os.path.join(out, 'SHA256SUMS.txt'), 'w', encoding='ascii', newline='\n') as f:
        f.write(f'{digest}  {top}.zip\n')
    print(f'{path}\n{len(files)} files, sha256 {digest}')


if __name__ == '__main__':
    main()
