<div align="center">
  
  ![Logo](logo.svg)
  
</div>

GitHub Actions pipelines for a three-role AI engineering workflow using issue labels, without a GitHub Project dependency.

## Setup

1. Create these repository secrets:
   - `COPILOT_GITHUB_TOKEN`: a token authorized to use GitHub Copilot. It is only provided to the Copilot CLI steps.
   - `SQUADRON_GITHUB_TOKEN`: a fine-grained token for this repository with **Contents**, **Pull requests**, **Issues**, and **Workflows** set to **Read and write**. Approve it for the organization if required. It is used for pull requests, labels, comments, pushes, and merges; the update workflow also needs **Workflows** permission to replace workflow files.
2. Run **Actions → Squadron Setup → Run workflow**. It creates or updates the `status:*`, `agent:*`, and `directive:*` labels and checks that both secrets are present and that `SQUADRON_GITHUB_TOKEN` can write to the repository.
3. Optionally set these repository variables when the defaults do not fit the product (see [Supported languages](#supported-languages) for the defaults):
   - `SQUADRON_TEST_COMMAND`: the command that must pass before a merge. It defaults to the detected stack's test command.
   - `SQUADRON_TEST_PATHS`: comma-separated glob patterns for test files. They default to the detected stack's test file patterns.
   - `SQUADRON_CODER_MODEL`, `SQUADRON_REVIEWER_MODEL`, `SQUADRON_TESTER_MODEL`: the model a role uses when the issue has no `directive:use-model-*` label, for example a low-cost model for the tester to spend fewer credits. Each must be a model id listed in `.github/squadron-models.txt`; unset, the role uses Copilot's default model.
   - `SQUADRON_FIX_MODEL`: the model the coder uses to fix review findings and test failures when the issue has no `directive:use-model-*` label. It must be listed in `.github/squadron-models.txt`; unset, fixes use the least expensive listed model (the first `low` model). Set it to the coder's model if fixes on the cheap model do not succeed often enough.
   - `SQUADRON_MAX_REVIEW_FIX_ROUNDS`, `SQUADRON_MAX_TEST_FIX_ROUNDS`: how many times the coder fixes blocking reviews (default 2) and test failures (default 1) on one pull request before a person must step in.
   - `SQUADRON_SKIP_REVIEW_MAX_LINES`: pull requests that change at most this many lines (added plus deleted) skip the AI review and go straight to the tester. Default 0, which turns this off.
4. Configure branch protection and required checks as you like. When the coder's direct merge is blocked, for example by required checks still running on the tester's commit, it enables auto-merge instead, so turn on **Settings → General → Allow auto-merge** if you use required checks.

## Supported languages

Squadron detects the project's languages from the files at the repository root and the tester sets up the toolchain, installs the dependencies, and picks the test command and test file patterns. Several languages can be combined, for example a Python API with a JavaScript front end; their test commands then run one after the other.

| Language | Detected from | Default test command | Default test files |
| --- | --- | --- | --- |
| JavaScript / TypeScript | `package.json` | `npm run test` | `**/*.test.*`, `**/*.spec.*` |
| Python | `pyproject.toml`, `setup.py`, `setup.cfg`, `Pipfile`, `requirements*.txt` | `python -m pytest` | `**/test_*.py`, `**/*_test.py`, `**/tests/**`, `**/conftest.py` |
| C# / .NET | `*.sln`, `*.slnx`, `*.csproj` | `dotnet test` | test projects: `**/*Tests/**`, `**/*.Tests/**`, `**/tests/**`, ... |
| Java (Maven) | `pom.xml` | `mvn -B -ntp test` (`./mvnw` when present) | `**/src/test/**` |
| Java (Gradle) | `build.gradle(.kts)`, `settings.gradle(.kts)` | `./gradlew test` (or `gradle test`) | `**/src/test/**` |

- **Versions:** Python uses `.python-version` (else 3.12). .NET uses `global.json`, else the newest `net<N>.0` target framework. Java uses `.java-version`, `.sdkmanrc`, or the Java version in `pom.xml` or the Gradle build (else 21). Add these files to pin a version.
- **Python dependencies** are installed with uv (`uv.lock`), Poetry (`poetry.lock`), Pipenv (`Pipfile`), or pip (`requirements*.txt`, and the package itself with its `dev`/`test` extras).
- **Build outputs** (`bin/`, `obj/`, `target/`, `build/`, `.venv/`, `__pycache__/`, `node_modules/`) are never committed by the agents. Add them to your `.gitignore` too.
- When the project lives in a subfolder, or has several solutions, set `SQUADRON_TEST_COMMAND` (for example `cd backend && python -m pytest`).

## Mockups

Give the agents mockups and designs in either of two ways:

- **Commit them to the repository** and reference them in the issue by their path.
- **Attach them to the issue as images**, without committing anything: in Squadron Vibe, add them in the issue form's **Artifacts** block. Each image is stored on the issue as an HTML [issue artifact](https://docs.github.com/en/issues/tracking-your-work-with-issues/using-issues/using-artifacts-with-issues) that contains it. Before each agent runs, Squadron saves these images to the agent's working folder (`.squadron/issue-images/`, never committed) and lists them in its instructions with their names and alt text. Give each image a name and alt text that say which screen or state it shows. Issue artifacts are a GitHub preview feature: if GitHub cannot list them, the run continues without the images and shows a warning.

Every agent uses them:

- The requirements check reads them instead of asking about what they show.
- The coder treats mockups as requirements. It lists each screen's layout, texts, and states before coding, and reuses the project's components. When the app can run, it compares a screenshot of its result with the mockup and fixes the differences.
- The reviewer checks that every element and text in the mockups is implemented.
- The tester takes its screenshots at the mockup's size, of the same screens.

For the best results, say in the issue which mockup (or page) shows which screen or state, and which source wins if the mockup and the text disagree. Links to Figma, Google Drive, or other private sites cannot be opened by the agents, nor can images pasted into the issue body on github.com: export the frames, then commit them to the repository or attach them as images.

## Screenshots of the result

When an issue changes a user interface, the tester starts the application and takes screenshots of the screens the acceptance criteria describe. They are posted on the issue in a `Squadron tester screenshots` comment, with one caption per screenshot and whether the tests passed, and the tester's pull request comment links to it. They are taken again when the pull request changes.

When the tester takes no screenshots, it says why. If the issue changes no user interface, its pull request comment says so and later runs do not try again. If the issue changes a UI but the tester could not start the application or reach the screens, it comments the reason on the issue (once, until screenshots are published again) and tries again on its next run of the pull request, after a fix or a conflict resolution. To help it, make sure the application can start on a CI runner without secrets (a start, dev, or preview script, and an `.env.example` with placeholder values), or describe in the issue body how to start it and which screens to open.

The images are stored on a `squadron-screenshots` branch that Squadron creates and never merges (deleting it breaks the images in old comments), and are kept for 30 days as a workflow artifact. If a branch protection rule blocks pushes to that branch, only the artifact is available.

## Fewer questions, fewer credits

- **Defaults first.** The requirements check answers what the repository, the mockups, or common practice settle (names, styling, message wording, empty states, formats, and similar details) instead of asking. It asks at most 5 questions, each one explaining why no default works. The defaults it chooses are posted on the issue as `Squadron coder assumptions` and listed in the pull request. Correct one by writing the right behavior in the issue body.
- **No repeated research.** The coder gets the files and decisions the requirements check found instead of researching the repository again. Add an `AGENTS.md` or `.github/copilot-instructions.md` with your conventions: the agents read it, which saves both questions and exploration.
- **Incremental reviews.** After a fix, the reviewer reviews only what changed since its last review and checks that its findings were resolved.
- **Tests are written once.** After a fix, the tester reruns the tests it already wrote instead of starting a new session.
- **Cheaper roles.** Set `SQUADRON_TESTER_MODEL` or `SQUADRON_REVIEWER_MODEL` to a low-cost model (see [Setup](#setup)). Fixes already run on the least expensive model unless `SQUADRON_FIX_MODEL` says otherwise.
- **No AI review when it adds little.** Pull requests that only change documentation (`docs/` and `.md`, `.mdx`, `.rst`, `.adoc` files), or that change at most `SQUADRON_SKIP_REVIEW_MAX_LINES` lines, are approved without an AI review and go straight to the tester.
- **Fast track for small tasks.** Add `directive:fast-track` to an issue to skip both the requirements check and the AI review (see [Issue directives](#issue-directives)).

## Update from the template

Run **Actions → Squadron Update → Run workflow** to copy the latest Squadron files from the Squadron template's default branch.

1. The workflow first compares its own file (`.github/workflows/update.yml`) with the template's. If it changed, it commits the new version as `chore: update Squadron update workflow`, relaunches itself, and stops; the relaunched run performs the update with the new version.
2. Otherwise it copies the template files explicitly listed in the workflow (the Squadron issue forms, scripts, skills, and workflows under `.github/`, plus `SQUADRON.md`, `SQUADRON-CHANGELOG.md`, and `USAGE.md`), then commits and pushes the changes as `chore: update Squadron`. If those files already match, it commits nothing.
3. It then starts **Squadron Setup**, which is safe to run any number of times: it brings the labels in line with the updated template (including deleting model labels the template no longer lists) and checks the secrets.

## Issue directives

Add these labels to an issue, before it starts, to change how the agents handle it. Every agent reads them from the issue, including on later review, test, and fix runs.

- `directive:skip-requirements-check`: the coder implements the issue directly, without the requirements check.
- `directive:fast-track`: for small, well-specified tasks. The coder implements the issue without the requirements check, and every review is skipped: the pull request goes straight to the tester, whose test run still gates the merge.
- `directive:use-model-<model>-cost-<low|medium|high>`: every agent (coder, reviewer, tester) runs Copilot with that model instead of the default, except the requirements check, which always uses the least expensive listed model (the first `low` model in `.github/squadron-models.txt`). The cost tier shows the model's relative price. Low is under $2, medium is $2 to $8, and high is over $8 per 1M output tokens, from GitHub's per-token pricing. The models come from `.github/squadron-models.txt`, which lists models included in Copilot Pro. Use one model label per issue. If several are set, the first in alphabetical order is used.

The listed files are overwritten, so customizations in them will be lost. Other files, including your own files under `.github/` and `README.md`, are left unchanged. Files removed from the template are not deleted from your repository.

See the [changelog](SQUADRON-CHANGELOG.md) to find all the available updates.

## Workflow

1. Create an issue from the Feature, Technical task, or Bug form. The form applies `status:todo`, which queues the issue for the coder. For other issues, add `status:todo` when the issue is ready. Squadron works on one issue at a time to avoid merge conflicts between its pull requests: if another issue is `status:refinement`, `status:in-progress`, `status:review`, or `status:testing`, the new issue gets a comment and waits, and it starts automatically when the pipeline is free (oldest queued issue first). The `squadron-requirements-helper` Copilot skill helps draft an issue that passes the coder's requirements check.
2. When the issue starts, it becomes `status:refinement` while the coder checks that the issue's requirements and scope are complete (or `status:in-progress` directly with `directive:skip-requirements-check` or `directive:fast-track`). If something blocking is missing, it comments the questions on the issue and removes its status label without implementing anything, and the next queued issue starts: answer the questions in the issue body (agents do not read comments), then add `status:todo` again. An issue gets at most 2 rounds of questions; after the second, the coder skips the check and implements the issue as written, with the smallest reasonable assumptions. The check always runs on the least expensive listed model. Otherwise the issue becomes `status:in-progress` and the coder implements it, documents it (user-facing Markdown pages in `docs/`, indexed in `docs/README.md`, for every new or changed feature, option, or behavior, and doc comments on new or changed public code), opens a pull request from `squadron/issue-<number>` that contains `Closes #<number>`, and queues review with `agent:reviewer`.
3. The issue becomes `status:review` while the reviewer checks the code and documentation against the issue (missing documentation blocks approval) and posts a verdict comment. On approval the issue becomes `status:testing` and the PR gets `agent:tester`; otherwise the issue returns to `status:in-progress` and the PR gets `agent:coder`. The coder then fixes the same PR and queues another review. The AI review is skipped, and the PR approved, when the issue has `directive:fast-track`, when the PR only changes documentation, or when it changes at most `SQUADRON_SKIP_REVIEW_MAX_LINES` lines.
4. The tester uses only the issue title and body as its requirements source. It adds or updates tests matching `SQUADRON_TEST_PATHS`, makes sure `SQUADRON_TEST_COMMAND` works (adding a missing test script, runner, test project, or test dependency if needed), takes screenshots when the issue changes a UI, and never weakens tests or changes product code. Later tester runs on the same pull request rerun those tests without writing new ones. The workflow then reinstalls dependencies and runs the command as the merge gate. On success it comments `Squadron tester passed` with the tested commit and queues the coder. The coder first checks whether the PR conflicts with its base branch. If it does, the coder resolves the conflicts, pushes a merge commit, comments the list of conflicting files, and sends the PR back to the reviewer, so the resolved code is reviewed and tested again. Otherwise it squash-merges the PR (or enables auto-merge when required checks are still running) as long as the branch has not changed since; on failure it comments the last 80 log lines, returns the issue to `status:in-progress`, and queues the coder.
5. When the PR is merged, the issue becomes `status:done`.

The reviewer verdict is a pull request comment, not a GitHub approval review. Branch protection and required checks remain authoritative.

## When something fails

Every failed run comments on the issue or pull request with a link to the run. To retry, re-apply the label named in the comment: `status:todo` on the issue for the coder, or `agent:coder`, `agent:reviewer`, or `agent:tester` on the pull request. If the coder could not merge because the branch changed after the tester passed, re-apply `agent:tester`. If it could not resolve merge conflicts, re-apply `agent:coder` to retry, or resolve them yourself, push, and re-apply `agent:reviewer`; conflicts in `.github/workflows` always need a person. If the coder fix makes no changes, it automatically asks the reviewer for a fresh review, once per commit. If it makes no changes again, re-applying `agent:coder` would repeat the same result: resolve the remaining findings yourself (or update the issue), then re-apply `agent:reviewer`.

To keep AI costs bounded, the agents stop looping on a pull request after 2 rounds of fixes for blocking reviews or 1 round of fixes for test failures (change them with `SQUADRON_MAX_REVIEW_FIX_ROUNDS` and `SQUADRON_MAX_TEST_FIX_ROUNDS`). The coder then comments that it reached the limit and the pull request waits for a person: fix it yourself and re-apply `agent:reviewer`, or update the issue and re-apply `agent:coder`, which gives the agents a new budget of rounds. Each agent session also has a time limit (requirements check 15 minutes, implementation 45, conflict resolution 30, fixes 30, review 20, tests 30); a session that runs over fails like any other failure.

The next queued issue starts automatically as soon as the pipeline is free: after a merge, after the requirements check sends an issue back, or after the coder fails before opening a pull request (that issue leaves the queue; add `status:todo` to retry). Once a pull request exists, its issue keeps the pipeline busy until the pull request merges or closes, even after a failure, so queued issues wait: retry it with the label named in the comment, or close the pull request to free the pipeline. Closing a Squadron pull request without merging removes the issue's status; add `status:todo` to queue it again.

Only pull requests from `squadron/issue-<number>` branches in this repository are automated. Pull requests you open yourself are left alone.

## What agents cannot change

Agents never publish changes under `.github/workflows`. If an issue needs a GitHub Actions workflow (for example CI, releases, or deployments), the coder's requirements check sends it back to its author until the issue either limits the scope to what agents can deliver (scripts, configuration, documentation, or an example workflow stored outside `.github/workflows`) or states that a person will add the workflow. The reviewer does not block a pull request for a missing workflow change; it mentions it as a manual follow-up. Add or change workflow files yourself.
