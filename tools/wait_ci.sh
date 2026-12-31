#!/bin/bash
# wait_ci.sh push|workflow_dispatch：等這次提交的該類 CI 跑完；排不到 Mac 就自動重排，印出結果
cd "$(dirname "$0")/.."; H=$(git rev-parse HEAD); E=${1:-push}
for i in $(seq 1 1000); do
  L=$(python -I tools/gh.py last $H $E 2>/dev/null)
  if [[ "$L" == *" completed "* ]]; then python -I tools/gh.py rerun $H 2>/dev/null | grep -q requeued || break; fi
  sleep 20
done
python -I tools/gh.py last $H $E
[ "$E" = push ] || exit 0
git fetch -q; for s in iphoneos iphonesimulator; do echo "== $s"; git show origin/native-ci:ci-out/out-$s/errors.txt 2>/dev/null | cut -c1-260 | head -50; done
git show origin/native-ci:ci-out/out-iphonesimulator/run.log 2>/dev/null | grep -E "RULE|rror|atal" | head -40
