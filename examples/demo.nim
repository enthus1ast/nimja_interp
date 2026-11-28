import nimja_interp

let scope = newScope()
scope["name"] = initValue("World")
scope["count"] = initValue(3)
scope["price"] = initValue(1.5)
scope["tags"] = initArray(@[initValue("alpha"), initValue("beta")])
scope["nums"] = initArray(@[initValue(1), initValue(2), initValue(3)])

echo "=== basic output ==="
echo tmpls("Hello, {{ name }}! You have {{ count }} messages.", scope)

echo "=== if/elif/else ==="
echo tmpls(
  "{% if count > 2 %}many{% elif count == 1 %}one{% else %}none{% endif %}", scope
)

echo "=== for over array (index, value) ==="
echo tmpls("{% for i, t in tags %}[{{i}}:{{t}}]{% endfor %}", scope)

echo "=== for over object pairs ==="
let users = initObject(
  @["alice", "bob"], @[initValue("alice@example.com"), initValue("bob@example.com")]
)
scope["users"] = users
echo tmpls("{% for k, v in users.pairs() %}{{k}}=<{{v}}>{% endfor %}", scope)

echo "=== arithmetic / precedence ==="
echo tmpls("{{ 2 + 3 * 4 }} {{ (2 + 3) * 4 }} {{ 7 / 2 }} {{ 7 % 2 }}", scope)
echo tmpls("{{ price * 2 }}", scope)

echo "=== builtins ==="
echo tmpls("{{ name.upper() }} {{ tags.join(\", \") }} {{ nums.len() }}", scope)
echo tmpls("{{ \"  pad  \".strip() }} {{ -3.abs() }}", scope)

echo "=== custom builtin ==="
scope.registerBuiltin(
  "bang",
  proc(args: seq[Value]): Value =
    initValue(args[0].valueToStr & "!"),
)
echo tmpls("{{ name.bang() }} {{ bang(\"hi\") }}", scope)

echo "=== var / set ==="
echo tmpls(
  "{% var total = count * 2 %}{{ total }}{% set total = total + 1 %}{{ total }}", scope
)

echo "=== or-default ==="
echo tmpls("{{ missing or \"anonymous\" }}", scope)

echo "=== blocks / render ==="
echo tmpls("{% block greet %}hi {{ name }}{% endblock %}[{% render greet %}]", scope)

echo "=== break / continue / stop ==="
echo tmpls(
  "{% for n in nums %}{% if n == 2 %}{% continue %}{% endif %}{{n}}{% endfor %}", scope
)
echo tmpls(
  "{% for n in nums %}{% if n == 3 %}{% break %}{% endif %}{{n}}{% endfor %}", scope
)
echo tmpls(
  "{% for n in nums %}{{n}}{% if n == 2 %}{% stop %}{% endif %}{% endfor %}!", scope
)

echo "=== nested ==="
echo tmpls(
  "{% for k, v in users.pairs() %}{{k}}:{% for c in v %}{% if c == \"a\" %}A{% endif %}{% endfor %} {% endfor %}",
  scope,
)

echo "=== sample (random) ==="
echo tmpls("{{ tags.sample() }}", scope)
