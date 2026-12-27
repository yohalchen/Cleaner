"""Run once per release from the source tree: python3 Tools/bump-version.py 1.1.1"""
from pathlib import Path
import plistlib
import re
import sys

root = Path(__file__).resolve().parent.parent
if len(sys.argv) != 2 or not re.fullmatch(r'\d+\.\d+\.\d+', sys.argv[1]):
    sys.exit('Supply a new version in major.minor.patch format')
version = sys.argv[1]
app = root / 'App/Info.plist'
metadata = plistlib.loads(app.read_bytes())
old = metadata['CFBundleShortVersionString']
if tuple(map(int, version.split('.'))) <= tuple(map(int, old.split('.'))):
    sys.exit(f'Version must be higher than {old}')
build = str(int(metadata['CFBundleVersion']) + 1)
changes = {}
for path in (app, root / 'FinderSync/Info.plist'):
    source = path.read_text()
    for key, value in [('CFBundleShortVersionString',version), ('CFBundleVersion',build)]:
        source, count = re.subn(rf'(<key>{key}</key>\s*<string>)[^<]+',rf'\g<1>{value}',source)
        if count != 1:
            sys.exit(f'Expected a single {key} in {path}')
    plistlib.loads(source.encode())
    changes[path] = source
project = root / 'YohalCleaner.xcodeproj/project.pbxproj'
source = project.read_text()
for key, value in [('MARKETING_VERSION',version), ('CURRENT_PROJECT_VERSION',build)]:
    source, count = re.subn(rf'{key} = [\d.]+;', f'{key} = {value};', source)
    if not count:
        sys.exit(f'Missing {key} in Xcode project')
changes[project] = source
for path, source in changes.items():
    path.write_text(source)
print(f'Cleaner {version} ({build})')
