# Nimja Interp - Builtin functions
#
# Every builtin is a `BuiltinProc`, so native and user-registered functions use
# the same calling convention. `builtinTable` maps template names (including
# aliases) to implementations; `builtinNames` is the parser's view of the same
# set. Add a builtin by writing a `bi*` proc and adding its name(s) to both.

import std/[strutils, tables, random, math]
import ./value

type BuiltinProc* = proc(args: seq[Value]): Value
  ## A function callable from a template. Method calls receive the receiver as
  ## `args[0]`; missing arguments are `nil`.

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

proc argAt(args: seq[Value], i: int): Value {.inline.} =
  if i < args.len:
    args[i]
  else:
    nil

proc biLen(args: seq[Value]): Value =
  initValue(argAt(args, 0).lenOf)

proc biPairs(args: seq[Value]): Value =
  ## An array of {key, value} objects so `for k, v in x.pairs()` destructures.
  let col = initArray()
  let obj = argAt(args, 0)
  if obj != nil and obj.kind == vkObject:
    for i in 0 ..< obj.keys.len:
      col.arr.add(
        initObject(@["key", "value"], @[initValue(obj.keys[i]), obj.vals[i]])
      )
  col

proc biItems(args: seq[Value]): Value =
  let col = initArray()
  let v = argAt(args, 0)
  if v != nil and v.kind == vkObject:
    for item in v.vals:
      col.arr.add(item)
  elif v != nil and v.kind == vkArray:
    for item in v.arr:
      col.arr.add(item)
  col

proc biKeys(args: seq[Value]): Value =
  let col = initArray()
  let obj = argAt(args, 0)
  if obj != nil and obj.kind == vkObject:
    for k in obj.keys:
      col.arr.add(initValue(k))
  col

proc biValues(args: seq[Value]): Value =
  let col = initArray()
  let obj = argAt(args, 0)
  if obj != nil and obj.kind == vkObject:
    for v in obj.vals:
      col.arr.add(v)
  col

proc biSample(args: seq[Value]): Value =
  let v = argAt(args, 0)
  if v != nil and v.kind == vkArray and v.arr.len > 0:
    return v.arr[rand(v.arr.len - 1)]
  elif v != nil and v.kind == vkObject and v.vals.len > 0:
    return v.vals[rand(v.vals.len - 1)]
  nil

proc biUpper(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.toUpperAscii)

proc biLower(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.toLowerAscii)

proc biStrip(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.strip)

proc biCapitalize(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.capitalizeAscii)

proc biEscape(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.escapeHtml)

proc biStartsWith(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.startsWith(argAt(args, 1).valueToStr))

proc biEndsWith(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.endsWith(argAt(args, 1).valueToStr))

proc biContains(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr.contains(argAt(args, 1).valueToStr))

proc biReplace(args: seq[Value]): Value =
  let s = argAt(args, 0).valueToStr
  let needle = argAt(args, 1).valueToStr
  let repl = argAt(args, 2).valueToStr
  initValue(s.replace(needle, repl))

proc biReverse(args: seq[Value]): Value =
  let v = argAt(args, 0)
  if v != nil and v.kind == vkArray:
    var rev = newSeq[Value](v.arr.len)
    for i, item in v.arr:
      rev[v.arr.len - 1 - i] = item
    return initArray(rev)
  let s = v.valueToStr
  var outStr = newStringOfCap(s.len)
  for i in countdown(s.len - 1, 0):
    outStr.add(s[i])
  initValue(outStr)

proc biRepeat(args: seq[Value]): Value =
  let s = argAt(args, 0).valueToStr
  let n = toInt(argAt(args, 1))
  var outStr = ""
  for i in 0 ..< n:
    outStr.add(s)
  initValue(outStr)

proc biJoin(args: seq[Value]): Value =
  let sep =
    if args.len > 1:
      args[1].valueToStr
    else:
      ", "
  var parts: seq[string] = @[]
  let v = argAt(args, 0)
  if v != nil and v.kind == vkArray:
    for item in v.arr:
      parts.add(item.valueToStr)
  initValue(parts.join(sep))

proc biAbs(args: seq[Value]): Value =
  let v = argAt(args, 0)
  if v != nil and v.kind == vkInt:
    initValue(abs(v.intVal))
  else:
    initValue(abs(toFloat(v)))

proc biInt(args: seq[Value]): Value =
  initValue(toInt(argAt(args, 0)))

proc biFloat(args: seq[Value]): Value =
  initValue(toFloat(argAt(args, 0)))

proc biStr(args: seq[Value]): Value =
  initValue(argAt(args, 0).valueToStr)

const builtinNames* =
  @[
    "len", "count", "size", "pairs", "items", "keys", "values", "sample",
    "upper", "lower",
    "strip", "trim", "capitalize", "escape", "startsWith", "endsWith", "contains",
    "replace", "reverse", "repeat", "join", "abs", "int", "float", "str", "string",
  ]
  ## Every builtin callable from a template.

let builtinTable* = block:
  var t = initTable[string, BuiltinProc]()
  t["len"] = biLen
  t["count"] = biLen
  t["size"] = biLen
  t["pairs"] = biPairs
  t["items"] = biItems
  t["keys"] = biKeys
  t["values"] = biValues
  t["sample"] = biSample
  t["upper"] = biUpper
  t["lower"] = biLower
  t["strip"] = biStrip
  t["trim"] = biStrip
  t["capitalize"] = biCapitalize
  t["escape"] = biEscape
  t["startsWith"] = biStartsWith
  t["endsWith"] = biEndsWith
  t["contains"] = biContains
  t["replace"] = biReplace
  t["reverse"] = biReverse
  t["repeat"] = biRepeat
  t["join"] = biJoin
  t["abs"] = biAbs
  t["int"] = biInt
  t["float"] = biFloat
  t["str"] = biStr
  t["string"] = biStr
  t

proc callBuiltinBase*(callee: string, args: seq[Value]): Value =
  ## Call a native builtin by name, returning `nil` when it is unknown.
  if builtinTable.hasKey(callee):
    builtinTable[callee](args)
  else:
    nil
