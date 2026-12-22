"""Runs the tests without sound: python -I tests/run.py <vise-src> [script to test instead of scripts/open_access.luau]

The runner wants the script beside the tests, so they are copied to a temporary folder. The copy differs in one place:
vise.gameui.text_key needs the game, so a row's key is its words' hash.
"""
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEY = 'pcall(vise.gameui.text_key, words)'


def main():
    v = os.path.abspath(sys.argv[1])
    script = sys.argv[2] if len(sys.argv) > 2 else os.path.join(ROOT, 'scripts', 'open_access.luau')
    with tempfile.TemporaryDirectory(prefix='oai-test-') as work:
        dst = os.path.join(work, 'mod')
        shutil.copytree(os.path.join(ROOT, 'scripts'), dst)
        shutil.copytree(os.path.join(ROOT, 'tests'), os.path.join(dst, 'tests'))
        with open(script, encoding='utf-8') as f:
            s = f.read()
        if s.count(KEY) != 1:
            raise SystemExit('the text key call is not where this runner expects it')
        with open(os.path.join(dst, 'open_access.luau'), 'w', encoding='utf-8', newline='\n') as f:
            f.write(s.replace(KEY, 'pcall(vise.joaat, words)'))
        return subprocess.run([os.path.join(v, r'build\hosts\mod-test\Release\vise-mod-test.exe'), dst,
                               '--lib', os.path.join(v, r'scripts\lib'),
                               '--natives', os.path.join(v, r'profiles\natives.1.0.2.1.json'), '--verbose']).returncode


if __name__ == '__main__':
    sys.exit(main())
