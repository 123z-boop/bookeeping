#!/usr/bin/env python3
import json
import plistlib
import sys
import zipfile
import struct
import hashlib
from pathlib import Path

path = Path(sys.argv[1])
with zipfile.ZipFile(path) as archive:
    names = archive.namelist()
    app = 'Payload/Yubai.app/'
    widget = app + 'PlugIns/YubaiWidget.appex/'
    for required in [app + 'Info.plist', app + 'Yubai', widget + 'Info.plist', widget + 'YubaiWidget']:
        assert required in names, f'Missing {required}'
    info = plistlib.loads(archive.read(app + 'Info.plist'))
    widget_info = plistlib.loads(archive.read(widget + 'Info.plist'))
    assert info['CFBundleIdentifier'] == 'com.zboop.yubai'
    assert widget_info['CFBundleIdentifier'] == 'com.zboop.yubai.widget'
    assert widget_info['CFBundleShortVersionString'] == info['CFBundleShortVersionString']
    for executable in [app + 'Yubai', widget + 'YubaiWidget']:
        magic, cpu_type = struct.unpack('<II', archive.read(executable)[:8])
        assert magic == 0xFEEDFACF and cpu_type == 0x0100000C, 'Expected ARM64 Mach-O executable'
    assert float(info['MinimumOSVersion']) <= 18.1
    assert any('yubai' in item.get('CFBundleURLSchemes', []) for item in info['CFBundleURLTypes'])
    assert widget_info['NSExtension']['NSExtensionPointIdentifier'] == 'com.apple.widgetkit-extension'
    assert info['CFBundleIcons']['CFBundlePrimaryIcon']['CFBundleIconName'] == 'AppIcon'
    assert app + 'Assets.car' in names
    icon_files = [name for name in names if name.startswith(app + 'AppIcon') and name.endswith('.png')]
    assert icon_files and all(len(archive.read(name)) > 1000 for name in icon_files), 'Missing compiled app icon'
    root = Path(__file__).resolve().parent.parent
    prepared_icon = (root / 'App/Assets.xcassets/AppIcon.appiconset/AppIcon.png').read_bytes()
    assert prepared_icon[:8] == b'\x89PNG\r\n\x1a\n'
    assert struct.unpack('>II', prepared_icon[16:24]) == (1024, 1024)
    assert prepared_icon[25] == 2, 'App icon must be opaque RGB'
    metadata = json.loads(archive.read(app + 'Metadata.appintents/extract.actionsdata'))
    intent = metadata['actions']['PreparePaymentDraftIntent']
    assert intent['isDiscoverable'] is True
    assert any(parameter['name'] == 'image' for parameter in intent['parameters'])
    assert not any(name.endswith(('.jpg', '.jpeg')) for name in names), 'Unexpected personal photo'
    report = {'bundle_id': info['CFBundleIdentifier'], 'version': info['CFBundleShortVersionString'], 'minimum_ios': info['MinimumOSVersion'], 'architecture': 'arm64', 'widget_bundle_id': widget_info['CFBundleIdentifier'], 'shortcut_action': 'PreparePaymentDraftIntent', 'size_bytes': path.stat().st_size, 'icon_source_sha256': hashlib.sha256((root / 'Design/AppIcon.png').read_bytes()).hexdigest(), 'prepared_icon_sha256': hashlib.sha256(prepared_icon).hexdigest(), 'compiled_icons': icon_files, 'signing': 'unsigned; user signing required', 'validation': 'passed'}
path.with_suffix('.validation.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(report, ensure_ascii=False))
