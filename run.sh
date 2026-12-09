#!/bin/sh
HERE=$(cd "$(dirname "$0")" && pwd)
GODOT=${GODOT:-"$HOME/Applications/Godot.app/Contents/MacOS/Godot"}
if [ ! -x "$GODOT" ]; then
    for candidate in /Applications/Godot.app/Contents/MacOS/Godot "$HERE/tools/Godot.app/Contents/MacOS/Godot"; do
        if [ -x "$candidate" ]; then GODOT="$candidate"; break; fi
    done
fi
if [ ! -x "$GODOT" ]; then
    echo "Godot 4.5 not found. Set GODOT=/path/to/Godot or install it in ~/Applications." >&2
    exit 1
fi
if [ ! -f "$HERE/.godot/extension_list.cfg" ]; then
    mkdir -p "$HERE/.godot"
    printf 'res://addons/applewin_core/applewin_core.gdextension\n' > "$HERE/.godot/extension_list.cfg"
fi
exec "$GODOT" --path "$HERE" --rendering-driver opengl3 -- "$@"
