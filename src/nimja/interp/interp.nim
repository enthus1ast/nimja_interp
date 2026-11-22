# Nimja Interp - Interpreter
#
# Interprets a Nimja template (the local AST from ast.nim) by walking it
# recursively and producing a string. Runtime values are the small dynamic
# `Value` in value.nim.

import std/[strutils, tables, parseutils, options, random, math, os]
import ./ast
import ./value

export value, options

type Scope* = ref object
  ## A variable environment: a table of name -> Value with a parent chain.
  vars*: OrderedTable[string, Value]
  blocks*: OrderedTable[string, NNode] ## named `block` definitions
  parent*: Option[Scope]

proc newScope*(parent: Option[Scope] = none(Scope)): Scope =
  Scope(
    vars: initOrderedTable[string, Value](0),
    blocks: initOrderedTable[string, NNode](0),
    parent: parent,
  )

proc `[]`*(scope: Scope, name: string): Value =
  ## Read a variable, walking up the parent chain. A missing variable is a
  ## nil `Value` ("undefined").
  var s: Scope = scope
  while s != nil:
    if s.vars.hasKey(name):
      return s.vars[name]
    if s.parent.isSome:
      s = s.parent.get()
    else:
      break
  nil

proc `[]=`*(scope: Scope, name: string, v: Value) =
  ## Set a variable in this scope (writes never propagate to the parent).
  scope.vars[name] = v

proc defineBlock*(scope: Scope, name: string, node: NNode) =
  ## Register a named block fragment.
  scope.blocks[name] = node

proc lookupBlock*(scope: Scope, name: string): NNode =
  ## Find a named block, walking up the parent chain.
  var s: Scope = scope
  while s != nil:
    if s.blocks.hasKey(name):
      return s.blocks[name]
    if s.parent.isSome:
      s = s.parent.get()
    else:
      break
  nil

# ---------------------------------------------------------------------------
# Coercions
# ---------------------------------------------------------------------------

proc truthy*(v: Value): bool =
  ## Nimja's notion of truth: nil/undefined, false, 0, "" and empty
  ## composites are falsy.
  if v.isNilValue:
    return false
  case v.kind
  of vkNil:
    false
  of vkBool:
    v.boolVal
  of vkInt:
    v.intVal != 0
  of vkFloat:
    v.floatVal != 0
  of vkString:
    v.stringVal.len > 0
  of vkArray:
    v.arr.len > 0
  of vkObject:
    v.keys.len > 0

proc toFloat*(v: Value): float =
  ## Coerce any value to a float, defaulting to 0 when not numeric.
  if v == nil:
    return 0.0
  case v.kind
  of vkFloat:
    v.floatVal
  of vkInt:
    float(v.intVal)
  of vkBool:
    float(if v.boolVal: 1 else: 0)
  of vkString:
    var f: float
    if parseutils.parseFloat(v.stringVal, f) > 0: f else: 0.0
  else:
    0.0

proc toInt*(v: Value): int =
  ## Coerce any value to an integer, defaulting to 0 when not numeric.
  if v == nil:
    return 0
  case v.kind
  of vkInt:
    v.intVal
  of vkFloat:
    v.floatVal.int
  of vkBool:
    (if v.boolVal: 1 else: 0)
  of vkString:
    var n: int
    if parseutils.parseInt(v.stringVal, n) > 0: n else: 0
  else:
    0

proc valuesEqual(a, b: Value): bool =
  ## Equality, with numeric cross-comparison between int and float.
  if a.isNilValue or b.isNilValue:
    return a.isNilValue and b.isNilValue
  if (a.kind == vkInt and b.kind == vkFloat) or (a.kind == vkFloat and b.kind == vkInt):
    return toFloat(a) == toFloat(b)
  if a.kind != b.kind:
    return false
  case a.kind
  of vkNil:
    true
  of vkBool:
    a.boolVal == b.boolVal
  of vkInt:
    a.intVal == b.intVal
  of vkFloat:
    a.floatVal == b.floatVal
  of vkString:
    a.stringVal == b.stringVal
  else:
    a == b

# ---------------------------------------------------------------------------
# Operators
# ---------------------------------------------------------------------------

proc binOp*(a, b: Value, op: string): Value =
  ## Apply a binary operator to two values, returning the result Value.
  let bothInts = a != nil and b != nil and a.kind == vkInt and b.kind == vkInt
  let eitherString =
    (a != nil and a.kind == vkString) or (b != nil and b.kind == vkString)
  case op
  of "+":
    if eitherString:
      initValue(a.valueToStr & b.valueToStr)
    elif bothInts:
      initValue(a.intVal + b.intVal)
    else:
      initValue(toFloat(a) + toFloat(b))
  of "-":
    if bothInts:
      initValue(a.intVal - b.intVal)
    else:
      initValue(toFloat(a) - toFloat(b))
  of "*":
    if bothInts:
      initValue(a.intVal * b.intVal)
    else:
      initValue(toFloat(a) * toFloat(b))
  of "/":
    if bothInts and b.intVal != 0:
      initValue(a.intVal div b.intVal)
    elif bothInts:
      initValue(0.0)
    else:
      initValue(toFloat(a) / toFloat(b))
  of "%":
    if bothInts and b.intVal != 0:
      initValue(a.intVal mod b.intVal)
    elif bothInts:
      initValue(0)
    else:
      let q = toFloat(a) / toFloat(b)
      initValue(toFloat(a) - toFloat(b) * q.floor)
  of "==":
    initValue(valuesEqual(a, b))
  of "!=":
    initValue(not valuesEqual(a, b))
  of "<", "<=", ">", ">=":
    if a != nil and b != nil and a.kind == vkString and b.kind == vkString:
      case op
      of "<":
        initValue(a.stringVal < b.stringVal)
      of "<=":
        initValue(a.stringVal <= b.stringVal)
      of ">":
        initValue(a.stringVal > b.stringVal)
      else:
        initValue(a.stringVal >= b.stringVal)
    else:
      let x = toFloat(a)
      let y = toFloat(b)
      case op
      of "<":
        initValue(x < y)
      of "<=":
        initValue(x <= y)
      of ">":
        initValue(x > y)
      else:
        initValue(x >= y)
  of "and", "or":
    # Nimja treats `or`/`and` like Python: they yield one of the operands
    # rather than a bool, so `name or "anonymous"` works.
    if op == "or":
      if truthy(a): a else: b
    else:
      if truthy(a): b else: a
  else:
    nil

# ---------------------------------------------------------------------------
# Builtins
# ---------------------------------------------------------------------------

proc escapeHtml*(s: string): string =
  ## Escapes `& < > " '` for safe embedding in HTML/XML text and attributes.
  ## Output is XML-safe too, which is what feeds and sitemaps need.
  result = newStringOfCap(s.len + s.len div 8)
  for c in s:
    case c
    of '&':
      result.add("&amp;")
    of '<':
      result.add("&lt;")
    of '>':
      result.add("&gt;")
    of '"':
      result.add("&quot;")
    of '\'':
      result.add("&#39;")
    else:
      result.add(c)

proc callBuiltin*(callee: string, args: seq[Value]): Value =
  ## Call a builtin function by name. Kept small for the JSON-like subset.
  let arg0 =
    if args.len > 0:
      args[0]
    else:
      nil
  case callee
  of "len", "count", "size":
    return initValue(arg0.lenOf)
  of "pairs":
    # An array of {key, value} objects so `for k, v in x.pairs()` destructures.
    let col = initArray()
    if arg0 != nil and arg0.kind == vkObject:
      for i in 0 ..< arg0.keys.len:
        col.arr.add(
          initObject(@["key", "value"], @[initValue(arg0.keys[i]), arg0.vals[i]])
        )
    return col
  of "items":
    let col = initArray()
    if arg0 != nil and arg0.kind == vkObject:
      for v in arg0.vals:
        col.arr.add(v)
    elif arg0 != nil and arg0.kind == vkArray:
      for v in arg0.arr:
        col.arr.add(v)
    return col
  of "keys":
    let col = initArray()
    if arg0 != nil and arg0.kind == vkObject:
      for k in arg0.keys:
        col.arr.add(initValue(k))
    return col
  of "values":
    let col = initArray()
    if arg0 != nil and arg0.kind == vkObject:
      for v in arg0.vals:
        col.arr.add(v)
    return col
  of "sample":
    if arg0 != nil and arg0.kind == vkArray and arg0.arr.len > 0:
      return arg0.arr[rand(arg0.arr.len - 1)]
    elif arg0 != nil and arg0.kind == vkObject and arg0.vals.len > 0:
      return arg0.vals[rand(arg0.vals.len - 1)]
    else:
      return nil
  of "upper", "lower", "strip", "trim", "capitalize", "escape":
    let s = arg0.valueToStr
    case callee
    of "upper":
      return initValue(s.toUpperAscii)
    of "lower":
      return initValue(s.toLowerAscii)
    of "strip", "trim":
      return initValue(s.strip)
    of "escape":
      return initValue(s.escapeHtml)
    else:
      return initValue(s.capitalizeAscii)
  of "startsWith", "endsWith", "contains":
    let s = arg0.valueToStr
    let needle =
      if args.len > 1:
        args[1].valueToStr
      else:
        ""
    case callee
    of "startsWith":
      return initValue(s.startsWith(needle))
    of "endsWith":
      return initValue(s.endsWith(needle))
    else:
      return initValue(s.contains(needle))
  of "replace":
    let s = arg0.valueToStr
    let needle =
      if args.len > 1:
        args[1].valueToStr
      else:
        ""
    let repl =
      if args.len > 2:
        args[2].valueToStr
      else:
        ""
    return initValue(s.replace(needle, repl))
  of "reverse":
    if arg0 != nil and arg0.kind == vkArray:
      var rev = newSeq[Value](arg0.arr.len)
      for i, item in arg0.arr:
        rev[arg0.arr.len - 1 - i] = item
      return initArray(rev)
    let s = arg0.valueToStr
    var outStr = newStringOfCap(s.len)
    for i in countdown(s.len - 1, 0):
      outStr.add(s[i])
    return initValue(outStr)
  of "repeat":
    let s = arg0.valueToStr
    let n =
      if args.len > 1:
        toInt(args[1])
      else:
        0
    var outStr = ""
    for i in 0 ..< n:
      outStr.add(s)
    return initValue(outStr)
  of "join":
    let sep =
      if args.len > 1:
        args[1].valueToStr
      else:
        ", "
    var parts: seq[string] = @[]
    if arg0 != nil and arg0.kind == vkArray:
      for v in arg0.arr:
        parts.add(v.valueToStr)
    return initValue(parts.join(sep))
  of "abs":
    if arg0 != nil and arg0.kind == vkInt:
      return initValue(abs(arg0.intVal))
    else:
      return initValue(abs(toFloat(arg0)))
  of "int":
    return initValue(toInt(arg0))
  of "float":
    return initValue(toFloat(arg0))
  of "str", "string":
    return initValue(arg0.valueToStr)
  else:
    return nil

# ---------------------------------------------------------------------------
# Expression evaluation
# ---------------------------------------------------------------------------

proc evalExpr*(node: NNode, scope: Scope): Value =
  ## Evaluate an AST node to a runtime Value.
  if node.isNil:
    return nil
  case node.kind
  of nLit:
    case node.lit
    of liNil:
      nil
    of liStr:
      initValue(node.text)
    of liInt:
      initValue(node.intVal)
    of liFloat:
      initValue(node.floatVal)
    of liBool:
      initValue(node.boolVal)
  of nIdent:
    scope[node.ident]
  of nDot:
    getField(evalExpr(node.children[0], scope), node.text)
  of nIndex:
    let base = evalExpr(node.children[0], scope)
    let idx = evalExpr(node.children[1], scope)
    if base != nil and idx != nil and idx.kind == vkInt:
      case base.kind
      of vkArray:
        if idx.intVal >= 0 and idx.intVal < base.arr.len:
          base.arr[idx.intVal]
        else:
          nil
      of vkString:
        if idx.intVal >= 0 and idx.intVal < base.stringVal.len:
          initValue(base.stringVal[idx.intVal])
        else:
          nil
      else:
        nil
    elif base != nil and idx != nil and idx.kind == vkString:
      getField(base, idx.stringVal)
    else:
      nil
  of nInfix:
    binOp(
      evalExpr(node.children[0], scope), evalExpr(node.children[1], scope), node.ident
    )
  of nPrefix:
    let v = evalExpr(node.children[0], scope)
    case node.ident
    of "-":
      if v != nil and v.kind == vkInt:
        initValue(-v.intVal)
      else:
        initValue(-toFloat(v))
    of "not", "!":
      initValue(not truthy(v))
    else:
      v
  of nCall:
    let calleeNode = node.children[0]
    var args: seq[Value] = @[]
    for i in 1 ..< node.children.len:
      args.add(evalExpr(node.children[i], scope))
    if calleeNode.kind == nIdent:
      callBuiltin(calleeNode.ident, args)
    elif calleeNode.kind == nDot:
      let obj = evalExpr(calleeNode.children[0], scope)
      # Methods receive the receiver as their first argument.
      let methodArgs =
        if obj != nil:
          @[obj] & args
        else:
          args
      callBuiltin(calleeNode.text, methodArgs)
    else:
      nil
  else:
    nil

# ---------------------------------------------------------------------------
# Statement rendering
# ---------------------------------------------------------------------------

type ControlFlow* = enum
  ## How a block of nodes finished rendering.
  cfNone ## fell through normally
  cfBreak ## `{% break %}` - leave the enclosing loop
  cfContinue ## `{% continue %}` - go to the next loop iteration
  cfStop ## `{% stop %}` - abort rendering entirely

proc loopVarNames*(spec: NNode): seq[string] =
  ## The variable names bound by a `for` statement.
  result = @[]
  if spec.kind == nVarSpec:
    for c in spec.children:
      result.add(c.ident)
  elif spec.ident.len > 0:
    result.add(spec.ident)

proc unpackPair(el: Value): (bool, Value, Value) =
  ## Split a loop element into (hasKey, key, value). `pairs()` produces
  ## `{key, value}` objects; anything else is indexed by position.
  if el != nil and el.kind == vkObject and el.keys.len == 2 and el.keys[0] == "key" and
      el.keys[1] == "value":
    (true, el.vals[0], el.vals[1])
  else:
    (false, el, el)

proc bindLoopVars(scope: Scope, names: seq[string], key, value: Value) =
  ## Bind loop variables following Nimja conventions: a single name receives
  ## the element, two names receive (key/index, element).
  if names.len == 0:
    return
  if names.len == 1:
    scope[names[0]] = value
  else:
    scope[names[0]] = key
    scope[names[1]] = value
    for i in 2 ..< names.len:
      scope[names[i]] = nil

proc renderNodes*(nodes: openArray[NNode], scope: Scope, buf: var string): ControlFlow =
  ## Render a list of AST nodes, appending to `buf`.
  result = cfNone
  for node in nodes:
    case node.kind
    of nText:
      buf.add(node.text)
    of nOutput:
      let value = evalExpr(node.children[0], scope)
      if value.isNilValue:
        discard
      elif value.trusted:
        buf.add(value.valueToStr)
      else:
        buf.add(escapeHtml(value.valueToStr))
    of nExprStmt:
      discard evalExpr(node.children[0], scope)
    of nLet, nAssign:
      scope[node.ident] = evalExpr(node.children[0], scope)
    of nIf:
      # children: [cond, thenBody, (elifCond, elifBody)*, elseBody]
      var body = node.children[1]
      if not truthy(evalExpr(node.children[0], scope)):
        body = nil
        var i = 2
        let last = node.children.len - 1
        while i + 1 < last:
          if truthy(evalExpr(node.children[i], scope)):
            body = node.children[i + 1]
            break
          i += 2
        if body.isNil:
          body = node.children[last]
      let cf = renderNodes(body.children, scope, buf)
      if cf != cfNone:
        return cf
    of nFor:
      # children: [varspec, iterable, body]
      let iter = evalExpr(node.children[1], scope)
      let names = loopVarNames(node.children[0])
      let body = node.children[2]
      var i = 0
      if iter != nil:
        case iter.kind
        of vkArray:
          while i < iter.arr.len:
            let el = iter.arr[i]
            let (hasKey, k, v) = unpackPair(el)
            let child = newScope(some(scope))
            if hasKey:
              bindLoopVars(child, names, k, v)
            else:
              bindLoopVars(child, names, initValue(i), v)
            let cf = renderNodes(body.children, child, buf)
            if cf == cfStop:
              return cf
            if cf == cfBreak:
              break
            inc i
        of vkObject:
          while i < iter.keys.len:
            let child = newScope(some(scope))
            bindLoopVars(child, names, initValue(iter.keys[i]), iter.vals[i])
            let cf = renderNodes(body.children, child, buf)
            if cf == cfStop:
              return cf
            if cf == cfBreak:
              break
            inc i
        of vkString:
          while i < iter.stringVal.len:
            let child = newScope(some(scope))
            bindLoopVars(child, names, initValue(i), initValue(iter.stringVal[i]))
            let cf = renderNodes(body.children, child, buf)
            if cf == cfStop:
              return cf
            if cf == cfBreak:
              break
            inc i
        else:
          discard
    of nBlockDef:
      # A block renders its body in place and is also available to `render`.
      # A template that extends a master overrides blocks, so render whatever
      # the scope resolves for this name (defaults to this node).
      let blk = lookupBlock(scope, node.ident)
      if blk.isNil:
        defineBlock(scope, node.ident, node)
      let body = if blk.isNil: node else: blk
      let cf = renderNodes(body.children, scope, buf)
      if cf != cfNone:
        return cf
    of nRender:
      let blk = lookupBlock(scope, node.ident)
      if not blk.isNil:
        let cf = renderNodes(blk.children, scope, buf)
        if cf != cfNone:
          return cf
    of nBlock:
      let cf = renderNodes(node.children, scope, buf)
      if cf != cfNone:
        return cf
    of nInclude:
      # The included template is attached at compile time.
      if node.children.len > 0:
        let cf = renderNodes(node.children[0].children, scope, buf)
        if cf != cfNone:
          return cf
    of nBreak:
      return cfBreak
    of nContinue:
      return cfContinue
    of nStop:
      return cfStop
    else:
      discard

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

proc hoistBlocks*(node: NNode, scope: Scope) =
  ## Register every `block` definition in the tree before rendering so blocks
  ## can be used from anywhere.
  if node.isNil:
    return
  if node.kind == nBlockDef:
    defineBlock(scope, node.ident, node)
  for c in node.children:
    hoistBlocks(c, scope)

proc collectBlocks(node: NNode, into: var OrderedTable[string, NNode]) =
  ## Collect every `block` definition into `into` (last one wins). Blocks from
  ## included files are skipped: they render inline instead.
  if node.isNil or node.kind == nInclude or node.kind == nImport:
    return
  if node.kind == nBlockDef:
    into[node.ident] = node
  for c in node.children:
    collectBlocks(c, into)

type Template* = ref object ## A parsed template, ready to render with any `Scope`.
  root*: NNode ## the AST to render (the master's when extending)
  baseDir*: string ## where relative template paths resolve from
  overrides*: OrderedTable[string, NNode] ## blocks that beat the root's own

proc resolvePath*(path, baseDir: string): string =
  ## Resolve a template path relative to `baseDir`.
  if path.isAbsolute or baseDir.len == 0:
    path
  else:
    joinPath(baseDir, path)

proc compileSrc(src: string, baseDir: string, seen: seq[string]): Template

proc loadCompile(path: string, seen: seq[string]): Template =
  ## Compile a template file, erroring out on import/include/extends cycles.
  if path in seen:
    raise newException(ValueError, "nimja_interp: template cycle at " & path)
  var chain = seen
  chain.add(path)
  compileSrc(readFile(path), parentDir(path), chain)

proc attachNested(node: NNode, baseDir: string, seen: seq[string],
                 overrides: var OrderedTable[string, NNode]) =
  ## Inline every `include` and register every `importnimja` at any depth.
  ## Templates live inside `block`, `for` and `if` bodies as often as they do
  ## at the top level, so the walk has to be total.
  if node.isNil:
    return
  for c in node.children:
    case c.kind
    of nInclude:
      # Only attach once: a template compiled earlier already carries its own
      # children, and re-reading it here would ignore its base directory.
      if c.children.len == 0:
        c.children.add(loadCompile(resolvePath(c.ident, baseDir), seen).root)
    of nImport:
      collectBlocks(
        loadCompile(resolvePath(c.ident, baseDir), seen).root, overrides
      )
    else:
      attachNested(c, baseDir, seen, overrides)

proc compileSrc(src: string, baseDir: string, seen: seq[string]): Template =
  let root = parseTemplate(src)
  result =
    Template(root: root, baseDir: baseDir, overrides: initOrderedTable[string, NNode]())
  # Inline included files and pull imported blocks into scope, at any depth.
  attachNested(root, baseDir, seen, result.overrides)
  # `extends` swaps in the master's AST and keeps our blocks as overrides.
  var masterName = ""
  for c in root.children:
    if c.kind == nExtends:
      if masterName.len > 0:
        raise newException(ValueError, "nimja_interp: only one extends allowed")
      masterName = c.ident
  if masterName.len > 0:
    let master = loadCompile(resolvePath(masterName, baseDir), seen)
    for k, v in master.overrides:
      result.overrides[k] = v
    collectBlocks(root, result.overrides) # our own blocks win
    result.root = master.root

proc compileTemplateStr*(src: string, baseDir: string = ""): Template =
  ## Parse a template string into a compiled Template.
  compileSrc(src, baseDir, @[])

proc compileTemplateFile*(path: string, baseDir: string = ""): Template =
  ## Read and parse a template file into a compiled Template. Relative paths
  ## inside the template resolve from `baseDir`, defaulting to its directory.
  let dir =
    if baseDir.len > 0:
      baseDir
    else:
      parentDir(path)
  compileSrc(readFile(path), dir, @[resolvePath(path, dir)])

proc render*(
    t: Template, scope: Scope = newScope(), blockToRender: string = ""
): string =
  ## Render a compiled template into a string. When `blockToRender` is given,
  ## only that block is rendered (handy for htmx fragments).
  ##
  ## Output is escaped by default: `{{ value }}` HTML-escapes strings, so a
  ## template cannot be broken by data. Wrap pre-built markup in `initMarkup`
  ## to emit it verbatim.
  result = ""
  hoistBlocks(t.root, scope)
  for k, v in t.overrides:
    defineBlock(scope, k, v)
  if blockToRender.len > 0:
    let blk = lookupBlock(scope, blockToRender)
    if blk.isNil:
      raise newException(ValueError, "nimja_interp: no block named " & blockToRender)
    discard renderNodes(blk.children, scope, result)
  else:
    discard renderNodes(t.root.children, scope, result)

proc tmpls*(
    src: string,
    scope: Scope = newScope(),
    baseDir: string = "",
    blockToRender: string = "",
): string =
  ## Shorthand: parse and render a template string.
  render(compileTemplateStr(src, baseDir), scope, blockToRender)

proc tmplf*(
    path: string,
    scope: Scope = newScope(),
    baseDir: string = "",
    blockToRender: string = "",
): string =
  ## Shorthand: parse and render a template file.
  render(compileTemplateFile(path, baseDir), scope, blockToRender)
