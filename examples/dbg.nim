import nimja_interp
import nimja/interp/ast
import std/strutils

proc dump(n: NNode, indent = 0) =
  let pad = " ".repeat(indent)
  if n.isNil:
    echo pad, "NIL"
    return
  var extra = ""
  case n.kind
  of nLit:
    extra = " lit=" & $n.lit & " text=" & n.text
  of nIdent:
    extra = " ident=" & n.ident
  else:
    extra = " text=" & n.text & " ident=" & n.ident
  echo pad, $n.kind, extra
  for c in n.children:
    dump(c, indent + 2)

let t = parseTemplate("{% for (i, u) in users.pairs() %}[{{i}}={{u}}]{% endfor %}")
echo "--- template AST ---"
dump(t)
