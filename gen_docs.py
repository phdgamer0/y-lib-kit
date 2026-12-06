#!/usr/bin/env python3
"""Write a library's manual from its description file (the JSON that ymmlib.hpp writes).
usage: gen_docs.py <Module>.json <docs folder>     -> <docs>/<module>.json, .txt and .man
The JSON is the source; the text and man page are made from it, so they cannot disagree with the code."""
import json, os, shutil, sys

def sig(d, owner=""):
    ps = ", ".join(("*%s: %s" % (p["name"], p["type"])) if p.get("variadic") else ("%s%s: %s" % (p["name"], "?" if p["optional"] else "", p["type"])) for p in d["params"])
    return "%s%s(%s) -> %s" % (owner, d["name"], ps, d["returns"])

def entries(m):
    """(kind, signature, doc) rows in manual order"""
    mod = m["module"]
    for f in m["functions"]:
        yield "FUNCTION", sig(f, mod + "."), f["doc"]
    for v in m["values"]:
        yield "VALUE", "%s.%s: %s" % (mod, v["name"], v["type"]), v["doc"]
    for e in m.get("enums", []):
        members = ", ".join("%s = %s" % (n, val) for n, val in e["members"])
        yield "ENUM", "%s.%s" % (mod, e["name"]), (e["doc"] + " Members: " + members).strip()
    for c in m["classes"]:
        note = " Owns a resource: released by close(), by `delete`, or when the last reference dies." if c["resource"] else ""
        yield "CLASS", "%s.%s" % (mod, c["name"]), c["doc"] + note
        if c["constructor"]:
            yield "CONSTRUCTOR", sig(c["constructor"], mod + "."), c["constructor"]["doc"]
        for k in c.get("constants", []):
            yield "CONSTANT", "%s.%s: %s" % (c["name"], k["name"], k["type"]), k["doc"]
        for f in c.get("statics", []):
            yield "STATIC", sig(f, c["name"] + "."), f["doc"]
        for f in c["methods"]:
            yield "METHOD", sig(f, c["name"] + "."), f["doc"]

def main():
    src, out = sys.argv[1], sys.argv[2]
    m = json.load(open(src))
    low = m["module"].lower()
    os.makedirs(out, exist_ok=True)
    shutil.copyfile(src, os.path.join(out, low + ".json"))
    rows = list(entries(m))
    with open(os.path.join(out, low + ".txt"), "w") as f:
        f.write("MODULE: %s\nPURPOSE: %s\n\nImport:\n    import %s\n    import * from %s\n" % (m["module"], m["doc"], m["module"], m["module"]))
        for kind, s, doc in rows:
            f.write("\n%s\n%s: %s\n    %s\n" % ("-" * 76 if kind in ("FUNCTION", "CLASS", "VALUE", "ENUM") else "", kind, s, doc))
    esc = lambda s: s.replace("\\", "\\\\").replace("-", "\\-")
    with open(os.path.join(out, low + ".man"), "w") as f:
        f.write('.TH %s 3 "" "y--" "y-- library"\n.SH NAME\n%s \\- %s\n.SH SYNOPSIS\nimport %s\n' % (m["module"].upper(), m["module"], esc(m["doc"]), m["module"]))
        for kind, s, doc in rows:
            f.write('.SH %s\n.B %s\n.PP\n%s\n' % (kind, esc(s), esc(doc)))
    print("%s: %d functions, %d values, %d enums, %d classes" % (m["module"], len(m["functions"]), len(m["values"]), len(m.get("enums", [])), len(m["classes"])))

if __name__ == "__main__":
    main()
