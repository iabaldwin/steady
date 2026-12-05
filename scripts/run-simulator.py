"""Install and launch the built app in an available iPhone simulator."""
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys


def run(*args, **kwargs):
    return subprocess.run(args, check=True, text=True, **kwargs)


def main():
    app = Path(__file__).resolve().parent.parent / '.build-ios/Build/Products/Debug-iphonesimulator/Steady.app'
    if not app.is_dir():
        sys.exit('Build the app first with make build.')
    with (app / 'Info.plist').open('rb') as file:
        bundle_id = plistlib.load(file)['CFBundleIdentifier']
    result = run('xcrun', 'simctl', 'list', 'devices', 'available', '--json', capture_output=True)
    runtimes = json.loads(result.stdout)['devices']
    runtime_order = sorted(runtimes, key=lambda name: tuple(map(int, re.findall(r'\d+', name))), reverse=True)
    devices = [dict(device, runtime=runtime) for runtime in runtime_order
               if 'iOS' in runtime for device in runtimes[runtime]
               if device.get('isAvailable') and device['name'].startswith('iPhone')]
    requested = sys.argv[1] if len(sys.argv) > 1 else ''
    if requested:
        devices = [device for device in devices if device['udid'] == requested]
    if not devices:
        sys.exit('No matching iPhone simulator. Install an iOS simulator runtime in Xcode > Settings > Components, then use make simulators.')
    # Prefer the newest installed runtime, then a booted iPhone on that runtime.
    newest = [item for item in devices if item['runtime'] == devices[0]['runtime']]
    device = next((item for item in newest if item['state'] == 'Booted'), newest[0])
    udid = device['udid']
    print(f"Launching Steady on {device['name']} ({udid})", flush=True)
    if device['state'] != 'Booted':
        run('xcrun', 'simctl', 'boot', udid)
    run('xcrun', 'simctl', 'bootstatus', udid, '-b')
    developer = Path(run('xcode-select', '-p', capture_output=True).stdout.strip())
    hub = developer.parent / 'Applications/DeviceHub.app'
    simulator = developer / 'Applications/Simulator.app'
    if hub.is_dir():
        run('open', '-a', str(hub))
    elif simulator.is_dir():
        run('open', '-a', str(simulator), '--args', '-CurrentDeviceUDID', udid)
    else:
        print('Simulator UI not found in selected Xcode; continuing with simctl.', flush=True)
    run('xcrun', 'simctl', 'install', udid, str(app))
    run('xcrun', 'simctl', 'launch', '--terminate-running-process', udid, bundle_id)


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.stderr:
            print(error.stderr, file=sys.stderr)
        sys.exit(error.returncode)
