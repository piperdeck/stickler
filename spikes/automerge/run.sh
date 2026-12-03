#!/bin/zsh
# Runs the whole Automerge spike: both bindings round-trip every fixture, load each other's documents,
# merge concurrent edits, then pass a note through an automerge-repo server. See README.md.
set -e
cd "${0:A:h}"
root=../..
fixtures=$root/format/fixtures/notes
out=$(mktemp -d)
jbr="/Applications/Android Studio.app/Contents/jbr/Contents/Home"
[ -z "$JAVA_HOME" ] && [ -d "$jbr" ] && export JAVA_HOME="$jbr"

(cd swift && swift build -q)
$root/apps/android/gradlew -q -p jvm installDist
(cd server && npm install --silent --no-audit --no-fund)
S=swift/.build/debug/spike
J=jvm/build/install/spike/bin/spike

echo "== Swift round trip";            $S roundtrip $fixtures $out
echo "== JVM round trip";              $J roundtrip $fixtures $out
echo "== JVM loads Swift's documents"; $J load $fixtures $out
echo "== Swift loads JVM's documents"; $S load $fixtures $out
echo "== Concurrent edits";            $J edit $out && $S merge $out
echo "== Folds as cursors, across bindings"; $S folds $out && $J folds $out && $S folds $out

echo "== Through an automerge-repo server"
(cd server && DATA=$out/server PORT=3031 node server.mjs > $out/server.log 2>&1) &
server=$!
trap "kill $server 2>/dev/null" EXIT
sleep 1
url=$($S repo-put ws://localhost:3031 $fixtures/objects.json | grep '^automerge:')
$J repo-get ws://localhost:3031 $url $fixtures/objects.json
$S repo-get ws://localhost:3031 $url "from Java ☕"
echo "server log: $out/server.log"
