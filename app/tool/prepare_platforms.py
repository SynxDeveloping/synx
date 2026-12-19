"""Dostosowuje projekty platform wygenerowane przez `flutter create` do SYNX.
Uruchamiany automatycznie w GitHub Actions (i można go uruchomić ręcznie):

    flutter create --platforms=android,ios,windows,macos,web --org pl.synx --project-name synx .
    python3 tool/prepare_platforms.py

Ustawia: nazwę "SYNX", uprawnienie do internetu (Android), minimalną wersję
Androida, podpisywanie wersji produkcyjnej z pliku key.properties,
tytuł i rozmiar okna oraz dane wydawcy (Windows), sieć i sejf (macOS),
nazwę, kolory i tryb „aplikacji na ekranie początkowym” (wersja w przeglądarce)."""
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..'))


def edit(path, fn, required=True):
    full = os.path.join(ROOT, path)
    if not os.path.exists(full):
        if required:
            sys.exit(f'Brak pliku {path} — uruchom najpierw flutter create')
        return
    with open(full, encoding='utf-8') as f:
        before = f.read()
    after = fn(before)
    if after != before:
        with open(full, 'w', encoding='utf-8') as f:
            f.write(after)
        print('[zmieniono]', path)
    else:
        print('[bez zmian]', path)


# ----------------------------------------------------------------- Android
def manifest(s):
    if 'android.permission.INTERNET' not in s:
        s = s.replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
    s = re.sub(r'android:label="[^"]*"', 'android:label="SYNX"', s)
    return s


edit('android/app/src/main/AndroidManifest.xml', manifest)

SIGNING_KTS = '''
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
'''
# W skryptach .kts nazwa `java` wskazuje rozszerzenie Gradle, więc klasy importujemy na górze pliku.
KTS_IMPORTS = 'import java.io.FileInputStream\nimport java.util.Properties\n\n'


def gradle_kts(s):
    s = re.sub(r'minSdk\s*=\s*[^\n]+', 'minSdk = 23', s)
    if 'keystoreProperties' not in s:
        if 'import java.util.Properties' not in s:
            s = KTS_IMPORTS + s
        s = s.replace('\nandroid {', '\n' + SIGNING_KTS + '\nandroid {', 1)
        s = s.replace(
            '    buildTypes {',
            '''    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {''', 1)
        s = s.replace('signingConfig = signingConfigs.getByName("debug")',
                      'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") '
                      'else signingConfigs.getByName("debug")')
    return s


def gradle_groovy(s):
    s = re.sub(r'minSdkVersion\s+[^\n]+', 'minSdkVersion 23', s)
    s = re.sub(r'minSdk\s*=\s*[^\n]+', 'minSdk = 23', s)
    if 'keystoreProperties' not in s:
        s = s.replace('android {', '''def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}

android {''', 1)
        s = s.replace('    buildTypes {', '''    signingConfigs {
        release {
            if (keystorePropertiesFile.exists()) {
                keyAlias keystoreProperties['keyAlias']
                keyPassword keystoreProperties['keyPassword']
                storeFile file(keystoreProperties['storeFile'])
                storePassword keystoreProperties['storePassword']
            }
        }
    }

    buildTypes {''', 1)
        s = s.replace('signingConfig = signingConfigs.debug',
                      'signingConfig = keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug')
        s = s.replace('signingConfig signingConfigs.debug',
                      'signingConfig keystorePropertiesFile.exists() ? signingConfigs.release : signingConfigs.debug')
    return s


if os.path.exists(os.path.join(ROOT, 'android/app/build.gradle.kts')):
    edit('android/app/build.gradle.kts', gradle_kts)
else:
    edit('android/app/build.gradle', gradle_groovy, required=False)

# --------------------------------------------------------------------- iOS


def plist_set(s, key, value_xml):
    pattern = rf'<key>{key}</key>\s*<[^>]+>[^<]*</[^>]+>|<key>{key}</key>\s*<(true|false)/>'
    if re.search(pattern, s):
        return re.sub(pattern, f'<key>{key}</key>\n\t{value_xml}', s, count=1)
    return s.replace('<dict>', f'<dict>\n\t<key>{key}</key>\n\t{value_xml}', 1)


def info_plist(s):
    s = plist_set(s, 'CFBundleDisplayName', '<string>SYNX</string>')
    s = plist_set(s, 'CFBundleName', '<string>SYNX</string>')
    # Aplikacja używa tylko standardowego szyfrowania HTTPS — upraszcza TestFlight
    s = plist_set(s, 'ITSAppUsesNonExemptEncryption', '<false/>')
    # Zdjęcia w zadaniach
    s = plist_set(s, 'NSCameraUsageDescription', '<string>SYNX używa aparatu, aby dodać zdjęcie do zadania.</string>')
    s = plist_set(s, 'NSPhotoLibraryUsageDescription', '<string>SYNX potrzebuje dostępu do zdjęć, aby dodać je do zadania.</string>')
    return s


edit('ios/Runner/Info.plist', info_plist, required=False)


def podfile(s):
    # Firebase (powiadomienia) wymaga iOS 15
    s = re.sub(r"^#?\s*platform :ios, '[\d.]+'", "platform :ios, '15.0'", s, flags=re.M)
    return s


edit('ios/Podfile', podfile, required=False)

# ----------------------------------------------------------------- Windows


def win_main(s):
    s = re.sub(r'window\.Create\(L"[^"]*"', 'window.Create(L"SYNX"', s)
    s = re.sub(r'Win32Window::Size size\(\d+, \d+\)', 'Win32Window::Size size(1360, 860)', s)
    return s


def win_rc(s):
    s = re.sub(r'VALUE "CompanyName", "[^"]*"', 'VALUE "CompanyName", "SYNX"', s)
    s = re.sub(r'VALUE "FileDescription", "[^"]*"', 'VALUE "FileDescription", "SYNX"', s)
    s = re.sub(r'VALUE "ProductName", "[^"]*"', 'VALUE "ProductName", "SYNX"', s)
    s = re.sub(r'VALUE "LegalCopyright", "[^"]*"', 'VALUE "LegalCopyright", "Copyright (C) SYNX"', s)
    return s


edit('windows/runner/main.cpp', win_main, required=False)
edit('windows/runner/Runner.rc', win_rc, required=False)

# ------------------------------------------------------------------- macOS


def mac_entitlements(s):
    if 'com.apple.security.network.client' not in s:
        s = s.replace('<dict>', '<dict>\n\t<key>com.apple.security.network.client</key>\n\t<true/>', 1)
    if 'keychain-access-groups' not in s:
        s = s.replace('<dict>', '<dict>\n\t<key>keychain-access-groups</key>\n\t<array/>', 1)
    return s


edit('macos/Runner/DebugProfile.entitlements', mac_entitlements, required=False)
edit('macos/Runner/Release.entitlements', mac_entitlements, required=False)


def mac_appinfo(s):
    return re.sub(r'PRODUCT_NAME = .*', 'PRODUCT_NAME = SYNX', s)


edit('macos/Runner/Configs/AppInfo.xcconfig', mac_appinfo, required=False)
# ------------------------------------------------------------------- Przeglądarka (iPhone / każdy komputer)


def web_index(s):
    s = re.sub(r'<html[^>]*>', '<html lang="pl">', s, count=1)
    s = re.sub(r'<title>.*?</title>', '<title>SYNX</title>', s, count=1, flags=re.S)
    s = re.sub(r'<meta name="description" content="[^"]*">',
               '<meta name="description" content="SYNX — system zarządzania firmą">', s)
    s = re.sub(r'<meta name="apple-mobile-web-app-title" content="[^"]*">',
               '<meta name="apple-mobile-web-app-title" content="SYNX">', s)
    s = re.sub(r'<meta name="apple-mobile-web-app-status-bar-style" content="[^"]*">',
               '<meta name="apple-mobile-web-app-status-bar-style" content="black">', s)
    extra = []
    if 'name="viewport"' not in s:
        extra.append('<meta name="viewport" content="width=device-width, initial-scale=1.0">')
    if 'name="theme-color"' not in s:
        extra.append('<meta name="theme-color" content="#0B0B0B">')
    if 'apple-mobile-web-app-capable' not in s:
        extra.append('<meta name="apple-mobile-web-app-capable" content="yes">')
    if 'name="mobile-web-app-capable"' not in s:
        extra.append('<meta name="mobile-web-app-capable" content="yes">')
    if 'synx-bg' not in s:
        extra.append('<style id="synx-bg">html,body{background:#0B0B0B;}</style>')
    if extra:
        s = s.replace('</head>', '  ' + '\n  '.join(extra) + '\n</head>', 1)
    return s


def web_manifest(s):
    data = json.loads(s)
    data.update({
        'name': 'SYNX',
        'short_name': 'SYNX',
        'description': 'SYNX — system zarządzania firmą',
        'start_url': '.',
        'display': 'standalone',
        'background_color': '#0B0B0B',
        'theme_color': '#0B0B0B',
        'orientation': 'any',
        'lang': 'pl',
    })
    return json.dumps(data, ensure_ascii=False, indent=2) + '\n'


edit('web/index.html', web_index, required=False)
edit('web/manifest.json', web_manifest, required=False)
print('Gotowe.')
