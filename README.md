<div align="center">
  
  ![Logo](logo.svg)
  
</div>

# Squadron

**A GitHub Actions template for a three-agent engineering workflow.**

Squadron turns labeled GitHub issues into a coordinated implementation, review, and test cycle. It uses issue labels for status tracking, so it does not require a GitHub Project. It works with JavaScript/TypeScript, Python, C#/.NET, and Java projects, builds UIs from mockups committed to the repository or attached to the issue as images, and posts screenshots of the result on the issue.

## The workflow

1. **Start with an issue.** Choose a Feature, Technical task, or Bug form. Each form applies `status:todo`, which queues the issue for the coder. Squadron works on one issue at a time to avoid merge conflicts; queued issues start automatically, oldest first.
2. **Implement.** The coder first checks that the issue's requirements leave no doubt; if not, it comments the missing requirements and sends the issue back to its author. Otherwise it implements the issue, documents it (user-facing pages in `docs/` and doc comments on new or changed code), and opens a pull request.
3. **Review.** The reviewer checks the code and documentation against the issue. It queues the tester on approval or returns the same pull request to the coder when changes are needed. Documentation-only pull requests and `directive:fast-track` issues skip the AI review to save credits.
4. **Test.** The tester uses the issue as its requirements source and runs the configured test command. Success or failure, it returns the pull request to the coder.
5. **Merge.** After a successful test run, the coder squash-merges the pull request. If it conflicts with the base branch, the coder resolves the conflicts first and sends the pull request back through review and testing.

Issue status is tracked with `status:todo` (queued), `status:refinement` (requirements check), `status:in-progress` (implementation or fixes), `status:review` (code review), `status:testing`, and `status:done`. Agent handoffs use `agent:coder`, `agent:reviewer`, and `agent:tester`. `directive:*` labels on an issue skip the requirements check or switch the agents to another model (see [USAGE.md](USAGE.md#issue-directives)).

## Get started

1. Use this repository as a template to create your product repository.
2. Add the `COPILOT_GITHUB_TOKEN` and `SQUADRON_GITHUB_TOKEN` secrets described in the [usage guide](USAGE.md).
3. Run **Actions → Squadron Setup** to create the labels and check the secrets. It is safe to run again, and **Squadron Update** runs it after every update.
4. Create an issue from one of the forms to start the workflow. For manually created issues, add `status:todo` when the issue is ready.

To update the workflow files and template guides later, run **Actions → Squadron Update**. It first updates itself and relaunches if its own workflow changed, then copies the latest versions of the template's Squadron files (listed in the workflow) without touching your other `.github/` files.

If a step fails, Squadron comments with a link to the run and the label to re-apply to retry.

The repository includes issue forms for feature requests, technical tasks, and bugs. See [USAGE.md](USAGE.md) for setup details and [SQUADRON.md](SQUADRON.md) for template workflow and maintenance context.

## For generated products

This README describes the Squadron template. Replace it with your product's overview, setup, and usage when you create a product from this repository. Keep template-specific maintenance information in `SQUADRON.md`.
