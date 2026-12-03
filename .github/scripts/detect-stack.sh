#!/usr/bin/env bash
# Detects the languages and build tools of the project in the current directory (the product
# checkout) and prepares the job for them. Supported stacks: Node.js (npm), Python (pip, uv,
# Poetry, Pipenv), .NET (C#, F#) and Java (Maven, Gradle). Several stacks can be present.
#
# Writes to $GITHUB_OUTPUT (for the toolchain setup steps):
#   node, python, dotnet, java=true|false, java-build=maven|gradle|'',
#   python-version, dotnet-version, dotnet-global-json, java-version
# Writes to $GITHUB_ENV (for the agents and the tester):
#   SQUADRON_STACKS              space-separated list, e.g. "node python"
#   SQUADRON_TEST_COMMAND        $CONFIGURED_TEST_COMMAND, else the stacks' default commands
#   SQUADRON_TEST_PATHS          $CONFIGURED_TEST_PATHS, else the stacks' test file patterns
#   SQUADRON_TEST_SETUP_PATHS    manifests and lockfiles the tester may commit with its tests
# and adds the stacks' build output folders and .squadron/ (agent working files) to
# .git/info/exclude so they are never committed.
set -euo pipefail

has() { compgen -G "$1" > /dev/null; }
# Files matching a name pattern, in the root and up to 3 folders deep.
find_files() { find . -maxdepth 4 -path ./node_modules -prune -o -path ./.git -prune -o -type f -name "$1" -print; }

stacks=()
commands=()
test_paths=()
setup_paths=()
excludes=('.squadron/' 'node_modules/')

node=false python=false dotnet=false java=false java_build=''
python_version='' dotnet_version='' dotnet_global_json='' java_version=''

if [[ -f package.json ]]; then
  node=true
  stacks+=(node)
  commands+=('npm run test')
  test_paths+=('**/*.test.*' '**/*.spec.*')
  setup_paths+=(package.json package-lock.json npm-shrinkwrap.json)
fi

if [[ -f pyproject.toml || -f setup.py || -f setup.cfg || -f Pipfile ]] || has 'requirements*.txt' || has '*requirements.txt'; then
  python=true
  stacks+=(python)
  commands+=('python -m pytest')
  test_paths+=('**/test_*.py' '**/*_test.py' '**/tests/**' '**/conftest.py')
  setup_paths+=('requirements*.txt' '*requirements.txt' pyproject.toml setup.cfg pytest.ini tox.ini
    poetry.lock uv.lock Pipfile Pipfile.lock)
  excludes+=('.venv/' '__pycache__/' '*.pyc' '.pytest_cache/' '*.egg-info/')
  if [[ -f .python-version ]]; then
    python_version="$(grep -vE '^[[:space:]]*(#|$)' .python-version | head -n 1 | tr -d '[:space:]')"
  fi
  python_version="${python_version:-3.12}"
fi

mapfile -t solutions < <(find . -maxdepth 1 -type f \( -name '*.sln' -o -name '*.slnx' \) | sort)
mapfile -t projects < <({ find_files '*.csproj'; find_files '*.fsproj'; } | sort)
if ((${#solutions[@]} > 0 || ${#projects[@]} > 0)); then
  dotnet=true
  stacks+=(dotnet)
  if ((${#solutions[@]} > 1)); then
    echo "::warning::Several solutions found; the default test command uses ${solutions[0]#./}. Set SQUADRON_TEST_COMMAND to choose."
    commands+=("dotnet test ${solutions[0]#./}")
  elif ((${#solutions[@]} == 0)) && ! has '*.csproj' && ! has '*.fsproj'; then
    # No solution at the root: test every test project.
    commands+=("find . -name '*Test*.csproj' -not -path '*/bin/*' -not -path '*/obj/*' -print0 | xargs -0 -r -n 1 dotnet test")
  else
    commands+=('dotnet test')
  fi
  test_paths+=('**/*Tests/**' '**/*Test/**' '**/*.Tests/**' '**/*.Test/**' '**/tests/**' '**/test/**')
  setup_paths+=('*.sln' '*.slnx' Directory.Build.props Directory.Packages.props global.json NuGet.config nuget.config)
  excludes+=('bin/' 'obj/' 'TestResults/')
  if [[ -f global.json ]]; then
    dotnet_global_json=global.json
  else
    # The newest target framework (net8.0, net9.0, ...) decides which SDK to install.
    major="$(cat "${projects[@]}" 2> /dev/null | grep -oE '<TargetFrameworks?>[^<]*' | grep -oE 'net[0-9]+\.[0-9]' \
      | grep -oE '[0-9]+' | sort -n | tail -n 1 || true)"
    [[ -n "$major" ]] && dotnet_version="$major.0.x"
  fi
fi

if [[ -f pom.xml || -f build.gradle || -f build.gradle.kts || -f settings.gradle || -f settings.gradle.kts ]]; then
  java=true
  stacks+=(java)
  test_paths+=('**/src/test/**')
  if [[ -f pom.xml ]]; then
    java_build=maven
    if [[ -f mvnw ]]; then commands+=('sh ./mvnw -B -ntp test'); else commands+=('mvn -B -ntp test'); fi
    setup_paths+=(pom.xml '**/pom.xml' .mvn/wrapper/maven-wrapper.properties)
    excludes+=('target/')
  else
    java_build=gradle
    if [[ -f gradlew ]]; then commands+=('sh ./gradlew test --no-daemon'); else commands+=('gradle test --no-daemon'); fi
    setup_paths+=(build.gradle build.gradle.kts '**/build.gradle' '**/build.gradle.kts' settings.gradle
      settings.gradle.kts gradle/libs.versions.toml gradle.properties)
    excludes+=('.gradle/' 'build/')
  fi
  if [[ -f .java-version ]]; then
    java_version="$(head -n 1 .java-version | grep -oE '^[0-9]+(\.[0-9]+)?' || true)"
  elif [[ -f .sdkmanrc ]]; then
    java_version="$(grep -oE '^java=[0-9]+' .sdkmanrc | grep -oE '[0-9]+' || true)"
  fi
  if [[ -z "$java_version" ]]; then
    java_version="$(cat pom.xml build.gradle build.gradle.kts 2> /dev/null | grep -oE \
      '<(maven\.compiler\.(release|source)|java\.version|release)>(1\.)?[0-9]+|JavaLanguageVersion\.of\([0-9]+|jvmToolchain\([0-9]+|JavaVersion\.VERSION_(1_)?[0-9]+|sourceCompatibility *= *.?(1\.)?[0-9]+' \
      | grep -oE '[0-9]+$' | sort -n | tail -n 1 || true)"
  fi
  [[ "$java_version" == 1.* ]] && java_version="${java_version#1.}"
  java_version="${java_version:-21}"
fi

if ((${#stacks[@]} == 0)); then
  echo '::notice::No supported project manifest found (package.json, pyproject.toml, requirements.txt, *.sln, *.csproj, pom.xml, build.gradle).'
  commands+=('npm run test')
  test_paths+=('**/*.test.*' '**/*.spec.*')
  setup_paths+=(package.json package-lock.json)
fi

join() { local IFS="$1"; shift; echo "$*"; }
# Several stacks: run every stack's tests, stopping at the first failure.
default_command="${commands[0]}"
for command in "${commands[@]:1}"; do default_command+=" && $command"; done
test_command="${CONFIGURED_TEST_COMMAND:-$default_command}"
test_paths_value="${CONFIGURED_TEST_PATHS:-$(join ',' "${test_paths[@]}")}"

echo "::notice::Detected stacks: ${stacks[*]:-none}. Test command: $test_command"

if [[ -d .git ]]; then
  mkdir -p .git/info
  for pattern in "${excludes[@]}"; do
    grep -qxF "$pattern" .git/info/exclude 2> /dev/null || echo "$pattern" >> .git/info/exclude
  done
fi

{
  echo "node=$node"
  echo "python=$python"
  echo "dotnet=$dotnet"
  echo "java=$java"
  echo "java-build=$java_build"
  echo "python-version=$python_version"
  echo "dotnet-version=$dotnet_version"
  echo "dotnet-global-json=$dotnet_global_json"
  echo "java-version=$java_version"
} >> "${GITHUB_OUTPUT:-/dev/null}"

{
  echo "SQUADRON_STACKS=${stacks[*]:-}"
  echo "SQUADRON_TEST_COMMAND=$test_command"
  echo "SQUADRON_TEST_PATHS=$test_paths_value"
  echo "SQUADRON_TEST_SETUP_PATHS=$(join ',' "${setup_paths[@]}")"
} >> "${GITHUB_ENV:-/dev/null}"
