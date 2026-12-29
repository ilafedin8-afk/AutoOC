#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
# Web upload may omit the localization directory. Recreate it from bundled language tables.
if [[ ! -d Localizations ]]; then
python3 - <<'PYLOC'
import json
from pathlib import Path
line=Path("legacy_localizations.js").read_text(encoding="utf-8").splitlines()[0]
tables=json.loads(line.split("=",1)[1].strip().rstrip(";"))
assert len(tables)==100
for code,table in tables.items():
    folder=Path("Localizations")/(code+".lproj")
    folder.mkdir(parents=True,exist_ok=True)
    (folder/"Localizable.strings").write_text("\n".join(json.dumps(k,ensure_ascii=False)+" = "+json.dumps(v,ensure_ascii=False)+";" for k,v in sorted(table.items()))+"\n",encoding="utf-8")
PYLOC
fi
output="${AUTOOC_OUTPUT:-$PWD/build/AutoOC 1.0}"
mkdir -p "$output"
scratch=$(mktemp -d "$PWD/.build1.0.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
mode="${1:-all}"
modern=(AutoOCV6.swift AdvancedV6.swift DownloadsV6.swift HardwareV6.swift LanguageV6.swift TahoeAppearance.swift TrackpadV1.swift SleepV1.swift StressV1.swift)
build_one() {
  local os="$1" min="$2" kind="$3"
  local dest="$output/$os" stage="$scratch/$os" suffix="${min//./}"
  local archs=(x86_64)
  if [[ "$min" != "10.13" && "$min" != "10.14" && "$min" != "10.15" ]]; then archs+=(arm64); fi
  if [[ -d "$dest" ]]; then echo "Already exists: $dest"; return; fi
  mkdir -p "$stage/root/AutoOC.app/Contents/MacOS" "$stage/root/AutoOC.app/Contents/Resources"
  local app="$stage/root/AutoOC.app" res="$stage/root/AutoOC.app/Contents/Resources"
  local bins=() probes=() stress=()
  for arch in "${archs[@]}"; do
    local target="$arch-apple-macos$min.0"
    if [[ "$min" == "15.0" || "$min" == "26.0" || "$min" == "11.0" || "$min" == "12.0" || "$min" == "13.0" || "$min" == "14.0" ]]; then target="$arch-apple-macos$min"; fi
    if [[ "$kind" == "modern" ]]; then
      swiftc -parse-as-library -swift-version 5 -target "$target" "${modern[@]}" -o "$stage/gui-$arch"
    elif [[ "$kind" == "appkit" ]]; then
      clang -fobjc-arc -target "$target" LegacyMain.m LegacyBridge.m -framework AppKit -framework WebKit -framework Foundation -framework Metal -framework OpenCL -o "$stage/gui-$arch"
    else
      swiftc -parse-as-library -swift-version 5 -target "$target" MidNativeMain.swift MidHardware.swift MidDownloads.swift TrackpadV1.swift SleepV1.swift StressV1.swift -framework AppKit -framework Metal -framework OpenCL -o "$stage/gui-$arch"
    fi
    clang -fobjc-arc -target "$target" GraphicsProbeLegacy.m -framework Foundation -framework Metal -o "$stage/gfx-$arch"
    clang -fobjc-arc -target "$target" StressProbe.m -framework Foundation -framework Metal -o "$stage/stress-$arch"
    bins+=("$stage/gui-$arch");probes+=("$stage/gfx-$arch");stress+=("$stage/stress-$arch")
  done
  if [[ ${#bins[@]} -eq 1 ]]; then cp "${bins[0]}" "$app/Contents/MacOS/AutoOC";cp "${probes[0]}" "$res/GraphicsProbe";cp "${stress[0]}" "$res/StressProbe"; else
    lipo -create "${bins[@]}" -output "$app/Contents/MacOS/AutoOC"
    lipo -create "${probes[@]}" -output "$res/GraphicsProbe"
    lipo -create "${stress[@]}" -output "$res/StressProbe"
  fi
  chmod +x "$app/Contents/MacOS/AutoOC" "$res/GraphicsProbe" "$res/StressProbe"
  cp autooc_core.py hardware_v6.py AppIcon.icns icon.png icon-v6-dark.png "$res/"
  ditto Localizations "$res"
  if [[ "$kind" == appkit ]]; then
    for f in index.html legacy.js legacy.css legacy_catalog.js legacy_localizations.js translations.json catalog.json; do [[ ! -f "$f" ]] || cp "$f" "$res/"; done
    [[ -f "$res/index.html" ]] || { echo "Missing legacy index.html"; exit 1; }
  fi
  python3 - "$app" "$min" "$suffix" "$os" <<'PY'
import plistlib,sys
from pathlib import Path
p=Path(sys.argv[1]); minimum=sys.argv[2];suffix=sys.argv[3];os=sys.argv[4]
d={"CFBundleName":"AutoOC","CFBundleDisplayName":"AutoOC","CFBundleIdentifier":"com.ilya.autooc.v1."+suffix,"CFBundleExecutable":"AutoOC","CFBundlePackageType":"APPL","CFBundleIconFile":"AppIcon","CFBundleInfoDictionaryVersion":"6.0","CFBundleShortVersionString":"1.0","CFBundleVersion":"100","CFBundleSupportedPlatforms":["MacOSX"],"CFBundleDevelopmentRegion":"ru","NSPrincipalClass":"NSApplication","NSHighResolutionCapable":True,"LSApplicationCategoryType":"public.app-category.utilities","LSMinimumSystemVersion":minimum,"CFBundleLocalizations":sorted(x.stem for x in (p/"Contents/Resources").glob("*.lproj"))}
(p/"Contents/Info.plist").write_bytes(plistlib.dumps(d))
PY
  codesign --force --sign - "$res/GraphicsProbe"
  codesign --force --sign - "$res/StressProbe"
  codesign --force --sign - "$app"
  codesign --verify --deep --strict "$app"
  pkgbuild --analyze --root "$stage/root" "$stage/components.plist"
  python3 - "$stage/components.plist" <<'PY'
import plistlib,sys
from pathlib import Path
p=Path(sys.argv[1]);d=plistlib.loads(p.read_bytes())
for item in d:item['BundleIsRelocatable']=False
p.write_bytes(plistlib.dumps(d))
PY
  pkgbuild --root "$stage/root" --component-plist "$stage/components.plist" --identifier "com.ilya.autooc.v1.$suffix.pkg" --version 1.0 --install-location /Applications "$stage/AutoOC-1.0-$os.pkg"
  pkgutil --expand "$stage/AutoOC-1.0-$os.pkg" "$stage/expanded"
  grep -q 'relocatable="false"' "$stage/expanded/PackageInfo"
  mkdir -p "$dest"
  mv "$app" "$dest/"
  mv "$stage/AutoOC-1.0-$os.pkg" "$dest/"
  ditto -c -k --sequesterRsrc --keepParent "$dest/AutoOC.app" "$dest/AutoOC-1.0-$os.zip"
  (cd "$dest";shasum -a 256 ./*.pkg ./*.zip > SHA256SUMS)
  echo "READY $os: $(lipo -archs "$dest/AutoOC.app/Contents/MacOS/AutoOC")"
  vtool -show-build "$dest/AutoOC.app/Contents/MacOS/AutoOC" | grep -E 'arch|platform|minos|version' || /Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/otool-classic -l "$dest/AutoOC.app/Contents/MacOS/AutoOC" | grep -A4 LC_VERSION_MIN_MACOSX || true
}
if [[ "$mode" == modern || "$mode" == all ]]; then
  build_one Tahoe-26 26.0 modern
  build_one Sequoia-15 15.0 modern
fi
if [[ "$mode" == appkit || "$mode" == all ]]; then
  build_one HighSierra-10.13 10.13 appkit
  build_one Mojave-10.14 10.14 appkit
fi
if [[ "$mode" == mid || "$mode" == all ]]; then
  build_one Catalina-10.15 10.15 mid
  build_one BigSur-11 11.0 mid
  build_one Monterey-12 12.0 mid
  build_one Ventura-13 13.0 mid
  build_one Sonoma-14 14.0 mid
fi

