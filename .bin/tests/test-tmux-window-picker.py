#!/usr/bin/env python3
"""Behavior checks on isolated tmux sockets with sleep stubs and a PTY client."""
import json
import os
from pathlib import Path
import pty
import subprocess
import tempfile
import time
import unittest
import uuid

ROOT = Path(__file__).resolve().parents[2]
PICKER = ROOT / '.bin/tmux-window-picker'


class PickerTest(unittest.TestCase):
    def tmux(self, *args):
        return subprocess.check_output(['tmux', '-L', self.socket, *args], text=True).strip()

    def setUp(self):
        self.socket = 'picker-test-' + uuid.uuid4().hex
        self.tmp = tempfile.TemporaryDirectory(prefix='picker-test-')
        self.env = dict(os.environ, TERM='xterm-256color')
        self.env.pop('TMUX', None)
        self.env.pop('TMUX_PANE', None)
        subprocess.run(['tmux', '-L', self.socket, '-f', '/dev/null', 'new-session', '-d', '-s', 'alpha', '-n', 'one', 'exec sleep 2147483647'], env=self.env, check=True)
        self.tmux('set-option', '-g', 'default-command', 'exec sleep 2147483647')
        hooks = '\n'.join(line for line in (ROOT / '.tmux.conf').read_text().splitlines() if line.startswith('set-hook') and '[719]' in line)
        config = Path(self.tmp.name) / 'hooks.conf'
        config.write_text(hooks)
        self.hooks_config = config
        self.one = self.tmux('display-message', '-p', '-t', 'alpha:0', '#{window_id}')
        self.two = self.tmux('new-window', '-d', '-t', 'alpha', '-n', 'two', '-P', '-F', '#{window_id}')
        self.beta = self.tmux('new-session', '-d', '-s', 'beta', '-P', '-F', '#{window_id}')
        self.hidden = self.tmux('new-session', '-d', '-s', 'agents-test', '-P', '-F', '#{window_id}')
        self.master, slave = pty.openpty()
        self.client_process = subprocess.Popen(['tmux', '-L', self.socket, 'attach', '-t', 'alpha'], stdin=slave, stdout=slave, stderr=slave, env=self.env)
        os.close(slave)
        for _ in range(100):
            self.client = self.tmux('list-clients', '-F', '#{client_name}')
            if self.client:
                break
            time.sleep(.02)
        self.assertTrue(self.client)

    def tearDown(self):
        subprocess.run(['tmux', '-L', self.socket, 'kill-server'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.client_process.wait(timeout=5)
        os.close(self.master)
        self.tmp.cleanup()

    def visit(self, target):
        self.tmux('switch-client', '-c', self.client, '-t', target)
        subprocess.run([str(PICKER), '-L', self.socket, '--record', target], env=self.env, check=True)
        return float(self.tmux('show-option', '-wqv', '-t', target, '@window_picker_score').split()[1])

    def wait_for_visit(self, target):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            value = self.tmux('show-option', '-wqv', '-t', target, '@window_picker_last')
            if value:
                return value
            time.sleep(.01)
        self.fail('visit hook did not record ' + target)

    def inspect_picker(self, select=''):
        """Drive both fzf toggles through all four states and execute previews."""
        stub = Path(self.tmp.name) / 'fzf'
        stub.write_text('''#!/usr/bin/env python3
import json, os, shlex, subprocess, sys
from pathlib import Path
args = sys.argv[1:]
initial = sys.stdin.read().splitlines()
def binding(event):
    return next(a.split(event + ':transform:', 1)[1] for a in args if event + ':transform:' in a)
def run(command, prompt, **extra):
    return subprocess.check_output(['bash', '-c', command], env=dict(os.environ, FZF_PROMPT=prompt, **extra), text=True)
start = next(a.split('=', 1)[1] for a in args if a.startswith('--prompt='))
states = {start: initial}
transitions = {}
pending = [start]
while pending:
    prompt = pending.pop()
    for key in ('ctrl-s', 'ctrl-t'):
        action = run(binding(key), prompt)
        target, command = action.removeprefix('change-prompt(').split(')+reload(', 1)
        rows = run(command[:-1], prompt).splitlines()
        transitions[prompt + key] = target
        if target in states:
            assert states[target] == rows
        else:
            states[target] = rows
            pending.append(target)
positions = {prompt: [run(binding('load'), prompt), run(binding('change'), prompt, FZF_QUERY='query'),
                      run(binding('change'), prompt, FZF_QUERY='')] for prompt in states}
preview = next(a.split('=', 1)[1] for a in args if a.startswith('--preview='))
for row in states['all/ranked> ']:
    subprocess.run(['bash', '-c', preview.replace('{1}', shlex.quote(row.split('\\t')[0]))], check=True, stdout=subprocess.DEVNULL)
Path(os.environ['PICKER_REPORT']).write_text(json.dumps(dict(initial=initial, states=states, transitions=transitions, positions=positions, args=args)))
selection = os.environ['PICKER_SELECT']
if selection:
    print(next(row for row in states['all/ranked> '] if row.split('\\t')[0].endswith(':' + selection)))
else:
    sys.exit(1)
''')
        stub.chmod(0o755)
        report = Path(self.tmp.name) / 'report.json'
        env = dict(self.env, PATH=self.tmp.name + os.pathsep + os.environ['PATH'],
                   PICKER_REPORT=str(report), PICKER_SELECT=select)
        subprocess.run([str(PICKER), '-L', self.socket, '--client', self.client], env=env, check=True)
        return json.loads(report.read_text())

    def windows(self, rows):
        return [row.split('\t')[0].split(':')[1] for row in rows]

    def test_hidden_windows_and_sessions_never_reach_rows_or_previews(self):
        self.tmux('link-window', '-s', self.one, '-t', 'beta:9')
        self.tmux('set-option', '-t', 'alpha', '@hidden', '0')
        for value in ('1', 'true'):
            with self.subTest(hidden=value):
                self.tmux('set-option', '-w', '-t', self.two, '@hidden', value)
                self.tmux('set-option', '-p', '-t', self.two, '@hidden', '0')
                self.tmux('set-option', '-t', 'beta', '@hidden', value)
                self.tmux('set-option', '-w', '-t', self.beta, '@hidden', '0')
                result = self.inspect_picker()
                for rows in result['states'].values():
                    self.assertEqual(self.windows(rows), [self.one])
                    self.assertIn('alpha:', rows[0])
        self.tmux('set-option', '-wu', '-t', self.two, '@hidden')
        self.tmux('set-option', '-u', '-t', 'beta', '@hidden')
        result = self.inspect_picker()
        self.assertEqual(len(result['initial']), 2)
        self.assertEqual(len(result['states']['all/ranked> ']), 4)

    def test_empty_current_scope_can_toggle_to_visible_other_sessions(self):
        self.tmux('set-option', '-t', 'alpha', '@hidden', 'true')
        self.tmux('set-option', '-w', '-t', self.one, '@hidden', '0')
        result = self.inspect_picker()
        self.assertEqual(result['initial'], [])
        self.assertEqual(result['states']['current/original> '], [])
        for order in ('ranked', 'original'):
            self.assertEqual(self.windows(result['states'][f'all/{order}> ']), [self.beta])
            self.assertEqual(result['positions'][f'current/{order}> '], ['pos(1)', 'first', 'pos(1)'])
        self.inspect_picker(select=self.beta)
        self.assertEqual(self.tmux('list-clients', '-F', '#{window_id}'), self.beta)

    def test_hidden_group_member_does_not_hide_visible_link_and_current_group_wins(self):
        self.tmux('new-session', '-d', '-s', 'alpha-group', '-t', 'alpha')
        self.tmux('set-option', '-t', 'alpha', '@hidden', 'true')
        self.tmux('set-option', '-w', '-t', self.one, '@hidden', '0')
        result = self.inspect_picker()
        self.assertEqual(result['initial'], [])
        rows = result['states']['all/original> ']
        self.assertEqual(self.windows(rows), [self.one, self.two, self.beta])
        self.assertTrue(all('alpha-group:' in r for r in rows[:2]))
        self.tmux('set-option', '-u', '-t', 'alpha', '@hidden')
        self.tmux('switch-client', '-c', self.client, '-t', 'alpha-group:' + self.one)
        result = self.inspect_picker()
        self.assertEqual(self.windows(result['initial']), [self.one, self.two])
        self.assertTrue(all('alpha-group:' in r for r in result['initial']))
        self.assertEqual(len(result['states']['all/original> ']), 3)

    def test_decay_and_rapid_revisit_coalescing(self):
        target = 'alpha:' + self.one
        previous_time = time.time() - 15 * 60
        self.tmux('set-option', '-w', '-t', target, '@window_picker_score', f'8 {previous_time}')
        subprocess.run([str(PICKER), '-L', self.socket, '--record', target], env=self.env, check=True)
        recorded = self.tmux('show-option', '-wqv', '-t', target, '@window_picker_score')
        value, updated = map(float, recorded.split())
        expected = 8 * 0.5 ** ((updated - previous_time) / 900) + 1
        self.assertAlmostEqual(value, expected, places=8)
        self.assertEqual(float(self.tmux('show-option', '-wqv', '-t', target, '@window_picker_last')), updated)
        subprocess.run([str(PICKER), '-L', self.socket, '--record', target], env=self.env, check=True)
        self.assertEqual(self.tmux('show-option', '-wqv', '-t', target, '@window_picker_score'), recorded)
        # The last-visit stamp is never coalesced.
        self.assertGreater(float(self.tmux('show-option', '-wqv', '-t', target, '@window_picker_last')), updated)

    def test_idle_history_keeps_order_without_mutating_scores(self):
        self.visit('alpha:' + self.one)
        unvisited = self.tmux('new-window', '-d', '-t', 'alpha', '-P', '-F', '#{window_id}')
        for idle in (20 * 60, 12 * 3600, 30 * 86400):
            with self.subTest(idle_seconds=idle):
                now = time.time()
                records = {self.one: f'1 {now-idle}', self.two: f'8 {now-idle}', self.beta: f'4 {now-idle-900}'}
                for window, record in records.items():
                    self.tmux('set-option', '-w', '-t', window, '@window_picker_score', record)
                result = self.inspect_picker()
                self.assertEqual(self.windows(result['initial']), [self.two, self.one, unvisited])
                self.assertEqual(self.windows(result['states']['all/ranked> ']), [self.two, self.beta, self.one, unvisited])
                for window, record in records.items():
                    self.assertEqual(self.tmux('show-option', '-wqv', '-t', window, '@window_picker_score'), record)

    def test_history_all_toggle_combinations_cursor_preview_and_switch(self):
        second = self.visit('alpha:' + self.two)
        third = self.visit('beta:' + self.beta)
        self.assertGreater(third, second)
        self.visit('alpha:' + self.one)
        self.tmux('new-session', '-d', '-s', 'alpha-group', '-t', 'alpha')
        # Session order differs from ranking, so both sorting paths are observable.
        now = time.time()
        for window, value in [(self.one, 4), (self.two, 8), (self.beta, 2)]:
            self.tmux('set-option', '-w', '-t', window, '@window_picker_score', f'{value} {now}')
        result = self.inspect_picker(select=self.beta)
        expected = {'current/ranked> ': [self.two, self.one], 'current/original> ': [self.one, self.two],
                    'all/ranked> ': [self.two, self.one, self.beta], 'all/original> ': [self.one, self.two, self.beta]}
        for prompt, windows in expected.items():
            self.assertEqual(self.windows(result['states'][prompt]), windows)
            scope, order = prompt[:-2].split('/')
            self.assertEqual(result['transitions'][prompt + 'ctrl-s'], scope + '/' + ('original' if order == 'ranked' else 'ranked') + '> ')
            self.assertEqual(result['transitions'][prompt + 'ctrl-t'], ('all' if scope == 'current' else 'current') + '/' + order + '> ')
            position = 'pos(3)' if scope == 'all' else 'pos(1)' if order == 'ranked' else 'pos(2)'
            self.assertEqual(result['positions'][prompt], [position, 'first', position])
        self.assertEqual(result['initial'], result['states']['current/ranked> '])
        self.assertTrue(all('agents-' not in r and 'alpha-group' not in r for r in result['states']['all/ranked> ']))
        self.assertEqual(self.tmux('list-clients', '-F', '#{window_id}'), self.beta)
        reopened = self.inspect_picker()
        self.assertEqual(self.windows(reopened['initial']), [self.beta])
        self.assertEqual(reopened['positions']['all/ranked> '], ['pos(2)', 'first', 'pos(2)'])
        # The installed fzf accepts every option and searches visible labels.
        filtered = subprocess.check_output(['fzf', *result['args'], '--filter=beta'],
            input='\n'.join(result['states']['all/ranked> ']) + '\n', text=True, env=self.env)
        self.assertIn('beta:', filtered)
        self.assertEqual(len(filtered.splitlines()), 1)

    def test_detached_agent_sessions_popup_and_rename_preserve_history(self):
        self.tmux('source-file', str(self.hooks_config))
        self.tmux('switch-client', '-c', self.client, '-t', 'alpha:' + self.two)
        self.wait_for_visit('alpha:' + self.two)
        self.tmux('switch-client', '-c', self.client, '-t', 'alpha:' + self.one)
        self.wait_for_visit('alpha:' + self.one)
        before = self.tmux('show-option', '-wqv', '-t', self.one, '@window_picker_score')
        self.tmux('display-popup', '-c', self.client, '-E', 'true')
        self.assertEqual(self.tmux('show-option', '-wqv', '-t', self.one, '@window_picker_score'), before)
        self.tmux('rename-window', '-t', self.one, 'renamed $(touch SHOULD_NOT_EXIST)')
        self.assertEqual(self.tmux('show-option', '-wqv', '-t', self.one, '@window_picker_score'), before)
        for target in ('beta:' + self.beta, 'agents-test:' + self.hidden):
            subprocess.run([str(PICKER), '-L', self.socket, '--record', target], env=self.env, check=True)
            self.assertEqual(self.tmux('show-option', '-wqv', '-t', target, '@window_picker_score'), '')
        # Shell metacharacters in labels and temporary paths stay data.
        strange_tmp = Path(self.tmp.name) / "space ' quote; $dollar"
        strange_tmp.mkdir()
        self.env['TMPDIR'] = str(strange_tmp)
        self.inspect_picker()
        self.assertFalse((ROOT / 'SHOULD_NOT_EXIST').exists())


if __name__ == '__main__':
    unittest.main()
