from pathlib import Path
import json, subprocess
loc=Path("Localizations")
tables={}
for l in sorted(loc.glob("*.lproj")):
    f=l/"Localizable.strings";tables[l.stem]=json.loads(subprocess.check_output(["/usr/bin/plutil","-convert","json","-o","-",str(f)]))
names={}
try:
    raw=subprocess.check_output(["/usr/bin/swift","-e",'import Foundation; let loc=Locale(identifier:"en"); for code in CommandLine.arguments.dropFirst(){let name=Locale(identifier:code).localizedString(forIdentifier:code) ?? code;let en=loc.localizedString(forIdentifier:code) ?? code;print(code+"\\t"+name+"\\t"+en)}']+list(tables),timeout=30,text=True)
    for line in raw.splitlines():
        bits=line.split("\t")
        if len(bits)==3:names[bits[0]]=bits[1:]
except Exception:pass
native={"ru":["Русский","Russian"],"be":["Беларуская мова","Belarusian"],"en":["English","English"],"uk":["Українська","Ukrainian"],"pl":["Polski","Polish"],"de":["Deutsch","German"],"zh-Hans":["简体中文","Simplified Chinese"],"zh-Hant":["繁體中文","Traditional Chinese"]}
names.update(native)
rows=[{"code":code,"name":names.get(code,[code,code])[0],"english":names.get(code,[code,code])[1]} for code in tables]
Path("legacy_localizations.js").write_text("window.AUTOOC_LOCALIZATIONS = "+json.dumps(tables,ensure_ascii=False)+";\nwindow.AUTOOC_LANGUAGES = "+json.dumps(rows,ensure_ascii=False)+";\n")
print(len(tables),"localization tables",sum(len(t) for t in tables.values()),"entries",len(names),"display names")

