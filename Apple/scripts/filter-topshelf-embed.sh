#!/bin/sh
# XcodeGen can't write a tvOS platform filter. The Top Shelf extension is built for tvOS only, so mark its embed
# entry and target dependency with one (in the array form Xcode itself writes); otherwise the iOS and Mac builds try
# to embed a tvOS extension and fail.
set -e
cd "$(dirname "$0")/.."
python3 - <<'PY'
import re
p = "Zelefin.xcodeproj/project.pbxproj"
s = open(p).read()
s = re.sub(r"(ZelefinTopShelf\.appex in Embed Foundation Extensions \*/ = \{[^\n]*?)(platformFilters? = [^;]*;\s*)?(settings = )",
           lambda m: m.group(1) + "platformFilters = (tvos, ); " + m.group(3), s, count=1)
s = re.sub(r"(isa = PBXTargetDependency;\n)(\t+platformFilters? = [^\n]*\n)?(\t+target = [A-F0-9]+ /\* ZelefinTopShelf \*/;)",
           lambda m: m.group(1) + "\t\t\tplatformFilters = (\n\t\t\t\ttvos,\n\t\t\t);\n" + m.group(3), s, count=1)
open(p, "w").write(s)
PY
