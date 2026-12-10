#!/usr/bin/env bash
# The doctor's hub line when presence is on and the node dials no hub (ungasan-home, 28 Nov 2026: a hand-written block
# to an old address, every check green, nobody heard it). Runs the real presence_unheard() lifted out of bin/planetai.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
sed -n '/^reticulum_hub_on() {/p;/^presence_unheard() {/,/^}$/p' bin/planetai > "$d/fn.sh"
grep -q enable_transport "$d/fn.sh" || { echo "  FAIL could not lift presence_unheard() out of bin/planetai"; exit 1; }
run() {  # $1 = presence on (1/0), $2 = the config's text
  printf '%b' "$2" > "$d/config"; P="$1" bash -c "source '$d/fn.sh'; presence_on() { echo \"\$P\"; }; presence_unheard '$d/config'" && echo yes || echo no
}
fail=0
check() { [[ "$1" == "$2" ]] && echo "  ok  $3" || { echo "  FAIL $3: got '$1', expected '$2'"; fail=1; }; }
check "$(run 1 '[interfaces]\n  [[Hub bayu-ungasan]]\n    type = TCPClientInterface\n')" yes "presence on, an old hand-written block: unheard"
check "$(run 1 '[interfaces]\n  [[Fab City hub]]\n    type = PipeInterface\n')"           no  "presence on, the Fab City hub block: heard"
check "$(run 1 '[reticulum]\n  enable_transport = Yes\n')"                             no  "presence on, a hub itself: heard"
check "$(run 0 '[interfaces]\n')"                                                      no  "presence off: nothing to say"
[[ $fail -eq 0 ]] && echo "presence unheard: ok"
exit $fail
