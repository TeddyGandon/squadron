#!/usr/bin/env python3
"""Turn the requirements check's Copilot output into an issue comment, a verdict, and a handoff.

Usage: extract-requirements-report.py <copilot-output-file> <comment-file> [<handoff-file> <assumptions-comment-file>]

Finds the first JSON object with a boolean "ready" field in the output and writes
ready=true|false to $GITHUB_OUTPUT.
- Not ready: writes the missing-requirements comment to <comment-file>.
- Ready: writes <handoff-file>, the checker's findings for the coder (assumptions to apply
  and the files to read first), so the coder does not redo the research, and, when there are
  assumptions, <assumptions-comment-file>, an issue comment listing them for the author.

A "ready": false verdict without any listed requirement is treated as ready, so the coder is
never blocked without an actionable question. A question that comes with a proposed answer
(an "assumption", "default", or "proposed_answer" field) is not blocking: it becomes an
assumption. Missing or malformed optional fields are tolerated.
"""
import json
import os
import sys
from pathlib import Path

HEADER = "## Squadron requirements check"
# Not a requirements-check prefix: these comments do not count as refinement rounds.
ASSUMPTIONS_HEADER = "Squadron coder assumptions"
ANSWER_KEYS = ("assumption", "default", "proposed_answer", "suggested_answer")


def find_report(text):
    decoder = json.JSONDecoder()
    for offset, character in enumerate(text):
        if character != "{":
            continue
        try:
            report, _ = decoder.raw_decode(text, offset)
        except json.JSONDecodeError:
            continue
        if isinstance(report, dict) and isinstance(report.get("ready"), bool):
            return report
    return None


def text(value):
    return str(value or "").strip()


def format_requirement(index, requirement):
    if not isinstance(requirement, dict):
        return f"{index}. {requirement}"
    topic, question, reason = text(requirement.get("topic")), text(requirement.get("question")), text(requirement.get("reason"))
    line = f"{index}. **{topic}:** {question}" if topic else f"{index}. {question}"
    if reason:
        line += f"\n   _Why:_ {reason}"
    return line


def format_assumption(assumption):
    if not isinstance(assumption, dict):
        return f"- {assumption}"
    topic, value = text(assumption.get("topic")), text(assumption.get("assumption"))
    return f"- **{topic}:** {value}" if topic else f"- {value}"


def split_report(report):
    """Return (blocking questions, assumptions), moving answered questions to assumptions."""
    questions, assumptions = [], []
    raw_assumptions = report.get("assumptions")
    for item in raw_assumptions if isinstance(raw_assumptions, list) else []:
        if isinstance(item, dict) and text(item.get("assumption")) or isinstance(item, str) and item.strip():
            assumptions.append(item)
    raw_questions = report.get("missing_requirements")
    for item in raw_questions if isinstance(raw_questions, list) else []:
        if not item:
            continue
        answer = next((text(item.get(key)) for key in ANSWER_KEYS if isinstance(item, dict) and text(item.get(key))), "")
        if answer:
            assumptions.append({"topic": text(item.get("topic")), "assumption": answer})
        else:
            questions.append(item)
    return questions, assumptions


def refinement_round():
    """Return (this round's number, max rounds) from the workflow env, or (0, 0) if unset.

    REFINEMENT_ROUND is the number of earlier requirements-check comments on the issue.
    """
    try:
        previous = int(os.environ.get("REFINEMENT_ROUND") or 0)
        max_rounds = int(os.environ.get("MAX_REFINEMENT_ROUNDS") or 0)
    except ValueError:
        return 0, 0
    return previous + 1, max_rounds


def main():
    output_path, comment_path = Path(sys.argv[1]), Path(sys.argv[2])
    handoff_path = Path(sys.argv[3]) if len(sys.argv) > 3 else None
    assumptions_path = Path(sys.argv[4]) if len(sys.argv) > 4 else None
    report = find_report(output_path.read_text(encoding="utf-8", errors="replace"))
    if report is None:
        print("::error::Requirements check response did not contain a valid JSON report.", file=sys.stderr)
        raise SystemExit(1)

    questions, assumptions = split_report(report)
    ready = report["ready"] or not questions
    if not report["ready"] and ready:
        print("::notice::The requirements check listed no blocking question without a default: the issue is ready.")

    if not ready:
        lines = [
            HEADER,
            "",
            "The coder did not start: the issue is missing requirements needed to implement and test it without guessing.",
            "",
            text(report.get("summary")),
            "",
            "### Missing requirements",
            "\n".join(format_requirement(i, r) for i, r in enumerate(questions, start=1)),
        ]
        if assumptions:
            lines += [
                "",
                "### Assumptions the coder will make",
                "No answer is needed for these; correct them in the issue body if they are wrong.",
                "",
                "\n".join(format_assumption(a) for a in assumptions),
            ]
        lines += [
            "",
            "### Next step",
            "Answer these points **in the issue title or body** (the coder and tester only read those, not comments), "
            "then add `status:todo` again to queue the issue for the coder.",
        ]
        round_number, max_rounds = refinement_round()
        if max_rounds:
            lines += [
                "",
                f"_Refinement round {round_number} of {max_rounds}._"
                + (
                    " This was the last round: next time, the coder skips the requirements check and "
                    "implements the issue as written, making the smallest reasonable assumptions."
                    if round_number >= max_rounds
                    else ""
                ),
            ]
        comment_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    else:
        files = report.get("relevant_files")
        files = [text(f) for f in files if text(f)][:15] if isinstance(files, list) else []
        if handoff_path and (assumptions or files or text(report.get("summary"))):
            handoff = ["The requirements check already researched the repository for this issue:"]
            if text(report.get("summary")):
                handoff += ["", text(report.get("summary"))]
            if files:
                handoff += ["", "Files to read first (to change or to imitate):", *[f"- {f}" for f in files]]
            if assumptions:
                handoff += ["", "Apply these decisions where the issue is silent:", *[format_assumption(a) for a in assumptions]]
            handoff_path.write_text("\n".join(handoff) + "\n", encoding="utf-8")
        if assumptions_path and assumptions:
            assumptions_path.write_text(
                "\n".join(
                    [
                        f"{ASSUMPTIONS_HEADER}: the requirements check found no blocking question, so the coder started. "
                        "Where the issue is silent, it applies these decisions:",
                        "",
                        *[format_assumption(a) for a in assumptions],
                        "",
                        "If one is wrong, write the right behavior in the issue body before the pull request merges "
                        "(the reviewer and tester read the body), or fix it on the pull request yourself.",
                    ]
                )
                + "\n",
                encoding="utf-8",
            )

    github_output = os.environ.get("GITHUB_OUTPUT")
    if github_output:
        with open(github_output, "a", encoding="utf-8") as handle:
            handle.write(f"ready={str(ready).lower()}\n")


if __name__ == "__main__":
    main()
