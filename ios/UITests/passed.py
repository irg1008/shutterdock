"""Says if a test passed, from Xcode's list of results: passed.py results.json testVideo. A test that never ran didn't pass."""
import json
import sys


def cases(node):
    if node.get("nodeType") == "Test Case":
        yield node
    for child in node.get("children", []):
        yield from cases(child)


try:
    found = [case for node in json.load(open(sys.argv[1]))["testNodes"] for case in cases(node) if case["name"] == f"{sys.argv[2]}()"]
except (ValueError, KeyError):
    found = []
for case in found:
    # The line that failed, and why.
    print(*[f"WHY {child['name']}" for child in case.get("children", []) if child.get("nodeType") == "Failure Message"], sep="\n")
print(sys.argv[2], *[f"{case.get('result')} after {case.get('duration')}" for case in found] or ["didn't run"])
sys.exit(not found or any(case.get("result") != "Passed" for case in found))
