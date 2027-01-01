"""Install the optional Android plugin into a build checkout of conveer2."""
from hashlib import sha256
from pathlib import Path
import re
import sys
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
CHECKSUM = "f123122fedd6d49062ebd7faaf58e69de5bc65bd1ed4c7ef71a81288a62c0fc1"
PLUGIN = "addons/yandex_mobile_ads/"
ENTRY = f'"res://{PLUGIN}plugin.cfg"'


def set_option(text, section, key, value):
    """Update a single Godot option, leaving other presets and plugins intact."""
    start = text.index(f"[{section}]") + len(section) + 2
    end = text.find("\n[", start)
    if end == -1:
        end = len(text)
    block = text[start:end]
    pattern = rf"(?m)^{re.escape(key)}=.*$"
    line = f"{key}={value}"
    if re.search(pattern, block):
        block = re.sub(pattern, line, block)
    else:
        block = "\n" + line + block
    return text[:start] + block + text[end:]


def enable_plugin(text):
    if "[editor_plugins]" not in text:
        text += "\n[editor_plugins]\n"
    section = text.split("[editor_plugins]", 1)[1].split("\n[", 1)[0]
    match = re.search(r"(?m)^enabled=PackedStringArray\((.*)\)$", section)
    if "enabled=" in section and not match:
        raise SystemExit("Unexpected editor_plugins format. Enable Yandex Mobile Ads manually.")
    entries = match[1].strip() if match else ""
    if ENTRY not in entries:
        entries = f"{entries}, {ENTRY}" if entries else ENTRY
    return set_option(text, "editor_plugins", "enabled", f"PackedStringArray({entries})")


def prepare(archive):
    if sha256(archive.read_bytes()).hexdigest() != CHECKSUM:
        raise SystemExit("Expected the official Yandex Mobile Ads Godot 8.8.0 ZIP")
    settings = ROOT / "project.godot"
    presets = ROOT / "export_presets.cfg"
    project = enable_plugin(settings.read_text(encoding="utf-8"))
    export = presets.read_text(encoding="utf-8")
    if 'platform="Android"' not in export.split("[preset.0.options]")[0]:
        raise SystemExit("Expected Android in export preset 0")
    android = export.split("[preset.0.options]")[0]
    include = re.search(r'(?m)^include_filter="(.*)"$', android)
    licenses = include[1].split(",") if include and include[1] else []
    if PLUGIN + "LICENSE" not in licenses:
        licenses.append(PLUGIN + "LICENSE")
    export = set_option(export, "preset.0", "include_filter", '"' + ",".join(licenses) + '"')
    for option in ("gradle_build/use_gradle_build", "permissions/internet", "permissions/access_network_state"):
        export = set_option(export, "preset.0.options", option, "true")
    with ZipFile(archive) as plugin:
        plugin.extractall(ROOT, [name for name in plugin.namelist() if name.startswith(PLUGIN)])
    settings.write_text(project, encoding="utf-8")
    presets.write_text(export, encoding="utf-8")
    print("Enabled Yandex Mobile Ads 8.8.0 for Android Gradle export")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 integrations/yandex/prepare.py <addon.zip>")
    prepare(Path(sys.argv[1]))
