#!/bin/zsh
# Rebuild the match map after editing Scenes/World/Map/jungle_map.txt or
# redrawing the world art (python3 tools/art/build.py world): writes
# Scenes/World/Map/jungle_tiles.tres, Scenes/World/Map/JungleMap.tscn and
# Scenes/World/world_navigation.tres. See tools/map_builder.gd.
#
# Runs on a temp copy (the Godot binary may be newer than the project) and
# copies only those files back, plus the uids the import filled in for the two
# art sheets. Prints "MAP ..."; an error copies nothing and exits 1.
set -e
SRC="$(cd "$(dirname "$0")/.." && pwd)"
source "$SRC/tools/tool_env.zsh"
tool_tmp
USERDIR="evolvemobile_map_$$"
tool_clean "$HOME/Library/Application Support/$USERDIR"
rsync -a --exclude .git --exclude .DS_Store "$SRC/" "$TMP/proj/"
printf '[application]\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="%s"\n' "$USERDIR" > "$TMP/proj/override.cfg"
run_godot "$TMP/import.log" --headless --import --path "$TMP/proj" || true
run_godot "$TMP/map.log" --headless --path "$TMP/proj" -s res://tools/build_map.gd || true
if ! grep "^MAP " "$TMP/map.log" || grep -q "ERROR" "$TMP/map.log"; then
  grep -m 5 -A 2 "ERROR" "$TMP/map.log" >&2
  echo "the map did not build: nothing copied" >&2
  exit 1
fi
for f in Scenes/World/Map/jungle_tiles.tres Scenes/World/Map/JungleMap.tscn Scenes/World/world_navigation.tres \
    Assets/World/world_tiles.svg.import Assets/World/world_props.svg.import; do
  cp "$TMP/proj/$f" "$SRC/$f"
  echo "wrote $f"
done
