#!/usr/bin/env python3
import json
import plistlib
import sys
import zipfile
import struct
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
    metadata = json.loads(archive.read(app + 'Metadata.appintents/extract.actionsdata'))
    intent = metadata['actions']['PreparePaymentDraftIntent']
    assert intent['isDiscoverable'] is True
    assert any(parameter['name'] == 'image' for parameter in intent['parameters'])
    assert not any(name.endswith(('.jpg', '.jpeg')) for name in names), 'Unexpected personal photo'
    report = {'bundle_id': info['CFBundleIdentifier'], 'version': info['CFBundleShortVersionString'], 'minimum_ios': info['MinimumOSVersion'], 'architecture': 'arm64', 'widget_bundle_id': widget_info['CFBundleIdentifier'], 'shortcut_action': 'PreparePaymentDraftIntent', 'size_bytes': path.stat().st_size, 'signing': 'unsigned; user signing required', 'validation': 'passed'}
path.with_suffix('.validation.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(report, ensure_ascii=False))
