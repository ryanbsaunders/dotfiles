#!/usr/bin/env bash
#
# bin/op hands the service-account token to 1Password's own tool and to nothing
# else. A made-up token and a stand-in for `op` are used; nothing is asked of
# 1Password.
#
# Usage: tests/test_op.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
fail=0
check() { # check NAME WANTED GOT
  if [ "$2" = "$3" ]; then echo "PASS $1"; else
    echo "FAIL $1"; echo "    wanted: $2"; echo "    got:    $3"; fail=1
  fi
}

# the stand-in says which token it was given, and like the real one `run`
# hands its whole environment to the program it starts
mkdir -p "$WORK/real" "$WORK/home/.config/op"
cat > "$WORK/real/op" <<'OP'
#!/usr/bin/env bash
case " $* " in *" run "*)
  while [ "$1" != run ]; do shift; done; shift
  while [ "${1#-}" != "$1" ]; do # its options, and "--"
    [ "$1" != --env-file ] || shift
    shift
  done
  exec "$@" ;;
esac
echo "op got ${OP_SERVICE_ACCOUNT_TOKEN:-nothing}, called with $*"
exit 7
OP
chmod +x "$WORK/real/op"
printf 'made-up\n' > "$WORK/home/.config/op/service-account-token"
ln -s "$ROOT/bin" "$WORK/home/bin" # as on the Mac: ~/bin is a link
run() { env -i HOME="$WORK/home" PATH="$WORK/home/bin:$WORK/real:/usr/bin:/bin" "$@" 2>&1; }

check "op is given the token from the file" \
  "op got made-up, called with read a b" "$(run op read 'a b')"
run op read x > /dev/null; check "its exit code comes back" 7 $?
check "a token that is set already is left alone" \
  "op got mine, called with whoami" "$(run env OP_SERVICE_ACCOUNT_TOKEN=mine op whoami)"
check "what op run starts does not get it" \
  "nothing" "$(run op run --env-file=x -- bash -c 'echo ${OP_SERVICE_ACCOUNT_TOKEN:-nothing}')"
check "nor with options before run" \
  "nothing" "$(run op --debug --account x run --no-masking -- bash -c 'echo ${OP_SERVICE_ACCOUNT_TOKEN:-nothing}')"
run op run bash -c 'echo ${OP_SERVICE_ACCOUNT_TOKEN:-nothing}' > "$WORK/out"; code=$?
check "run without -- starts nothing: it could not be kept from the token" \
  '2 op: put "--" before the command: op run -- COMMAND' "$code $(cat "$WORK/out")"
run op run npm run build -- --watch > "$WORK/out"; code=$?
check "nor when a later -- belongs to the command" \
  '2 op: put "--" before the command: op run -- COMMAND' "$code $(cat "$WORK/out")"
check "an option's value is not taken for the command" \
  "nothing" "$(run op --format json run --env-file .envrc --no-masking -- bash -c 'echo ${OP_SERVICE_ACCOUNT_TOKEN:-nothing}')"
check "help on run needs no token" \
  "nothing" "$(run op run bash -c 'echo ${OP_SERVICE_ACCOUNT_TOKEN:-nothing}' --help)"
check "words with spaces reach what op run starts" \
  "a b|c" "$(run op run -- printf '%s|%s' 'a b' c)"
check "op called by what op run starts has it again" \
  "op got made-up, called with read y" "$(run op run -- op read y)"
mv "$WORK/home/.config/op/service-account-token" "$WORK/gone"
check "without the file op runs without a token" \
  "op got nothing, called with whoami" "$(run op whoami)"
rm "$WORK/real/op"
run op whoami > "$WORK/out"; code=$?
check "without 1Password's tool it says so" \
  "127 op: 1Password's own op is not on the PATH" "$code $(cat "$WORK/out")"

exit $fail
