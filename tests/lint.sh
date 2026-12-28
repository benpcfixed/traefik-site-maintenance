#!/bin/bash
# Static checks: shellcheck, ASCII scripts, same messages in every language, unit test coverage.
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
rc=0
shellcheck -x maintenance.sh install.sh uninstall.sh lib/common.sh lang/*.sh tests/*.sh || rc=1
if grep -nP '[^\x00-\x7F]' maintenance.sh install.sh uninstall.sh lib/*.* lang/*.sh tests/*.* web/* docker-compose.yml ./*.example; then
    echo "non-ASCII character"; rc=1
fi
keys() { grep -oE '^(MSG|WEB)\[[A-Za-z_]+\]' "$1" | sort; }
for l in lang/*.sh; do diff <(keys lang/en.sh) <(keys "$l") || rc=1; done
# The printf of bash has no numbered arguments (%1$s): the text would be cut short.
if grep -nE '%[0-9]+\\?\$' lang/*.sh; then
    echo "numbered printf argument"; rc=1
fi
python3 -m venv /tmp/tm-venv && /tmp/tm-venv/bin/pip install -q coverage==7.11.0 || exit 1
COVERAGE_FILE=/tmp/tm-venv/.coverage; export COVERAGE_FILE
/tmp/tm-venv/bin/coverage run --branch --source=lib -m unittest -q tests/test_detect.py || rc=1
/tmp/tm-venv/bin/coverage report -m --fail-under=100 || rc=1
exit $rc
