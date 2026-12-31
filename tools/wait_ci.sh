#!/bin/bash
# 等最新一次 CI 跑完，印出各工作結果、編譯錯誤與規則檢查
cd "$(dirname "$0")/.."; sleep 15
for i in $(seq 1 220); do python -I tools/gh.py runs 2>/dev/null > /tmp/lbruns && [ -s /tmp/lbruns ] && ! grep -qE ' (queued|in_progress|waiting|pending) ' /tmp/lbruns && break; sleep 15; done
python -I tools/gh.py runs | head -1; python -I tools/gh.py jobs; git fetch -q
git ls-tree -r --name-only origin/native-ci | grep ci-out
for s in iphoneos iphonesimulator; do echo "== $s"; git show origin/native-ci:ci-out/out-$s/errors.txt 2>/dev/null | cut -c1-260 | head -50; done
git show origin/native-ci:ci-out/out-iphonesimulator/run.log 2>/dev/null | grep -E "RULE|CMSHOT|rror|atal" | head -40
