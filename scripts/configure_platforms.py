from pathlib import Path
import xml.etree.ElementTree as ET

ET.register_namespace("android", "http://schemas.android.com/apk/res/android")

manifest = Path("app/android/app/src/main/AndroidManifest.xml")
if manifest.exists():
    tree = ET.parse(manifest)
    root = tree.getroot()
    android = "{http://schemas.android.com/apk/res/android}"
    wanted = [
        ("android.permission.INTERNET", None),
        ("android.permission.ACCESS_COARSE_LOCATION", None),
        ("android.permission.ACCESS_FINE_LOCATION", None),
        ("android.permission.ACCESS_BACKGROUND_LOCATION", None),
        ("android.permission.FOREGROUND_SERVICE", None),
        ("android.permission.FOREGROUND_SERVICE_LOCATION", None),
        ("android.permission.WAKE_LOCK", None),
        ("android.permission.RECORD_AUDIO", None),
        ("android.permission.CAMERA", None),
        ("android.permission.POST_NOTIFICATIONS", None),
        ("android.permission.MODIFY_AUDIO_SETTINGS", None),
        ("android.permission.REQUEST_INSTALL_PACKAGES", None),
    ]
    existing = {node.get(android + "name") for node in root.findall("uses-permission")}
    for name, _ in wanted:
        if name not in existing:
            node = ET.Element("uses-permission")
            node.set(android + "name", name)
            root.insert(0, node)
    for name in ("android.hardware.camera", "android.hardware.camera.autofocus"):
        if not any(node.get(android + "name") == name for node in root.findall("uses-feature")):
            node = ET.Element("uses-feature")
            node.set(android + "name", name)
            node.set(android + "required", "false")
            root.insert(0, node)
    tree.write(manifest, encoding="utf-8", xml_declaration=True)

plist = Path("app/ios/Runner/Info.plist")
if plist.exists():
    content = plist.read_text(encoding="utf-8")
    additions = """
\t<key>NSLocationWhenInUseUsageDescription</key>
\t<string>Track360 uses your location while you start a trip to show and save the route you travel.</string>
\t<key>NSLocationAlwaysAndWhenInUseUsageDescription</key>
\t<string>Track360 uses location only for tracking features you explicitly start.</string>
"""
    if "NSMicrophoneUsageDescription" not in content:
        microphone = """
	<key>NSMicrophoneUsageDescription</key>
	<string>Track360 uses the microphone only when you start or answer an internet call.</string>
"""
        content = content.replace("</dict>", microphone + "</dict>")
    if "NSCameraUsageDescription" not in content:
        content = content.replace("</dict>", "\n<key>NSCameraUsageDescription</key>\n<string>Track360 uses your camera only during video calls you start or accept.</string>\n</dict>")
    if "NSLocationWhenInUseUsageDescription" not in content:
        content = content.replace("</dict>", additions + "</dict>")
    if "<key>UIBackgroundModes</key>" not in content:
        background_modes = """
	<key>UIBackgroundModes</key>
	<array>
		<string>location</string>
	</array>
"""
        content = content.replace("</dict>", background_modes + "</dict>")
    plist.write_text(content, encoding="utf-8")


# Configure Firebase only when the private google-services.json was supplied
# by GitHub Actions. Never commit that file to the public repository.
android_dir = Path("app/android")
google_services = android_dir / "app/google-services.json"
settings_gradle = android_dir / "settings.gradle.kts"
app_gradle = android_dir / "app/build.gradle.kts"
if google_services.exists() and settings_gradle.exists() and app_gradle.exists():
    settings = settings_gradle.read_text(encoding="utf-8")
    if 'id("com.google.gms.google-services")' not in settings:
        marker = 'plugins {'
        if marker in settings:
            settings = settings.replace(
                marker,
                marker + '\n    id("com.google.gms.google-services") version "4.4.4" apply false',
                1,
            )
            settings_gradle.write_text(settings, encoding="utf-8")

    app_build = app_gradle.read_text(encoding="utf-8")
    if 'id("com.google.gms.google-services")' not in app_build:
        marker = 'plugins {'
        if marker in app_build:
            app_build = app_build.replace(
                marker,
                marker + '\n    id("com.google.gms.google-services")',
                1,
            )
            app_gradle.write_text(app_build, encoding="utf-8")

# Initialize Firebase Messaging on Android; other platforms remain unaffected
# until their own Firebase app registrations are configured.
main_dart = Path("app/lib/main.dart")
if main_dart.exists():
    dart = main_dart.read_text(encoding="utf-8")
    if "package:firebase_core/firebase_core.dart" not in dart:
        dart = dart.replace(
            "import 'package:flutter/material.dart';",
            "import 'package:flutter/material.dart';\n"
            "import 'package:firebase_core/firebase_core.dart';\n"
            "import 'package:firebase_messaging/firebase_messaging.dart';",
            1,
        )
    if "Future<void> _firebaseMessagingBackgroundHandler" not in dart:
        dart = dart.replace(
            "void main() => runApp(const Track360App());",
            "@pragma('vm:entry-point')\n"
            "Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {\n"
            "  await Firebase.initializeApp();\n"
            "}\n\n"
            "Future<void> main() async {\n"
            "  WidgetsFlutterBinding.ensureInitialized();\n"
            "  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {\n"
            "    try {\n"
            "      await Firebase.initializeApp();\n"
            "      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);\n"
            "      await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);\n"
            "    } catch (error) {\n"
            "      debugPrint('Firebase Messaging is not configured yet: $error');\n"
            "    }\n"
            "  }\n"
            "  runApp(const Track360App());\n"
            "}",
            1,
        )
    main_dart.write_text(dart, encoding="utf-8")
