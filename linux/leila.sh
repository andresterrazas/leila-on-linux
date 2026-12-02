#!/usr/bin/env bash
# shellcheck disable=SC2155,SC2054
# Leila on Linux: starts the game through Steam's Proton, with what the Windows launcher does
# (settings.xml, shader preload, engine switches) and the fixes Proton needs.
#
# In Steam: add ~/.local/share/leila/engine/victory.exe as a non-Steam game, force Proton
# (Experimental or GE-Proton) in Compatibility, and set its launch options to:
#
#     ~/.local/share/leila/leila.sh -- %command%
#
# Settings: ~/.config/leila/leila.conf (start from leila.conf.example beside this script).
# Logs: ~/.local/share/leila/logs. linux/README.md in the repository has the details.
set -uo pipefail

home=${LEILA_HOME:-$HOME/.local/share/leila}
conf=${LEILA_CONF:-${XDG_CONFIG_HOME:-$HOME/.config}/leila/leila.conf}
engine="$home/engine"
logs="$home/logs"
mkdir -p "$logs"
stamp=$(date +%Y%m%d-%H%M%S)
launcher_log="$logs/leila-$stamp.log"

say() { printf '[leila] %s\n' "$*" | tee -a "$launcher_log" >&2; }
note() {
    say "$*"
    command -v notify-send >/dev/null 2>&1 && notify-send -a Leila "Leila" "$*" 2>/dev/null || true
}
die() { note "error: $*"; exit 1; }
# A Linux path as Wine sees it (Z: is the root).
dos() { local p; p=$(realpath -m "$1"); printf 'Z:%s' "${p//\//\\}"; }

# --- settings -------------------------------------------------------------------------------
GAME_DIR=
CONSOLE=series-s
RESOLUTION=1080to1440
PRESET=low
FPS_CAP=0
SMOOTH_MOTION=1
GAMEMODE=1
STARTER_PIPELINES=1
PRELOAD_ALL=1
MOD_MENU=1
MOUSE_KEYBOARD=1
FULLSCREEN=1
WATER_LIGHT=1
AMBIENT=0.8
RAY_TRACING=0
PIPELINE_WORKERS=
PIPELINE_STACK_MB=4096
EXTRA=()
# shellcheck source=/dev/null
[[ -f $conf ]] && source "$conf"

cmd=()
while (($#)); do
    case $1 in
        --game) GAME_DIR=$2; shift ;;
        --console) CONSOLE=$2; shift ;;
        --preload) force_preload=1 ;;
        --) shift; cmd=("$@"); break ;;
        *) die "unknown option: $1 (Steam launch options: leila.sh -- %command%)" ;;
    esac
    shift
done
((${#cmd[@]})) || die "start it from Steam with: $0 -- %command%"
[[ -n $GAME_DIR ]] || die "set GAME_DIR in $conf (the folder with game_scarlett_master.exe)"
game_exe="$GAME_DIR/game_scarlett_master.exe"
[[ -f $game_exe ]] || die "no game_scarlett_master.exe in $GAME_DIR"
[[ -f $engine/victory.exe ]] || die "no engine in $engine: run engine/build-linux.sh --install"
[[ $CONSOLE == series-s || $CONSOLE == series-x ]] || die "CONSOLE is series-s or series-x"

# --- the PC -----------------------------------------------------------------------------------
# 16 GB of RAM: the game holds 10-16 GB of console memory, so swap has to make up the rest, and
# Bazzite's systemd-oomd kills the game on memory pressure long before swap is full.
mem_kb=$(awk '/^MemTotal/ {print $2}' /proc/meminfo)
swap_kb=$(awk '/^SwapTotal/ {print $2}' /proc/meminfo)
if ((mem_kb + swap_kb < 32 * 1024 * 1024)); then
    note "RAM + swap is $(((mem_kb + swap_kb) / 1048576)) GB; 32 GB or more is needed (add a swapfile: linux/README.md)"
fi
if systemctl is-active --quiet systemd-oomd 2>/dev/null; then
    note "systemd-oomd is running and can close the game when memory is tight: sudo systemctl stop systemd-oomd"
fi
if (($(cat /proc/sys/vm/max_map_count 2>/dev/null || echo 0) < 1048576)); then
    note "vm.max_map_count is low; the game maps tens of thousands of views: sudo sysctl -w vm.max_map_count=2147483642"
fi

# --- Microsoft's shader compiler --------------------------------------------------------------
# The engine compiles its own helper shaders with D3DCompile. Wine's d3dcompiler_47 lacks
# InterlockedOr on byte-address buffers and isnan, so the indirect-draw clamp did not build and
# every indirect draw was dropped (black world). Microsoft's own DLL is put beside victory.exe
# (taken from VS Code's Windows archive, from Microsoft's update server) and loaded first.
compiler="$engine/d3dcompiler_47.dll"
compiler_ok() {
    [[ -f $compiler ]] && python3 - "$compiler" <<'PY'
import re, sys
data = open(sys.argv[1], "rb").read()
key = "FileVersion".encode("utf-16-le")
at = data.find(key)
text = data[at + len(key):at + len(key) + 64].decode("utf-16-le", "ignore").strip("\0") if at >= 0 else ""
sys.exit(0 if re.match(r"10\.0\.", text) else 1)
PY
}
if ! compiler_ok; then
    note "Fetching Microsoft's d3dcompiler_47.dll (once, about 130 MB to download)"
    tmp=$(mktemp -d)
    if curl -fsSL "https://update.code.visualstudio.com/latest/win32-x64-archive/stable" -o "$tmp/vscode.zip" &&
        python3 - "$tmp/vscode.zip" "$compiler" <<'EOF'; then
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
name = next(n for n in z.namelist() if n.lower().endswith("/d3dcompiler_47.dll") or n.lower() == "d3dcompiler_47.dll")
open(sys.argv[2], "wb").write(z.read(name))
EOF
        compiler_ok || { rm -f "$compiler"; say "the d3dcompiler_47.dll found is not version 10"; }
    else
        rm -f "$compiler"
        say "could not fetch d3dcompiler_47.dll: the engine's helper shaders may not build"
    fi
    rm -rf "$tmp"
fi

# --- the engine's switches --------------------------------------------------------------------
for name in $(compgen -e); do [[ $name == VICTORY_* ]] && unset "$name"; done
# The Windows launcher's base switches (launcher/src-tauri/src/launch.rs, BASE).
base=(
    VICTORY_THIN=1 VICTORY_JOIN_PARTS=8 VICTORY_RELAY=2 VICTORY_RELAY_COPY=1 VICTORY_WIDE_BACK=1
    VICTORY_CARD_REHASH_RUNS=1 VICTORY_JOIN_COPIES=1 VICTORY_CARD_STEPS=2 VICTORY_CARD_AWAKE=1
    VICTORY_CARD_BUFFERS_MIN_KB=64 VICTORY_INDIRECT_WINDOW=1 VICTORY_INDIRECT_BATCH=2 VICTORY_UPLOAD_AHEAD=1
    VICTORY_SHOW_AFTER=1 VICTORY_MAP_THREADS=1 VICTORY_WC_NO_BACK=1 VICTORY_WC_NO_BACK_MIN_KB=1024
    VICTORY_SOFT_VIEWS=copies VICTORY_TEXTURE_POOL=1 VICTORY_RIPE_BLOCKS=0 VICTORY_TEXTURE_NO_WAIT=1
    VICTORY_TEXTURE_CATCHUP=0 VICTORY_TEXTURE_STAGE_MS=16 VICTORY_LEVELS_ON_DEMAND=0 VICTORY_PRELUDE_UPLOADS=1
    VICTORY_SHOW_NEW_LATER=1 VICTORY_POOL_SMALL=0 VICTORY_TABLED_REREAD=1 VICTORY_QUEUE_HOST_TEXTURES=0
    VICTORY_HEAP_SYNC_FIRST=1 VICTORY_SYNC_IN_PLACE=1 VICTORY_SPANS_QUICK=1 VICTORY_SYNC_FINE=1
    VICTORY_HEAP_SYNC_AT_SUBMIT=1 VICTORY_AMBIENT_AIR=1.5 VICTORY_AMBIENT_SPECULAR=1 VICTORY_EARLY_DEPTH=1
    VICTORY_LEAVE_OUT=02384a60fda6f2d0,731a39171b568298 VICTORY_PIPELINE_BOOK=1 VICTORY_DYNAMIC_WAIT=1
    VICTORY_HELPER_PRIORITY=1 VICTORY_TEXSPK_PASS_MS=8 VICTORY_PASSES_HOT=1 VICTORY_FILL_TITLE=1
    VICTORY_PLACED_TITLE=1 VICTORY_RAM_SOFT_FLOOR_MB=1024 VICTORY_TRIM_BELOW_MB=1536
)
for kv in "${base[@]}"; do export "${kv?}"; done
export VICTORY_AMBIENT=$AMBIENT VICTORY_WATER_LIGHT=$WATER_LIGHT VICTORY_TITLE_WATCHDOG=0 VICTORY_LEILA_LAUNCHER=1
((MOD_MENU)) && export VICTORY_LEILA_MENU=1
((RAY_TRACING)) && export VICTORY_BVH_BUILDER=1
((FULLSCREEN)) && export VICTORY_FULLSCREEN=1
if ((MOUSE_KEYBOARD)); then
    export VICTORY_MNK=1 VICTORY_MOUSE_CAPTURE=1 VICTORY_MNK_BINDINGS="$(dos "$home/bindings.ini")"
fi
export VICTORY_SAVE_CAPTURE="$(dos "$home/saves-json")"
if [[ $CONSOLE == series-x ]]; then
    case $RESOLUTION in
        1440) export VICTORY_NATIVE_1440P=1 ;;
        1080to1440) export VICTORY_RENDER_1080P=1 ;;
    esac
fi
fps=$FPS_CAP
((fps == 0)) && fps=1000
((fps < 20)) && fps=20
export VICTORY_FRAME_INTERVAL_US=$((1000000 / fps))
mkdir -p "$home/data" "$home/cache/vkd3d" "$home/home" "$home/saves-json"
export VICTORY_DATA_DIR="$(dos "$home/data")" VICTORY_CACHE_DIR="$(dos "$home/cache")" VICTORY_HOME="$(dos "$home/home")"
[[ -n $PIPELINE_WORKERS ]] && export VICTORY_PIPELINE_WORKERS=$PIPELINE_WORKERS
# 4 GiB of stack (reserved, not used) for each pipeline worker: with 1 GiB all eight hung within the
# same second on the RTX 4060 (one overflowed holding vkd3d-proton's cache lock, the rest waited).
[[ -n $PIPELINE_STACK_MB ]] && export VICTORY_PIPELINE_STACK_MB=$PIPELINE_STACK_MB
for kv in "${EXTRA[@]}"; do export "${kv?}"; done

# --- Proton -----------------------------------------------------------------------------------
# NVAPI on: DXVK then reports the card as NVIDIA, not AMD.
export PROTON_ENABLE_NVAPI=1 DXVK_ENABLE_NVAPI=1
# Microsoft's compiler beside victory.exe first, Wine's if it is not there.
export WINEDLLOVERRIDES="d3dcompiler_47=n,b${WINEDLLOVERRIDES:+;$WINEDLLOVERRIDES}"
# vkd3d-proton's own cache (DXIL to SPIR-V): in a folder that exists. Without it every pipeline was
# converted again in the game, one every few seconds, while the draws behind them were dropped.
export VKD3D_SHADER_CACHE_PATH="$(dos "$home/cache/vkd3d")"
# The NVIDIA driver's cache: large enough for this game, and never cleaned up behind its back.
export __GL_SHADER_DISK_CACHE_SIZE=${__GL_SHADER_DISK_CACHE_SIZE:-12000000000}
export __GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
if ((SMOOTH_MOTION)); then export NVPRESENT_ENABLE_SMOOTH_MOTION=1; else unset NVPRESENT_ENABLE_SMOOTH_MOTION; fi
runner=()
((GAMEMODE)) && command -v gamemoderun >/dev/null 2>&1 && runner=(gamemoderun)
cd "$engine" || die "cannot enter $engine"

# --- graphics settings into the game's settings.xml -------------------------------------------
python3 - "$home/data" "$CONSOLE" "$RESOLUTION" "$PRESET" <<'EOF' 2>>"$launcher_log" || say "settings.xml was not changed"
import pathlib, re, sys
data, console, resolution, preset = sys.argv[1:5]
g = dict(detail=0.7, grass=0.45, small=1.5, deco=1, sharp=-0.5, fog="standard", long=False, particle=False,
         tinted=False, ao=2, water="medium", ssr=False, blur=False, blur_s=1.0, sharpen=True, sharpen_s=1.0,
         fsr=0.2, trees=False, damage=True, gamma=15)
if preset == "low":
    g.update(detail=0.5, grass=0.2, small=2.0, deco=2, sharp=0.0, ao=1, water="low", sharpen=False)
elif preset == "high":
    g.update(detail=1.0, grass=0.8, small=1.0, deco=1, sharp=-1.5, fog="high", long=True, particle=True,
             water="medium", ssr=True)
ui = (3840, 2160) if (console, resolution) == ("series-x", "4k") else (2560, 1440) if console == "series-x" else (1920, 1080)
wx, wy = {"low": (256, 128), "high": (1024, 512)}.get(g["water"], (512, 256))
f = lambda v: f"{v:.6f}"
b = lambda v: "true" if v else "false"
values = {
    "video/uiResolution/width": str(ui[0]), "video/uiResolution/height": str(ui[1]),
    "graphics/hdr": "false", "graphics/gamma": str(min(g["gamma"], 30)),
    "advancedGraphics/lodScale": f(g["detail"]), "advancedGraphics/grassLod": f(g["grass"]),
    "advancedGraphics/smallCullThreshold": f(g["small"]),
    "advancedGraphics/decorationResolutionShift": str(min(g["deco"], 3)),
    "advancedGraphics/manualMipBias": f(g["sharp"]),
    "advancedGraphics/volumetricsRaymarchResolutionUnclamped": b(g["fog"] == "high"),
    "advancedGraphics/rtDynamicShadows": "false",
    "advancedGraphics/shadowLongShadows": b(g["long"]), "advancedGraphics/shadowParticleShadows": b(g["particle"]),
    "advancedGraphics/shadowAlphaTintedShadows": b(g["tinted"]),
    "advancedGraphics/ssroSampleCount": str(max(1, min(g["ao"], 4))),
    "advancedGraphics/waterReflectionResX": str(wx), "advancedGraphics/waterReflectionResY": str(wy),
    "advancedGraphics/waterReflectionSSR": b(g["ssr"]), "advancedGraphics/motionBlur": b(g["blur"]),
    "advancedGraphics/motionBlurScale": f(g["blur_s"]), "advancedGraphics/sharpenEnabled": b(g["sharpen"]),
    "advancedGraphics/sharpenIntensity": f(g["sharpen_s"]), "advancedGraphics/fsrSharpen": f(g["fsr"]),
    "advancedGraphics/treeTessellationEnabled": b(g["trees"]), "advancedGraphics/damageModelsEnabled": b(g["damage"]),
}

def find(xml, lo, hi, tag):
    hay = xml[lo:hi]
    starts = [i for i in (hay.find(f"<{tag}>"), hay.find(f"<{tag} ")) if i >= 0]
    if not starts:
        return None
    s = min(starts) + lo
    e = xml.find(f"</{tag}>", s, hi)
    return None if e < 0 else (s, e)

def put(xml, path, value):
    parts = path.split("/")
    lo, hi = 0, len(xml)
    for p in parts[:-1]:
        r = find(xml, lo, hi, p)
        if not r:
            return xml
        lo, hi = r
    m = re.compile(rf'<{parts[-1]} value="([^"]*)"').search(xml, lo, hi)
    return xml if not m else xml[:m.start(1)] + value + xml[m.end(1):]

for f_ in pathlib.Path(data).glob("*/storage/settings/settings.xml"):
    xml = f_.read_text()
    backup = f_.with_suffix(".xml.original")
    if not backup.exists():
        backup.write_text(xml)
    for k, v in values.items():
        xml = put(xml, k, v)
    f_.write_text(xml)
    print(f"settings written: {f_}")
EOF

# --- shader preload (again only when the translator changed) ----------------------------------
# PRELOAD_ALL=1: every pipeline the title has (about 83,500), not only those earlier runs drew with.
# With 16 GB of RAM a pipeline the driver has to compile inside the game does not finish: the title
# holds most of the memory, the compile swaps, and the three to eight workers sat on their first
# real compiles for minutes while the world stayed black. Made here, outside the game, they are
# cache hits in it (vkd3d-proton's cache and the driver's). About an hour the first time.
translator=$(sed -n 3p "$engine/engine.txt" 2>/dev/null)
want="$translator${PRELOAD_ALL:+ all=$PRELOAD_ALL}"
mark="$home/preloaded.txt"
if [[ ${force_preload:-0} == 1 || $(cat "$mark" 2>/dev/null) != "$want" ]]; then
    if ((PRELOAD_ALL)); then
        note "Preloading every pipeline of the game (about an hour the first time; the game opens when it is done)."
    else
        note "Preloading shaders. The first time takes a while (the game opens when it is done)."
    fi
    preload_env=(env "VICTORY_PRELOAD_ALL=$PRELOAD_ALL")
    if ((STARTER_PIPELINES)) && [[ -f $engine/starter-pipelines.bin ]]; then
        preload_env+=("VICTORY_STARTER=$(dos "$engine/starter-pipelines.bin")")
    fi
    "${preload_env[@]}" "${cmd[@]}" preload "$(dos "$GAME_DIR")" >>"$logs/preload-$stamp.log" 2>&1
    status=$?
    if ((status == 0)); then
        printf '%s' "$want" >"$mark"
        note "Shaders ready"
    else
        say "the preload stopped ($status); the game starts anyway (see $logs/preload-$stamp.log)"
    fi
fi

# --- play ------------------------------------------------------------------------------------
export VICTORY_LOG_FILE="$(dos "$logs/game-$stamp.log")"
{
    echo "# leila.sh $stamp console=$CONSOLE resolution=$RESOLUTION preset=$PRESET smooth_motion=$SMOOTH_MOTION runner=${runner[*]:-none}"
    env | grep -E '^(VICTORY_|PROTON_|DXVK_|VKD3D_|NVPRESENT|WINEDLLOVERRIDES|__GL_)' | sort
} >>"$launcher_log"
say "Starting the game ($CONSOLE)"
"${runner[@]}" "${cmd[@]}" run "$(dos "$game_exe")" --console "$CONSOLE" --execute >>"$launcher_log" 2>&1
status=$?
say "The game closed ($status). Engine log: $logs/game-$stamp.log"
exit "$status"
