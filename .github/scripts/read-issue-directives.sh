#!/usr/bin/env bash
# Reads the Squadron `directive:*` labels of an issue and exports them to the rest of the job
# through $GITHUB_ENV:
#   SQUADRON_SKIP_REQUIREMENTS_CHECK=true|false  (`directive:skip-requirements-check`)
#   SQUADRON_MODEL=<model id> or empty            (`directive:use-model-<model>-cost-<tier>`,
#                                                  else $SQUADRON_ROLE_MODEL when listed)
# and, whatever the labels, the model the requirements check (refinement) always uses:
#   SQUADRON_REFINEMENT_MODEL=<model id>          (first `low` model, else first listed model)
# Usage: read-issue-directives.sh <issue.json from `gh issue view --json labels`>
set -euo pipefail

issue_json="$1"
models_file="$(dirname "${BASH_SOURCE[0]}")/../squadron-models.txt"

# Allowed model labels, built from the same list the setup workflow uses.
allowed=()
refinement_model=''
first_model=''
while read -r model cost _; do
  allowed+=("directive:use-model-$model-cost-$cost")
  first_model="${first_model:-$model}"
  if [[ -z "$refinement_model" && "$cost" == 'low' ]]; then
    refinement_model="$model"
  fi
done < <(tr -d '\r' < "$models_file" | grep -vE '^[[:space:]]*(#|$)')
refinement_model="${refinement_model:-$first_model}"

skip=false
model=''
# Sorted, so the choice is stable when several model labels are present.
while IFS= read -r label; do
  case "$label" in
    directive:skip-requirements-check)
      skip=true
      ;;
    directive:use-model-*)
      if [[ " ${allowed[*]} " != *" $label "* ]] ||
        [[ ! "$label" =~ ^directive:use-model-([a-z0-9][a-z0-9.-]*)-cost-(low|medium|high)$ ]]; then
        echo "::warning::Ignoring label $label: its model is not listed in .github/squadron-models.txt."
      elif [[ -n "$model" ]]; then
        echo "::warning::Several model labels are set; using $model and ignoring $label."
      else
        model="${BASH_REMATCH[1]}"
      fi
      ;;
  esac
done < <(jq -r '.labels[].name' "$issue_json" | tr -d '\r' | LC_ALL=C sort)

# Without a model label, the role's default model (repository variable SQUADRON_CODER_MODEL,
# SQUADRON_REVIEWER_MODEL or SQUADRON_TESTER_MODEL, passed as SQUADRON_ROLE_MODEL) applies,
# for example a low-cost model for the tester. It must be listed in squadron-models.txt.
role_model="$(tr -d '[:space:]' <<< "${SQUADRON_ROLE_MODEL:-}")"
if [[ -z "$model" && -n "$role_model" ]]; then
  if [[ " ${allowed[*]} " == *" directive:use-model-$role_model-cost-"* ]]; then
    model="$role_model"
  else
    echo "::warning::Ignoring the role's default model $role_model: it is not listed in .github/squadron-models.txt."
  fi
fi

if [[ "$skip" == 'true' ]]; then
  echo '::notice::directive:skip-requirements-check is set: the requirements check is skipped.'
fi
if [[ -n "$model" ]]; then
  echo "::notice::Copilot uses model $model for this issue."
fi
{
  echo "SQUADRON_SKIP_REQUIREMENTS_CHECK=$skip"
  echo "SQUADRON_MODEL=$model"
  echo "SQUADRON_REFINEMENT_MODEL=$refinement_model"
} >> "$GITHUB_ENV"
