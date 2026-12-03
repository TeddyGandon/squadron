#!/usr/bin/env bash
# Reads the Squadron `directive:*` labels of an issue and exports them to the rest of the job
# through $GITHUB_ENV:
#   SQUADRON_SKIP_REQUIREMENTS_CHECK=true|false  (`directive:skip-requirements-check` or
#                                                  `directive:fast-track`)
#   SQUADRON_FAST_TRACK=true|false               (`directive:fast-track`: no requirements
#                                                  check and no AI review)
#   SQUADRON_MODEL=<model id> or empty            (`directive:use-model-<model>-cost-<tier>`,
#                                                  else $SQUADRON_ROLE_MODEL when listed)
#   SQUADRON_FIX_MODEL=<model id>                 (the model label, else $SQUADRON_FIX_ROLE_MODEL
#                                                  when listed, else SQUADRON_REFINEMENT_MODEL):
#                                                  the coder's review and test fixes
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
fast_track=false
model=''
# Sorted, so the choice is stable when several model labels are present.
while IFS= read -r label; do
  case "$label" in
    directive:skip-requirements-check)
      skip=true
      ;;
    directive:fast-track)
      skip=true
      fast_track=true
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

# Sets `listed` to the model id given in $1 when squadron-models.txt lists it, else warns.
listed_model() {
  listed="$(tr -d '[:space:]' <<< "$1")"
  if [[ -n "$listed" && " ${allowed[*]} " != *" directive:use-model-$listed-cost-"* ]]; then
    echo "::warning::Ignoring the default model $listed: it is not listed in .github/squadron-models.txt."
    listed=''
  fi
}
label_model="$model"
# Without a model label, the role's default model (repository variable SQUADRON_CODER_MODEL,
# SQUADRON_REVIEWER_MODEL or SQUADRON_TESTER_MODEL, passed as SQUADRON_ROLE_MODEL) applies,
# for example a low-cost model for the tester. It must be listed in squadron-models.txt.
if [[ -z "$model" ]]; then
  listed_model "${SQUADRON_ROLE_MODEL:-}"
  model="$listed"
fi

# Fixing review findings or test failures is narrower work than implementing the issue, so the
# coder's fixes run on the cheapest listed model unless the issue has a model label or the
# repository variable SQUADRON_FIX_MODEL (passed as SQUADRON_FIX_ROLE_MODEL) names another one.
fix_model="$label_model"
if [[ -z "$fix_model" ]]; then
  listed_model "${SQUADRON_FIX_ROLE_MODEL:-}"
  fix_model="$listed"
fi
fix_model="${fix_model:-$refinement_model}"

if [[ "$fast_track" == 'true' ]]; then
  echo '::notice::directive:fast-track is set: no requirements check and no AI review.'
elif [[ "$skip" == 'true' ]]; then
  echo '::notice::directive:skip-requirements-check is set: the requirements check is skipped.'
fi
if [[ -n "$model" ]]; then
  echo "::notice::Copilot uses model $model for this issue."
fi
{
  echo "SQUADRON_SKIP_REQUIREMENTS_CHECK=$skip"
  echo "SQUADRON_FAST_TRACK=$fast_track"
  echo "SQUADRON_MODEL=$model"
  echo "SQUADRON_FIX_MODEL=$fix_model"
  echo "SQUADRON_REFINEMENT_MODEL=$refinement_model"
} >> "$GITHUB_ENV"
