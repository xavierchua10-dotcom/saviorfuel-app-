# SaviorFuel (app)

The Android app version of SaviorFuel, written in Flutter.

**Get the app:** open [Releases](../../releases/latest) on your phone, tap `SaviorFuel.apk`, then install it.
Every change pushed to `main` builds a new APK (about 10 minutes). It installs over the old one and keeps your data.

## Google sign-in (one-time setup)

1. Firebase console, project `saviorfuel-64e86`, Project settings, *Add app*, Android.
2. Package name: `com.savior.saviorfuel`
3. SHA-1: see `android_overlay/README.md`
4. Download `google-services.json` and upload it to the top level of this repo. The next build switches Google sign-in on.

## Signing key

`android_overlay/signing.keystore` signs every build. Keep this repository private.
Before publishing to the Play Store, make a new upload key and keep it in GitHub Actions secrets instead.

Copyright (c) 2026 Xavier Chua (Savior). All rights reserved.
