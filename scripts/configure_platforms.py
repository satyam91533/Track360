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
        ("android.permission.MODIFY_AUDIO_SETTINGS", None),
        ("android.permission.REQUEST_INSTALL_PACKAGES", None),
    ]
    existing = {node.get(android + "name") for node in root.findall("uses-permission")}
    for name, _ in wanted:
        if name not in existing:
            node = ET.Element("uses-permission")
            node.set(android + "name", name)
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
	<string>Track360 uses the microphone only when you start or answer an internet voice call.</string>
"""
        content = content.replace("</dict>", microphone + "</dict>")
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
