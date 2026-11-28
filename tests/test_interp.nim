discard """
  joinable: false
"""

import std/[os, strutils, options, tables]
import nimja_interp

var failures = 0

proc check*(tmpl: string, want: string, scope: Scope = newScope()) =
  let got = tmpls(tmpl, scope)
  if got != want:
    inc failures
    echo "FAIL ", repr(tmpl)
    echo "  want: ", repr(want)
    echo "  got:  ", repr(got)
  else:
    echo "ok   ", repr(tmpl), " -> ", repr(got)

proc checkErr*(tmpl: string, msgPart = "") =
  var got = ""
  try:
    got = tmpls(tmpl)
  except ValueError as e:
    if msgPart.len > 0 and not e.msg.contains(msgPart):
      inc failures
      echo "FAIL ", repr(tmpl), " wrong error: ", e.msg
    else:
      echo "ok   raises ", repr(tmpl), " -> ", e.msg
    return
  inc failures
  echo "FAIL ", repr(tmpl), " expected error, got: ", repr(got)

proc mkScope(): Scope =
  let s = newScope()
  s["name"] = initValue("World")
  s["count"] = initValue(3)
  s["price"] = initValue(1.5)
  s["nums"] = initArray(@[initValue(1), initValue(2), initValue(3)])
  s["tags"] = initArray(@[initValue("alpha"), initValue("beta")])
  s["users"] = initObject(
    @["alice", "bob"], @[initValue("alice@example.com"), initValue("bob@example.com")],
  )
  s

let s = mkScope()

echo "--- text and output ---"
check "plain text", "plain text"
check "{{ name }}", "World", s
check "{{ 42 }}", "42"
check "{{ \"hi\" }}", "hi"
check "no tags in {}", "no tags in {}"
check "{# a comment #}x", "x"

echo "--- arithmetic and precedence ---"
check "{{ 2 + 3 * 4 }}", "14"
check "{{ (2 + 3) * 4 }}", "20"
check "{{ 10 - 2 - 3 }}", "5"
check "{{ 7 / 2 }}", "3"
check "{{ 7 % 2 }}", "1"
check "{{ -3 }}", "-3"
check "{{ 1 + 2.5 }}", "3.5"
check "{{ price * 2 }}", "3.0", s
check "{{ 2 * 3 == 6 }}", "true"

echo "--- comparisons and logic ---"
check "{{ count > 2 }}", "true", s
check "{{ count <= 3 }}", "true", s
check "{{ count != 4 }}", "true", s
check "{{ \"a\" < \"b\" }}", "true"
check "{{ true and false }}", "false"
check "{{ true or false }}", "true"
check "{{ not false }}", "true"
check "{{ name or \"anon\" }}", "World", s
check "{{ missing or \"anon\" }}", "anon", s
check "{{ missing and \"x\" }}", "", s
check "{{ ifmissing }}", "", s

echo "--- if / elif / else ---"
check "{% if count > 2 %}many{% endif %}", "many", s
check "{% if count > 9 %}many{% else %}few{% endif %}", "few", s
check "{% if count == 9 %}a{% elif count == 3 %}b{% else %}c{% endif %}", "b", s
check "{% if count == 9 %}a{% elif count == 8 %}b{% elif count == 3 %}c{% endif %}",
  "c", s
check "{% if false %}{% elif true %}x{% endif %}", "x"
check "{% if tags %}yes{% endif %}", "yes", s
check "{% if missing %}yes{% else %}no{% endif %}", "no", s

echo "--- for loops ---"
check "{% for x in nums %}{{x}}{% endfor %}", "123", s
check "{% for i, x in nums %}{{i}}={{x}};{% endfor %}", "0=1;1=2;2=3;", s
check "{% for i, x in tags %}[{{i}}:{{x}}]{% endfor %}", "[0:alpha][1:beta]", s
check "{% for k, v in users %}{{k}}={{v}};{% endfor %}",
  "alice=alice@example.com;bob=bob@example.com;", s
check "{% for k, v in users.pairs() %}{{k}}={{v}};{% endfor %}",
  "alice=alice@example.com;bob=bob@example.com;", s
check "{% for c in \"abc\" %}<{{c}}>{% endfor %}", "<a><b><c>"
check "{% for x in missing %}nope{% endfor %}", ""
check "{% for x in nums %}{% for y in tags %}{{x}}{{y}} {% endfor %}{% endfor %}",
  "1alpha 1beta 2alpha 2beta 3alpha 3beta ", s

echo "--- break / continue / stop ---"
check "{% for n in nums %}{% if n == 2 %}{% continue %}{% endif %}{{n}}{% endfor %}",
  "13", s
check "{% for n in nums %}{% if n == 3 %}{% break %}{% endif %}{{n}}{% endfor %}",
  "12", s
check "{% for n in nums %}{{n}}{% if n == 2 %}{% stop %}{% endif %}{% endfor %}!",
  "12", s
check "{% if true %}{% stop %}{% endif %}after", ""

echo "--- var / set ---"
check "{% var total = count * 2 %}{{ total }}", "6", s
check "{% var x = 1 %}{% set x = x + 1 %}{{ x }}", "2"
check "{% for n in nums %}{% var sq = n * n %}{{ sq }},{% endfor %}", "1,4,9,", s
check "{% var flag = count > 1 %}{{ flag }}", "true", s

echo "--- builtins and methods ---"
check "{{ name.upper() }}", "WORLD", s
check "{{ name.lower() }}", "world", s
check "{{ \"  pad  \".strip() }}", "pad"
check "{{ \"bob\".capitalize() }}", "Bob"
check "{{ name.len() }}", "5", s
check "{{ nums.len() }}", "3", s
check "{{ users.count() }}", "2", s
check "{{ tags.join(\"-\") }}", "alpha-beta", s
check "{{ nums.join(\", \") }}", "1, 2, 3", s
check "{{ -3.abs() }}", "-3" # unary minus binds looser than a method call
check "{{ \"12\".int() + 1 }}", "13"
check "{{ (3 - 4).abs() }}", "1"
check "{{ \"a\\tb\" }}", "a\tb"
check "{{ int(\"42\") }}", "42"
check "{{ float(\"1.5\") }}", "1.5"
check "{{ str(42) }}", "42"
check "{% for v in users.values() %}{{v}};{% endfor %}",
  "alice@example.com;bob@example.com;", s
check "{% for k in users.keys() %}{{k}};{% endfor %}", "alice;bob;", s
check "{% for v in users.items() %}{{v}};{% endfor %}",
  "alice@example.com;bob@example.com;", s
check "{% for k, v in users.pairs() %}{% if k == \"bob\" %}{{v}}{% endif %}{% endfor %}",
  "bob@example.com", s

echo "--- indexing and field access ---"
check "{{ nums[0] }}{{ nums[2] }}", "13", s
check "{{ nums[9] }}", "", s
check "{{ users[\"alice\"] }}", "alice@example.com", s
check "{{ tags[0].len() }}", "5", s
check "{{ users.alice }}", "alice@example.com", s
check "{{ users.missing }}", "", s

echo "--- blocks ---"
check "{% block greet %}hi {{ name }}{% endblock %}[{% render greet %}]",
  "hi World[hi World]", s
check "{% render late %}{% block late %}L{% endblock %}", "LL", s
check "{% block a %}A{% endblock %}{% block b %}B{% endblock %}{% render b %}", "ABB", s

echo "--- whitespace control ---"
check "line1\nline2", "line1\nline2"
check "a\n  {%- if true %}\n  x\n  {%- endif %}", "a\n  x"
check "a {% if true %} b {% endif %} ", "a  b  " # no trimming without `-` markers
check "{%- if true -%}\n  x\n{%- endif %}", "x"
check "{% for n in nums -%}\n{{ n }}\n{% endfor %}", "1\n2\n3\n", s
check "{{\n  name\n}}", "World", s

echo "--- errors ---"
checkErr "{% if x %}no end", "endif"
checkErr "{% for x in y %}no end", "endfor"
checkErr "{% block b %}no end", "endblock"
checkErr "{% endif %}", "unbalanced"
checkErr "{{ 1 + }}", ""
checkErr "{{ (1 }}", ""

echo "--- files ---"
let dir = getTempDir() / "nimja_interp_test"
createDir(dir)
let path = dir / "page.nimja"
writeFile(path, "file:{{ name }}\n")
check tmplf(path, s), "file:World\n"
let nested = dir / "loop.nimja"
writeFile(nested, "{% for x in nums %}[{{x}}]{% endfor %}")
check tmplf(nested, s), "[1][2][3]"

echo "--- extends / include / import ---"
let t = dir / "fixtures"
createDir(t / "partials")
writeFile(
  t / "master.nimja",
  "<html><title>{% block title %}default{% endblock %}</title>" &
    "<body>{% block body %}no body{% endblock %}</body></html>",
)
writeFile(
  t / "child.nimja",
  "{% extends \"master.nimja\" %}\n{% block title %}Child{% endblock %}ignored\n",
)
check tmplf(t / "child.nimja", s),
  "<html><title>Child</title><body>no body</body></html>"
check tmplf(t / "child.nimja", s, "", "title"), "Child"
check tmplf(t / "child.nimja", s, "", "body"), "no body"
check tmplf(t / "master.nimja", s, "", "title"), "default"

writeFile(t / "partial.nimja", "<P>{{ name }}</P>")
writeFile(t / "page.nimja", "before{% include \"partial.nimja\" %}after")
check tmplf(t / "page.nimja", s), "before<P>World</P>after"
writeFile(t / "partials/_item.nimja", "({{ name }})")
writeFile(t / "nested.nimja", "{% include \"partials/_item.nimja\" %}")
check tmplf(t / "nested.nimja", s), "(World)"

# Includes inside a block, a loop or an `if` are just as common as top level
# ones - they all have to render.
writeFile(
  t / "inblock.nimja",
  "{% extends \"master.nimja\" %}{% block body %}[{% include \"partial.nimja\" %}]" &
    "{% endblock %}",
)
check tmplf(t / "inblock.nimja", s),
  "<html><title>default</title><body>[<P>World</P>]</body></html>"
let loopScope = newScope()
loopScope["name"] = initValue("x")
loopScope["nums"] = initArray(@[initValue(1), initValue(2)])
check tmpls(
  "{% for n in nums %}{% include \"partials/_item.nimja\" %}{% endfor %}",
  loopScope, t
), "(x)(x)"
check tmpls(
  "{% if name %}{% include \"partials/_item.nimja\" %}{% else %}nope{% endif %}",
  loopScope, t
), "(x)"
writeFile(t / "partials/_deep.nimja", "<<{% include \"_item.nimja\" %}>>")
writeFile(t / "deep.nimja", "{% include \"partials/_deep.nimja\" %}")
check tmplf(t / "deep.nimja", s), "<<(World)>>"

writeFile(t / "defs.nimja", "{% block greeting %}hello {{ name }}{% endblock %}")
writeFile(
  t / "useimport.nimja", "{% importnimja \"defs.nimja\" %}[{% render greeting %}]"
)
check tmplf(t / "useimport.nimja", s), "[hello World]"

writeFile(
  t / "gp.nimja", "{% block a %}GP{% endblock %}|{% block b %}GPB{% endblock %}"
)
writeFile(t / "mid.nimja", "{% extends \"gp.nimja\" %}{% block a %}MID{% endblock %}")
writeFile(
  t / "leaf.nimja", "{% extends \"mid.nimja\" %}{% block b %}LEAF{% endblock %}"
)
check tmplf(t / "leaf.nimja", s), "MID|LEAF"
check tmplf(t / "mid.nimja", s), "MID|GPB"

writeFile(t / "defs2.nimja", "{% block bye %}bye{% endblock %}")
writeFile(
  t / "useimport2.nimja",
  "{% importnimja \"defs.nimja\", \"defs2.nimja\" %}[{% render greeting %}{% render bye %}]",
)
check tmplf(t / "useimport2.nimja", s), "[hello Worldbye]"

writeFile(t / "cycleA.nimja", "{% extends \"cycleB.nimja\" %}")
writeFile(t / "cycleB.nimja", "{% extends \"cycleA.nimja\" %}")
try:
  discard tmplf(t / "cycleA.nimja", s)
  inc failures
  echo "FAIL extends cycle was not detected"
except ValueError:
  echo "ok   extends cycle detected"
except IOError:
  inc failures
  echo "FAIL extends cycle: could not read fixture"
removeDir(dir)

echo "--- string builtins ---"
let eb = newScope()
eb["s"] = initValue("Tom & Jerry <3 \"quotes\" & 'single'")
eb["xs"] = initArray(@[initValue(1), initValue(2), initValue(3)])
check "{{ s.escape }}", "Tom &amp;amp; Jerry &amp;lt;3 &amp;quot;quotes&amp;quot; &amp;amp; &amp;#39;single&amp;#39;", eb
check "{{ \"a<b\".escape }}", "a&amp;lt;b", eb
check "{{ s.contains(\"Jerry\") }}", "true", eb
check "{{ s.startsWith(\"Tom\") }}", "true", eb
check "{{ s.endsWith(\"single'\") }}", "true", eb
check "{{ s.replace(\"&\", \"and\") }}", "Tom and Jerry &lt;3 &quot;quotes&quot; and &#39;single&#39;", eb
check "{{ xs.reverse.join(\",\") }}", "3,2,1", eb
check "{{ \"ab\".reverse }}", "ba", eb
check "{{ \"-\".repeat(3) }}", "---", eb
check "{{ \"  x \".trim }}", "x", eb
check "{{ xs.reverse.len }}", "3", eb
check "{{ xs.size }}", "3", eb
check "{{ s.size }}", "34", eb
check "{{ xs.size > 0 }}", "true", eb

echo "--- scope ---"
let outer = newScope()
outer["a"] = initValue(1)
let inner = newScope(some(outer))
inner["b"] = initValue(2)
check "{{ a }}{{ b }}", "12", inner
check "{% set a = 9 %}{{ a }}", "9", inner
check "{{ a }}", "1", outer

# --- default escaping ------------------------------------------------------

let escScope = newScope()
escScope["payload"] = initValue("</pre><script>alert(1)</script>")
escScope["markup"] = initMarkup("<strong>ok</strong>")

check "{{ payload }}", "&lt;/pre&gt;&lt;script&gt;alert(1)&lt;/script&gt;", escScope
check "{{ markup }}", "<strong>ok</strong>", escScope
check "{{ payload.len }}", "31", escScope
check "{% if payload %}x{% endif %}", "x", escScope
check "{{ markup.len }}", "19", escScope

# --- builtin registry ------------------------------------------------------

echo "--- builtin registry ---"
for name in builtinNames:
  if not builtinTable.hasKey(name):
    inc failures
    echo "FAIL missing builtin implementation: ", name
if builtinTable.len != builtinNames.len:
  inc failures
  echo "FAIL builtinTable and builtinNames disagree: ", builtinTable.len, " vs ",
    builtinNames.len

# --- custom builtins -------------------------------------------------------

echo "--- custom builtins ---"
let cb = newScope()
cb["name"] = initValue("world")
cb.registerBuiltin(
  "shout",
  proc(args: seq[Value]): Value =
    initValue(args[0].valueToStr.toUpperAscii & "!"),
)
check "{{ shout(name) }}", "WORLD!", cb
check "{{ name.shout() }}", "WORLD!", cb
check "{{ name.shout }}", "", cb # bare attribute access stays field access

let cbChild = newScope(some(cb))
check "{{ shout(\"hi\") }}", "HI!", cbChild # inherited through parent chain

cb.registerBuiltin("len", proc(args: seq[Value]): Value = initValue(99))
check "{{ len(name) }}", "99", cb # custom builtins shadow natives

cb.registerBuiltin("answer", proc(args: seq[Value]): Value = initValue(40))
check "{{ answer() + 2 }}", "42", cb
check "{{ answer() * 2 + 2 }}", "82", cb

if failures > 0:
  echo failures, " FAILURES"
  quit 1
echo "all tests passed"
