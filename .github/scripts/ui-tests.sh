#!/bin/bash
# Runs the iPhone UI tests (Apps/UITests) in the background, on a device or
# the `WristNote iPhone` simulator, or one driver step of DriveSteps; or the
# Watch UI test (Apps/WatchUITests) on a Watch, which records and makes a
# paid Note on the paired iPhone:
#
#   .github/scripts/ui-tests.sh device <udid> --env privates/.env [options]
#   .github/scripts/ui-tests.sh simulator [--env privates/.env] [options]
#   .github/scripts/ui-tests.sh watch <udid> --env privates/.env [--out <dir>]
#
#   --env <file>        OPENAI_API_KEY for the key and Note tests (skipped
#                       without it); for a device also ASC_KEY_ID,
#                       ASC_ISSUER_ID and ASC_KEY_PATH (relative to the folder
#                       above the env file's, or absolute), which sign.
#   --only <test>       one test, such as testRecordsANote; --only
#                       testSavesTheOpenAIKey replaces a saved key, which the
#                       other tests keep
#   --drive <step>      a driver step instead of the tests: screen (prints the
#                       accessibility tree, keeps a screenshot) or retry-failed
#   --launch "<args>"   launch arguments for --drive screen, such as
#                       "-openEngineSettings"
#   --out <dir>         DerivedData, result bundle and log (default build/ui-tests)
#
# The key goes from the env file to the iPhone's pasteboard on stdin, never
# on a command line, and the pasteboard is emptied when the run ends. The
# tests paste it, never type it. After the run the script searches the result
# bundle, what xcresulttool reads out of it, the log and DerivedData for the
# key, and fails if it finds it.
set -euo pipefail

usage="usage: ui-tests.sh device <udid> | simulator | watch <udid> [--env <file>] [--only <test>] [--drive screen|retry-failed] [--launch \"<args>\"] [--out <dir>]"
target=${1:?$usage}
shift
scheme=WristNote
case "$target" in
  device | watch)
    udid=${1:?$usage}
    shift
    destination="id=$udid"
    [[ $target == watch ]] && scheme="WristNote Watch App"
    ;;
  simulator)
    udid="WristNote iPhone"
    destination="platform=iOS Simulator,name=$udid"
    ;;
  *)
    echo "$usage" >&2
    exit 64
    ;;
esac

env_file="" only="" drive="" launch="" out=build/ui-tests
while [[ $# -gt 0 ]]; do
  case "$1" in
    --env) env_file=$2 ;;
    --only) only=$2 ;;
    --drive) drive=$2 ;;
    --launch) launch=$2 ;;
    --out) out=$2 ;;
    *)
      echo "$usage" >&2
      exit 64
      ;;
  esac
  shift 2
done

selection=()
[[ -n $only ]] && selection=(-only-testing:"WristNote UITests/WristNoteUITests/$only")
case "$drive" in
  "") ;;
  screen) selection=(-only-testing:"WristNote UITests/DriveSteps/testScreen") ;;
  retry-failed) selection=(-only-testing:"WristNote UITests/DriveSteps/testRetryFailedNotes") ;;
  *)
    echo "$usage" >&2
    exit 64
    ;;
esac

key=""
signing=()
if [[ -n $env_file ]]; then
  env_dir=$(cd "$(dirname "$env_file")" && pwd)
  # shellcheck disable=SC1090
  source "$env_file"
  key=${OPENAI_API_KEY:-}
  if [[ $target != simulator ]]; then
    key_path=${ASC_KEY_PATH:?the env file names no ASC_KEY_PATH}
    # Relative to the repository, as provision-signing.sh reads it.
    [[ $key_path == /* ]] || key_path="$env_dir/../$key_path"
    signing=(
      -allowProvisioningUpdates
      -authenticationKeyPath "$(cd "$(dirname "$key_path")" && pwd)/$(basename "$key_path")"
      -authenticationKeyID "${ASC_KEY_ID:?the env file names no ASC_KEY_ID}"
      -authenticationKeyIssuerID "${ASC_ISSUER_ID:?the env file names no ASC_ISSUER_ID}"
    )
  fi
elif [[ $target != simulator ]]; then
  echo "ui-tests.sh: a device run needs --env, which holds the signing key" >&2
  exit 64
fi
unset OPENAI_API_KEY
# The Watch test needs no key on the pasteboard.
if [[ $target == watch ]]; then
  key=""
  export TEST_RUNNER_WRISTNOTE_WATCH_RECORDING=1
fi

cd "$(dirname "$0")/../.."
mkdir -p "$out"
out=$(cd "$out" && pwd)
result="$out/result.xcresult"
log="$out/xcodebuild.log"
rm -rf "$result"

pasteboard() {
  if [[ $target == device ]]; then
    xcrun devicectl device pasteboard copy --quiet -d "$udid"
  else
    xcrun simctl pbcopy "$udid"
  fi
}

xcodegen generate --quiet
echo "Building into $out/DerivedData"
xcodebuild build-for-testing -scheme "$scheme" -destination "$destination" \
  -derivedDataPath "$out/DerivedData" ${signing[@]+"${signing[@]}"} >"$log" 2>&1 || {
  tail -30 "$log"
  exit 65
}

export TEST_RUNNER_WRISTNOTE_DRIVE=$drive
export TEST_RUNNER_WRISTNOTE_LAUNCH_ARGUMENTS=$launch
# The key test replaces a saved key only when run on its own.
if [[ $only == testSavesTheOpenAIKey ]]; then export TEST_RUNNER_WRISTNOTE_REPLACE_KEY=1; fi
if [[ -n $key ]]; then
  if [[ $target == simulator ]]; then xcrun simctl boot "$udid" 2>/dev/null || true; fi
  printf '%s' "$key" | pasteboard
  trap 'printf "" | pasteboard' EXIT
  export TEST_RUNNER_WRISTNOTE_KEY_ON_PASTEBOARD=1
fi

status=0
xcodebuild test-without-building -destination "$destination" \
  -xctestrun "$(ls "$out/DerivedData/Build/Products/${scheme}_"*.xctestrun)" \
  -resultBundlePath "$result" ${selection[@]+"${selection[@]}"} >>"$log" 2>&1 || status=$?
grep -E "Test Case .*(passed|failed|skipped)|error:|\*\* TEST" "$log" || true
if [[ $drive == screen ]]; then sed -n '/^Attributes: Application/,/^Test Case/p' "$log"; fi

if [[ -n $key ]]; then
  # The result bundle stores compressed, so search what xcresulttool reads out too.
  readout="$out/readout"
  rm -rf "$readout"
  mkdir -p "$readout"
  xcrun xcresulttool get test-results tests --path "$result" >"$readout/tests.json" 2>/dev/null || true
  for test_id in $(python3 -I -c '
import json, sys
def walk(node):
    if node.get("nodeType") == "Test Case": print(node["nodeIdentifier"])
    for child in node.get("children", []): walk(child)
for node in json.load(open(sys.argv[1])).get("testNodes", []): walk(node)
' "$readout/tests.json" 2>/dev/null); do
    xcrun xcresulttool get test-results activities --path "$result" --test-id "$test_id" \
      >"$readout/activities-${test_id//\//-}.json" 2>/dev/null || true
  done
  xcrun xcresulttool get log --path "$result" --type action >"$readout/action.log" 2>/dev/null || true
  xcrun xcresulttool export attachments --path "$result" --output-path "$readout" >/dev/null 2>&1 || true
  # XCTest records typed text by its first 18 characters, so search for those
  # and the key's end as well as the whole key.
  if grep -rqF -e "$key" -e "${key:0:18}" -e "${key: -12}" \
    "$result" "$readout" "$log" "$out/DerivedData"; then
    echo "ui-tests.sh: the OpenAI key is in the run's output under $out" >&2
    exit 70
  fi
  echo "Key check: not in the result bundle, $(find "$readout" -type f | wc -l | tr -d ' ') readout files, the log or DerivedData."
  rm -rf "$readout"
fi
echo "Result bundle: $result"
exit "$status"
