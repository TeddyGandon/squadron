#!/usr/bin/env bash
# Installs the dependencies of the project in the current directory for every detected stack:
# Node.js (npm), Python (uv, Poetry, Pipenv, pip), .NET (dotnet restore) and Java (Maven,
# Gradle). Run it after detect-stack.sh and the toolchain setup steps. Installing before the
# agents start saves them the turns (and AI credits) of doing it themselves.
#
# Python projects managed by uv or Poetry get an in-project .venv, which is added to $PATH
# (and $GITHUB_PATH for later steps) so `python` and `pytest` resolve to it.
set -euo pipefail

status=0
step() { echo "::group::$1"; }
fail() { echo "::warning::$1"; status=1; }

if [[ -f package.json ]]; then
  step 'npm dependencies'
  if [[ -f package-lock.json || -f npm-shrinkwrap.json ]]; then
    npm ci || fail 'npm ci failed.'
  else
    # No lockfile: do not create one, so agents do not commit it by accident.
    npm install --no-package-lock || fail 'npm install failed.'
  fi
  echo '::endgroup::'
fi

use_venv() {
  export VIRTUAL_ENV="$PWD/.venv"
  export PATH="$VIRTUAL_ENV/bin:$PATH"
  [[ -n "${GITHUB_PATH:-}" ]] && echo "$VIRTUAL_ENV/bin" >> "$GITHUB_PATH"
  [[ -n "${GITHUB_ENV:-}" ]] && echo "VIRTUAL_ENV=$VIRTUAL_ENV" >> "$GITHUB_ENV"
  return 0
}

if [[ -f pyproject.toml || -f setup.py || -f Pipfile ]] || compgen -G 'requirements*.txt' > /dev/null || compgen -G '*requirements.txt' > /dev/null; then
  step 'Python dependencies'
  python -m pip install --quiet --upgrade pip || true
  if [[ -f uv.lock ]]; then
    python -m pip install --quiet uv && uv sync --frozen --all-extras && use_venv || fail 'uv sync failed.'
  elif [[ -f poetry.lock ]]; then
    python -m pip install --quiet poetry &&
      poetry config virtualenvs.in-project true &&
      poetry install --no-interaction --all-extras && use_venv || fail 'poetry install failed.'
  elif [[ -f Pipfile ]]; then
    python -m pip install --quiet pipenv && pipenv install --dev --system || fail 'pipenv install failed.'
  else
    for file in requirements.txt requirements-dev.txt requirements_dev.txt requirements-test.txt \
      requirements_test.txt dev-requirements.txt test-requirements.txt; do
      [[ -f "$file" ]] && { python -m pip install -r "$file" || fail "pip install -r $file failed."; }
    done
    if [[ -f setup.py ]] || grep -qE '^\[(project|tool\.poetry)\]' pyproject.toml 2> /dev/null; then
      # Install the package itself with its usual development extras, when it declares any.
      python -m pip install -e '.[dev,test,tests]' 2> /dev/null || python -m pip install -e . ||
        fail 'pip install -e . failed.'
    fi
    if grep -qE '^\[dependency-groups\]' pyproject.toml 2> /dev/null; then
      for group in dev test; do python -m pip install --group "$group" 2> /dev/null || true; done
    fi
  fi
  # Safety net for the default test command: pytest also runs unittest test cases.
  if [[ "${SQUADRON_TEST_COMMAND:-}" == *pytest* ]] && ! python -m pytest --version > /dev/null 2>&1; then
    echo '::notice::pytest is not installed by the project; installing it for the test command.'
    python -m pip install --quiet pytest || fail 'pip install pytest failed.'
  fi
  echo '::endgroup::'
fi

if compgen -G '*.sln' > /dev/null || compgen -G '*.slnx' > /dev/null || [[ -n "$(find . -maxdepth 4 -name '*.csproj' -not -path './node_modules/*' -print -quit)" ]]; then
  step '.NET dependencies'
  if compgen -G '*.sln' > /dev/null || compgen -G '*.slnx' > /dev/null || compgen -G '*.csproj' > /dev/null || compgen -G '*.fsproj' > /dev/null; then
    dotnet restore || fail 'dotnet restore failed.'
  else
    while IFS= read -r project; do
      dotnet restore "$project" || fail "dotnet restore $project failed."
    done < <(find . -maxdepth 4 \( -name '*.csproj' -o -name '*.fsproj' \) -not -path '*/bin/*' -not -path '*/obj/*')
  fi
  echo '::endgroup::'
fi

if [[ -f pom.xml ]]; then
  step 'Maven dependencies'
  maven='mvn'
  [[ -f mvnw ]] && maven='sh ./mvnw'
  # test-compile also resolves the test dependencies and plugins.
  $maven -B -ntp -q test-compile -DskipTests || fail 'Maven dependency resolution failed.'
  echo '::endgroup::'
elif [[ -f build.gradle || -f build.gradle.kts || -f settings.gradle || -f settings.gradle.kts ]]; then
  step 'Gradle dependencies'
  gradle_cmd='gradle'
  [[ -f gradlew ]] && gradle_cmd='sh ./gradlew'
  $gradle_cmd testClasses --no-daemon -q || fail 'Gradle dependency resolution failed.'
  echo '::endgroup::'
fi

if [[ ! -f package.json && ! -f pyproject.toml && ! -f pom.xml && ! -f build.gradle && ! -f build.gradle.kts ]] &&
  ! compgen -G 'requirements*.txt' > /dev/null && ! compgen -G '*.sln' > /dev/null &&
  [[ -z "$(find . -maxdepth 4 -name '*.csproj' -print -quit)" ]]; then
  echo 'No supported project manifest found; the test command must provide its own setup.'
fi

exit "$status"
