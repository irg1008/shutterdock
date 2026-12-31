#!/bin/bash
# Runs screen tests on a small iPhone, where a layout breaks first. They share a simulator and one start of Xcode, which alone takes 2 minutes.
# Each test starts the app as if it were new (see TestRun.swift). What fails runs once more, alone and on a simulator of its own.
# Needs the app built for testing in ScreensTest.xctestproducts. Run it from the ios folder: UITests/run.sh testVideo ...
python3 -m venv /tmp/venv && /tmp/venv/bin/pip install -q pillow
xcrun simctl list runtimes
# Newer ones can ignore the pretend App Store, so buying is tested on iOS 26.2.
older=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-26-2$' | tail -1)

# Runs the named tests on a new simulator, in one go. Those that didn't pass end up in $failed.
run() {
  local name=$1 start=$SECONDS device photos="" fakes watcher limit
  [ $# -gt 1 ] && name=together
  echo "::group::$*"
  if [ -n "$older" ] && [ "$name" = testPro ]; then
    device=$(xcrun simctl create "$name" "iPhone 13 mini" "$older")
  elif [[ "$name" = testReadme* ]]; then
    # Pictures for the App Store, which wants the largest iPhone and makes the others from it.
    device=$(xcrun simctl create "$name" "${STORE_PHONE:-iPhone 17 Pro Max}")
  else
    device=$(xcrun simctl create "$name" "iPhone 13 mini")
  fi
  # A new simulator prepares Photos on first use, which can hold up its permission box for minutes.
  xcrun simctl bootstatus "$device" -b > /dev/null
  xcrun simctl launch "$device" com.apple.mobileslideshow
  sleep 10
  if [[ "$name" = testReadme* ]]; then
    # Left open, Photos puts a way back to itself in the status bar.
    xcrun simctl terminate "$device" com.apple.mobileslideshow
    xcrun simctl status_bar "$device" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
    # The simulator's own photos look better in pictures of the app than drawings do.
    photos=$(dirname "$(find ~/Library/Developer/CoreSimulator/Devices/"$device"/data/Media/DCIM -name '*.JPG' -print -quit)")
    ls "$photos"
  fi
  : > /tmp/fakes.log
  PHOTOS=$photos /tmp/venv/bin/python Tests/fake_cameras.py > /tmp/fakes.log 2>&1 &
  fakes=$!
  for _ in $(seq 60); do grep -q ready /tmp/fakes.log && break; sleep 1; done
  # Where the app is stuck, if it is: what each of its threads does, once a minute.
  mkdir -p "screenshots/$name"
  (n=0; while sleep 60; do n=$((n + 1)); sample Sunpier 1 -file "screenshots/$name/threads-$n.txt" > /dev/null 2>&1; done) &
  watcher=$!
  echo "The simulator was ready after $((SECONDS - start)) s"
  walk() {
    rm -rf "$name.xcresult"
    # Xcode sometimes hangs for good. The longest test takes 10 minutes.
    (sleep $((600 + 600 * $#)); echo "$name hung and was stopped"; pkill -f "resultBundlePath $name.xcresult") &
    limit=$!
    xcodebuild test-without-building -quiet -testProductsPath ScreensTest.xctestproducts \
      -destination "id=$device" -resultBundlePath "$name.xcresult" \
      -test-timeouts-enabled YES -maximum-test-execution-time-allowance 900 -default-test-execution-time-allowance 900 \
      "${@/#/-only-testing:SunpierUITests/ScreensTest/}" 2>&1 | tee "/tmp/$name.log"
    kill "$limit" 2> /dev/null
  }
  walk "$@"
  # A busy simulator sometimes can't start any app at all. Only then a test gets a second chance here.
  grep -q "Simulator device failed to launch" "/tmp/$name.log" && [ $# -eq 1 ] && echo "$name couldn't start, once more" && walk "$@"
  xcrun xcresulttool get test-results tests --path "$name.xcresult" > "/tmp/$name.json"
  failed=()
  for test in "$@"; do
    # The log only names a test that failed, so this adds the line.
    if ! python3 UITests/passed.py "/tmp/$name.json" "$test"; then
      failed+=("$test")
      xcrun xcresulttool get test-results test-details --path "$name.xcresult" --test-id "ScreensTest/$test()" | grep '"lineNumber"' | sort -u | sed "s/^/WHY $test/"
    fi
    xcrun xcresulttool export attachments --path "$name.xcresult" --output-path "screenshots/$test" --test-id "ScreensTest/$test()" > /dev/null
  done
  if [ $# -eq 1 ] && [ ${#failed[@]} -gt 0 ]; then
    # What the app said, and what Photos complained about inside it.
    xcrun simctl spawn "$device" log show --last 6m --info --style compact --predicate \
      'subsystem == "com.sunpier.app" OR (process == "Sunpier" AND subsystem CONTAINS "photo" AND messageType == error)' | tail -80 | sed 's/^/LOG /'
    # What iOS tells the widget.
    [ "$name" = testWidgets ] && xcrun simctl spawn "$device" log show --last 4m --info --debug --style compact --predicate \
      '(process == "SunpierWidgets" AND (messageType == error OR eventMessage CONTAINS "PickCamera")) OR (eventMessage CONTAINS "sunpier" AND (process == "chronod" OR process == "linkd") AND (eventMessage CONTAINS[c] "intent" OR messageType == error))' | cut -c1-400 | tail -120 | sed 's/^/WIDGET /'
  fi
  [ "$name" = testLaunchTime ] && xcrun xcresulttool get test-results metrics --path "$name.xcresult"
  kill "$fakes" "$watcher"; wait "$fakes" "$watcher" 2> /dev/null
  xcrun simctl delete "$device"
  cat /tmp/fakes.log
  echo "::endgroup::"
  echo "$* took $((SECONDS - start)) s"
}

again=()
together=()
for test in "$@"; do
  # These need another iPhone or iOS, or measure time.
  case $test in
    testPro | testReadme* | testLaunchTime) run "$test"; again+=("${failed[@]}") ;;
    *) together+=("$test") ;;
  esac
done
if [ ${#together[@]} -gt 0 ]; then
  run "${together[@]}"
  # When nothing passed, the simulator itself was broken. A new one is far quicker than one for each test.
  [ ${#together[@]} -gt 1 ] && [ ${#failed[@]} -eq ${#together[@]} ] && echo "::warning::Nothing passed, so all start over" && run "${together[@]}"
  again+=("${failed[@]}")
fi

# A simulated finger sometimes gets lost. What fails twice is a real problem.
lost=()
for test in "${again[@]}"; do
  echo "::warning::$test failed the first time and runs once more"
  mv "screenshots/$test" "screenshots/$test-first"
  run "$test"
  lost+=("${failed[@]}")
done

for test in "${lost[@]}"; do
  echo "error: $test failed"
  xcrun xcresulttool get test-results summary --path "$test.xcresult" | grep failureText | sed 's/^/error: /'
done
[ ${#lost[@]} -eq 0 ] && exit 0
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
