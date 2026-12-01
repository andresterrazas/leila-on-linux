#!/usr/bin/env bash
# Builds Leila's engine on Linux, for Proton: the Linux side of engine/build.ps1.
#
#   engine/build-linux.sh             clone, patch, build, and put everything in dist/leila-linux
#   engine/build-linux.sh --install   the same, then install it into ~/.local/share/leila (linux/README.md)
#
# It clones the engine at the commit in engine/BASE, applies engine/patches in order (the 0157+ ones are
# the Linux ones) and cross-compiles the Windows victory.exe with cargo-xwin. Run it inside a distrobox
# (Arch: pacman -S rustup clang lld git base-devel python; cargo install cargo-xwin --locked). The first
# build downloads Microsoft's CRT and Windows SDK into cargo-xwin's cache (~/.cache/cargo-xwin).
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/.." && pwd)
work=${LEILA_WORK:-$here/work}
out=${LEILA_OUT:-$root/dist/leila-linux}
upstream=https://github.com/trustno1-coder/VIctory-NVIDIA.git
mirror=${LEILA_MIRROR:-https://github.com/andresterrazas/leila-on-linux.git}
base=$(tr -d '[:space:]' <"$here/BASE")
install=0

for a in "$@"; do
    case $a in
        --install) install=1 ;;
        -h | --help) sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
    esac
done

say() { printf '\033[1m%s\033[0m\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 not found: $2"; }

PATH="$HOME/.cargo/bin:$PATH"
need git "install git"
need python3 "install python (pacman -S python)"
need curl "install curl"
need sha256sum "install coreutils"

# Never stop to ask for a GitHub login (Bazzite's KDE askpass is not inside the distrobox).
export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/bin/true SSH_ASKPASS=/bin/true

say "Engine at $base"
[[ -d $work/.git ]] || git init --quiet "$work"
git -C "$work" am --abort >/dev/null 2>&1 || true
# The engine's own repository first; if it is unreachable (taken down, renamed, private), the
# same tree kept in this repository's engine-base branch (a snapshot of engine/BASE).
if git -C "$work" fetch --quiet --depth 1 "$upstream" "$base" 2>/dev/null; then
    start=$base
elif git -C "$work" fetch --quiet --depth 1 "$mirror" engine-base 2>/dev/null; then
    say "$upstream is unreachable: using the engine-base snapshot from $mirror"
    start=FETCH_HEAD
else
    die "could not get the engine from $upstream nor from $mirror (engine-base)"
fi
git -C "$work" checkout --quiet --force -B leila "$start"
git -C "$work" clean -fdq -e target

n=0
for p in "$here"/patches/*.patch; do
    git -C "$work" -c user.name=leila -c user.email=leila@localhost am --quiet "$p" ||
        { git -C "$work" am --abort; die "patch $(basename "$p") did not apply"; }
    n=$((n + 1))
done
say "$n patches applied"

say "Building victory.exe (first time: several minutes)"
"$work/scripts/build-linux.sh" release
exe="$work/target/x86_64-pc-windows-msvc/release/victory.exe"
[[ -f $exe ]] || die "the build gave no victory.exe"

mkdir -p "$out/engine/amd"
cp -f "$exe" "$out/engine/victory.exe"
cp -f "$work/LICENSE" "$out/engine/LICENSE.txt"
cp -f "$here/starter-pipelines.bin" "$out/engine/starter-pipelines.bin"
# The game window's icon: the engine takes leila.ico from beside itself.
cp -f "$root/launcher/src-tauri/icons/game.ico" "$out/engine/leila.ico"

# AMD FidelityFX frame generation DLLs, as engine/build.ps1 fetches them (same tag, same hashes).
fsr_base="https://raw.githubusercontent.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/v2.4.0/Kits/FidelityFX"
while read -r name sum; do
    to="$out/engine/amd/$name"
    if [[ ! -f $to ]] || ! echo "$sum  $to" | sha256sum -c --status; then
        curl -fsSL "$fsr_base/signedbin/$name" -o "$to"
    fi
    echo "$sum  $to" | sha256sum -c --status || { rm -f "$to"; die "$name does not match its expected hash"; }
done <<'EOF'
amd_fidelityfx_loader_dx12.dll e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb
amd_fidelityfx_framegeneration_dx12.dll e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6
EOF
curl -fsSL "$fsr_base/docs/license.md" -o "$out/engine/amd/LICENSE.md"

hash=$(sha256sum "$out/engine/victory.exe" | cut -d' ' -f1)
translator=$(python3 "$here/translator-key.py" "$work")
printf '%s\n%s\n%s' "$base" "$hash" "$translator" >"$out/engine/engine.txt"
cp -f "$root/linux/leila.sh" "$out/leila.sh"
cp -f "$root/linux/leila.conf.example" "$out/leila.conf.example"
chmod +x "$out/leila.sh"
say "Engine ready in $out"

if ((install)); then
    dest=${LEILA_HOME:-$HOME/.local/share/leila}
    mkdir -p "$dest"
    rm -rf "$dest/engine.new"
    cp -r "$out/engine" "$dest/engine.new"
    rm -rf "$dest/engine"
    mv "$dest/engine.new" "$dest/engine"
    cp -f "$out/leila.sh" "$dest/leila.sh"
    cp -f "$out/leila.conf.example" "$dest/leila.conf.example"
    say "Installed into $dest"
    say "Steam: add $dest/engine/victory.exe as a non-Steam game, force Proton, and set its launch options to:"
    printf '  %s -- %%command%%\n' "$dest/leila.sh" >&2
fi
