#!/usr/bin/env python3
"""Offline audit: every anim variable this mod SETS must be registered for network sync.

This is the audit for the defect that shipped: on a multiplayer server the archer saw their
bow animations and EVERY OTHER PLAYER SAW A RIFLE.

Animations are computed independently on every client that renders a character, from that
client's own copy of that character's variables, and nothing about a variable is implicitly
networked. IsoGameCharacter.setVariable emits a VariableSync packet only when the key is
already in VariableSyncPacket.syncedVariables (IsoGameCharacter.java:13070-13072), and that
set is populated from exactly one place a mod controls: the addVariableToSyncList global
(LuaManager.java:7673-7676). Miss the call and setVariable is a purely local write.

Everything about that failure is silent. It cannot happen in single player, it cannot happen
to the player testing it, there is no console line, and the character still animates -- just
as the vanilla weapon its nodes were shadowing. It is only visible to a SECOND person on a
real server, which is why it survived into a release and why it is checked here instead.

The checks:

  1. Every variable the mod writes with setVariable and gates a node on must appear in
     RadArchery.SyncedAnimVars.
  2. The shared module must actually call addVariableToSyncList for each of them. Declaring
     the list without registering it looks correct and does nothing.
  3. The registration must live in lua/shared, not lua/client. GameServer.setCustomVariables
     re-sends synced variables to players coming into range (GameServer.java:2866-2872) by
     iterating the SERVER's copy of the set, so a client-only registration leaves anyone who
     joins or walks up later seeing the un-synced fallback.
  4. No handler may spell a synced variable name as a literal. A setter writing
     "RadArcheryRangedType" while the sync list holds "RadArcheryRangedtype" desyncs
     animations on every server forever with nothing in console.txt.
  5. The registration must be unguarded. An existence check would convert a missing engine
     method into a silent no-op that reports success.

Usage:  python RadArcheryMPTest/tools/anim-var-sync-audit.py
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "42" / "media"

ANIMSETS = MEDIA / "AnimSets"
LUA = MEDIA / "lua"
SHARED_FILE = LUA / "shared" / "RadArcheryAnimVars.lua"

LIST_TABLE = "RadArchery.SyncedAnimVars"
NAMES_TABLE = "RadArchery.AnimVars"
REQUIRE_LINE = 'require "RadArcheryAnimVars"'


def read(path):
    return path.read_text(encoding="utf-8", errors="replace")


def strip_comments(text):
    """Blank out Lua comments, preserving line numbering.

    Every file in this mod carries long block comments that quote these variable names on
    purpose -- that is the documentation this codebase runs on. Scanning raw text would flag
    those as literals and make the audit fail on correct code, so the checks below run against
    code only. Line count is preserved so reported line numbers still point at the source.
    """
    out = []
    i, n = 0, len(text)
    quote = None
    while i < n:
        ch = text[i]
        if quote:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 2
                continue
            if ch == quote:
                quote = None
            i += 1
            continue
        if ch in "\"'":
            quote = ch
            out.append(ch)
            i += 1
            continue
        if text.startswith("--", i):
            m = re.match(r"--\[(=*)\[", text[i:])
            if m:  # long comment: runs to the matching close bracket
                close = "]" + m.group(1) + "]"
                end = text.find(close, i)
                end = n if end == -1 else end + len(close)
            else:  # line comment
                end = text.find("\n", i)
                end = n if end == -1 else end
            out.append("".join(c if c == "\n" else " " for c in text[i:end]))
            i = end
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def lua_files():
    """Every Lua file in the mod except the module that owns the names."""
    return sorted(p for p in LUA.rglob("*.lua") if p.resolve() != SHARED_FILE.resolve())


def vars_set_by_lua(names):
    """Variable names this mod passes to setVariable, however they are spelled.

    Resolving the indirection matters more than it looks. Check 4 forces every handler to
    reference RadArchery.AnimVars.* instead of a literal, so a scan for setVariable("...")
    alone finds NOTHING once the mod is correct -- and then check 1 silently passes no matter
    what is missing from the sync list. That is the audit failing exactly where the bug it
    exists for lives, so all three spellings are resolved here:

        setVariable("Name"                       -- a literal, i.e. a variable added the old way
        setVariable(RadArchery.AnimVars.Key      -- referenced inline
        local V = RadArchery.AnimVars.Key ... setVariable(V   -- the house style, via a local
    """
    found = {}
    for path in lua_files():
        code = strip_comments(read(path))
        aliases = dict(re.findall(
            r"local\s+(\w+)\s*=\s*" + re.escape(NAMES_TABLE) + r"\.(\w+)", code))
        for m in re.finditer(r"setVariable\s*\(\s*([^,)]+)", code):
            arg = m.group(1).strip()
            literal = re.match(r'"([^"]+)"$', arg)
            if literal:
                name = literal.group(1)
            elif arg.startswith(NAMES_TABLE + "."):
                name = names.get(arg[len(NAMES_TABLE) + 1:])
            else:
                name = names.get(aliases.get(arg))
            if name:
                found.setdefault(name, []).append(path)
    return found


def vars_gating_nodes():
    """Variable names used as <m_Conditions> names in the mod's own anim nodes."""
    names = set()
    for path in ANIMSETS.rglob("*.xml"):
        text = read(path)
        for block in re.findall(r"<m_Conditions\b.*?</m_Conditions>", text, re.S):
            m = re.search(r"<m_Name>([^<]+)</m_Name>", block)
            if m:
                names.add(m.group(1))
    return names


def declared_names(text):
    m = re.search(re.escape(NAMES_TABLE) + r"\s*=\s*\{(.*?)\n\}", text, re.S)
    if not m:
        return {}
    return dict(re.findall(r'(\w+)\s*=\s*"([^"]+)"', m.group(1)))


def declared_sync_list(text):
    m = re.search(re.escape(LIST_TABLE) + r"\s*=\s*\{(.*?)\n\}", text, re.S)
    if not m:
        return None
    return re.findall(re.escape(NAMES_TABLE) + r"\.(\w+)", m.group(1))


def check(defects):
    if not SHARED_FILE.is_file():
        defects.append(
            "MISSING {}: nothing registers this mod's anim variables for network sync, so "
            "every one of them is a local-only write and other players see vanilla "
            "animations.".format(SHARED_FILE.relative_to(ROOT)))
        return

    text = read(SHARED_FILE)
    code = strip_comments(text)

    if SHARED_FILE.parent.name != "shared":
        defects.append(
            "{} is not in lua/shared. The SERVER must register these too -- "
            "GameServer.setCustomVariables re-sends synced variables to players coming into "
            "range by iterating the server's own set (GameServer.java:2866-2872) -- and "
            "lua/client never executes on a dedicated server.".format(SHARED_FILE.name))

    names = declared_names(text)
    listed = declared_sync_list(text)
    if listed is None:
        defects.append("{} does not declare {}.".format(SHARED_FILE.name, LIST_TABLE))
        listed = []

    for key in listed:
        if names.get(key) is None:
            defects.append(
                "{}.{} is listed in {} but has no name in {}."
                .format(NAMES_TABLE, key, LIST_TABLE, NAMES_TABLE))

    listed_values = set(filter(None, (names.get(k) for k in listed)))

    if not re.search(r"addVariableToSyncList\s*\(", code):
        defects.append(
            "{} never calls addVariableToSyncList. The list is declared and nothing is "
            "registered, which reads as correct and syncs nothing.".format(SHARED_FILE.name))

    if re.search(r"if\s+addVariableToSyncList\b", code):
        defects.append(
            "{} guards addVariableToSyncList behind an existence check. That turns a missing "
            "engine method into a silent no-op that reports success; it must fail loudly."
            .format(SHARED_FILE.name))

    # Every name the module declares must also be registered. RadArchery.AnimVars exists to
    # hold the variables this mod's nodes are selected on; adding one and forgetting to list it
    # is the whole defect, and it looks completely correct on the page.
    for key, value in sorted(names.items()):
        if value not in listed_values:
            defects.append(
                "{}.{} ({!r}) is declared but missing from {}, so it is never registered for "
                "sync. Other players will fail every condition that reads it and render the "
                "vanilla node instead.".format(NAMES_TABLE, key, value, LIST_TABLE))

    gating = vars_gating_nodes()
    for name, paths in sorted(vars_set_by_lua(names).items()):
        if name not in gating or name in listed_values:
            continue
        defects.append(
            "anim variable {!r} is written by {} and gates at least one of this mod's nodes, "
            "but is not in {}. On a multiplayer server that write never leaves the setter's "
            "machine: every other client fails the condition and renders the vanilla node "
            "instead.".format(name, ", ".join(sorted(p.name for p in paths)), LIST_TABLE))

    for path in lua_files():
        body = strip_comments(read(path))
        for value in sorted(listed_values):
            for m in re.finditer(r'"' + re.escape(value) + r'"', body):
                defects.append(
                    "{}:{} spells the synced anim variable {!r} as a literal. Reference {}.* "
                    "instead -- a setter and a sync list that disagree by one character desync "
                    "animations on every server forever, silently."
                    .format(path.name, body.count("\n", 0, m.start()) + 1, value, NAMES_TABLE))
        if NAMES_TABLE in body and REQUIRE_LINE not in body:
            defects.append(
                "{} uses {} without {}. Load order would decide whether the table exists."
                .format(path.name, NAMES_TABLE, REQUIRE_LINE))


def main():
    defects = []
    check(defects)
    for defect in defects:
        print(defect)
    if defects:
        print("FAIL {} defect(s)".format(len(defects)))
        return 1
    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
