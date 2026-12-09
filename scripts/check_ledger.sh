#!/usr/bin/env bash
set -uo pipefail

failures=0

pass() { printf '[PASS] %s\n' "$1"; }
fail() { printf '[FAIL] %s\n' "$1" >&2; failures=$((failures + 1)); }

check_structure() {
  echo "== Phase 1: check_structure =="
  local dir
  for dir in batches scripts tests/sample_batches; do
    if [[ -d "$dir" ]]; then
      pass "directory $dir exists"
    else
      fail "directory $dir is missing"
    fi
  done
  if [[ -f tests/expected_output.txt ]]; then
    pass "tests/expected_output.txt exists"
  else
    fail "tests/expected_output.txt is missing"
  fi
}

check_scripts() {
  echo "== Phase 2: check_scripts =="
  local script first_line
  for script in scripts/*.sh; do
    [[ -f "$script" ]] || continue
    first_line=$(head -n 1 "$script")
    if [[ "$first_line" == "#!/usr/bin/env bash" || "$first_line" == "#!/bin/bash" ]]; then
      pass "$script has a valid shebang"
    else
      fail "$script has a missing or invalid shebang"
    fi
    if [[ -x "$script" ]]; then
      pass "$script is executable"
    else
      fail "$script is not executable"
    fi
    if bash -n "$script"; then
      pass "$script passes bash -n"
    else
      fail "$script has syntax errors"
    fi
  done
}

check_secrets() {
  echo "== Phase 3: check_secrets =="
  local hits
  hits=$(grep -rnE --exclude="check_ledger.sh" 'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/ 2>/dev/null || true)
  if [[ -z "$hits" ]]; then
    pass "no secrets found in batches/ or scripts/"
  else
    fail "possible secret leak found:"
    printf '%s\n' "$hits" >&2
  fi
}

check_batches() {
  echo "== Phase 4: check_batches =="
  local csv_file tx_id category status amount extra row_count
  for csv_file in batches/*.csv; do
    [[ -e "$csv_file" ]] || continue
    if [[ ! -s "$csv_file" ]]; then
      fail "$csv_file is empty"
      continue
    fi
    row_count=0
    while IFS=, read -r tx_id category status amount extra; do
      row_count=$((row_count + 1))
      if [[ -z "$tx_id" || -z "$category" || -n "$extra" ]]; then
        fail "$csv_file row $row_count does not have exactly 4 columns"
        continue
      fi
      if [[ ! "$status" =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        fail "$csv_file row $row_count has invalid status: $status"
      fi
      if [[ ! "$amount" =~ ^[0-9]+$ ]]; then
        fail "$csv_file row $row_count has invalid amount: $amount"
      fi
    done < "$csv_file"
    pass "$csv_file checked ($row_count rows)"
  done
}

check_functional_test() {
  echo "== Phase 5: check_functional_test =="
  if diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt; then
    pass "generated report matches tests/expected_output.txt"
  else
    fail "generated report does not match tests/expected_output.txt"
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  echo "RESULT: ALL CHECKS PASSED!"
  exit 0
fi
echo "RESULT: $failures CHECK(S) FAILED!" >&2
exit 1
