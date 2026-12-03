#!/bin/zsh
# Two people edit the same note at once through Stickler Server in its container: Swift (the owner, as
# the Mac would) and Java (an editor, as Android would) type into the same spot. Then the two clients'
# texts and the server's own copy must be identical, and each person's typing must be in one piece.
set -e
cd "${0:A:h}"
out=$(mktemp -d)
export JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
S=swift/.build/debug/spike; J=jvm/build/install/spike/bin/spike
F=../../format/fixtures/notes
NOTE=00000000-0000-4000-8000-000000000004
H=localhost:18080

(cd swift && swift build -q)
../../apps/android/gradlew -q -p jvm installDist
docker build -q -t stickler-server:dev ../../apps/server >/dev/null

docker rm -f stickler-live >/dev/null 2>&1 || true; docker volume rm stickler-live-data >/dev/null 2>&1 || true
docker run -d --name stickler-live -p 18080:8080 -v stickler-live-data:/data -e STICKLER_ALLOW_HTTP=true -e STICKLER_ADVERTISE=false stickler-server:dev >/dev/null
trap "docker rm -f stickler-live >/dev/null; docker volume rm stickler-live-data >/dev/null; rm -rf $out" EXIT
until curl -s $H/api/info >/dev/null; do sleep 0.5; done

# The first account (an admin), then an invite for the second.
link=$(docker logs stickler-live 2>&1 | grep -o '/admin/setup/[A-Za-z0-9_-]*')
curl -s -o /dev/null -c $out/cj -X POST "$H$link" --data-urlencode username=piper --data-urlencode displayName=Piper --data-urlencode password=correct-horse-battery
csrf=$(curl -s -b $out/cj $H/admin | grep -o 'name="csrf" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"//')
code=$(curl -s -b $out/cj -o /dev/null -w '%{redirect_url}' -X POST $H/admin/invites --data-urlencode csrf=$csrf | sed 's/.*invite=//')
json() { python3 -c "import sys,json;print(json.load(sys.stdin)$1)"; }
ALEX=$(curl -s -X POST "$H/api/invites/$code/accept" -H 'content-type: application/json' \
  -d '{"username":"alex","displayName":"Alex","password":"alex-password-1","deviceName":"Alex Pixel","platform":"Android","protocol":1}' | json '["token"]')
PIPER=$(curl -s -X POST $H/api/sessions -H 'content-type: application/json' \
  -d '{"username":"piper","password":"correct-horse-battery","deviceName":"Piper Mac","platform":"macOS","protocol":1}' | json '["token"]')

curl -s -o /dev/null -X POST $H/api/notes -H "authorization: Bearer $PIPER" -H 'content-type: application/json' -d "{\"id\":\"$NOTE\"}"
url=$($S repo-put "ws://$H/api/ws?token=$PIPER" $F/objects.json $NOTE | grep '^automerge:')
curl -s -o /dev/null -X PUT $H/api/notes/$NOTE/shares -H "authorization: Bearer $PIPER" -H 'content-type: application/json' -d '{"username":"alex","role":"editor"}'
echo "Shared with alex as: $(curl -s $H/api/notes -H "authorization: Bearer $ALEX" | json '[0]["role"]')"

echo "== Both typing at once"
$S repo-type "ws://$H/api/ws?token=$PIPER" $url piper $out/swift.txt > $out/swift.log 2>&1 &
s=$!
$J repo-type "ws://$H/api/ws?token=$ALEX" $url alex $out/java.txt > $out/java.log 2>&1 &
j=$!
wait $s || echo "swift exited $?"; wait $j || echo "java exited $?"
echo "-- swift:"; grep typed $out/swift.log; echo "-- java:"; grep typed $out/java.log

# The server's own copy, read back with its documents → note mapping.
docker exec stickler-live stickler-server export piper /tmp/export >/dev/null
docker exec stickler-live cat /tmp/export/Notes/$NOTE.json | json '["text"]' > $out/server.txt
printf '%s\n' "$(cat $out/swift.txt)" > $out/swift.n; printf '%s\n' "$(cat $out/java.txt)" > $out/java.n

echo "== First line on each side"
for x in swift java; do echo "$x:   $(head -1 $out/$x.n)"; done
echo "server: $(head -1 $out/server.txt)"
if cmp -s $out/swift.n $out/java.n && cmp -s $out/swift.n $out/server.txt; then
  echo "SAME: Swift, Java and the server hold the same text ($(wc -c < $out/server.txt | tr -d ' ') bytes)"
else
  echo "DIFFERENT"; diff $out/swift.n $out/java.n | head; diff $out/swift.n $out/server.txt | head; exit 1
fi
# Everything else in the note is as it was.
python3 - $out/server.txt $F/objects.json <<'EOF'
import sys, json, re
got = open(sys.argv[1]).read().rstrip("\n")
want = json.load(open(sys.argv[2]))["text"]
first, rest = want.split("\n", 1)
assert got.endswith("\n" + rest), "the rest of the note changed"
assert got.startswith(first), "the first line's own text changed"
print("ok: the rest of the note is untouched")
EOF
