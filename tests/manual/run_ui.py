#!/usr/bin/env python3
"""Opt-in integration probe with an attached Neovim UI and a 45s phase deadline.

Requires Python msgpack, bootstrapped Devicons, a trusted host checkout
and Catppuccin. Only scoped and session phases need Scope. No plugin installs
or private local configuration are involved.
"""
import argparse
import json
import os
from pathlib import Path
import queue
import shutil
import signal
import subprocess
import tempfile
import threading
import time

try:
    import msgpack
except ImportError:
    raise SystemExit('The optional attached UI probe requires Python msgpack')

ROOT = Path(__file__).resolve().parents[2]


def run_phase(nvim, phase, env, cwd):
    replies, grids = queue.Queue(), {}
    deadline = time.monotonic() + 45
    with tempfile.TemporaryFile() as errors, subprocess.Popen(
        [nvim, '--embed', '--headless', '--noplugin', '-u', 'NONE', '-i', 'NONE'],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=errors,
        env=env, cwd=cwd, bufsize=0, start_new_session=os.name != 'nt',
    ) as process:
        # Redraw notifications share stdout with RPC replies. Rebuild the screen
        # in stream order and send only replies to the synchronous caller.
        def read():
            try:
                for packet in msgpack.Unpacker(process.stdout, raw=False, read_size=4096):
                    if packet[0] == 1:
                        replies.put(packet)
                    elif packet[:2] == [2, 'redraw']:
                        for event in packet[2]:
                            for args in event[1:]:
                                if event[0] == 'grid_resize':
                                    grid, width, height = args
                                    grids[grid] = [[' '] * width for _ in range(height)]
                                elif event[0] == 'grid_line':
                                    grid, row, col, cells = args[:4]
                                    for cell in cells:
                                        for _ in range(cell[2] if len(cell) > 2 else 1):
                                            grids[grid][row][col] = cell[0]
                                            col += 1
                                elif event[0] == 'grid_clear':
                                    for row in grids[args[0]]:
                                        row[:] = [' '] * len(row)
                replies.put(RuntimeError('Neovim exited before replying'))
            except Exception as error:
                replies.put(error)

        thread = threading.Thread(target=read, daemon=True)
        thread.start()
        serial = 0

        def rpc(method, args):
            nonlocal serial
            serial += 1
            process.stdin.write(msgpack.packb([0, serial, method, args]))
            try:
                reply = replies.get(timeout=max(0.01, deadline - time.monotonic()))
            except queue.Empty:
                raise TimeoutError(f'{phase}: no reply to {method} within the 45s deadline') from None
            if isinstance(reply, Exception):
                raise reply
            if reply[1] != serial or reply[2] is not None:
                raise RuntimeError(f'{phase}: {method} failed: {reply[2] or reply}')
            return reply[3]

        def click(button, column, condition, *args):
            # Mouse input is queued. Wait for the selection or float before
            # asking Lua to inspect it, even on a busy CI runner.
            for action in ('press', 'release'):
                rpc('nvim_input_mouse', [button, action, '', 0, 0, column])
            until = min(deadline, time.monotonic() + 3)
            while time.monotonic() < until:
                if rpc('nvim_exec_lua', [condition, list(args)]):
                    return
                time.sleep(0.02)
            raise TimeoutError(f'{phase}: {button} click at column {column} had no effect')

        try:
            rpc('nvim_ui_attach', [180, 60, {'ext_linegrid': True}])
            result = rpc('nvim_exec_lua', [
                'local path, phase = ...; return assert(loadfile(path))(phase)',
                [str(ROOT / 'tests/manual/ui_probe.lua'), phase],
            ])
            if result.get('mouse_probe'):
                click('left', result['column'], 'return vim.api.nvim_get_current_buf() == ...', result['target'])
                column = rpc('nvim_exec_lua', ['return bufferline_right_click_column()', []])
                click('right', column, 'return vim.api.nvim_win_get_config(0).relative == "editor"')
                rpc('nvim_ui_try_resize', [48, 20])
                result = rpc('nvim_exec_lua', ['return finish_bufferline_ui_probe()', []])
            result['screen'] = [''.join(row).rstrip() for row in grids.get(1, [])]
            return result
        finally:
            if process.poll() is None:
                if os.name == 'nt':
                    process.kill()
                else:
                    os.killpg(process.pid, signal.SIGKILL)
            process.wait(timeout=5)
            thread.join(timeout=1)
            errors.seek(0)
            stderr = errors.read().decode(errors='replace')
            if stderr:
                print(stderr)


def phase_environment(home, project, args, icons, phase):
    # Each editor gets a fresh profile, even when it restores the session
    # files from the previous process. Keep temporary sockets here as well.
    home.mkdir(mode=0o700)
    # Host specs run in the child. Pass only process and locale settings,
    # keeping personal editor settings and unrelated credentials out of it.
    keep = ('PATH', 'LANG', 'LC_ALL', 'LC_CTYPE', 'TERM', 'COLORTERM',
            'SYSTEMROOT', 'WINDIR', 'COMSPEC', 'PATHEXT')
    env = {key: os.environ[key] for key in keep if key in os.environ}
    env.update(
        HOME=str(home), USERPROFILE=str(home), NVIM_APPNAME='nvim',
        APPDATA=str(home / 'AppData/Roaming'), LOCALAPPDATA=str(home / 'AppData/Local'),
        NVIM_LOG_FILE=str(home / 'nvim.log'), BUFFERLINE_ROOT=str(ROOT),
        BUFFERLINE_CONFIG_ROOT=str(args.config.resolve()),
        BUFFERLINE_THEME=str(args.theme.resolve()), BUFFERLINE_ICONS=str(icons),
        BUFFERLINE_PROBE_DIR=str(project),
    )
    if phase != 'global':
        env['BUFFERLINE_SCOPE'] = str(args.scope.resolve())
    for key in ('XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME',
                'XDG_RUNTIME_DIR', 'TMPDIR'):
        path = home / key
        path.mkdir(mode=0o700)
        env[key] = str(path)
    env['TMP'] = env['TEMP'] = env['TMPDIR']
    return env


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--nvim', required=True)
    parser.add_argument('--config', type=Path, required=True)
    parser.add_argument('--scope', type=Path, help='Scope checkout, optional for --phases global')
    parser.add_argument('--theme', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--phases', default='scoped,global,save,restore',
                        help='comma-separated phases (default: %(default)s), save must precede restore')
    args = parser.parse_args()
    nvim = shutil.which(args.nvim)
    if not nvim:
        parser.error(f'Neovim executable not found: {args.nvim}')
    nvim = str(Path(nvim).resolve())
    phases = [phase.strip() for phase in args.phases.split(',')]
    if not set(phases) <= {'scoped', 'global', 'save', 'restore'}:
        parser.error('expected comma-separated phases from scoped,global,save,restore')
    if 'restore' in phases and 'save' not in phases[:phases.index('restore')]:
        parser.error('restore requires save earlier in the same run')
    icons = ROOT / '.tests/site/pack/deps/start/nvim-web-devicons'
    fixtures = [args.config / 'lua/plugins/ui.lua', args.theme / 'lua/catppuccin', icons]
    if set(phases) - {'global'}:
        if not args.scope:
            parser.error('--scope is required for scoped, save and restore')
        fixtures.append(args.scope / 'lua/scope')
    if {'save', 'restore'}.intersection(phases):
        fixtures.append(args.config / 'lua/plugins/session.lua')
    for path in fixtures:
        if not path.exists():
            hint = ' (run bash scripts/bootstrap-tests.sh)' if path == icons else ''
            parser.error(f'missing fixture: {path}{hint}')
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='bufferline-ui-') as directory:
        root = Path(directory).resolve()
        # Only the synthetic files and session scripts need to survive a
        # restart. Never use a plugin or the host checkout as Neovim's cwd.
        project = root / 'project'
        project.mkdir()
        for index, phase in enumerate(phases):
            home = root / f'{index}-{phase}'
            env = phase_environment(home, project, args, icons, phase)
            result = run_phase(nvim, phase, env, project)
            (args.output / (phase + '.json')).write_text(
                json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
            print(json.dumps({k: v for k, v in result.items() if k != 'screen'}), flush=True)


if __name__ == '__main__':
    main()
