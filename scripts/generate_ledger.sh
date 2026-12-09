#!/usr/bin/env bash
set -euo pipefail

maintainer_id="241009016"
high_value_limit=800
CARD_NUMBER="4111111111111111"
target_dir="${1:-batches}"

if [[ ! -d "$target_dir" ]]; then
  echo "Error: directory '$target_dir' does not exist" >&2
  exit 1
fi

shopt -s nullglob
csv_files=("$target_dir"/*.csv)
shopt -u nullglob

if (( ${#csv_files[@]} == 0 )); then
  echo "Error: no .csv files found in '$target_dir'" >&2
  exit 1
fi

total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0

declare -A cat_tx=()
declare -A cat_approved=()
declare -A cat_issues=()

for csv_file in "${csv_files[@]}"; do
  if [ ! -f "$csv_file" ]; then
    continue
  fi
  while IFS=, read -r tx_id category status amount extra; do
    if [ -z "${tx_id:-}" ]; then
      continue
    fi
    total_tx=$((total_tx + 1))

    cur=${cat_tx["$category"]:-0}
    cat_tx["$category"]=$((cur + 1))

    if [ "$status" = "APPROVED" ]; then
      approved_volume=$((approved_volume + amount))
      cur=${cat_approved["$category"]:-0}
      cat_approved["$category"]=$((cur + amount))
    else
      total_issues=$((total_issues + 1))
      cur=${cat_issues["$category"]:-0}
      cat_issues["$category"]=$((cur + 1))
    fi

    if [ "$amount" -gt "$high_value_limit" ]; then
      high_value_tx=$((high_value_tx + 1))
    fi
  done < "$csv_file"
done

echo "# Payment Ledger Audit Report"
echo "-Maintainer ID: ${maintainer_id}"
echo "-Total Transactions: ${total_tx}"
echo "-Approved Volume: \$${approved_volume}"
echo "-Flagged or Declined: ${total_issues}"
echo "-High-Value Transactions (>${high_value_limit}): ${high_value_tx}"
echo "## Breakdown by Category"

for category in $(printf '%s\n' "${!cat_tx[@]}" | sort); do
  tx=${cat_tx["$category"]}
  appr=${cat_approved["$category"]:-0}
  iss=${cat_issues["$category"]:-0}
  if [ "$iss" -gt 0 ]; then
    flag="REVIEW"
  else
    flag="CLEAR"
  fi
  echo "-${category}: ${tx} transactions (\$${appr} approved, ${iss} issues) [${flag}]"
done
