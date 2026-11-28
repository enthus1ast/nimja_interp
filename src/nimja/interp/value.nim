# Nimja Interp - Runtime values
#
# A small, self-contained dynamic value model for the template interpreter.
# Objects are ordered key/value maps and arrays are sequences, which is all a
# template needs. `Value` is a `ref object`, so `nil` is used to represent an
# *undefined* value (an unset variable), while `vkNil` represents an explicit
# null literal.

import std/[strutils, parseutils]

type
  ValKind* = enum
    vkNil ## an explicit null
    vkBool
    vkInt
    vkFloat
    vkString
    vkArray ## ordered sequence of values
    vkObject ## ordered string -> value map

  Value* = ref object
    trusted*: bool ## pre-rendered markup: rendered verbatim, never escaped
    case kind*: ValKind
    of vkNil:
      discard
    of vkBool:
      boolVal*: bool
    of vkInt:
      intVal*: int
    of vkFloat:
      floatVal*: float
    of vkString:
      stringVal*: string
    of vkArray:
      arr*: seq[Value]
    of vkObject:
      keys*: seq[string]
      vals*: seq[Value]

# ---------------------------------------------------------------------------
# Constructors
# ---------------------------------------------------------------------------

proc initValue*(b: bool): Value =
  Value(kind: vkBool, boolVal: b)

proc initValue*(i: int): Value =
  Value(kind: vkInt, intVal: i)

proc initValue*(i: int64): Value =
  Value(kind: vkInt, intVal: i.int)

proc initValue*(f: float): Value =
  Value(kind: vkFloat, floatVal: f)

proc initValue*(s: string): Value =
  Value(kind: vkString, stringVal: s)

proc initValue*(c: char): Value =
  Value(kind: vkString, stringVal: $c)

proc initMarkup*(s: string): Value =
  ## A string that is already HTML. Templates emit it verbatim; every other
  ## value is escaped on output. Use this only for markup the program built.
  Value(kind: vkString, stringVal: s, trusted: true)

proc initArray*(items: seq[Value] = @[]): Value =
  Value(kind: vkArray, arr: items)

proc initObject*(keys: seq[string] = @[], vals: seq[Value] = @[]): Value =
  Value(kind: vkObject, keys: keys, vals: vals)

# ---------------------------------------------------------------------------
# Accessors
# ---------------------------------------------------------------------------

proc isNilValue*(v: Value): bool {.inline.} =
  ## True for both an undefined value and an explicit null.
  v == nil or v.kind == vkNil

proc getField*(v: Value, name: string): Value =
  ## Look up an object field, returning a nil `Value` when absent.
  if v != nil and v.kind == vkObject:
    for i in 0 ..< v.keys.len:
      if v.keys[i] == name:
        return v.vals[i]
  nil

proc setField*(v: Value, name: string, value: Value) =
  ## Set (or overwrite) an object field, keeping insertion order.
  if v != nil and v.kind == vkObject:
    for i in 0 ..< v.keys.len:
      if v.keys[i] == name:
        v.vals[i] = value
        return
    v.keys.add(name)
    v.vals.add(value)

proc lenOf*(v: Value): int =
  ## The "size" of a value: string length, array/object count.
  if v == nil:
    return 0
  case v.kind
  of vkString: v.stringVal.len
  of vkArray: v.arr.len
  of vkObject: v.keys.len
  else: 0

# ---------------------------------------------------------------------------
# Coercions
# ---------------------------------------------------------------------------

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

# ---------------------------------------------------------------------------
# Display
# ---------------------------------------------------------------------------

proc valueToStr*(v: Value): string =
  ## Render a value as template output text.
  if v == nil:
    return ""
  result =
    case v.kind
    of vkNil:
      ""
    of vkBool:
      (if v.boolVal: "true" else: "false")
    of vkInt:
      $v.intVal
    of vkFloat:
      $v.floatVal
    of vkString:
      v.stringVal
    of vkArray:
      var parts: seq[string] = @[]
      for it in v.arr:
        parts.add(it.valueToStr)
      "[" & parts.join(", ") & "]"
    of vkObject:
      var parts: seq[string] = @[]
      for i in 0 ..< v.keys.len:
        parts.add(v.keys[i] & ": " & v.vals[i].valueToStr)
      "{" & parts.join(", ") & "}"

proc reprValue*(v: Value): string =
  ## A debug representation with types visible.
  if v == nil:
    return "<undef>"
  result =
    case v.kind
    of vkNil:
      "null"
    of vkBool, vkInt, vkFloat, vkString:
      v.valueToStr
    of vkArray:
      var parts: seq[string] = @[]
      for it in v.arr:
        parts.add(it.reprValue)
      "[" & parts.join(", ") & "]"
    of vkObject:
      var parts: seq[string] = @[]
      for i in 0 ..< v.keys.len:
        parts.add(v.keys[i] & ": " & v.vals[i].reprValue)
      "{" & parts.join(", ") & "}"
