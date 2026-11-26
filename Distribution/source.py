"""Build the AltStore Classic source for the tagged, verified iPhone package."""
import hashlib
import json
import os
import plistlib
from datetime import datetime, timezone
from pathlib import Path
from zipfile import ZipFile

ipa = Path("VisorPOC.ipa")
tag = os.environ["GITHUB_REF_NAME"]
root = "https://github.com/" + os.environ["GITHUB_REPOSITORY"]
with ZipFile(ipa) as archive:
    info = plistlib.loads(archive.read("Payload/VisorPOC.app/Info.plist"))
version = info["CFBundleShortVersionString"]
assert tag == "v" + version, "Use a release tag matching the app version"
source_url = f"{root}/releases/latest/download/source.json"
app = {
    "name": "Visor do Diário IA",
    "bundleIdentifier": info["CFBundleIdentifier"],
    "developerName": "Diário IA",
    "localizedDescription": "Visor de leitura do Windows com blocos, lembretes e atalhos.",
    "iconURL": f"{root}/releases/download/{tag}/icon.png",
    "appPermissions": {"entitlements": ["com.apple.security.application-groups"], "privacy": {}},
    "versions": [{
        "version": version,
        "buildVersion": info["CFBundleVersion"],
        "date": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "minOSVersion": info["MinimumOSVersion"],
        "downloadURL": f"{root}/releases/download/{tag}/{ipa.name}",
        "size": ipa.stat().st_size,
        "sha256": hashlib.sha256(ipa.read_bytes()).hexdigest(),
    }],
}
source = {"name": "Diário IA", "identifier": "br.arq.ederloureiro.visor.source",
          "sourceURL": source_url, "apps": [app], "news": []}
Path("source.json").write_text(json.dumps(source, ensure_ascii=False, indent=2), encoding="utf-8")
