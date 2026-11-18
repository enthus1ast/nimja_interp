# Nimja Interp - AST (parser)
#
# Turns a Nimja template string into a small local AST. Runtime values live in
# `./value` and are produced by the interpreter, not by the parser.
#
# Supported subset: plain text, `{{ expr }}`, `{% if/elif/else %}`,
# `{% for %}`, `{% var %}`, assignments, comments, blocks, render, break,
# continue, stop, and function/method calls.

import std/[strutils, math]

proc isDigitC(c: char): bool {.inline.} =
  c in '0' .. '9'

proc isAlphaC(c: char): bool {.inline.} =
  c in 'a' .. 'z' or c in 'A' .. 'Z'

proc isAlnumC(c: char): bool {.inline.} =
  c.isDigitC or c.isAlphaC

proc isWsC(c: char): bool {.inline.} =
  c in {' ', '\t', '\n', '\r'}

proc ltrimWs(s: string): string =
  var i = 0
  while i < s.len and s[i].isWsC:
    inc i
  s[i ..< s.len]

proc rtrimWs(s: string): string =
  var e = s.len
  while e > 0 and s[e - 1].isWsC:
    dec e
  s[0 ..< e]

type
  NKind = enum
    nText ## raw template text
    nOutput ## `{{ expr }}` - evaluate and print
    nExprStmt ## `{% expr %}` - evaluate and discard
    nIf ## if / elif / else
    nFor ## for ... in ...
    nVarSpec ## the `i, x` variable list of a for loop
    nLet ## var name = expr
    nAssign ## name = expr
    nBlock ## anonymous body wrapper (if/for branches)
    nBlockDef ## `block name` ... `endblock`
    nRender ## `render name`
    nExtends ## `extends "file"` - inherit another template
    nInclude ## `include "file"` - render another template inline
    nImport ## `importnimja "file"` - bring its blocks into scope
    nBreak ## `break`
    nContinue ## `continue`
    nStop ## `stop` - abort rendering
    nComment ## ignored
    nLit ## a literal (int/float/bool/string)
    nIdent ## identifier reference
    nDot ## member access obj.field
    nIndex ## indexing base[idx]
    nCall ## call callee(args...)
    nInfix ## binary op lhs op rhs
    nPrefix ## prefix op operand

  LitKind = enum
    liNil
    liStr
    liInt
    liFloat
    liBool

  NNode = ref object
    kind*: NKind
    text*: string ## text / comment / operator / field name
    ident*: string ## identifier name / operator
    intVal*: int64 ## int literal
    floatVal*: float64 ## float literal
    boolVal*: bool ## bool literal
    lit*: LitKind = liStr ## literal kind
    children*: seq[NNode]

export NKind, NNode, LitKind

proc newN*(kind: NKind): NNode =
  NNode(kind: kind)

proc blockNode*(body: seq[NNode]): NNode =
  let n = newN(nBlock)
  n.children = body
  n

proc newLit*(v: string, isInt, isFloat, isBool: bool): NNode =
  result = newN(nLit)
  if isBool:
    result.boolVal = v == "true"
    result.lit = liBool
  elif isInt:
    result.intVal = v.parseInt
    result.lit = liInt
  elif isFloat:
    result.floatVal = v.parseFloat
    result.lit = liFloat
  else:
    result.text = v
    result.lit = liStr

proc newCall*(callee: NNode): NNode =
  let n = newN(nCall)
  n.children.add(callee)
  n

proc newInfix*(op: string, lhs, rhs: NNode): NNode =
  let n = newN(nInfix)
  n.ident = op
  n.children.add(lhs)
  n.children.add(rhs)
  n

proc newDot*(obj: NNode, field: string): NNode =
  let n = newN(nDot)
  n.children.add(obj)
  n.text = field
  n

proc newIdent*(name: string): NNode =
  let n = newN(nIdent)
  n.ident = name
  n

const builtinNames* =
  @[
    "len", "count", "size", "pairs", "items", "keys", "values", "sample",
    "upper", "lower",
    "strip", "trim", "capitalize", "escape", "startsWith", "endsWith", "contains",
    "replace", "reverse", "repeat", "join", "abs", "int", "float", "str", "string",
  ]
  ## Every builtin callable from a template.

proc isBuiltin*(name: string): bool =
  ## True when `name` is the name of a builtin function.
  builtinNames.contains(name)

# ---------------------------------------------------------------------------
# Lexer: split template into parts
# ---------------------------------------------------------------------------

type
  PKind = enum
    pText ## raw template text
    pOutput ## `{{ ... }}`
    pStmt ## `{% ... %}`
    pComment ## `{# ... #}`

  Part = object
    kind: PKind
    text: string
    ltrim: bool ## `{%-` / `{#-`: drop whitespace before this tag
    rtrim: bool ## `-%}` / `-%}`: drop whitespace after this tag

proc lex*(src: string): seq[Part] =
  ## Split a template into text / output / statement / comment parts.
  var i = 0
  while i < src.len:
    if i + 1 < src.len and src[i] == '{' and src[i + 1] in {'{', '%', '#'}:
      let closer =
        case src[i + 1]
        of '{': "}}"
        of '%': "%}"
        else: "#}"
      var k = i + 3
      while k < src.len:
        if src[k ..< k + closer.len] == closer:
          break
        inc k
      var body = src[i + 2 ..< k]
      var ltrim = false
      var rtrim = false
      if body.startsWith("-"):
        ltrim = true
        body = body[1 ..< body.len]
      if body.endsWith("-"):
        rtrim = true
        body = body[0 ..< body.len - 1]
      result.add(Part(kind:
        case src[i + 1]
        of '{': pOutput
        of '%': pStmt
        else: pComment, text: body, ltrim: ltrim, rtrim: rtrim))
      i = k + closer.len
    else:
      var j = i
      while j < src.len and
          not (src[j] == '{' and j + 1 < src.len and src[j + 1] in {'{', '%', '#'}):
        inc j
      result.add(Part(kind: pText, text: src[i ..< j]))
      i = j
  # Apply whitespace control to the neighbouring text parts.
  for n in 0 ..< result.len:
    let p = result[n]
    if p.kind == pText or (not p.ltrim and not p.rtrim):
      continue
    if p.ltrim and n > 0 and result[n - 1].kind == pText:
      result[n - 1].text = result[n - 1].text.rtrimWs
    if p.rtrim and n + 1 < result.len and result[n + 1].kind == pText:
      result[n + 1].text = result[n + 1].text.ltrimWs

# ---------------------------------------------------------------------------
# Expression parser (recursive descent)
# ---------------------------------------------------------------------------

proc parseExpr*(s: string): NNode =
  ## Parse a single expression into an AST node.
  var pos = 0
  let t = s

  proc skipWs() =
    while pos < t.len and t[pos] in {' ', '\t', '\n', '\r'}:
      inc pos

  proc atEnd(): bool =
    pos >= t.len

  proc peek(): char =
    if pos < t.len:
      t[pos]
    else:
      '\0'

  proc startsWord(w: string): bool =
    ## True when the cursor is on `w` and the next character cannot continue
    ## an identifier, so `or` does not match `order`.
    if pos + w.len > t.len:
      return false
    if t[pos ..< pos + w.len] != w:
      return false
    let after = pos + w.len
    after >= t.len or not (t[after].isAlnumC or t[after] == '_')

  proc take(w: string): bool =
    if startsWord(w):
      pos += w.len
      true
    else:
      false

  proc parsePrimary(): NNode
  proc parsePostfix(): NNode
  proc parseUnary(): NNode
  proc parseMul(): NNode
  proc parseAdd(): NNode
  proc parseCmp(): NNode
  proc parseAnd(): NNode
  proc parseOr(): NNode

  proc parsePrimary(): NNode =
    skipWs()
    if atEnd():
      raise newException(ValueError, "nimja_interp: unexpected end of expression")
    if peek() == '"' or peek() == '\'':
      let quote = t[pos]
      inc pos
      var buf = ""
      while pos < t.len and t[pos] != quote:
        if t[pos] == '\\' and pos + 1 < t.len:
          inc pos
          case t[pos]
          of 'n':
            buf.add('\n')
          of 't':
            buf.add('\t')
          of 'r':
            buf.add('\r')
          else:
            buf.add(t[pos])
        else:
          buf.add(t[pos])
        inc pos
      if pos >= t.len:
        raise newException(ValueError, "nimja_interp: unterminated string literal")
      inc pos # closing quote
      newLit(buf, false, false, false)
    elif peek().isDigitC:
      var buf = ""
      var isFloat = false
      while pos < t.len:
        if t[pos].isDigitC:
          buf.add(t[pos])
          inc pos
        elif t[pos] == '.' and not isFloat and pos + 1 < t.len and t[pos + 1].isDigitC:
          isFloat = true
          buf.add('.')
          inc pos
        else:
          break
      newLit(buf, not isFloat, isFloat, false)
    elif peek() == '(':
      inc pos
      let inner = parseOr()
      skipWs()
      if atEnd() or t[pos] != ')':
        raise newException(ValueError, "nimja_interp: expected ')'")
      inc pos
      inner
    else:
      var buf = ""
      while pos < t.len and (t[pos].isAlnumC or t[pos] == '_'):
        buf.add(t[pos])
        inc pos
      if buf.len == 0:
        raise newException(
          ValueError, "nimja_interp: unexpected char in expression: '" & t[pos] & "'"
        )
      case buf
      of "true":
        newLit("true", false, false, true)
      of "false":
        newLit("false", false, false, true)
      of "nil", "null":
        let n = newN(nLit)
        n.lit = liNil
        n
      else:
        newIdent(buf)

  proc parsePostfix(): NNode =
    var node = parsePrimary()
    while true:
      skipWs()
      if atEnd():
        break
      if t[pos] == '.':
        inc pos
        skipWs()
        var name = ""
        while pos < t.len and (t[pos].isAlnumC or t[pos] == '_'):
          name.add(t[pos])
          inc pos
        var field = newDot(node, name)
        # A builtin used as a bare property (`{{ xs.len }}`, `{{ s.upper }}`) is
        # a zero-argument call. Fields of the same name still win, because this
        # node only becomes a call when no `(` follows.
        skipWs()
        if name.isBuiltin and not (not atEnd() and t[pos] == '('):
          field = newCall(field)
        node = field
      elif t[pos] == '(':
        inc pos
        var args: seq[NNode] = @[]
        skipWs()
        while pos < t.len and t[pos] != ')':
          skipWs()
          args.add(parseOr())
          skipWs()
          if pos < t.len and t[pos] == ',':
            inc pos
          else:
            break
        if atEnd() or t[pos] != ')':
          raise newException(ValueError, "nimja_interp: expected ')'")
        inc pos
        let call = newCall(node)
        for a in args:
          call.children.add(a)
        node = call
      elif t[pos] == '[':
        inc pos
        skipWs()
        let idx = parseOr()
        skipWs()
        if atEnd() or t[pos] != ']':
          raise newException(ValueError, "nimja_interp: expected ']'")
        inc pos
        let n = newN(nIndex)
        n.children.add(node)
        n.children.add(idx)
        node = n
      else:
        break
    node

  proc parseUnary(): NNode =
    skipWs()
    if not atEnd() and peek() == '-' and not (pos + 1 < t.len and t[pos + 1] == '>'):
      inc pos
      let v = parseUnary()
      let n = newN(nPrefix)
      n.ident = "-"
      n.children.add(v)
      n
    elif take("not"):
      let v = parseUnary()
      let n = newN(nPrefix)
      n.ident = "not"
      n.children.add(v)
      n
    else:
      parsePostfix()

  proc parseMul(): NNode =
    var node = parseUnary()
    while true:
      skipWs()
      if not atEnd() and t[pos] in {'*', '/', '%'}:
        let op = $t[pos]
        inc pos
        node = newInfix(op, node, parseUnary())
      else:
        break
    node

  proc parseAdd(): NNode =
    var node = parseMul()
    while true:
      skipWs()
      if not atEnd() and t[pos] in {'+', '-'}:
        let op = $t[pos]
        inc pos
        node = newInfix(op, node, parseMul())
      else:
        break
    node

  proc parseCmp(): NNode =
    var node = parseAdd()
    while true:
      skipWs()
      var op = ""
      if not atEnd() and pos + 1 < t.len:
        let a = t[pos]
        let b = t[pos + 1]
        if a == '=' and b == '=':
          op = "=="
          pos += 2
        elif a == '!' and b == '=':
          op = "!="
          pos += 2
        elif a == '<' and b == '=':
          op = "<="
          pos += 2
        elif a == '>' and b == '=':
          op = ">="
          pos += 2
        elif a == '<' or a == '>':
          op = $a
          inc pos
      if op.len == 0:
        break
      node = newInfix(op, node, parseAdd())
    node

  proc parseAnd(): NNode =
    var node = parseCmp()
    while true:
      skipWs()
      if take("and"):
        node = newInfix("and", node, parseCmp())
      else:
        break
    node

  proc parseOr(): NNode =
    var node = parseAnd()
    while true:
      skipWs()
      if take("or"):
        node = newInfix("or", node, parseAnd())
      else:
        break
    node

  result = parseOr()
  skipWs()
  if pos < t.len:
    raise newException(
      ValueError,
      "nimja_interp: trailing input in expression: '" & t[pos ..< t.len] & "'",
    )

# ---------------------------------------------------------------------------
# Statement parser (index based, handles nested blocks)
# ---------------------------------------------------------------------------

proc quotedPaths*(s: string): seq[string] =
  ## Every `"..."` or `'...'` argument in a statement, e.g. `"a", "b"` ->
  ## `@["a", "b"]`.
  result = @[]
  var i = 0
  while i < s.len:
    if s[i] == '"' or s[i] == '\'':
      let q = s[i]
      var buf = ""
      inc i
      while i < s.len and s[i] != q:
        buf.add(s[i])
        inc i
      inc i # closing quote
      result.add(buf)
    else:
      inc i

proc isBlockTerminator*(nm: string): bool =
  ## True when `nm` closes or short-circuits a block body.
  nm in [
    "elif", "else", "endif", "endfor", "endblock", "endvar", "endmacro", "endcall",
    "endset",
  ]

proc parseTemplate*(src: string): NNode =
  ## Parse a full Nimja template into a root node (an `nBlock` wrapper).
  let parts = lex(src)
  var pos = 0

  proc keywordOf(p: Part): string =
    var k = 0
    while k < p.text.len and p.text[k] in {' ', '\t'}:
      inc k
    var nm = ""
    while k < p.text.len and (p.text[k].isAlnumC or p.text[k] == '_'):
      nm.add(p.text[k])
      inc k
    nm

  proc argText(p: Part, kw: string): string =
    ## The part's text with the leading keyword and surrounding whitespace
    ## removed, e.g. ` if a > 1 ` -> `a > 1`.
    var k = 0
    while k < p.text.len and p.text[k] in {' ', '\t'}:
      inc k
    k += kw.len
    var e = p.text.len
    while e > k and p.text[e - 1] in {' ', '\t', '\n', '\r'}:
      dec e
    if k >= e:
      ""
    else:
      p.text[k ..< e]

  proc parseBody(target: var seq[NNode]): string
  proc buildIf(cond: NNode): NNode

  proc buildIf(cond: NNode): NNode =
    ## Consume an if-body (plus any elif/else branches) and an `endif`.
    var thenBody: seq[NNode] = @[]
    var elifBodies: seq[tuple[econd: NNode, ebody: seq[NNode]]] = @[]
    var elseBody: seq[NNode] = @[]
    var term = parseBody(thenBody)
    while term == "elif":
      let econd = parseExpr(parts[pos].argText("elif"))
      inc pos
      var ebody: seq[NNode] = @[]
      term = parseBody(ebody)
      elifBodies.add((econd, ebody))
    if term == "else":
      inc pos
      term = parseBody(elseBody)
    if term != "endif":
      raise newException(ValueError, "nimja_interp: expected endif, got " & term)
    inc pos
    result = NNode(kind: nIf)
    result.children.add(cond)
    result.children.add(blockNode(thenBody))
    for e in elifBodies:
      result.children.add(e.econd)
      result.children.add(blockNode(e.ebody))
    result.children.add(blockNode(elseBody))

  proc parseBody(target: var seq[NNode]): string =
    ## Parse statements into `target`. Stops (without consuming) at the first
    ## block terminator keyword, which is returned for the caller to handle.
    result = ""
    while pos < parts.len:
      let p = parts[pos]
      case p.kind
      of pText:
        if p.text.len > 0:
          target.add(NNode(kind: nText, text: p.text))
        inc pos
      of pComment:
        inc pos
      of pOutput:
        let n = NNode(kind: nOutput)
        n.children.add(parseExpr(p.text))
        target.add(n)
        inc pos
      of pStmt:
        let nm = p.keywordOf
        if nm.isBlockTerminator:
          return nm
        case nm
        of "if":
          let cond = parseExpr(p.argText("if"))
          inc pos
          target.add(buildIf(cond))
        of "for":
          let rest = p.argText("for")
          let inIdx = rest.find(" in ")
          if inIdx < 0:
            raise newException(ValueError, "nimja_interp: bad for: " & rest)
          var varPart = rest[0 ..< inIdx].strip
          let iterPart = rest[inIdx + 4 ..< rest.len].strip
          # strip optional parentheses around a tuple var spec: (i, x)
          if varPart.startsWith("(") and varPart.endsWith(")"):
            varPart = varPart[1 ..< varPart.len - 1].strip
          let forNode = NNode(kind: nFor)
          if varPart.contains(','):
            let spec = newN(nVarSpec)
            for pp in varPart.split(','):
              let name = pp.strip
              if name.len > 0:
                spec.children.add(newIdent(name))
            forNode.children.add(spec)
          else:
            forNode.children.add(newIdent(varPart))
          forNode.children.add(parseExpr(iterPart))
          inc pos
          var body: seq[NNode] = @[]
          let term = parseBody(body)
          if term != "endfor":
            raise newException(ValueError, "nimja_interp: expected endfor, got " & term)
          inc pos
          forNode.children.add(blockNode(body))
          target.add(forNode)
        of "var", "set":
          let rest = p.argText(nm)
          let eq = rest.find("=")
          if eq < 0:
            raise newException(ValueError, "nimja_interp: bad " & nm & ": " & rest)
          let kind = if nm == "var": nLet else: nAssign
          let n = NNode(kind: kind)
          n.ident = rest[0 ..< eq].strip
          n.children.add(parseExpr(rest[eq + 1 ..< rest.len]))
          inc pos
          target.add(n)
        of "block":
          let name = p.argText("block").strip
          inc pos
          var body: seq[NNode] = @[]
          let term = parseBody(body)
          if term != "endblock":
            raise
              newException(ValueError, "nimja_interp: expected endblock, got " & term)
          inc pos
          let n = NNode(kind: nBlockDef)
          n.ident = name
          n.children = body
          target.add(n)
        of "render":
          let n = NNode(kind: nRender)
          n.ident = p.argText("render").strip
          inc pos
          target.add(n)
        of "extends":
          let rest = p.argText("extends")
          let paths = rest.quotedPaths
          let n = NNode(kind: nExtends)
          n.ident =
            if paths.len > 0:
              paths[0]
            else:
              rest.strip
          inc pos
          target.add(n)
        of "include":
          let rest = p.argText("include")
          let paths = rest.quotedPaths
          let n = NNode(kind: nInclude)
          n.ident =
            if paths.len > 0:
              paths[0]
            else:
              rest.strip
          inc pos
          target.add(n)
        of "importnimja", "import":
          for path in p.argText(nm).quotedPaths:
            let n = NNode(kind: nImport)
            n.ident = path
            target.add(n)
          inc pos
        of "break", "continue", "stop":
          let kind =
            case nm
            of "break": nBreak
            of "continue": nContinue
            else: nStop
          target.add(NNode(kind: kind))
          inc pos
        else:
          let n = NNode(kind: nExprStmt)
          n.children.add(parseExpr(p.text))
          inc pos
          target.add(n)

  var root: seq[NNode] = @[]
  discard parseBody(root)
  if pos < parts.len:
    raise newException(
      ValueError,
      "nimja_interp: unexpected '" & parts[pos].keywordOf & "' - unbalanced block",
    )
  result = blockNode(root)
