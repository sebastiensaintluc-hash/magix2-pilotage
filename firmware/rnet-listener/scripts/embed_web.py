Import("env")
from pathlib import Path

project = Path(env["PROJECT_DIR"])
src = project / "web" / "index.html"
dst = project / "src" / "web_page.h"

html = src.read_text(encoding="utf-8")
if ")HTML" in html:
    raise SystemExit("web/index.html contient le delimiteur )HTML")

header = (
    "#pragma once\n"
    "#include <Arduino.h>\n\n"
    "static const char INDEX_HTML[] PROGMEM = R\"HTML(\n"
    + html
    + "\n)HTML\";\n"
)
dst.write_text(header, encoding="utf-8")
print("Embedded", src, "->", dst)
