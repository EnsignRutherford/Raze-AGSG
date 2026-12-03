#!/usr/bin/env bash
# Stages the Raze package for Atari GameStation Go and validates the ELF closure.
# Usage: stage.sh <work-dir> <output-dir>

set -euo pipefail

work="${1:?usage: stage.sh <work-dir> <output-dir>}"
out="${2:?usage: stage.sh <work-dir> <output-dir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../.." && pwd)"
SDK="${SYSROOT:-/mnt/d/Development/SDKs/gamestation-go-dice-stretch-armhf}"
LEGACY="${LEGACY_SYSROOT:-/home/lebla/armhf-stretch-sysroot}"
LEGACY_CXX="${LEGACY_CXX_ROOT:-$LEGACY/opt/mame-gcc8/usr}"
READELF="${READELF:-arm-linux-gnueabihf-readelf}"
db="${GAMECONTROLLERDB:-$root/../gamecontrollerdb.txt}"

die() { echo "stage: $*" >&2; exit 1; }

rm -rf "$out"
mkdir -p "$out/lib" "$out/soundfont"
cp "$work/build/raze" "$out/raze"
cp "$work/build/raze.pk3" "$out/raze.pk3"
cp "$root/soundfont/raze.sf2" "$out/soundfont/raze.sf2"
cp "$here/run-raze.sh" "$out/run-raze.sh"
cp "$db" "$out/gamecontrollerdb.txt"
cp "$root/README.md" "$out/README.md"
[[ -f "$root/LICENSE" ]] && cp "$root/LICENSE" "$out/LICENSE" || true
sed -i 's/\r$//' "$out/run-raze.sh"
chmod 755 "$out/raze" "$out/run-raze.sh"

search_dirs=(
    "$work/toolchain/prefix/lib"
    "$work/openal-build"
    "$LEGACY_CXX/lib/arm-linux-gnueabihf"
    "$SDK/runtime"
    "$LEGACY/lib/arm-linux-gnueabihf"
    "$LEGACY/usr/lib/arm-linux-gnueabihf"
)

is_baseline() {
    case $1 in
        ld-linux-armhf.so.3|libc.so.6|libdl.so.2|libm.so.6|libpthread.so.0|librt.so.1) return 0 ;;
    esac
    return 1
}

needed() { "$READELF" -d "$1" | awk '/\(NEEDED\)/ { gsub(/\[|\]/, "", $NF); print $NF }'; }

find_lib() {
    local d
    for d in "${search_dirs[@]}"; do
        [[ -e "$d/$1" ]] && { readlink -f "$d/$1"; return 0; }
    done
    return 1
}

# OpenAL is dlopen()ed at run time; stage it explicitly (soname libopenal.so.1).
cp -L "$work/openal-build/libopenal.so.1" "$out/lib/libopenal.so.1"

queue=("$out/raze" "$out/lib/libopenal.so.1")
declare -A seen=()
while ((${#queue[@]})); do
    f=${queue[0]}; queue=("${queue[@]:1}")
    [[ -n "${seen[$f]:-}" ]] && continue
    seen[$f]=1
    hdr="$("$READELF" -h "$f")"
    grep -Eq 'Machine:[[:space:]]+ARM' <<<"$hdr" || die "not ARM: $f"
    grep -Eq 'Flags:.*hard-float' <<<"$hdr" || die "not hard-float: $f"
    while read -r l; do
        [[ -n "$l" ]] || continue
        is_baseline "$l" && continue
        if [[ ! -e "$out/lib/$l" ]]; then
            src="$(find_lib "$l")" || die "cannot resolve $l"
            cp -L "$src" "$out/lib/$l"
        fi
        queue+=("$out/lib/$l")
    done < <(needed "$f")
done

# libasound is dlopen()ed by OpenAL.
[[ -e "$out/lib/libasound.so.2" ]] || cp -L "$(find_lib libasound.so.2)" "$out/lib/libasound.so.2"

"$READELF" -h "$out/raze" | grep -E 'Class|Machine|Type|Flags'
"$READELF" -l "$out/raze" | grep -F 'Requesting program interpreter'
echo "staged: $out"
ls -l "$out" "$out/lib"
