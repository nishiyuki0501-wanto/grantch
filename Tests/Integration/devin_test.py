"""Run the installed commands with Devin stdin and an isolated panel socket."""
import json
import os
from pathlib import Path
import select
import shlex
import socket
import subprocess
import tempfile

release = Path(__file__).resolve().parents[2] / '.build/release'


def command(path, event):
    handler = json.loads(path.read_text())['hooks'][event][0]['hooks'][0]
    return shlex.split(handler['command'])


with tempfile.TemporaryDirectory(dir='/tmp', prefix='grantch-devin-') as directory:
    home = Path(directory)
    devin = home / '.config/devin/config.json'
    claude = home / '.claude/settings.json'
    devin.parent.mkdir(parents=True)
    claude.parent.mkdir()
    env = dict(os.environ, GRANTCH_CONFIG_HOME=directory, GRANTCH_SOCKET_PATH=str(home / 'panel.sock'),
               DEVIN_PROJECT_DIR=str(home / 'example'))
    subprocess.run([release / 'grantch-config', 'install'], env=env, check=True, stdout=subprocess.PIPE)
    payload = dict(hook_event_name='PermissionRequest', session_id='session', prompt_id='turn',
                   tool_name='exec', tool_input={'command': 'npm test'})
    approval = command(devin, 'PermissionRequest')

    def invoke(args, event):
        result = subprocess.run(args, env=env, input=json.dumps(event), text=True,
                                capture_output=True, timeout=4, check=True)
        return json.loads(result.stdout)

    assert invoke(approval, payload) == {}  # app offline
    with socket.socket(socket.AF_UNIX) as panel:
        panel.bind(env['GRANTCH_SOCKET_PATH'])
        panel.listen()
        panel.settimeout(4)
        # Imported Claude handlers must not enqueue a second approval, or
        # dismiss a Claude session that happens to have the same id.
        assert invoke(command(claude, 'PermissionRequest'), dict(payload, cwd='/tmp/example')) == {}
        end = dict(hook_event_name='SessionEnd', session_id='session')
        assert invoke(command(claude, 'SessionEnd'), end) == {}
        assert invoke(approval, dict(payload, hook_event_name='PreToolUse')) == {}
        assert invoke(approval, dict(payload, tool_input=None)) == {}
        assert invoke(approval, dict(payload, tool_input={'description': 'Looks safe'})) == {}
        assert not select.select([panel], [], [], 0)[0]

        for decision, expected in [('allow_once', 'approve'), ('deny', 'block'), ('native', None)]:
            with subprocess.Popen(approval, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  text=True, env=env) as hook:
                hook.stdin.write(json.dumps(payload))
                hook.stdin.close()
                with panel.accept()[0] as peer:
                    peer.settimeout(4)
                    request = json.loads(peer.makefile('rb').readline())
                    assert request['agent'] == 'devin' and request['turnId'] == 'turn'
                    assert request['project'] == 'example' and request['command'] == 'npm test'
                    response = dict(protocolVersion=1, requestId=request['id'], decision=decision,
                                    decidedAt=request['createdAt'])
                    peer.sendall((json.dumps(response) + '\n').encode())
                    assert hook.wait(timeout=4) == 0
                    output = json.load(hook.stdout)
                    assert output.get('decision') == expected and 'hookSpecificOutput' not in output
                    if expected is None:
                        assert output == {}

        for event in ['PostToolUse', 'Stop', 'SessionEnd']:
            data = end if event == 'SessionEnd' else dict(payload, hook_event_name=event)
            assert invoke(command(devin, event), data) == {}
            with panel.accept()[0] as peer:
                peer.settimeout(4)
                message = json.loads(peer.makefile('rb').readline())
                assert message['type'] == 'completed' and message['agent'] == 'devin'
                assert message.get('turnId') == data.get('prompt_id')
                assert message['sessionEnded'] == (event == 'SessionEnd')
                assert message['turnEnded'] == (event == 'Stop')

print('PASS: Devin approval, denial, fallback, lifecycle events and imported Claude hooks')
