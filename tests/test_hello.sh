#!/usr/bin/env bash
# `planetai hello` (docs/SPEC_hello.md §5): it shows what goes public, sends nothing on a no, and on a yes opens one
# pull request that adds this node to registry.json, or replaces it, keeping its history. curl and gh are stubs; git
# is real, pushing to a bare repo standing in for the fork.
set -uo pipefail
cd "$(dirname "$0")/.."
REPO="$PWD"; fails=0
ok(){ echo "  ok   $1"; }; bad(){ echo "  FAIL $1"; fails=$((fails+1)); }

D="$(mktemp -d)"; mkdir -p "$D/node/bin" "$D/stub"
printf 'NODE_NAME=mahon1\nNODE_CITY=Mahon\nAPP_PORT=8080\n' > "$D/node/.env"
cp "$REPO/bin/planetai" "$D/node/bin/planetai"
cat > "$D/stub/curl" <<S
#!/bin/sh
case "\$*" in
  *4243/health*) [ -e "$D/bridge" ] && printf '{"ok": true, "address": "%s"}' "\$(cat "$D/bridge")" || exit 7;;
  *4243/hello*) cat > "$D/hellosent"; cat "$D/answer";;
  *4243/inbox*) cat "$D/inbox";;
  */registry.json*) [ -e "$D/listed" ] && cat "$D/listed" || echo '{"nodes": []}';;
  */sensors*) echo '[{"sensor_id": "sck-1", "source": "smartcitizen"}, {"sensor_id": "om", "source": "open-meteo"}, {"sensor_id": "sck-2", "source": "smartcitizen"}]';;
  */ground/meta*) echo '{"on_disk": {"vector": true, "drone": false, "imagery": true}}';;
  *) if [ -e "$D/key" ]; then echo '{"node": "mahon1", "position": "cell", "lat": 39.889, "lon": 4.265, "cell": {"id": "8839a1b2c3fffff", "res": 8}, "node_id": "cc5gqlek2e2rhfy6", "node_key": "0EqyMnQrtKs6E2i9RhXk5tAiSrcaAWuvhSCjMsl3hzc="}';
     else echo '{"node": "mahon1", "position": "cell", "lat": 39.889, "lon": 4.265, "cell": {"id": "8839a1b2c3fffff", "res": 8}}'; fi;;
esac
S
# fabcity's main is a bare repo: an old commit that still lists a node since gone, then today's registry. The fork
# stops at the old one. #365 was cut from such a fork and undid every entry merged after it.
git init -q --bare -b main "$D/upstream.git"
( g="$(mktemp -d)" && cd "$g" && git init -q \
  && python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); r["nodes"].append({"name": "gone"}); print(json.dumps(r))' \
       "$REPO/registry.json" > registry.json \
  && git add . && git -c user.name=t -c user.email=t@t commit -qm old && git push -q "$D/upstream.git" HEAD:refs/tags/old \
  && cp "$REPO/registry.json" . && git -c user.name=t -c user.email=t@t commit -qam today && git push -q "$D/upstream.git" HEAD:main && rm -rf "$g" )
# gh: logged in; a fork is a bare repo whose main is the old commit; sync fast-forwards it; the PR is recorded, not sent
cat > "$D/stub/gh" <<S
#!/bin/sh
case "\$1 \$2" in
  "auth status") exit 0;;
  "repo fork") git clone -q --bare "$D/upstream.git" "$D/fork.git" && git --git-dir="$D/fork.git" update-ref refs/heads/main old \\
      && git clone -q "$D/fork.git" planetai-node 2>/dev/null;;
  "repo sync") git --git-dir="$D/fork.git" fetch -q "$D/upstream.git" main:main;;
  "api user") echo someone;;
  "pr create") echo "\$@" > "$D/pr";;
esac
S
chmod +x "$D/stub/curl" "$D/stub/gh"
run() { PATH="$D/stub:/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin" PLANETAI_HOME="$D/node" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
        GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t python3 "$REPO/tests/pty_run.py" "$@" -- bash "$D/node/bin/planetai" hello 2>&1; }

echo "hello: what goes public is shown first, and a yes opens one pull request"

out="$(run "Mahon, Menorca, ES" "Lucas" "" n)"
[[ "$out" == *"8839a1b2c3fffff"* && "$out" == *"39.889"* ]] && ok "the cell and its centre are shown before anything is sent" || bad "the entry was not shown: $out"
[[ "$out" == *"sources   open-meteo, openstreetmap, sentinel-2, smartcitizen"* && "$out" != *"sck-1"* ]] \
  && ok "sources are every source the node reads and the map it keeps, by name, never a kit id" || bad "sources wrong: $out"
[[ ! -e "$D/pr" && ! -d "$D/fork.git" ]] && ok "a no sends nothing" || bad "a no forked or opened a pull request"

# no terminal at all (a script, cron): the prompts read nothing, and nothing leaves without a typed yes
out="$(PATH="$D/stub:/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin" PLANETAI_HOME="$D/node" python3 -c 'import os, subprocess, sys; os.setsid(); sys.exit(subprocess.call(sys.argv[1:], stdin=subprocess.DEVNULL))' bash "$D/node/bin/planetai" hello 2>&1)"
[[ ! -e "$D/pr" && ! -d "$D/fork.git" && "$out" == *"no terminal to answer from"* ]] && ok "with no terminal, hello sends nothing" || bad "a run with no terminal sent: $out"

out="$(run "Mahon, Menorca, ES" "Lucas" "" y)"
[[ -e "$D/pr" ]] && grep -q -- "--repo fabcity/planetai-node" "$D/pr" && ok "a yes opens the pull request on fabcity/planetai-node" || bad "no pull request: $out"
reg="$(git --git-dir="$D/fork.git" show "$(git --git-dir="$D/fork.git" for-each-ref --format='%(refname)' refs/heads/hello-mahon1-*)":registry.json)"
printf '%s' "$reg" | python3 -c '
import json, sys
r = json.load(sys.stdin)["nodes"]
m = [n for n in r if n["name"] == "mahon1"]
assert len(m) == 1 and m[0]["operator"] == "Lucas" and m[0]["place"] == "Mahon, Menorca, ES", m
assert m[0]["lat"] == 39.889 and "contact" not in m[0], m
assert any(n["name"] == "bayu-ungasan" for n in r), "the other nodes stay"
' && ok "the branch adds mahon1 once, with no contact when none was given, and keeps the others" || bad "registry.json on the branch is wrong"
printf '%s' "$reg" | python3 -c '
import json, sys
r = [n for n in json.load(sys.stdin)["nodes"] if n["name"] != "mahon1"]
assert r == json.load(open(sys.argv[1]))["nodes"], r
' "$REPO/registry.json" && ok "the branch starts from fabcity main, not from an old fork" || bad "the branch was cut from the fork's stale list"

# already listed: the list's words are the defaults, and the same entry again sends nothing (12 Oct 2026: node #1's
# hello offered "bali" and an empty operator while the list said "Ungasan, Badung, Bali, ID" and who runs it)
rm -rf "$D/pr" "$D/fork.git"
echo '{"nodes": [{"name": "mahon1", "place": "Mahon, Menorca, ES", "operator": "Lucas", "cell": "8839a1b2c3fffff",
  "since": "2026-09", "sources": ["open-meteo", "openstreetmap", "sentinel-2", "smartcitizen"], "parent": null, "contact": "l@x.es"}]}' > "$D/listed"
out="$(run "" "" "")"
[[ "$out" == *"already listed, since 2026-09"* && "$out" == *"[Mahon, Menorca, ES]"* && "$out" == *"[Lucas]"* && "$out" == *"[l@x.es]"* ]] \
  && ok "a listed node is told so, and its listed place, operator and contact are the defaults" || bad "the listing was not offered: $out"
[[ "$out" == *"Nothing to send"* && ! -e "$D/pr" && ! -d "$D/fork.git" ]] && ok "the same entry again sends nothing" || bad "an unchanged listing was sent again: $out"

# a node that got its key after it was listed: the key is news, and the entry carries the id (docs/SPEC_identity.md §6)
touch "$D/key"
out="$(run "" "" "" n)"
[[ "$out" == *"id        cc5gqlek2e2rhfy6"* && "$out" != *"Nothing to send"* ]] && ok "a key the list does not have yet is sent, with its id" || bad "the new key was not offered: $out"
rm -f "$D/key"

out="$(run "" "" "new@x.es" n)"
[[ "$out" == *"since     2026-09"* && "$out" == *"new@x.es"* && ! -e "$D/pr" ]] \
  && ok "a changed listing keeps the month it was first listed, and a no still sends nothing" || bad "since was reset: $out"

# #367 was titled "list bayu-ungasan" for a node listed since September, and read as a new node
out="$(run "" "" "new@x.es" y)"
grep -q "registry: update mahon1" "$D/pr" 2>/dev/null && ok "a listed node's pull request says update, not list" || bad "a listed node's title: $(cat "$D/pr" 2>/dev/null) $out"

# step 4 (docs/SPEC_hub.md §9): with this node's bridge up and an inbox on the list, hello goes over Reticulum and gh is
# not asked; on the inbox's own node, --inbox lists what arrived and opens the pull request for the one the keeper picks
rm -rf "$D/pr" "$D/fork.git"; rm -f "$D/key"
echo '{"inbox": "1b4f76404c56eba4864090aa33a28f35", "nodes": []}' > "$D/listed"
echo aaaa1111aaaa1111aaaa1111aaaa1111 > "$D/bridge"
echo '{"sent": true, "answer": "received: a person reads it before it is listed"}' > "$D/answer"
out="$(run "Mahon, Menorca, ES" "Lucas" "" n)"
[[ ! -e "$D/hellosent" && ! -e "$D/pr" ]] && ok "over Reticulum too, a no sends nothing" || bad "a no sent something: $out"
out="$(run "Mahon, Menorca, ES" "Lucas" "" y)"
[[ "$out" == *"the inbox answered: received: a person reads it before it is listed"* && ! -e "$D/pr" && ! -d "$D/fork.git" ]] \
  && ok "a yes sends the entry to the inbox over Reticulum, and gh is not asked" || bad "not sent over Reticulum: $out"
python3 -c '
import json, sys
b = json.load(open(sys.argv[1]))
assert b["inbox"] == "1b4f76404c56eba4864090aa33a28f35" and b["entry"]["name"] == "mahon1" and b["entry"]["operator"] == "Lucas", b
' "$D/hellosent" && ok "the bridge is handed the inbox and the entry as it was shown" || bad "the bridge got the wrong hello: $(cat "$D/hellosent" 2>/dev/null)"
echo '{"sent": false, "answer": null}' > "$D/answer"; rm -f "$D/hellosent"
out="$(run "Mahon, Menorca, ES" "Lucas" "" y)"
[[ "$out" == *"no way to the inbox yet"* && ! -e "$D/pr" ]] && ok "a bridge with no way to the inbox says so, and opens no pull request" || bad "$out"

runi() { PATH="$D/stub:/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin" PLANETAI_HOME="$D/node" GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t \
         GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t python3 "$REPO/tests/pty_run.py" "$@" -- bash "$D/node/bin/planetai" hello --inbox 2>&1; }
echo 1b4f76404c56eba4864090aa33a28f35 > "$D/bridge"; rm -f "$D/hellosent"
echo '{"inbox": [{"from": "ee55ee55ee55ee55ee55ee55ee55ee55", "at": 1795560000, "entry": {"name": "oulu-1", "place": "Oulu, FI",
  "cell": "8808a6c4a5fffff", "lat": 65.01, "lon": 25.47, "scale": "community", "operator": "Lars", "sources": ["smartcitizen"],
  "since": "2026-11", "parent": null}}]}' > "$D/inbox"
out="$(runi "")"
[[ "$out" == *"oulu-1"* && "$out" == *"Oulu, FI"* && "$out" == *"not listed"* && "$out" == *"nothing sent"* && ! -e "$D/pr" ]] \
  && ok "--inbox lists what arrived, and Enter opens nothing" || bad "--inbox listing: $out"
out="$(runi 1 y)"
grep -q "registry: list oulu-1" "$D/pr" 2>/dev/null && grep -q "Sent over Reticulum by oulu-1" "$D/pr" \
  && ok "the keeper's pick opens the pull request, saying it came over Reticulum" || bad "no pull request for the pick: $(cat "$D/pr" 2>/dev/null) $out"
git --git-dir="$D/fork.git" show "$(git --git-dir="$D/fork.git" for-each-ref --format='%(refname)' refs/heads/hello-oulu-1-*)":registry.json \
  | python3 -c 'import json, sys; r = json.load(sys.stdin); assert [n for n in r["nodes"] if n["name"] == "oulu-1"][0]["operator"] == "Lars" and r["inbox"], r' \
  && ok "the branch adds the entry as it arrived, and keeps the inbox" || bad "registry.json on the inbox branch is wrong"

[[ "$fails" == 0 ]] || { rm -rf "$D"; exit 1; }
rm -rf "$D"
