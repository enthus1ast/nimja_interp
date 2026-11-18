# Nimja Interp - Interpreted template engine
#
# A small, JSON-like subset of Nimja that is interpreted by walking a local
# AST with dynamic values (no bytecode compilation, no external dependencies).

import nimja/interp/ast
import nimja/interp/value
import nimja/interp/interp

export value, ast, interp
