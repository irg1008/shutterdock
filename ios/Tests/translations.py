"""Fails when a text in the app has no Spanish translation. Takes the .xliff that Xcode exports."""
import re
import sys
import xml.etree.ElementTree as ET

# Names, numbers and signs are the same in every language.
SAME = re.compile(r"^[\W\d]*((%(\d+\$)?(@|lld|lf))[\W\d]*)*$|^(JPEG|RAW|ISO|MP|OK|LUT)$")
missing = []
checked = 0
for file in ET.parse(sys.argv[1]).getroot().findall(".//{*}file"):
    if "UITests" in file.get("original", ""):
        continue
    for unit in file.findall(".//{*}trans-unit"):
        source = unit.findtext("{*}source") or ""
        checked += 1
        if unit.find("{*}target") is None and not SAME.match(source) and not unit.get("id").startswith("CFBundle"):
            missing.append(source)
for text in missing:
    print("No Spanish for:", repr(text))
print(checked, "texts,", len(missing), "without Spanish")
# An export without the texts from the code would pass by accident.
sys.exit(bool(missing) or checked < 400)
