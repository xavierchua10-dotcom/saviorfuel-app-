#!/usr/bin/env python3
"""Run after `flutter create`: applies SaviorFuel's Android settings."""
import json, os, re, shutil, sys

APP_ID = 'com.savior.saviorfuel'
MAIN = 'android/app/src/main'


def read(p):
    with open(p, encoding='utf-8') as f:
        return f.read()


def write(p, s):
    with open(p, 'w', encoding='utf-8') as f:
        f.write(s)


# Permissions and app name.
manifest = f'{MAIN}/AndroidManifest.xml'
s = read(manifest)
if 'android.permission.CAMERA' not in s:
    s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
    s = s.replace('<application', '''<uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="com.android.vending.BILLING"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.RECORD_AUDIO"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-feature android:name="android.hardware.camera" android:required="false"/>
    <queries>
        <intent><action android:name="android.speech.RecognitionService"/></intent>
    </queries>
    <application''', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="SaviorFuel"', s, count=1)
# Meal reminders: the receivers that fire scheduled notifications and bring them back after a reboot.
if 'ScheduledNotificationReceiver' not in s:
    s = s.replace('</application>', '''    <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
            </intent-filter>
        </receiver>
    </application>''', 1)
write(manifest, s)

# Icons.
shutil.copytree('android_overlay/res', f'{MAIN}/res', dirs_exist_ok=True)

# Always sign with the same key, so a new APK installs over the old one.
shutil.copy('android_overlay/signing.keystore', 'android/app/signing.keystore')
gradle = 'android/app/build.gradle.kts'
s = read(gradle)
if 'signing.keystore' not in s:
    block = '''android {
    signingConfigs {
        getByName("debug") {
            storeFile = file("signing.keystore")
            storePassword = "android"
            keyAlias = "androiddebugkey"
            keyPassword = "android"
        }
    }
'''
    if 'android {\n' not in s:
        sys.exit('build.gradle.kts has no android block')
    s = s.replace('android {\n', block, 1)
    write(gradle, s)

# flutter_local_notifications needs Java 8+ time APIs on older Android versions.
s = read(gradle)
if 'coreLibraryDesugaring' not in s:
    if 'compileOptions {' in s:
        s = s.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
    else:
        s = s.replace('android {\n', 'android {\n    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n    }\n', 1)
    s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
    write(gradle, s)

# Android lint crashes on the camera plugin's comments (a bug in lint itself),
# so the release-time lint pass is off. `flutter analyze` still checks our code.
root = 'android/build.gradle.kts'
s = read(root)
if 'lintVital' not in s:
    write(root, s + '''
subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital")) enabled = false
    }
}
''')

# Google sign-in: switched on when google-services.json is in the repo root.
if os.path.exists('google-services.json'):
    j = json.loads(read('google-services.json'))
    client = next((c for c in j['client']
                   if c['client_info']['android_client_info']['package_name'] == APP_ID), None)
    if client is None:
        sys.exit(f'google-services.json has no Android app named {APP_ID}')
    others = client.get('oauth_client', []) + \
        client.get('services', {}).get('appinvite_service', {}).get('other_platform_oauth_client', [])
    web = next((o['client_id'] for o in others if o.get('client_type') == 3), '')
    info = j['project_info']
    values = {
        'firebaseApiKey': client['api_key'][0]['current_key'],
        'firebaseAppId': client['client_info']['mobilesdk_app_id'],
        'firebaseProjectId': info['project_id'],
        'firebaseSenderId': info['project_number'],
        'firebaseBucket': info.get('storage_bucket', ''),
        'googleServerClientId': web,
    }
    write('lib/firebase_config.dart', ''.join(f'const {k} = {json.dumps(v)};\n' for k, v in values.items()))
    print('Google sign-in:', 'on' if web else 'no web client id found')

# The template test refers to the template app.
if os.path.exists('test/widget_test.dart'):
    os.remove('test/widget_test.dart')
