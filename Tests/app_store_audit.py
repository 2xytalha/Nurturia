import pathlib, plistlib, re, json
root = pathlib.Path(".")
sources = [root / "PlantCare" / f for f in ("App.swift", "Store.swift", "Models.swift", "WidgetShared.swift")]
sources += [root / "NurturiaWidgets" / "Widgets.swift"]
contents = [p.read_text() for p in sources]
for path in (root / "PlantCare/PrivacyInfo.xcprivacy", root / "NurturiaWidgets/PrivacyInfo.xcprivacy"):
    manifest = plistlib.loads(path.read_bytes())
    assert manifest["NSPrivacyTracking"] is False
    assert manifest["NSPrivacyTrackingDomains"] == []
    assert manifest["NSPrivacyCollectedDataTypes"] == []
manifest = plistlib.loads((root/"PlantCare/PrivacyInfo.xcprivacy").read_bytes())
reasons = {x["NSPrivacyAccessedAPIType"]: set(x["NSPrivacyAccessedAPITypeReasons"]) for x in manifest["NSPrivacyAccessedAPITypes"]}
assert "CA92.1" in reasons["NSPrivacyAccessedAPICategoryUserDefaults"]
assert "C617.1" in reasons["NSPrivacyAccessedAPICategoryFileTimestamp"]
project = (root/"PlantCare.xcodeproj/project.pbxproj").read_text()
assert "com.talhaates.nurturia" in project
assert "com.talhaates.nurturia.widgets" in project
for path in (root/"PlantCare/Nurturia.entitlements", root/"NurturiaWidgets/NurturiaWidgets.entitlements"):
    assert plistlib.loads(path.read_bytes())["com.apple.security.application-groups"] == ["group.com.talhaates.nurturia"]
for lang in ("en","tr"):
    assert "NSCameraUsageDescription" in (root/f"PlantCare/{lang}.lproj/InfoPlist.strings").read_text()
pattern = r'\bL\("((?:\\.|[^"\\])*)",\s*"'
keys = set(k for source in contents for k in re.findall(pattern, source))
dictionary = contents[2].split("static let translated:",1)[1].split("func L(",1)[0]
mapped = set(re.findall(r'^\s*"((?:\\.|[^"\\])*)":\s*\[', dictionary, re.M))
missing = sorted(keys-mapped)
languages = ("de","fr","es","it","pt","ru","ja","ko","zh","ar")
rows = re.findall(r'^\s*"((?:\\.|[^"\\])*)":\s*\[(.*?)\],?\s*$', dictionary, re.M)
partial = {}
for key, row in rows:
    absent = [lang for lang in languages if not re.search(r'"' + lang + r'":\s*"[^"]+', row)]
    if absent:
        partial[key] = absent
print(f"Literal L() keys: {len(keys)}; dictionary matches: {len(keys & mapped)}; unmatched: {len(missing)}")
print(f"Dictionary rows with missing languages: {len(partial)}")
print("EN/TR are primary. Other languages remain partial; scientific names are intentional where local common names are unavailable.")
report = {"literal_keys": len(keys), "dictionary_matches": len(keys & mapped), "unmatched": missing, "partial_dictionary_rows": partial}
pathlib.Path("app-store-localization-audit.json").write_text(json.dumps(report, ensure_ascii=False, indent=2)+"\n")
print("PASS: privacy manifests, app groups and localization structural checks")
