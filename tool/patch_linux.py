"""Linux: window title, default and minimum size."""
import pathlib
import re
import sys

app = pathlib.Path(sys.argv[1]).resolve()
p = app / "linux" / "runner" / "my_application.cc"
if not p.exists():
    p = app / "linux" / "my_application.cc"
if not p.exists():
    print("[warn] my_application.cc not found")
    sys.exit(0)
s = p.read_text(encoding="utf-8")
s = s.replace('"turbo_share"', '"Turbo Share"')
s2, n = re.subn(r"gtk_window_set_default_size\(window,\s*\d+,\s*\d+\);",
                "gtk_window_set_default_size(window, 1100, 760);\n  gtk_widget_set_size_request(GTK_WIDGET(window), 420, 640);", s, count=1)
if n == 0:
    print("[warn] default size not found")
p.write_text(s2, encoding="utf-8")
print("[ok] linux runner patched")
