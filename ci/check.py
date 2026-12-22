"""Portable structural checks. No Apple SDK or signing credentials required."""
import json
import plistlib
from pathlib import Path
import struct
import yaml

root = Path(__file__).resolve().parents[1]
app = root / "LumeBeauty"
spec = yaml.safe_load((root / "project.yml").read_text())
name = spec["name"]
assert name == app.name
scheme = spec["schemes"][name]
assert scheme["archive"]["config"] == "Release"
assert set(scheme["test"]["targets"]) == {name+"Tests", name+"UITests"}
for target in [name, *scheme["test"]["targets"]]:
    assert spec["targets"][target]["platform"] == "iOS"
for package in spec["packages"].values():
    assert (root / package["path"] / "Package.swift").is_file()
config = json.loads((root / scheme["run"]["storeKitConfiguration"]).read_text())
products = config["subscriptionGroups"][0]["subscriptions"]
assert {p["productID"] for p in products} == {"com.lumebeauty.premium."+s for s in ("monthly","yearly")}
catalog = json.loads((app / "Localization/Localizable.xcstrings").read_text())
for key, entry in catalog["strings"].items():
    assert set(entry["localizations"]) == {"ru","en","tr","es","de","fr"}, key
    assert all(v["stringUnit"]["value"] for v in entry["localizations"].values())
for contents in (app / "Assets.xcassets").rglob("Contents.json"):
    for image in json.loads(contents.read_text()).get("images", []):
        if "filename" in image:
            data = (contents.parent / image["filename"]).read_bytes()
            if image.get("size") == "1024x1024":
                assert struct.unpack(">IIBB", data[16:26]) == (1024,1024,8,2)
assert not plistlib.loads((app / "Resources/PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyTracking"]
print("Project structure, catalog, privacy manifest, StoreKit IDs and assets OK")
flows = yaml.safe_load((root / "codemagic.yaml").read_text())["workflows"]
assert set(flows) == {"ios-test","ios-release","ios-testflight"}
for key,flow in flows.items():
    env = flow["environment"]
    assert "triggering" not in flow
    assert flow["scripts"][0]["script"] == "bash ci/build.sh " + key.split("-")[1]
    if key == "ios-test":
        assert "ios_signing" not in env and "groups" not in env
    else:
        assert env["ios_signing"] == dict(bundle_identifier=env["vars"]["BUNDLE_ID"],
                                          distribution_type="app_store")
    if key == "ios-testflight":
        publishing = flow["publishing"]["app_store_connect"]
        assert publishing["submit_to_app_store"] is False
        assert publishing["submit_to_testflight"] is False
    else:
        assert "publishing" not in flow
print("Workflow consistency and publishing checks OK")
permissions = json.loads((app / "Localization/InfoPlist.xcstrings").read_text())["strings"]
assert len(permissions) == 3
for key, entry in permissions.items():
    assert set(entry["localizations"]) == {"ru","en","tr","es","de","fr"}
    assert spec["targets"][name]["settings"]["base"]["INFOPLIST_KEY_"+key] == entry["localizations"]["en"]["stringUnit"]["value"]
for target in spec["targets"].values():
    for location in target["sources"]:
        assert (root / (location["path"] if isinstance(location,dict) else location)).exists()
assert len(catalog["strings"]) >= 135
print("Six locales, permissions and target source paths OK")
