# Squadron Changelog

## 2026-12-04

- **Screenshots are more reliable, and their absence is explained.** The tester tries harder to start the application (the project's start, dev, or preview script, missing dependencies installed, `.env.example` or placeholder settings). When it takes no screenshots, it says why: for an issue that changes no UI, a line in its pull request comment; for a UI change it could not capture, a comment on the issue with the reason. In that case it also tries again on its next run of the pull request, which it did not do before.

## 2026-12-03

- Runs started by an issue event are now named `Issue #<n>: <title>` in the Actions tab, so each run shows which issue started it. Squadron Vibe uses the name to list them on the issue.
- **Mockups as issue images.** Mockups no longer have to be committed: attach them to the issue as images from Squadron Vibe's issue form (Artifacts block). The requirements check, the coder, the reviewer, and the tester receive them like committed mockups. Run **Squadron Update** to get the new `fetch-issue-images.sh` script. See [Mockups](USAGE.md#mockups).
- **Even fewer AI credits per issue.**
  - The agents stop looping sooner: the coder now fixes blocking reviews at most 2 times (was 3) and test failures at most once (was 2) per pull request before asking a person. Change the limits with the new variables `SQUADRON_MAX_REVIEW_FIX_ROUNDS` and `SQUADRON_MAX_TEST_FIX_ROUNDS`.
  - The coder's review and test fixes now run on the least expensive listed model, unless the issue has a model label. Set the new variable `SQUADRON_FIX_MODEL` to use another model for fixes.
  - Pull requests that only change documentation skip the AI review and go straight to the tester. Set the new variable `SQUADRON_SKIP_REVIEW_MAX_LINES` to also skip it for pull requests up to that many changed lines.
  - New issue directive `directive:fast-track` for small tasks: no requirements check and no AI review; the tests still gate the merge. Run **Squadron Setup** (or **Squadron Update**) to create the label.
- **Better UIs from mockups.** Commit mockups to the repository and reference them in the issue by path. The coder now treats mockups as requirements: it lists every screen's layout, texts, and states, reuses the project's components, and, when the app can run, compares a screenshot of its result with the mockup and fixes the differences. The reviewer checks that every element of the mockups is implemented. See [Mockups](USAGE.md#mockups).
- **Screenshots of the result.** When an issue changes a UI, the tester takes screenshots and posts them on the issue in a `Squadron tester screenshots` comment, with captions and the test result. The images are stored on a new `squadron-screenshots` branch, which is never merged.
- **Fewer questions about obvious details.** The requirements check now chooses a default for anything the repository, the mockups, or common practice settle, and asks at most 5 questions, each explaining why no default works. A question that comes with a proposed answer is no longer asked. The chosen defaults are posted on the issue as `Squadron coder assumptions` and listed in the pull request body.
- **Fewer AI credits per issue.**
  - The coder receives the files and decisions found by the requirements check instead of researching again.
  - After a fix, the reviewer reviews only the new changes, and the tester reruns its existing tests instead of writing them again.
  - New optional variables `SQUADRON_CODER_MODEL`, `SQUADRON_REVIEWER_MODEL`, and `SQUADRON_TESTER_MODEL` set a default model per role, for example a low-cost model for the tester.
- **Python, C#/.NET, and Java support**, alongside JavaScript. Squadron detects the stack, sets up the right Python, .NET SDK, or Java version, installs the dependencies (pip, uv, Poetry, Pipenv, dotnet restore, Maven, Gradle), and defaults the test command and test file patterns to the stack's (`python -m pytest`, `dotnet test`, `mvn test`, `./gradlew test`). `SQUADRON_TEST_COMMAND` and `SQUADRON_TEST_PATHS` still override them, and JavaScript projects keep the same defaults. Build outputs (`bin/`, `obj/`, `target/`, `build/`, `.venv/`) are never committed by the agents. See [Supported languages](USAGE.md#supported-languages).

## 2026-12-01

- The agents no longer loop on a pull request for ever. The coder fixes blocking reviews at most 3 times and test failures at most 2 times per pull request; after that it comments that it reached the limit and a person takes over. Re-applying `agent:coder` after that comment gives the agents a new budget.
- Each Copilot session has a time limit (requirements check 15 minutes, implementation 45, conflict resolution 30, fixes 30, review 20, tests 30), so a stuck agent cannot keep spending. A session that runs over fails and is reported like any other failure.
- Refinement (the coder's requirements check) costs less. It always runs on the least expensive model listed in `.github/squadron-models.txt` (the first `low` model), whatever the issue's `directive:use-model-*` label, which now applies only to implementation, review, testing, and fixes. An issue gets at most 2 rounds of requirements questions: the second comment says it is the last round, and the next time the issue starts the coder skips the check and implements it as written, making the smallest reasonable assumptions.

## 2026-11-27

- The coder now documents its work more thoroughly: it writes user-facing documentation as Markdown pages in the `docs/` directory (created if missing, indexed in `docs/README.md`, linked from the root `README.md`) for every new or changed feature, option, configuration key, environment variable, API, or behavior, with a usage example, and adds doc comments to new or changed public functions, classes, and modules. The reviewer treats missing documentation in `docs/`, product docs written elsewhere, or missing doc comments as a blocking finding, so the pull request goes back to the coder until it is documented.

## 2026-11-25

- Two new statuses make it easier to see where an issue is: `status:refinement` while the coder checks the requirements, and `status:review` while the reviewer checks the pull request. An issue now goes `status:todo` → `status:refinement` → `status:in-progress` → `status:review` → `status:testing` → `status:done`. With `directive:skip-requirements-check` it goes straight to `status:in-progress`. Both new statuses keep the pipeline busy, like `status:in-progress` and `status:testing`. **Squadron Update** runs **Squadron Setup**, which creates the new labels.

## 2026-11-24

- New issue directive labels (all the same color). `directive:skip-requirements-check` makes the coder implement the issue without checking its requirements. `directive:use-model-<model>-cost-<low|medium|high>` makes every agent use that Copilot model for the issue. The available models, all included in Copilot Pro, are listed in `.github/squadron-models.txt`.
- **Squadron Setup** is now idempotent: it creates or updates every label and deletes model labels that are no longer listed. **Squadron Update** runs it automatically after each update.

- The next queued issue now starts whenever the pipeline is free, whatever freed it: a new `next-issue` job runs at the end of every Squadron workflow run and when an issue closes, instead of only after some paths. This fixes queued issues not starting after the coder rejected an issue.
- When the coder fails before opening a pull request, the issue now leaves the queue so the next issue can start. Add `status:todo` to retry it.

## 2026-11-20

- Fixed queueing when three or more issues get `status:todo` at once. GitHub cancelled the claims in between, so those issues got no queue comment. Each claim now processes the whole queue: it starts the oldest issue when the pipeline is free and comments on every other waiting issue.
- When the coder makes no changes for the latest feedback, it now asks the reviewer for a fresh review instead of failing, once per commit. If it makes no changes again on the same commit, it fails and asks a person to step in, as before.

## 2026-11-19

- Squadron now works on one issue at a time so its pull requests do not conflict with each other. A `status:todo` issue starts only when no other issue is `status:in-progress` or `status:testing`; otherwise it gets a comment and waits. The oldest queued issue starts automatically when the previous one is merged, closed, abandoned (its pull request closed without merging), or sent back for requirements. A failed issue keeps the pipeline busy until it is retried or closed.
- When the requirements check finds missing information, the issue now loses its status label instead of returning to `status:todo`, so the queue does not restart it. Add `status:todo` again after updating the issue.
- Closing a Squadron pull request without merging now removes its issue's status. Run **Squadron Setup** again to refresh the `status:todo` label description.

## 2026-11-18

- The coder now merges pull requests instead of the tester. When the tests pass, the tester comments `Squadron tester passed` with the tested commit and queues the coder, which squash-merges that commit (or enables auto-merge). It refuses to merge if the branch changed after the tests passed.
- Before merging, the coder checks for conflicts with the base branch. It resolves them, pushes a merge commit, comments the conflicting files, and sends the pull request back through review and testing. Conflicts in `.github/workflows` are left to a person.
- The coder now only follows Squadron comments posted with `SQUADRON_GITHUB_TOKEN`, so other users' comments cannot steer it.

## 2026-11-17

- Fixed a loop where the reviewer asked for a GitHub Actions workflow change that agents are not allowed to make, so the coder fix failed with no changes. The requirements check now returns issues that need workflow files to `status:todo` unless that part is marked out of scope or manual, and the reviewer reports missing workflow changes as a manual follow-up instead of a blocking finding.
- The reviewer also ignores requirements that only a workflow can meet (automatic CI, tagging, releases, deployments), not just missing workflow files. When the coder fix makes no changes, its comment now says to resolve the findings manually and re-apply `agent:reviewer` instead of retrying `agent:coder`.
- The requirements helper skill now warns when an issue needs a workflow file and helps scope it accordingly.

## 2026-11-15

- The **Squadron Update** workflow now updates itself first: if its own file changed in the template, it commits the new version and relaunches itself to finish the update.
- The update now copies an explicit list of template files instead of replacing the whole `.github/` directory, so your own `.github/` files are kept. It also commits `SQUADRON-CHANGELOG.md`, which was copied but not committed before.
- Added the manual **Squadron Update** workflow to sync the template's `.github/`, `SQUADRON.md`, and `USAGE.md` into product repositories and commit changes as `chore: update Squadron`.
- Documented the update process and its overwrite behavior; updated setup guidance for the token's Workflows permission.
- Added a changelog to understand the updates.

## 2026-11-14

- Added a requirements check before implementation. The checker identifies missing or ambiguous issue requirements, reports questions, and returns the issue to the ready state instead of starting implementation prematurely.
- Added the requirements-checker skill and report extraction helper, and updated the workflow and documentation to describe the behavior.

## 2026-11-12

- Improved the role workflows and their handoffs, including shared label handling, dependency installation, setup checks, and clearer reporting.
- Added helper scripts and refreshed the workflow and template documentation.

## 2026-11-10

- Added a skill to help users write actionable issues.
- Expanded test-file matching to cover supported test files throughout the repository and centralized the test command and path configuration.
- Simplified the role workflows and updated their documentation.

## 2026-11-02

- Improved tester dependency installation, test command handling, and reviewer/coder label transitions.
- Switched issue processing to use `status:todo` as the coder trigger.
- Updated the README and usage guidance.

## 2026-11-01

- Established the initial GitHub Actions workflow for issue-driven coding, review, and testing, with Feature, Technical task, and Bug issue forms.
- Added workflow setup and documentation, plus the Squadron logo and project branding.
- Improved workflow reliability with token-permission checks, reviewer response validation, safer report extraction, and tester handling for unmatched test paths.
- Updated successful tester runs to squash-merge pull requests and refined the workflow guidance.
