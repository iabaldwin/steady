"""Configure Steady with a public Google iOS OAuth client ID (no secret)."""
from pathlib import Path
import re
import shutil
import subprocess
import sys


def main():
    client_id = (sys.argv[1] if len(sys.argv) > 1 else '').strip()
    if not client_id:
        client_id = input('Google iOS OAuth client ID: ').strip()
    if not re.fullmatch(r'[0-9]+-[a-zA-Z0-9_-]+\.apps\.googleusercontent\.com', client_id):
        sys.exit('Expected an iOS client ID such as 123456-abc.apps.googleusercontent.com, not a client secret.')
    if not shutil.which('xcodegen'):
        sys.exit('XcodeGen is required to apply the configuration. Install it before retrying.')
    root = Path(__file__).resolve().parent.parent
    spec = root / 'project.yml'
    original = spec.read_text()
    updated, count = re.subn(r'(?m)^    GOOGLE_CLIENT_ID: .*$', f'    GOOGLE_CLIENT_ID: {client_id}', original)
    updated, reversed_count = re.subn(r'(?m)^    GOOGLE_REVERSED_CLIENT_ID: .*$',
                                    f"    GOOGLE_REVERSED_CLIENT_ID: {'.'.join(reversed(client_id.split('.')))}", updated)
    if count != 1 or reversed_count != 1:
        sys.exit('Expected exactly one Google client ID and URL scheme in project.yml. No files changed.')
    spec.write_text(updated)
    try:
        subprocess.run(['xcodegen', 'generate', '--spec', str(spec)], cwd=root, check=True)
    except subprocess.CalledProcessError:
        spec.write_text(original)
        sys.exit('Project generation failed. Restored project.yml; fix the error and retry.')
    print('Google client ID and callback URL configured. Run make run, then Settings > Sign in with Google.')


if __name__ == '__main__':
    try:
        main()
    except (EOFError, KeyboardInterrupt):
        sys.exit('Configuration cancelled. No files changed.')
