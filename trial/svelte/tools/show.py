import json, sys
text = sys.stdin.read()
d = json.loads(text[text.index("{"):])
print(d["number_of_files"], "files")
for x in d["diagnostics"]:
    print(x["filename"], x["labels"][0]["span"]["line"] if x["labels"] else 0, x.get("code"), x["message"][:130])
