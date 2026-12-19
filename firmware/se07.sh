#!/bin/bash
set -euo pipefail
image=$(dirname "$(realpath "$0")")/se07-129.6MHz.svf
expected=e6cc5a3ab817a6bed018f29d3672f217878c3fa6c5d3a0c892154dbfc80d18f4
printf '%s  %s\n' "$expected" "$image" | sha256sum -c -
case ${1:---check} in
 --verify) exit 0;;
 --check|--program) ;;
 *) exit 2;;
esac
[[ $EUID != 0 && -x ./pistormflash ]] || { echo 'Run from the Firmware_Writer directory as a non-root user.'; exit 1; }
if pgrep -x emulator >/dev/null; then echo 'Stop emulator first.'; exit 1; else [[ $? == 1 ]] || exit 1; fi
report=$(./pistormflash -c)
printf '%s\n' "$report"
[[ ${report%%,*} == idcode=0x020a10dd && $report != *$'\n'* ]] || { echo 'Expected one EPM240. Stopping.'; exit 1; }
if [[ ${1:---check} != --program ]]; then echo 'EPM240 detected. Check only; no programming.'; exit 0; fi
read -r -p 'Known-good recovery available? Type PROGRAM-SE07 to overwrite EPM240: ' reply
[[ $reply == PROGRAM-SE07 ]] || exit 1
exec ./pistormflash -s "$image"
