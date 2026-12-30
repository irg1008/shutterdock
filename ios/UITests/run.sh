#!/bin/bash
# Runs screen tests one after another on a small iPhone, where a layout breaks first, each on a fresh copy of one prepared simulator, so none sees another's photos.
# Needs the app built for testing in ScreensTest.xctestproducts. Run it from the ios folder: UITests/run.sh testVideo ...
python3 -m venv /tmp/venv && /tmp/venv/bin/pip install -q pillow
clean=$(xcrun simctl create clean "iPhone 13 mini")
# A new simulator prepares Photos on first use, which can hold up its permission box for minutes.
prepare() {
  xcrun simctl bootstatus "$1" -b > /dev/null
  xcrun simctl launch "$1" com.apple.mobileslideshow
  sleep 10
}
prepare "$clean"
xcrun simctl shutdown "$clean"

xcrun simctl list runtimes
# Newer ones can ignore the pretend App Store, so buying is tested on iOS 26.2, or on 27.0 where that is the oldest.
older=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-(26-2|27-0)$' | sort | head -1)
failed=()
run() {
  local test=$1
  echo "::group::$test"
  start=$SECONDS
  : > /tmp/fakes.log
  # The simulator's own photos look better in pictures of the app than drawings do.
  photos=""
  [[ "$test" = testReadme* ]] && photos=$(find ~/Library/Developer/CoreSimulator/Devices/"$clean"/data/Media/DCIM -name '*.JPG' -print -quit) && photos=$(dirname "$photos") && ls "$photos"
  PHOTOS=$photos /tmp/venv/bin/python Tests/fake_cameras.py > /tmp/fakes.log 2>&1 &
  fakes=$!
  for _ in $(seq 60); do grep -q ready /tmp/fakes.log && break; sleep 1; done
  if [ -n "$older" ] && [ "$test" = testPro ]; then
    device=$(xcrun simctl create "$test" "iPhone 13 mini" "$older")
    prepare "$device"
  elif [[ "$test" = testReadme* ]]; then
    # Pictures for the App Store, which wants the largest iPhone and makes the others from it.
    device=$(xcrun simctl create "$test" "${STORE_PHONE:-iPhone 17 Pro Max}")
    prepare "$device"
    # Left open, Photos puts a way back to itself in the status bar.
    xcrun simctl terminate "$device" com.apple.mobileslideshow
    xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  else
    device=$(xcrun simctl clone "$clean" "$test")
  fi
  xcrun simctl bootstatus "$device" -b > /dev/null
  # Where the app is stuck, if it is: what each of its threads does, once a minute.
  mkdir -p "screenshots/$test"
  (n=0; while sleep 60; do n=$((n + 1)); sample Sunpier 1 -file "screenshots/$test/threads-$n.txt" > /dev/null 2>&1; done) &
  watcher=$!
  walk() {
    rm -rf "$test.xcresult"
    # Xcode sometimes hangs for good, which would use up the time of all other tests. The longest one takes 7 minutes.
    (sleep 900; echo "$test hung and was stopped"; pkill -f "only-testing:SunpierUITests/ScreensTest/$test") &
    local limit=$! result
    xcodebuild test-without-building -quiet -testProductsPath ScreensTest.xctestproducts \
      -destination "id=$device" -resultBundlePath "$test.xcresult" \
      -only-testing:"SunpierUITests/ScreensTest/$test" 2>&1 | tee "/tmp/$test.log"
    result=${PIPESTATUS[0]}
    kill "$limit" 2> /dev/null
    return "$result"
  }
  # The log only names the test, so this adds the line that failed.
  why() { xcrun xcresulttool get test-results test-details --path "$test.xcresult" --test-id "ScreensTest/$test()" | grep '"lineNumber"' | sort -u | sed 's/^/WHY /'; }
  # A busy simulator sometimes can't start any app at all. Only then the test gets a second chance.
  walk || { grep -q "Simulator device failed to launch" "/tmp/$test.log" && echo "$test couldn't start, once more" && walk; } || {
    failed+=("$test")
    why
    # What the app said, and what Photos complained about inside it.
    xcrun simctl spawn "$device" log show --last 6m --info --style compact --predicate \
      'subsystem == "com.sunpier.app" OR (process == "Sunpier" AND subsystem CONTAINS "photo" AND messageType == error)' | tail -80 | sed 's/^/LOG /'
  }
  xcrun xcresulttool export attachments --path "$test.xcresult" --output-path "screenshots/$test"
  [ "$test" = testLaunchTime ] && xcrun xcresulttool get test-results metrics --path "$test.xcresult"
  kill "$fakes" "$watcher"; wait "$fakes" "$watcher" 2> /dev/null
  xcrun simctl delete "$device"
  cat /tmp/fakes.log
  echo "::endgroup::"
  echo "$test took $((SECONDS - start)) s"
}
for test in "$@"; do run "$test"; done

# A simulated finger sometimes gets lost. What fails twice on fresh simulators is a real problem.
again=("${failed[@]}")
failed=()
for test in "${again[@]}"; do
  echo "::warning::$test failed the first time and runs once more"
  mv "screenshots/$test" "screenshots/$test-first"
  run "$test"
done

for test in "${failed[@]}"; do
  echo "error: $test failed"
  xcrun xcresulttool get test-results summary --path "$test.xcresult" | grep failureText | sed 's/^/error: /'
done
[ ${#failed[@]} -eq 0 ] && exit 0
for report in ~/Library/Logs/DiagnosticReports/Sunpier-*.ips; do
  [ -e "$report" ] || break
  python3 - "$report" <<'END'
import json, sys
report = json.loads(open(sys.argv[1]).read().split("\n", 1)[1])
print("CRASH", report.get("exception"), report.get("asi"))
thread = next(t for t in report["threads"] if t.get("triggered"))
for frame in thread["frames"][:25]:
    print("  CRASH", frame.get("symbol"), frame.get("sourceFile"), frame.get("sourceLine"))
END
done
exit 1
