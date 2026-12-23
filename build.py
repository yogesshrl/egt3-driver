"""Makes dist/EGT3_Driver_v<version>.zip, ready to drag into Content Manager:  python build.py"""
import os, re, zipfile
ROOT = os.path.dirname(os.path.abspath(__file__))
APP = os.path.join(ROOT, 'app', 'EGT3-Driver')
version = re.search(r'^VERSION = (\S+)', open(os.path.join(APP, 'manifest.ini'), encoding='utf8').read(), re.M)[1]
in_code = re.search(r"^local VERSION = '([^']+)'", open(os.path.join(APP, 'EGT3-Driver.lua'), encoding='utf8').read(), re.M)[1]
assert version == in_code, f'manifest.ini says {version}, EGT3-Driver.lua says {in_code}'
os.makedirs(os.path.join(ROOT, 'dist'), exist_ok=True)
out = os.path.join(ROOT, 'dist', f'EGT3_Driver_v{version}.zip')
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    for folder, _, files in os.walk(APP):
        for f in sorted(files):
            full = os.path.join(folder, f)
            z.write(full, 'assettocorsa/apps/lua/EGT3-Driver/' + os.path.relpath(full, APP).replace(os.sep, '/'))
    for f in ('LICENSE', 'THIRD_PARTY.md'): z.write(os.path.join(ROOT, f), 'assettocorsa/apps/lua/EGT3-Driver/' + f)
print(out, os.path.getsize(out) // 1024, 'KB')
