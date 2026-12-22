"""Runs the tests without the game and without sound.

usage: python -I tests/run.py <VISE source> [--runner <vise-mod-test.exe>] [--scripts <folder to test instead of scripts/>]
                              [--filter "text"] [--verbose]

The runner wants the script beside the tests, so they are copied to a temporary folder. The copy differs in one place:
vise.gameui.text_key needs the game, so a row's key is its words' hash. tests/no_ground runs with a natives list that
lacks the ground native, which makes that call fail.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEY = 'pcall(vise.gameui.text_key, words)'
GROUND = 'MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('vise')
    ap.add_argument('--runner')
    ap.add_argument('--scripts', default=os.path.join(ROOT, 'scripts'))
    ap.add_argument('--filter')
    ap.add_argument('--verbose', action='store_true')
    a = ap.parse_args()
    v = os.path.abspath(a.vise)
    runner = a.runner or os.path.join(v, r'build\hosts\mod-test\Release\vise-mod-test.exe')
    natives = os.path.join(v, r'profiles\natives.1.0.2.1.json')
    failed = 0
    with tempfile.TemporaryDirectory(prefix='oai-test-') as work:
        dst = os.path.join(work, 'mod')
        shutil.copytree(a.scripts, dst)
        main_script = os.path.join(dst, 'open_access.luau')
        with open(main_script, encoding='utf-8') as f:
            s = f.read()
        if s.count(KEY) != 1:
            raise SystemExit('the text key call is not where this runner expects it')
        with open(main_script, 'w', encoding='utf-8', newline='\n') as f:
            f.write(s.replace(KEY, 'pcall(vise.joaat, words)'))
        with open(natives, encoding='utf-8') as f:
            lines = f.read()
        if GROUND not in lines:
            raise SystemExit('the ground native is not in the natives list')
        pruned = os.path.join(work, 'natives-no-ground.json')
        with open(pruned, 'w', encoding='utf-8') as f:
            f.write(lines.replace(GROUND, 'MISC::NOT_IN_THIS_BUILD'))
        for folder, profile in ((os.path.join(ROOT, 'tests'), natives), (os.path.join(ROOT, 'tests', 'no_ground'), pruned)):
            tests = os.path.join(work, 'tests-' + os.path.basename(folder))
            os.mkdir(tests)
            for name in os.listdir(folder):
                if name.endswith('.test.luau'):
                    shutil.copy(os.path.join(folder, name), tests)
            cmd = [runner, dst, '--tests', tests, '--lib', os.path.join(v, r'scripts\lib'), '--natives', profile, '--seconds', '900']
            if a.filter:
                cmd += ['--filter', a.filter]
            if a.verbose:
                cmd.append('--verbose')
            failed |= subprocess.run(cmd).returncode
    return failed


if __name__ == '__main__':
    sys.exit(main())
