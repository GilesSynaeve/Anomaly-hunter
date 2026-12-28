#!/usr/bin/env python3
"""Builds the codebase knowledge graph in docs/knowledge-graph/.

Run from the repo root:  python3 tools/knowledge-graph/build.py

It reads every .luau file under src/ and tests/ and writes:
  graph.json   nodes (one per module) + edges (requires, remotes, save fields)
  INDEX.md     the map: layers, features, remotes, save fields, start order
  modules.md   one short card per module (what it does, API, who uses it)

Nothing here runs Luau; it only reads the source text. Re-run it after big changes so the
graph stays true (a CI-free check: `git diff --stat docs/knowledge-graph` after running).
"""
from __future__ import annotations

import json
import os
import re
import sys
from collections import defaultdict

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "docs", "knowledge-graph")

# Rojo mapping (default.project.json): instance path -> folder on disk
MOUNTS = {
    "ReplicatedStorage/Shared": "src/shared",
    "ServerScriptService/Server": "src/server",
    "StarterPlayer/StarterPlayerScripts/Client": "src/client",
    "ReplicatedFirst/LoadingScreen": "src/first/LoadingScreen.client.luau",
}
SERVICE_ROOTS = {
    "ReplicatedStorage": "ReplicatedStorage",
    "ServerScriptService": "ServerScriptService",
    "StarterPlayer": "StarterPlayer",
    "ReplicatedFirst": "ReplicatedFirst",
}


# ---------------------------------------------------------------- files and ids
def list_files() -> list[str]:
    out = []
    for base in ("src", "tests"):
        for dirpath, _, files in os.walk(os.path.join(ROOT, base)):
            for f in files:
                if f.endswith(".luau") or f.endswith(".lua"):
                    out.append(os.path.relpath(os.path.join(dirpath, f), ROOT).replace(os.sep, "/"))
    return sorted(out)


def strip_ext(name: str) -> str:
    for ext in (".server.luau", ".client.luau", ".luau", ".lua"):
        if name.endswith(ext):
            return name[: -len(ext)]
    return name


def instance_path(rel: str) -> str | None:
    """Roblox instance path of a file ("ServerScriptService/Server/Services/CatchService")."""
    for inst, disk in MOUNTS.items():
        if rel == disk:
            return inst
        if rel.startswith(disk + "/"):
            rest = rel[len(disk) + 1 :]
            parts = rest.split("/")
            parts[-1] = strip_ext(parts[-1])
            if parts[-1] == "init":  # init.server.luau becomes its folder
                parts = parts[:-1]
            return "/".join([inst] + parts) if parts else inst
    return None


def node_id(rel: str) -> str:
    """Short id: server/Services/CatchService, shared/Config/Monsters, client/init."""
    p = rel
    for pre in ("src/",):
        if p.startswith(pre):
            p = p[len(pre) :]
    parts = p.split("/")
    parts[-1] = strip_ext(parts[-1])
    return "/".join(parts)


def kind_of(nid: str) -> str:
    if nid.startswith("server/Services/"):
        return "service"
    if nid.startswith("client/Controllers/"):
        return "controller"
    if nid.startswith("shared/Config/"):
        return "config"
    if nid.startswith("shared/Util/"):
        return "util"
    if nid.endswith("/init") or nid.startswith("first/"):
        return "entry"
    if "/Tests/" in nid or nid.startswith("tests/"):
        return "test"
    if "/Vendor/" in nid:
        return "vendor"
    if nid.startswith("server/"):
        return "server-module"
    if nid.startswith("client/"):
        return "client-module"
    return "other"


# ---------------------------------------------------------------- parsing
COMMENT_LINE = re.compile(r"^\s*--(?!\[)(.*)$")


def header(text: str) -> str:
    """The comment block at the top of the file (after --!strict), joined into one paragraph."""
    lines = []
    started = False
    for line in text.splitlines():
        if line.startswith("--!"):
            continue
        m = COMMENT_LINE.match(line)
        if m:
            started = True
            lines.append(re.sub(r"\s{3,}", ": ", m.group(1).strip()))  # aligned two-column comments
        elif started or line.strip():
            break
    para = " ".join(l for l in lines if l)
    return re.sub(r"\s+", " ", para).strip()


def summary(text: str, limit: int = 260) -> str:
    h = header(text)
    if len(h) <= limit:
        return h
    cut = h[:limit]
    dot = cut.rfind(". ")
    return (cut[: dot + 1] if dot > 80 else cut.rstrip() + "...")


LOCAL_ASSIGN = re.compile(r"^\s*local\s+(\w+)(?:\s*:\s*[^=]+)?\s*=\s*(.+?)\s*$", re.M)
REQUIRE = re.compile(r"require\(")


def balanced(text: str, start: int) -> str:
    """Text inside the parentheses that open at text[start-1]."""
    depth = 1
    i = start
    while i < len(text) and depth:
        c = text[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        i += 1
    return text[start : i - 1]


STEP = re.compile(r'\.(\w+)|:WaitForChild\(\s*"([^"]+)"[^)]*\)|:FindFirstChild\(\s*"([^"]+)"[^)]*\)|\[\s*"([^"]+)"\s*\]')
GETSERVICE = re.compile(r'^game:GetService\(\s*"(\w+)"\s*\)|^game\.(\w+)')


def resolve_expr(expr: str, locals_: dict[str, str], script_path: str, depth: int = 0) -> str | None:
    """Turns an instance expression into an instance path, or None."""
    expr = expr.strip()
    if depth > 6:
        return None
    m = GETSERVICE.match(expr)
    if m:
        base = m.group(1) or m.group(2)
        rest = expr[m.end() :]
        cur = SERVICE_ROOTS.get(base, base)
    else:
        m = re.match(r"^(\w+)", expr)
        if not m:
            return None
        name = m.group(1)
        rest = expr[m.end() :]
        if name == "script":
            cur = script_path
        elif name in SERVICE_ROOTS and name not in locals_:
            cur = SERVICE_ROOTS[name]
        elif name in locals_:
            cur = resolve_expr(locals_[name], locals_, script_path, depth + 1)
            if cur is None:
                return None
        else:
            return None
    pos = 0
    while pos < len(rest):
        m = STEP.match(rest, pos)
        if not m:
            break
        step = m.group(1) or m.group(2) or m.group(3) or m.group(4)
        if step == "Parent":
            cur = cur.rsplit("/", 1)[0]
        elif step in ("LocalPlayer",):
            return None
        else:
            cur = cur + "/" + step
        pos = m.end()
    return cur


def resolve_string(arg: str, rel: str) -> str | None:
    """Luau string require: relative to the file's folder."""
    target = arg.strip().strip('"').strip("'")
    base = os.path.dirname(rel)
    path = os.path.normpath(os.path.join(base, target)).replace(os.sep, "/")
    for ext in (".luau", ".lua", "/init.luau"):
        if os.path.exists(os.path.join(ROOT, path + ext)):
            return path + ext
    return None


def module_names(nid: str) -> list[str]:
    last = nid.split("/")[-1]
    return [last, last.replace("Service", "").replace("Controller", "")]


def public_api(text: str, nid: str) -> list[str]:
    # The module table is usually `local X = {}` returned at the end as `return X`.
    m = re.search(r"^return\s+(\w+)\s*$", text, re.M)
    names = {m.group(1)} if m else set(module_names(nid))
    api = []
    for fm in re.finditer(r"^function\s+(\w+)[.:](\w+)\s*\(([^)]*)\)", text, re.M):
        if fm.group(1) in names:
            params = re.sub(r"\s*:\s*[^,]+", "", fm.group(3))  # drop type annotations
            api.append(f"{fm.group(2)}({params})")
    seen, out = set(), []
    for a in api:
        if a not in seen:
            seen.add(a)
            out.append(a)
    return out


def save_fields(text: str) -> list[str]:
    """Top-level keys of DataService.Template."""
    m = re.search(r"DataService\.Template\s*=\s*\{", text)
    if not m:
        return []
    depth, i = 1, m.end()
    while i < len(text) and depth:
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        i += 1
    body = text[m.end() : i - 1]
    fields = []
    depth = 0
    for line in body.splitlines():
        if depth == 0:
            fm = re.match(r"\s*(\w+)\s*=", line)
            if fm:
                comment = line.split("--", 1)[1].strip() if "--" in line else ""
                fields.append((fm.group(1), comment))
        depth += line.count("{") - line.count("}")
    return fields


# ---------------------------------------------------------------- build
def build():
    files = list_files()
    by_inst: dict[str, str] = {}
    nodes = {}
    texts = {}
    for rel in files:
        with open(os.path.join(ROOT, rel), encoding="utf-8") as fh:
            text = fh.read()
        texts[rel] = text
        nid = node_id(rel)
        inst = instance_path(rel)
        if inst:
            by_inst[inst] = rel
        nodes[rel] = {
            "id": nid,
            "file": rel,
            "kind": kind_of(nid),
            "lines": text.count("\n") + 1,
            "summary": summary(text),
            "api": public_api(text, nid),
            "instance": inst,
        }

    edges = []
    unresolved = []
    for rel, text in texts.items():
        locals_ = {m.group(1): m.group(2) for m in LOCAL_ASSIGN.finditer(text)}
        inst = nodes[rel]["instance"] or ""
        targets = set()
        for m in REQUIRE.finditer(text):
            arg = balanced(text, m.end())
            if arg.startswith('"') or arg.startswith("'"):
                t = resolve_string(arg, rel)
            else:
                p = resolve_expr(arg, locals_, inst)
                t = by_inst.get(p) if p else None
            if t and t != rel:
                targets.add(t)
            elif not t:
                unresolved.append((rel, arg))
        for t in sorted(targets):
            edges.append({"from": nodes[rel]["id"], "to": nodes[t]["id"], "type": "requires"})

    # Remotes: the list in ServerChecks.KnownRemotes is the source of truth.
    sc = texts.get("src/server/Tests/ServerChecks.luau", "")
    km = re.search(r"KnownRemotes\s*=\s*\{", sc)
    remotes = re.findall(r'"([\w]+)\.([\w]+)"', balanced(sc, km.end())) if km else []
    folders = defaultdict(list)
    for folder, name in remotes:
        folders[folder].append(name)
    remote_info = {}
    for folder, names in folders.items():
        makers, users = [], []
        for rel, text in texts.items():
            if "/Tests/" in rel:
                continue
            nid = nodes[rel]["id"]
            if re.search(r'\.Name\s*=\s*"%s"' % folder, text) or re.search(r'remoteFolder\(\s*"%s"' % folder, text):
                makers.append(nid)
            elif f'"{folder}"' in text:
                users.append(nid)
        if folder == "Remotes":  # shared generic folder: match by remote name instead
            makers, users = [], []
            for rel, text in texts.items():
                if "/Tests/" in rel:
                    continue
                nid = nodes[rel]["id"]
                hits = [n for n in names if f'"{n}"' in text]
                if not hits:
                    continue
                (makers if nid.startswith("server/") else users).append(nid)
        remote_info[folder] = {"remotes": names, "made_by": sorted(set(makers)), "used_by": sorted(set(users))}
        for mk in set(makers):
            for us in set(users):
                if mk != us and us.startswith(("client/", "first/")):
                    edges.append({"from": us, "to": mk, "type": "remote", "via": folder})

    data_rel = "src/server/Services/DataService.luau"
    fields = save_fields(texts.get(data_rel, ""))
    field_users = {}
    for f, _ in fields:
        pat = re.compile(r"\b(?:\w*[Dd]ata\w*|d|save|from|to)\.%s\b" % f)
        field_users[f] = sorted(nodes[r]["id"] for r, t in texts.items() if pat.search(t) and r.startswith("src/server"))

    # server start order
    init = texts.get("src/server/init.server.luau", "")
    order = re.findall(r'\{\s*name\s*=\s*"(\w+)"', init)

    return nodes, edges, unresolved, remote_info, fields, field_users, order


def feature_of(nid: str, features: set[str]) -> str | None:
    last = nid.split("/")[-1]
    base = re.sub(r"(Service|Controller|Remotes)$", "", last)
    return base if base in features else None


ALIASES = {  # module stem -> feature, where names differ
    "Catching": "Catch", "Struggles": "Catch", "Spawning": "Spawn", "Haunting": "Haunt",
    "Heists": "Heist", "Steal": "Heist", "Missions": "Mission", "Trading": "Trade",
    "Cakes": "Cake", "Potions": "Potion", "Badges": "Badges", "Codes": "Codes",
    "Wings": "Mansion", "Layout": "Plot", "MansionList": "Mansion", "Shop": "Workshop",
    "Tools": "Workshop", "ToolLooks": "Workshop", "ToolModel": "Workshop", "Restock": "Workshop",
    "AdminRestock": "Dev", "Admins": "Dev", "Admin": "Dev", "Events": "Watcher", "Sky": "Watcher",
    "EventIcon": "Watcher", "VariantMachine": "Merger", "Variant": "Merger", "Merge": "Merger",
    "Attacks": "MonsterAi", "Attack": "MonsterAi", "CakeModel": "Cake", "Recipe": "Bakery",
    "Stands": "Dialogue", "Counter": "Dialogue", "Store": "Robux", "Leaderboard": "Leaderboard",
    "Spin": "Spin", "Playtime": "Playtime", "Rookie": "Rookie", "Tips": "Tip", "Codex": "Codex",
    "CodexRewards": "Codex", "Feedback": "Feedback", "Community": "Community", "Rebirth": "Rebirth",
    "RareCatch": "RareCatch", "GoldenGhost": "GoldenGhost", "Growth": "Growth", "Slap": "Slap",
    "Travel": "Travel", "Hunt": "Hunt", "Tutorial": "Tutorial", "Settings": "Settings",
    "Inventory": "Inventory", "HotbarLayout": "Hotbar", "Storage": "Inventory", "Movement": "Movement",
    "Care": "Care", "Away": "Care", "AwayBook": "Care", "Roam": "Roam", "Collector": "Collector",
    "PriceLevels": "Collector", "Value": "Collector", "Robux": "Robux", "Perks": "Robux",
    "Weight": "Growth", "Sizes": "Growth", "MutationLog": "Cake", "Analytics": "Analytics",
    "Rarities": "Spawn", "Monsters": "Spawn", "Names": "Spawn", "Zones": "Hunt", "Gate": "Hunt",
    "Effects": "Cake", "EffectLooks": "Cake", "Variants": "Merger",
    "AreaLight": "AreaLight", "Sounds": "Sound", "SoundSheets": "Sound", "MonsterVoice": "Sound",
}


def write(nodes, edges, unresolved, remote_info, fields, field_users, order):
    os.makedirs(OUT, exist_ok=True)
    by_id = {n["id"]: n for n in nodes.values()}
    req_out = defaultdict(list)
    req_in = defaultdict(list)
    for e in edges:
        if e["type"] == "requires":
            req_out[e["from"]].append(e["to"])
            req_in[e["to"]].append(e["from"])
    rem_out = defaultdict(set)
    for e in edges:
        if e["type"] == "remote":
            rem_out[e["from"]].add(f'{e["to"]} ({e["via"]})')

    # features: every service stem, plus aliases
    services = {n["id"].split("/")[-1].replace("Service", "") for n in nodes.values() if n["kind"] == "service"}
    services |= set(ALIASES.values())
    feat = defaultdict(list)
    for n in nodes.values():
        last = n["id"].split("/")[-1]
        stem = re.sub(r"(Service|Controller)$", "", last)
        f = ALIASES.get(stem) or (stem if stem in services else None)
        if f and n["kind"] not in ("test", "vendor", "entry"):
            feat[f].append(n["id"])
            n["feature"] = f
    for folder, info in remote_info.items():
        f = folder.replace("Remotes", "")
        f = ALIASES.get(f, f)
        if f in feat:
            info["feature"] = f

    graph = {
        "about": "Hunt a Monster (anomaly-hunter) codebase graph. Built by tools/knowledge-graph/build.py; do not edit by hand.",
        "nodes": sorted(nodes.values(), key=lambda n: n["id"]),
        "edges": edges,
        "remotes": remote_info,
        "save_fields": [{"field": f, "note": c, "touched_by": field_users.get(f, [])} for f, c in fields],
        "server_start_order": order,
        "features": {k: sorted(v) for k, v in sorted(feat.items())},
    }
    with open(os.path.join(OUT, "graph.json"), "w", encoding="utf-8") as fh:
        json.dump(graph, fh, indent=1, ensure_ascii=False)
        fh.write("\n")

    # ---------------- INDEX.md
    kinds = defaultdict(list)
    for n in nodes.values():
        kinds[n["kind"]].append(n)
    total_lines = sum(n["lines"] for n in nodes.values())
    L = []
    L.append("# Codebase knowledge graph: Hunt a Monster\n")
    L.append("_Generated by `python3 tools/knowledge-graph/build.py`. Do not edit by hand; re-run it after big changes._\n")
    L.append("Start here to find your way in the code. `graph.json` holds the same data for scripts and search "
             "(nodes, require/remote edges, save fields, features). `modules.md` has one card per module.\n")
    L.append(f"**{len(nodes)} modules, {total_lines:,} lines.**\n")
    L.append("## How the code is laid out\n")
    L.append("| Layer | Folder | Ends up in | Count | Role |\n| --- | --- | --- | --- | --- |")
    rows = [
        ("Services", "src/server/Services", "ServerScriptService.Server.Services", "service", "Server game logic. Each has `start()`; owns its remotes and checks every client request."),
        ("Server modules", "src/server", "ServerScriptService.Server", "server-module", "Server helpers with no start(): models, Notify, Counter (stands), TextFilter, Perks..."),
        ("Controllers", "src/client/Controllers", "StarterPlayerScripts.Client.Controllers", "controller", "Client UI + input, one per feature. Started by client/init."),
        ("Client modules", "src/client", "StarterPlayerScripts.Client", "client-module", "Client UI kit: Ui (style), Scale, Icons, ShopCards, Robux, Locks..."),
        ("Config", "src/shared/Config", "ReplicatedStorage.Shared.Config", "config", "Pure data tables: every tunable number lives here."),
        ("Util", "src/shared/Util", "ReplicatedStorage.Shared.Util", "util", "Pure rules/math shared by server, client and the plain-Luau tests (string requires)."),
        ("Entry points", "src/*/init, src/first", "", "entry", "Server/client boot + loading screen."),
        ("Tests", "tests, src/*/Tests", "", "test", "`luau tests/run.luau` (plain Luau) + Studio cheat/save checks."),
    ]
    for name, folder, inst, k, role in rows:
        L.append(f"| {name} | `{folder}` | {inst} | {len(kinds[k])} | {role} |")
    L.append("")
    L.append("Rules that hold everywhere (from the code): the server decides everything, the client only asks; "
             "every remote must be listed in `server/Tests/ServerChecks.luau` `KnownRemotes` (the cheat tests fire them all); "
             "shared modules use string requires so `luau tests/run.luau` can load them; all custom UI goes in the Scale canvas "
             "and uses `Ui.Style`/`Ui.corner`/`Ui.paint` (flat style); player-visible names come from `Config/Names`.\n")

    L.append("## Server start order\n")
    L.append("Each service may only use services started before it (`src/server/init.server.luau`):\n")
    L.append(" → ".join(order) + "\n")

    L.append("## Features: where each one lives\n")
    L.append("Find a feature, then open its files. Service = server rules, Controller = UI, Util = shared math, Config = numbers.\n")
    L.append("| Feature | Files |\n| --- | --- |")
    for f in sorted(feat):
        ids = sorted(feat[f], key=lambda i: ("server" not in i, "client" not in i, i))
        L.append(f"| **{f}** | " + ", ".join(f"`{i}`" for i in ids) + " |")
    L.append("")

    L.append("## Remotes (client ↔ server)\n")
    L.append("Folder in ReplicatedStorage, the remotes in it, the server file that makes it and the client files that use it.\n")
    L.append("| Folder | Remotes | Made by | Used by |\n| --- | --- | --- | --- |")
    for folder in sorted(remote_info):
        i = remote_info[folder]
        L.append(f"| `{folder}` | {', '.join(i['remotes'])} | {', '.join(f'`{x}`' for x in i['made_by']) or '?'} | "
                 f"{', '.join(f'`{x}`' for x in i['used_by']) or '-'} |")
    L.append("")

    L.append("## Save data (`DataService.Template`)\n")
    L.append("Top-level fields of a player's save and the server files that read or write them "
             "(matched on `data.<field>`; a file that renames the table is missed).\n")
    L.append("| Field | Note | Touched by |\n| --- | --- | --- |")
    for f, c in fields:
        users = field_users.get(f, [])
        short = [u.split("/")[-1] for u in users]
        L.append(f"| `{f}` | {c.replace('|', '/')} | {', '.join(short) or '-'} |")
    L.append("")

    L.append("## Hubs: most-used modules\n")
    L.append("Changing these touches the most code.\n")
    L.append("| Module | Used by (count) |\n| --- | --- |")
    for nid, users in sorted(req_in.items(), key=lambda kv: -len(kv[1]))[:20]:
        L.append(f"| `{nid}` | {len(users)} |")
    L.append("")

    L.append("## Server service dependencies\n")
    L.append("Which services require which (services only; Config/Util left out).\n")
    L.append("```mermaid\nflowchart LR")
    svc_ids = {n["id"] for n in nodes.values() if n["kind"] == "service"}
    for e in edges:
        if e["type"] == "requires" and e["from"] in svc_ids and e["to"] in svc_ids:
            a, b = e["from"].split("/")[-1], e["to"].split("/")[-1]
            L.append(f"  {a} --> {b}")
    L.append("```\n")

    if unresolved:
        L.append("## Requires the scanner could not resolve\n")
        L.append("Usually dynamic (built from a variable). Check these by hand if one matters.\n")
        for rel, arg in unresolved[:40]:
            L.append(f"- `{node_id(rel)}`: `require({arg[:80]})`")
        L.append("")
    with open(os.path.join(OUT, "INDEX.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(L))

    # ---------------- modules.md
    M = ["# Module cards\n", "_Generated by `tools/knowledge-graph/build.py`. One card per module: what it does "
         "(from its header comment), its public functions, what it requires and who requires it._\n"]
    order_k = ["entry", "service", "server-module", "controller", "client-module", "util", "config", "test", "vendor", "other"]
    titles = {"entry": "Entry points", "service": "Server services", "server-module": "Server modules",
              "controller": "Client controllers", "client-module": "Client modules", "util": "Shared Util",
              "config": "Shared Config", "test": "Tests", "vendor": "Vendor", "other": "Other"}
    for k in order_k:
        if not kinds[k]:
            continue
        M.append(f"## {titles[k]}\n")
        for n in sorted(kinds[k], key=lambda n: n["id"]):
            nid = n["id"]
            M.append(f"### {nid}\n")
            M.append(f"`{n['file']}` · {n['lines']} lines" + (f" · feature **{n['feature']}**" if n.get("feature") else ""))
            M.append("")
            if n["summary"]:
                M.append(n["summary"] + "\n")
            if n["api"]:
                M.append("- **API:** " + ", ".join(f"`{a}`" for a in n["api"][:25]) + (" ..." if len(n["api"]) > 25 else ""))
            if req_out[nid]:
                M.append("- **Requires:** " + ", ".join(sorted(x.split("/", 1)[1] if "/" in x else x for x in req_out[nid])))
            if req_in[nid]:
                users = sorted(req_in[nid])
                M.append(f"- **Used by ({len(users)}):** " + ", ".join(u.split("/")[-1] for u in users[:30]) + (" ..." if len(users) > 30 else ""))
            if rem_out[nid]:
                M.append("- **Talks to server:** " + ", ".join(sorted(rem_out[nid])))
            M.append("")
    with open(os.path.join(OUT, "modules.md"), "w", encoding="utf-8") as fh:
        fh.write("\n".join(M))

    return len(edges), len(unresolved)


if __name__ == "__main__":
    result = build()
    e, u = write(*result)
    print(f"{len(result[0])} modules, {e} edges, {u} unresolved requires -> {os.path.relpath(OUT, ROOT)}")
    if "--unresolved" in sys.argv:
        for rel, arg in result[2]:
            print(rel, arg)
