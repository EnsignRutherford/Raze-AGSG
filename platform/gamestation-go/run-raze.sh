#!/bin/sh
# Atari GameStation Go launcher for Raze.
#
#   run-raze.sh [--launcher [--debug | --debug-log FILE] --] [-j DIR | --data-dir DIR] [raze arguments...]
#
# -j DIR / --data-dir DIR   make DIR the current directory (Raze searches "." for
#                           game data) and let Raze auto-detect the game there.
# Any other arguments are passed to raze unchanged (e.g. -iwad, -gamegrp, -file).

usage() {
    printf 'Usage: %s [--launcher [--debug | --debug-log /path/to/log] --] [-j DIRECTORY | --data-dir DIRECTORY] [raze arguments...]\n' "$0" >&2
}

debug=0
input_log=${RAZE_GSG_INPUT_LOG:-}
if [ -n "${RAZE_GSG_INPUT_DEBUG:-}" ] && [ "${RAZE_GSG_INPUT_DEBUG}" != 0 ]; then
    debug=1
fi

if [ "${1:-}" = "--launcher" ]; then
    shift
    launcher_delimiter=0
    while [ "$#" -gt 0 ]; do
        case $1 in
            --debug)
                debug=1
                shift
                ;;
            --debug-log)
                if [ "$#" -lt 2 ]; then
                    usage
                    exit 64
                fi
                debug=1
                input_log=$2
                shift 2
                ;;
            --)
                shift
                launcher_delimiter=1
                break
                ;;
            *)
                usage
                exit 64
                ;;
        esac
    done
    if [ "$launcher_delimiter" -ne 1 ]; then
        usage
        exit 64
    fi
fi

package_dir=$(CDPATH= cd "$(dirname "$0")" && pwd) || {
    printf 'Cannot resolve package directory: %s\n' "$(dirname "$0")" >&2
    exit 70
}
lib_dir=$package_dir/lib
controller_config_file=$package_dir/gamecontrollerdb.txt
executable=$package_dir/raze

# Touch this file to write an input/debug log next to it on every launch.
debug_flag_file=$package_dir/gsg-debug
if [ -f "$debug_flag_file" ]; then
    debug=1
    input_log=${input_log:-$package_dir/gsg-input.log}
fi

# Docked HDMI: reset the connector and route audio to HDMI, like the other ports.
for connector in /sys/class/drm/card*-HDMI-* /sys/class/drm/card*-DP-* \
    /sys/class/drm/card*-DisplayPort-* /sys/class/drm/card*-DVI-* \
    /sys/class/drm/card*-VGA-*; do
    if [ -r "$connector/status" ] && [ "$(cat "$connector/status")" = connected ]; then
        printf 'External display detected at %s\n' "$connector" >&2
        if ! {
            printf off >"$connector/status"
            printf on >"$connector/status"
            printf detect >"$connector/status"
        }; then
            printf 'Warning: could not reset external display connector %s\n' "$connector" >&2
        fi
        AUDIODEV=hdmi
        export AUDIODEV
        if command -v alsactl >/dev/null 2>&1 && [ -r /sdcard/asound.state ]; then
            alsactl restore -f /sdcard/asound.state >/dev/null 2>&1 \
                || printf 'Warning: alsactl restore failed\n' >&2
        fi
        ALSA_CARD=0
        ALSA_DEVICE=1
        export ALSA_CARD ALSA_DEVICE
        break
    fi
done

if [ -n "${LD_LIBRARY_PATH:-}" ]; then
    LD_LIBRARY_PATH=$lib_dir:$LD_LIBRARY_PATH
else
    LD_LIBRARY_PATH=$lib_dir
fi
export LD_LIBRARY_PATH

# The package controller database always wins over an inherited (possibly
# partial) SDL_GAMECONTROLLERCONFIG.
if [ ! -r "$controller_config_file" ]; then
    printf 'Cannot read controller mapping: %s\n' "$controller_config_file" >&2
    exit 70
fi
# SDL splits this variable on newlines only; a semicolon join corrupts every
# mapping after the first.
SDL_GAMECONTROLLERCONFIG=$(sed -e 's/\r$//' -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' \
    "$controller_config_file")
if [ -z "$SDL_GAMECONTROLLERCONFIG" ]; then
    printf 'Controller mapping is empty: %s\n' "$controller_config_file" >&2
    exit 70
fi
export SDL_GAMECONTROLLERCONFIG

# Keep settings, saves and screenshots inside the package.
HOME=$package_dir/home
export HOME
mkdir -p "$HOME" 2>/dev/null

game_dir=${RAZE_DATA_DIR:-}
case ${1:-} in
    -j|--data-dir|--data_dir|-game_dir)
        if [ "$#" -lt 2 ] || [ -z "$2" ]; then
            printf '%s: %s requires a non-empty directory.\n' "$0" "$1" >&2
            usage
            exit 64
        fi
        game_dir=$2
        shift 2
        ;;
esac

if [ -n "$game_dir" ]; then
    cd "$game_dir" || {
        printf 'Cannot enter game directory: %s\n' "$game_dir" >&2
        exit 70
    }
else
    cd "$package_dir" || {
        printf 'Cannot enter package directory: %s\n' "$package_dir" >&2
        exit 70
    }
fi

# The Mali KMSDRM stack needs a native-size fullscreen window; Raze's default
# 80%-size windowed mode (e.g. 819x480) crashes inside libMali.
case " $* " in
    *" +vid_fullscreen "*) ;;
    *) set -- +vid_fullscreen 1 "$@" ;;
esac

# Avoid the interactive game picker unless explicitly asked for.
case " $* " in
    *" -setup "*|*" -nosetup "*) ;;
    *) set -- -nosetup "$@" ;;
esac

if [ "$debug" -eq 1 ]; then
    RAZE_GSG_INPUT_DEBUG=1
    export RAZE_GSG_INPUT_DEBUG
    if [ -z "$input_log" ]; then
        input_log=/tmp/runtime-$(id -u)/raze-gsg-input.log
    fi
    input_dir=$(dirname "$input_log")
    mkdir -p "$input_dir" 2>/dev/null
    : > "$input_log" 2>/dev/null || {
        printf 'Cannot open input debug log %s\n' "$input_log" >&2
        exit 73
    }
    {
        printf 'GSGDBG launcher: package=%s\n' "$package_dir"
        printf 'GSGDBG launcher: cwd=%s\n' "$(pwd)"
        printf 'GSGDBG launcher: args=%s\n' "$*"
        printf 'GSGDBG launcher: SDL_GAMECONTROLLERCONFIG lines=%s\n' \
            "$(printf '%s\n' "$SDL_GAMECONTROLLERCONFIG" | wc -l)"
    } >>"$input_log"
    exec "$executable" "$@" >>"$input_log" 2>&1
fi

exec "$executable" "$@"
