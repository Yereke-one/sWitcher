#!/usr/bin/env python3
"""Печатает StandardLayouts.swift из файлов раскладок macOS в Unicode CLDR 42."""
import re, sys, html, xml.etree.ElementTree as ET
raw = sys.argv[1]
def x(n): return ET.parse(f"{raw}/{n}").getroot()
iso = {m.get("iso"): int(m.get("keycode")) for m in x("cldr_osx_platform.xml").iter("map")}
print("// Создано tools/build_layouts.py из Unicode CLDR 42 (раскладки Apple). Не править вручную.\n")
print("extension KeyboardLayout {")
for var, f in (("abc", "en-t-k0-osx"), ("russian", "ru-t-k0-osx"), ("kazakh", "kk-t-k0-osx")):
    lay = {}
    for km in x(f"cldr_{f}.xml").iter("keyMap"):
        mod = km.get("modifiers")
        i = 0 if mod is None else 1 if mod.startswith("shift") else None
        if i is None: continue
        for m in km.iter("map"):
            to = re.sub(r"\\u\{([0-9A-Fa-f]+)\}", lambda g: chr(int(g[1], 16)), m.get("to"))
            if m.get("iso") in iso and len(to) == 1 and m.get("iso") != "A03": lay.setdefault(iso[m.get("iso")], ["", ""])[i] = to
    print(f"    public static let {var} = KeyboardLayout(id: .{var}, table: [")
    q = lambda s: '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'
    for k in sorted(lay):
        if lay[k][0] and lay[k][1]: print(f"        {k}: ({q(lay[k][0])}, {q(lay[k][1])}),")
    print("    ])")
print("}")
