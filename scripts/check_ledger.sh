#!/usr/bin/env bash
set -uo pipefail

failures=0

pass() { printf '[PASS] %s\n' "$1"; }
fail() { printf '[FAIL] %s\n' "$1" >&2; failures=$((failures + 1)); }

check_structure() {
  echo "== check_structure =="
  local required=(scripts/generate_ledger.sh scripts/check_ledger.sh .github/workflows/ci.yml tests/expected_output.txt .gitignore batches)
  local path
  for path in "${required[@]}"; do
    if [ -e "$path" ]; then
      pass "$path exists"
    else
      fail "$path is missing"
    fi
  done
  local csv_count
  csv_count=$(find batches -maxdepth 1 -name '*.csv' 2>/dev/null | wc -l | tr -d ' ')
  if [ "$csv_count" -gt 0 ]; then
    pass "batches holds $csv_count CSV file(s)"
  else
    fail "batches holds no CSV files"
  fi
}

check_scripts() {
  echo "== check_scripts =="
  local script
  for script in scripts/generate_ledger.sh scripts/check_ledger.sh; do
    if [ -x "$script" ]; then
      pass "$script is executable"
    else
      fail "$script is not executable"
    fi
    if head -n 1 "$script" | grep -qE '^#!/(usr/)?bin/(env )?bash'; then
      pass "$script has a bash shebang"
    else
      fail "$script is missing a bash shebang"
    fi
  done
  if grep -q 'maintainer_id=' scripts/generate_ledger.sh && grep -q 'high_value_limit=' scripts/generate_ledger.sh; then
    pass "generate_ledger.sh defines maintainer_id and high_value_limit"
  else
    fail "generate_ledger.sh must define maintainer_id and high_value_limit"
  fi
}

check_secrets() {
  echo "== check_secrets =="
  local hits
  hits=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches scripts 2>/dev/null || true)
  if [ -z "$hits" ]; then
    pass "no hard-coded secrets in batches/ or scripts/"
  else
    fail "possible secret leak found:"
    printf '%s\n' "$hits" >&2
  fi
}

check_batches() {
  echo "== check_batches =="
  local csv_file tx_id category status amount extra row_count=0
  for csv_file in batches/*.csv; do
    if [ ! -f "$csv_file" ]; then
      continue
    fi
    while IFS=, read -r tx_id category status amount extra; do
      if [ -z "${tx_id:-}" ]; then
        continue
      fi
      row_count=$((row_count + 1))
      if [ -n "${extra:-}" ]; then
        fail "$csv_file row $row_count has more than 5 fields"
        continue
      fi
      if ! printf '%s' "$status" | grep -qE '^(APPROVED|DECLINED|FLAGGED)$'; then
        fail "$csv_file row $row_count has an invalid status: $status"
      fi
      if ! printf '%s' "$amount" | grep -qE '^[0-9]+$'; then
        fail "$csv_file row $row_count has an invalid amount: $amount"
      fi
    done < "$csv_file"
  done
  if [ "$row_count" -gt 0 ]; then
    pass "validated $row_count transaction row(s)"
  else
    fail "no transaction rows found in batches/"
  fi
}

check_functional_test() {
  echo "== check_functional_test =="
  local output status
  output=$(bash scripts/generate_ledger.sh batches)
  status=$?
  if [ "$status" -ne 0 ]; then
    fail "generate_ledger.sh exited with status $status"
    return
  fi
  if diff -u tests/expected_output.txt <(printf '%s\n' "$output") >/dev/null 2>&1; then
    pass "generated report matches tests/expected_output.txt"
  else
    fail "generated report does not match tests/expected_output.txt"
    diff -u tests/expected_output.txt <(printf '%s\n' "$output") >&2 || true
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if [ "$failures" -eq 0 ]; then
  echo "RESULT: ALL CHECKS PASSED!" >&2
  exit 0
fi
echo "RESULT: $failures CHECK(S) FAILED!" >&2
exit 1
