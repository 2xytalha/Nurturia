import pathlib, plistlib, re, json
root = pathlib.Path(".")
sources = [root / "PlantCare" / f for f in ("App.swift","Store.swift","Models.swift")]
contents = [p.read_text() for p in sources]
manifest = plistlib.loads((root/"PlantCare/PrivacyInfo.xcprivacy").read_bytes())
assert manifest["NSPrivacyTracking"] is False
assert manifest["NSPrivacyTrackingDomains"] == []
assert manifest["NSPrivacyCollectedDataTypes"] == []
reasons = {x["NSPrivacyAccessedAPIType"]: set(x["NSPrivacyAccessedAPITypeReasons"]) for x in manifest["NSPrivacyAccessedAPITypes"]}
assert "CA92.1" in reasons["NSPrivacyAccessedAPICategoryUserDefaults"]
assert "C617.1" in reasons["NSPrivacyAccessedAPICategoryFileTimestamp"]
assert "com.talhaates.nurturia" in (root/"PlantCare.xcodeproj/project.pbxproj").read_text()
for lang in ("en","tr"):
    assert "NSCameraUsageDescription" in (root/f"PlantCare/{lang}.lproj/InfoPlist.strings").read_text()
# This is a conservative static estimate; runtime interpolation and system UI are not fully covered.
pattern = r'\bL\("((?:\\.|[^"\\])*)",\s*"'
keys = set(k for source in contents[:2] for k in re.findall(pattern, source))
dictionary = contents[2].split("static let translated:",1)[1].split("func L(",1)[0]
mapped = set(re.findall(r'^\s*"((?:\\.|[^"\\])*)":\s*\[', dictionary, re.M))
missing = sorted(keys-mapped)
print(f"App/Store L() keys: {len(keys)}; dictionary matches: {len(keys & mapped)}; not matched: {len(missing)}")
print("EN/TR are primary; other in-app languages are partial. Do not advertise full translations.")
report = {"literal_keys": len(keys), "dictionary_matches": len(keys & mapped), "unmatched": missing}
out = pathlib.Path("app-store-localization-audit.json")
out.write_text(json.dumps(report, ensure_ascii=False, indent=2)+"\n")
print("PASS: privacy manifest and localization resource structural checks")
