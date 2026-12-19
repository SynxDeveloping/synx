"""Usuwa biblioteki niepotrzebne na danej platformie przed budowaniem.

    python tool/platform_strip.py windows   # bez Firebase (Windows; iOS — kontrola kompilacji)
    python tool/platform_strip.py mobile    # bez powiadomień systemowych Windows (Android, przeglądarka)

Firebase dla Windows (C++) jest ogromny, a biblioteka powiadomień Windows
wymaga na Androidzie dodatkowej konfiguracji — każda wersja dostaje tylko swoje."""
import os
import re
import shutil
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))
target = sys.argv[1] if len(sys.argv) > 1 else ''
if target not in ('windows', 'mobile'):
    sys.exit('Użycie: platform_strip.py windows|mobile')

if target == 'windows':
    pattern, src, dst = r'firebase_[a-z_]+', 'fcm_stub.dart', 'fcm.dart'
else:
    pattern, src, dst = r'flutter_local_notifications', 'desktop_toast_stub.dart', 'desktop_toast.dart'

pub = os.path.join(ROOT, 'pubspec.yaml')
with open(pub, encoding='utf-8') as f:
    s = f.read()
s = re.sub(r'^\s*(' + pattern + r'):.*\n', '', s, flags=re.M)
with open(pub, 'w', encoding='utf-8') as f:
    f.write(s)
shutil.copyfile(os.path.join(ROOT, 'tool', src), os.path.join(ROOT, 'lib', 'core', 'push', dst))
print('Przygotowano biblioteki dla:', target)
