#!/usr/bin/env bash
# Re-proves every engine claim in SKILL.md against the INSTALLED jar. Run by /verify-lua-standards.
# One line per probe: PASS, DRIFT (the claim no longer holds) or PROBE-BROKEN (the probe could not look).
# IDs match SKILL.md: R<n> = rules-table row n, F<n> = folder facts. R2 is a project rule with no probe.
# Override the install with PZ_INSTALL=/path/to/ProjectZomboid, the extract dir with PROBE_DIR.
PZ="${PZ_INSTALL:-/d/SteamLibrary/steamapps/common/ProjectZomboid}"; J="$PZ/projectzomboid.jar"
X="${PROBE_DIR:-$(mktemp -d)}"; mkdir -p "$X"
unzip -qo "$J" -d "$X" zombie/Lua/LuaManager.class 'zombie/Lua/LuaManager$GlobalObject.class' 'zombie/Lua/Event$Add.class' \
  zombie/gameStates/GameLoadingState.class zombie/network/GameServer.class se/krka/kahlua/j2se/J2SEPlatform.class \
  se/krka/kahlua/luaj/compiler/LuaCompiler.class se/krka/kahlua/stdlib/BaseLib.class se/krka/kahlua/stdlib/TableLib.class \
  se/krka/kahlua/vm/KahluaThread.class zombie/core/NetTimedAction.class || { echo "PROBE-BROKEN: a class is missing from the jar"; }
jp() { javap -c -p -cp "$X" "$1" 2>/dev/null; }
# An absence probe passes vacuously on an empty disassembly, so every class must disassemble first.
for c in zombie.Lua.LuaManager 'zombie.Lua.LuaManager$GlobalObject' 'zombie.Lua.Event$Add'   zombie.gameStates.GameLoadingState zombie.network.GameServer se.krka.kahlua.j2se.J2SEPlatform   se.krka.kahlua.luaj.compiler.LuaCompiler se.krka.kahlua.stdlib.BaseLib se.krka.kahlua.stdlib.TableLib   se.krka.kahlua.vm.KahluaThread zombie.core.NetTimedAction; do
  [ "$(jp "$c" | wc -l)" -gt 5 ] || echo "PROBE-BROKEN: $c did not disassemble (renamed or moved?)"
done
[ -f "$PZ/stdlib.lua" ] || echo "PROBE-BROKEN: $PZ/stdlib.lua missing"
meth() { awk -v m="$2" 'index($0,m)&&/^  [a-z]/{f=1;next} f&&/^  [a-z]/{f=0} f' <<<"$(jp "$1")"; }
ok() { if eval "$2"; then echo "PASS  $1"; else echo "DRIFT $1"; fi; }
# A DRIFT can also be a renamed method; meth() matching nothing looks identical. Read before rewriting.
LM=zombie.Lua.LuaManager
ok "R1 LoadDirBase runs each lowercased key once" \
  '[ "$(meth $LM "LoadDirBase(java.lang.String, boolean)" | grep -c "HashSet.contains")" -ge 1 ] && meth $LM "searchFolders(" | grep -q toLowerCase'
ok "R3 global read is tableget, upvalue read is UpValue.getValue" \
  'meth se.krka.kahlua.vm.KahluaThread "luaMainloop()" | grep -q "UpValue.getValue" && meth se.krka.kahlua.vm.KahluaThread "luaMainloop()" | grep -q "tableget"'
ok "R4 pairs/ipairs reject non-tables" \
  '[ "$(meth se.krka.kahlua.stdlib.TableLib "int pairs(" | grep -c "Expected a table")" = 1 ] && [ "$(meth se.krka.kahlua.stdlib.TableLib "int ipairs(" | grep -c "Expected a table")" = 1 ] && grep -qx "pairs = table.pairs" "$PZ/stdlib.lua"'
ok "R5 Event.Add keeps only LuaClosure, never throws" \
  'meth "zombie.Lua.Event\$Add" "int call(" | grep -q "instanceof.*LuaClosure" && ! meth "zombie.Lua.Event\$Add" "int call(" | grep -qE "athrow|KahluaUtil.fail|luaAssert"'
ok "R6a loadstring registered by setupEnvironment" \
  'meth se.krka.kahlua.j2se.J2SEPlatform "setupEnvironment(" | grep -q "LuaCompiler.register" && jp se.krka.kahlua.luaj.compiler.LuaCompiler | grep -q "String loadstring"'
ok "R6b LuaManager never names loadstring (nothing removes it)" '! jp $LM | grep -q "String loadstring"'
ok "R6c load/dofile/loadfile absent from BaseLib and stdlib.lua" \
  '! jp se.krka.kahlua.stdlib.BaseLib | grep -qE "String (load|dofile|loadfile)$" && ! grep -qE "^(function )?(load|dofile|loadfile) *[=(]" "$PZ/stdlib.lua"'
ok "R7 getFileWriter extensions = ini cfg txt log json, rejects relative paths" \
  '[ "$(jp $LM | awk "/static \{\};/,0" | grep -oE "String (ini|cfg|txt|log|json|lua|xml|csv)$" | sort | tr "\n" " ")" = "String cfg String ini String json String log String txt " ] && meth "zombie.Lua.LuaManager\$GlobalObject" "LuaFileWriter getFileWriter(" | grep -q hasRelativePath && meth "zombie.Lua.LuaManager\$GlobalObject" "LuaFileWriter getFileWriter(" | grep -q getLuaCacheDir'
ok "F1 every client loads server/ in GameLoadingState.enter" \
  'meth zombie.gameStates.GameLoadingState "void enter()" | grep -A1 "String server$" | grep -q LoadDirBase'
ok "F2 dedicated server loads client/ checksum-only, which skips RunLua" \
  'meth zombie.network.GameServer "doMinimumInit()" | grep -A2 "String client$" | grep -q "LoadDirBase:(Ljava/lang/String;Z)V" && meth $LM "LoadDirBase(java.lang.String, boolean)" | grep -B3 RunLua | grep -q iload_1'
ok "F3 isClient=GameClient.client, isServer=GameServer.server" \
  'meth "zombie.Lua.LuaManager\$GlobalObject" "boolean isClient()" | grep -q "GameClient.client" && meth "zombie.Lua.LuaManager\$GlobalObject" "boolean isServer()" | grep -q "GameServer.server"'
ok "F4 ISBaseTimedAction lives in shared/TimedActions" '[ -f "$PZ/media/lua/shared/TimedActions/ISBaseTimedAction.lua" ]'
ok "F5 NetTimedAction.parse resolves the action class by global name" \
  'meth zombie.core.NetTimedAction "void parse(" | grep -q "LuaManager.get:" && meth zombie.core.NetTimedAction "void parse(" | grep -q "LuaManager.getFunctionObject"'
echo "INFO  vanilla timed actions: shared=$(ls "$PZ/media/lua/shared/TimedActions" | wc -l) client=$(ls "$PZ/media/lua/client/TimedActions" 2>/dev/null | wc -l)"
echo "INFO  installed build: $(grep -m1 -oE 'version=[0-9.]+ [0-9a-f]+' "$USERPROFILE/Zomboid/console.txt" 2>/dev/null || echo unknown)"
