#!/usr/bin/env bash
# Line coverage for tests plus a host process where isInTest is false.
# Fails unless lib/ stays at 100% line coverage.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

rm -rf coverage
mkdir -p coverage/tests coverage/host

dart test --coverage=coverage/tests -j 1
dart run coverage:format_coverage \
  --lcov \
  --in=coverage/tests \
  --out=coverage/tests.lcov \
  --packages=.dart_tool/package_config.json \
  --report-on=lib \
  --check-ignore

dart run --disable-service-auth-codes --enable-vm-service=8181 \
  .vscode/tasks/coverage_host.dart >/tmp/atrium_host.out 2>&1 &
HOST_PID=$!
for _ in $(seq 1 80); do
  if curl -sf "http://127.0.0.1:8181/getVM" >/dev/null; then
    break
  fi
  sleep 0.1
done
for _ in $(seq 1 80); do
  if grep -q 'Job result received for non-existent job (ID: 0)' /tmp/atrium_host.out; then
    break
  fi
  sleep 0.1
done
sleep 0.3
dart run coverage:collect_coverage \
  --uri=http://127.0.0.1:8181/ \
  --out=coverage/host/coverage.json \
  --resume-isolates
kill "$HOST_PID" 2>/dev/null || true
pkill -f '.vscode/tasks/coverage_host.dart' 2>/dev/null || true

dart run coverage:format_coverage \
  --lcov \
  --in=coverage/host/coverage.json \
  --out=coverage/host.lcov \
  --packages=.dart_tool/package_config.json \
  --report-on=lib \
  --check-ignore

python3 - <<'PY'
from pathlib import Path

def parse(path):
    files = {}
    cur = None
    for line in Path(path).read_text().splitlines():
        if line.startswith('SF:'):
            cur = line[3:]
            files.setdefault(cur, {})
        elif line.startswith('DA:') and cur:
            ln, cnt = line[3:].split(',')
            ln = int(ln)
            cnt = int(cnt)
            files[cur][ln] = max(files[cur].get(ln, 0), cnt)
    return files

tests = parse('coverage/tests.lcov')
host = parse('coverage/host.lcov')
merged = {}
for path in set(tests) | set(host):
    keys = set(tests.get(path, {})) | set(host.get(path, {}))
    merged[path] = {
        key: max(tests.get(path, {}).get(key, 0), host.get(path, {}).get(key, 0))
        for key in keys
    }

hit = sum(1 for data in merged.values() for count in data.values() if count > 0)
total = sum(len(data) for data in merged.values())
print(f'coverage {hit}/{total} = {100 * hit / total:.2f}%')
missed = False
for path, data in sorted(merged.items()):
    miss = [ln for ln, count in sorted(data.items()) if count == 0]
    if miss:
        missed = True
        rel = path.split('/lib/')[-1] if '/lib/' in path else path
        print(f'{rel}: miss {miss}')
if missed or hit != total:
    raise SystemExit(1)

out = Path('coverage/lcov.info')
lines = []
for path, data in sorted(merged.items()):
    lines.append(f'SF:{path}')
    for ln, count in sorted(data.items()):
        lines.append(f'DA:{ln},{count}')
    lines.append(f'LF:{len(data)}')
    lines.append(f'LH:{sum(1 for count in data.values() if count > 0)}')
    lines.append('end_of_record')
out.write_text('\n'.join(lines) + '\n')
PY

if command -v genhtml >/dev/null 2>&1; then
  genhtml coverage/lcov.info -o coverage/html
  CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  if [[ -x "$CHROME" ]]; then
    "$CHROME" --headless --disable-gpu --hide-scrollbars \
      --window-size=1280,900 \
      --screenshot="$ROOT/lcov-report.png" \
      "file://$ROOT/coverage/html/index.html" >/dev/null 2>&1 || true
  fi
  [[ -t 1 ]] && open coverage/html/index.html || true
fi
