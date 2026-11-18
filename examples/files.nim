import nimja_interp
import std/os

let dir = parentDir(currentSourcePath()) / "files"

let scope = newScope()
scope.setVar("name", initValue("Ada"))
scope.setVar("count", initValue(2))
scope.setVar(
  "items",
  initArray(@[initValue("compile"), initValue("interpret"), initValue("reload")]),
)

echo tmplf(dir / "index.nimja", scope)
echo "--- just the content block (htmx style) ---"
echo tmplf(dir / "index.nimja", scope, "", "content")
