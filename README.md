# nimja_interp

An **interpreted** flavour of [Nimja](https://github.com/enthus1ast/nimja): instead
of generating Nim code at compile time, it parses a template into a small AST and
walks it at runtime. That means template edits (in a REPL, a script, a doc tool,
an AI loop) need no recompilation — the price is that expressions are dynamically
typed rather than checked by the Nim compiler.

No third-party dependencies; only the Nim standard library.

## Quick start

```nim
import nimja_interp

let scope = newScope()
scope["name"] = initValue("World")
scope["count"] = initValue(3)

echo tmpls("Hello, {{ name }}! {{ count }} new messages.", scope)
# -> Hello, World! 3 new messages.
```

Files, master templates and fragments:

```nim
let t = compileTemplateFile("templates/index.nimja")  # baseDir = its directory
echo render(t, scope)                                 # full page
echo render(t, scope, blockToRender = "content")       # htmx fragment
```

## Values

Templates read values out of a `Scope` (a name -> `Value` map with a parent
chain). `Value` is a small dynamic model:

| constructor | kind |
| --- | --- |
| `initValue(true)` | bool |
| `initValue(3)` / `initValue(3'i64)` | int |
| `initValue(1.5)` | float |
| `initValue("hi")` | string |
| `initArray(@[...])` | array |
| `initObject(@["a", "b"], @[...])` | object (ordered) |

A `nil` `Value` means "undefined", which renders as `` and is falsy — so
`{{ missing or "anon" }}` works.

## Output is escaped by default

`{{ expr }}` HTML-escapes the rendered string, so template output cannot be
broken by data: a value holding `</pre><script>` arrives as text, not markup.
Comparisons, builtins and `{% if %}` still see the raw value.

When you *do* want to emit markup you built yourself, wrap it in `initMarkup`:

```nim
scope["row"] = initMarkup("<b>already HTML</b>")
```

and from a template, `{{ row }}` is emitted verbatim. Prefer a plain
`initValue` unless the string is markup the program produced.

Scopes nest: `newScope(some(parent))` inherits reads and keeps its own writes
local.

## Supported template syntax

```
{{ expr }}                      output
{# comment #}                   ignored
{% if x %}{% elif y %}{% else %}{% endif %}
{% for item in xs %}{% endfor %}          {% for i, item in xs %}
{% var x = 1 %}  {% set x = x + 1 %}
{% block name %}...{% endblock %}   {% render name %}
{% extends "master.nimja" %}
{% include "partials/_nav.nimja" %}
{% importnimja "partials/_defs.nimja", "other.nimja" %}
{% break %} {% continue %} {% stop %}
{%- whitespace control -%}
```

Expressions support `+ - * / %`, comparisons, `and`/`or`/`not`, unary `-`,
literals (`int`, `float`, `"string"` with `\n \t \\` escapes, `true`, `false`,
`nil`/`null`), field access (`a.b`), indexing (`a[0]`, `a["key"]`), and calls
as methods or functions. `and`/`or` yield an operand (Python style), so
`name or "anonymous"` behaves as you would hope.

Builtins (usable as `x.f()`, `x.f` or `f(x)`): `len`/`count`, `pairs`, `items`,
`keys`, `values`, `sample`, `upper`, `lower`, `strip`/`trim`, `capitalize`,
`escape` (HTML/XML), `startsWith`, `endsWith`, `contains`, `replace`, `reverse`,
`repeat`, `join`, `abs`, `int`, `float`, `str`.

`{% for %}` iterates arrays (index, value), objects (key, value), `pairs()`
output (key, value) and strings (index, char).

### Custom builtins

Host code can register its own builtins on a `Scope`:

```nim
let scope = newScope()
scope["name"] = initValue("world")
scope.registerBuiltin("shout", proc (args: seq[Value]): Value =
  initValue(args[0].valueToStr.toUpperAscii & "!"))

echo tmpls("{{ shout(name) }} / {{ name.shout() }}", scope)
# -> WORLD! / WORLD!
```

Native builtins live in `src/nimja/interp/builtins.nim`; each is a
`BuiltinProc` taking `seq[Value]`, and method calls receive the receiver as
`args[0]`. Custom builtins shadow native ones of the same name and are
inherited by child scopes. Call custom builtins with parentheses from a
template: bare `{{ name.shout }}` is still field access, because the parser
cannot know which custom names exist.

## Not supported (yet)

`{% raw %}`, macros, `withcontext`/`withscope` modifiers, `self`, filter
pipelines (Nimja has none either), and Nim expressions that need Nim types —
the interpreter only knows the dynamic `Value` model above.

## Layout

```
src/nimja_interp.nim        public module
src/nimja/interp/value.nim    dynamic Value model
src/nimja/interp/builtins.nim builtin implementations + dispatch table
src/nimja/interp/ast.nim      lexer + expression/statement parser
src/nimja/interp/interp.nim   evaluator, renderer, template loading
examples/demo.nim             one-liners for every feature
examples/files.nim            extends / include / blockToRender
examples/dbg.nim              dump a template's AST
tests/test_interp.nim         100+ assertions
```

## Tasks

```bash
nimble tests   # compile and run the test suite (106 assertions)
nimble demo     # run examples/demo.nim
nimble files   # run examples/files.nim (extends / include / fragments)
nimble docs    # NimDoc into docs/
nimble fmt     # nedfmt
```

Everything builds into `bin/`, which is gitignored.
