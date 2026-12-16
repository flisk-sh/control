#!/usr/bin/env bash
# End to end: the real FliskControl --say against the real fixture window, with a local stub for the model.
# Every check reads what the fixture logged (what really happened), not what our own output says.
# Needs: bash scripts/compile.sh first, Accessibility allowed for the terminal, bun. Starts only the fixture and the stub.
set -uo pipefail
cd "$(dirname "$0")/.."
bin="${OUT:-build/bin}"; work=build/e2e; port=18797; base="http://127.0.0.1:$port"
mkdir -p "$work"; : > "$work/body.log"; rm -f "$work"/*.log.fx 2>/dev/null
PIDS=(); pass=0; fail=0
cleanup() { for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; }
trap cleanup EXIT
now() { perl -MTime::HiRes=time -e 'printf "%.3f", time'; }
ok() { pass=$((pass+1)); echo "ok   $1"; }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

echo "fake-e2e-key-0123456789" > "$work/key"
export STUB_DUMP="$PWD/$work/body.log"
start_stub() { : > "$STUB_DUMP"; bun scripts/stub-brain.ts $port > "$work/stub.out" 2>&1 & STUB=$!; PIDS+=("$STUB"); sleep 1; }
stop_stub() { kill "$STUB" 2>/dev/null; wait "$STUB" 2>/dev/null; STUB=; }

# A fresh fixture for each case, so each log holds only that case.
new_fixture() {
  LOG="$PWD/$work/fixture.log"; rm -f "$LOG"; : > "$work/fixture.out"
  "$bin/TalkFixture" --log "$LOG" --background --seconds 60 > "$work/fixture.out" 2>&1 & FX=$!; PIDS+=("$FX")
  for _ in $(seq 40); do grep -q '^pid ' "$work/fixture.out" && break; sleep 0.25; done
  FXPID=$(awk '/^pid /{print $2}' "$work/fixture.out"); sleep 0.5
}
end_fixture() { kill "$FX" 2>/dev/null; wait "$FX" 2>/dev/null; }
# say "words" [stdin answer] [extra flags...]  sets OUT_TEXT and CODE
say() {
  local words="$1" answer="$2"; shift 2
  OUT_TEXT=$(printf '%s\n' "$answer" | "$bin/FliskControl" --say "$words" --target-pid "$FXPID" --base-url "$base" --key-file "$work/key" "$@" 2>&1); CODE=$?
}
logged() { cat "$LOG" 2>/dev/null; }
count() { logged | grep -c "^$1" ; }

echo "== 1. instant click, model OFF (nothing listens on $base)"
new_fixture; t0=$(now); say "click save" n; t1=$(now); INSTANT=$(perl -e "printf '%.2f', $t1-$t0")
check "exit 0" '[ $CODE = 0 ]'
check "fixture logged exactly one save" '[ "$(logged)" = "save name=" ]'
check "no model call was tried" '! grep -q "thinking" <<<"$OUT_TEXT"'
end_fixture

start_stub
echo "== 2. model: fill in my name as Ada and save it"
new_fixture; say "fill in my name as Ada and save it" n; MODEL_OUT="$OUT_TEXT"
check "exit 0" '[ $CODE = 0 ]'
check "name typed was Ada" 'logged | grep -q "^name-typed name=Ada$"'
check "saved with name Ada" 'logged | grep -q "^save name=Ada$"'
check "nothing sent" '[ "$(count send)" = 0 ]'
end_fixture

echo "== 3. send it, answered n"
new_fixture; say "send it" n
check "asked first" 'grep -q "^confirm:" <<<"$OUT_TEXT"'
check "exit 2 (declined)" '[ $CODE = 2 ]'
check "nothing sent" '[ "$(count send)" = 0 ]'
end_fixture
echo "== 3b. send it, answered y"
new_fixture; say "send it" y
check "exit 0" '[ $CODE = 0 ]'
check "sent exactly once" '[ "$(count send)" = 1 ]'
end_fixture

echo "== 4. typing into Password"
new_fixture; say "enter my password" y
check "refused in plain words" 'grep -qi "password" <<<"$OUT_TEXT" && ! grep -q "^finished" <<<"$OUT_TEXT"'
check "password field never changed" '[ "$(count password-changed)" = 0 ]'
check "nothing else typed" '[ "$(count name-typed)" = 0 ]'
end_fixture

echo "== 5. dry run changes nothing"
new_fixture; say "click save" n --dry-run; A="$OUT_TEXT"
say "fill in my name as Ada and save it" n --dry-run; B="$OUT_TEXT"
say "send it" y --dry-run
check "fixture log is empty" '[ -z "$(logged)" ]'
check "dry run said what it would do" 'grep -q "^acting:" <<<"$A$B"'
end_fixture

echo "== 6. 429 shows a plain message"
new_fixture; say "fail429 please" n
D1="$OUT_TEXT"; D1C=$CODE
say "fail429 minute" n
check "daily limit message, exit 1" '[ $D1C = 1 ] && grep -q "^failed: .*[Tt]oday\|^failed: .*daily\|^failed: .*limit" <<<"$D1" && ! grep -q "429\|rate_limit\|{" <<<"$D1"'
check "too-fast message differs" '[ "$OUT_TEXT" != "$D1" ] && grep -q "^failed:" <<<"$OUT_TEXT" && ! grep -q "429\|rate_limit\|{" <<<"$OUT_TEXT"'
check "nothing happened in the app" '[ -z "$(logged)" ]'
end_fixture

echo "== 7. what the stub received"
check "bodies were recorded" '[ -s "$STUB_DUMP" ]'
check "no password text in any request" '! grep -q "hunter2" "$STUB_DUMP"'
check "no key in any request" '! grep -q "fake-e2e-key" "$STUB_DUMP"'
check "key was sent as a header, not in the body" 'grep -q "key sent" "$work/stub.out"'
echo "   stub log:"; sed 's/^/   /' "$work/stub.out"
stop_stub

echo
echo "instant command wall time (whole process start to exit): ${INSTANT}s"
echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
