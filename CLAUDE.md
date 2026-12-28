# Notes for Claude

## Find your way in the code: the knowledge graph

Before searching the code, open `docs/knowledge-graph/INDEX.md`. It maps the whole codebase:
features to files, every remote (folder, who makes it, who uses it), save fields and which
services touch them, the server start order, and the most-used modules.

- `docs/knowledge-graph/modules.md`: one card per module (what it does, public functions,
  what it requires, who requires it). Search it for a module name: `grep -A8 '^### server/Services/CatchService' docs/knowledge-graph/modules.md`.
- `docs/knowledge-graph/graph.json`: the same data for scripts, e.g.
  - who requires a module: `jq -r '.edges[] | select(.to=="shared/Util/Value") | .from' docs/knowledge-graph/graph.json`
  - files of a feature: `jq '.features.Catch' docs/knowledge-graph/graph.json`
  - who touches a save field: `jq '.save_fields[] | select(.field=="storage")' docs/knowledge-graph/graph.json`

The graph is generated, never edited by hand. After adding, removing or renaming modules,
remotes or save fields, run `python3 tools/knowledge-graph/build.py` and commit the result
with your change.

## Checks

```
luau tests/run.luau
selene src
stylua --check src
```

New remotes must also go in `KnownRemotes` in `src/server/Tests/ServerChecks.luau` (the cheat
tests fire every remote with bad data).
