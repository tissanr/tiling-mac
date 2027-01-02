# Review

What a review of a pull request checks, how its findings are graded, how the verdict follows from them, and the comment that records it. These rules are the same whoever runs the review: the reviewer job of either vendor, and an on-demand review, including a builder checking its own change before it opens a pull request. How and when a review runs (locks, worktrees, labels, the checks on GitHub, merging) is in [pipeline.md](pipeline.md) and the [job files](pipeline.md#job-definitions).

## What a review checks

Review against the issue the pull request closes:

- the change is exactly the issue's scope, nothing more;
- every acceptance criterion is met, and the e2e test it names exists and drives the outermost interface (until the [e2e harness](../AGENTS.md#end-to-end-tests) exists: the issue says what is checked by hand instead, and the pull request says that nobody has checked it yet);
- unit or integration tests **and** the e2e test; a bug fix starts with a failing regression test;
- no weakened checks: no skipped or deleted tests, no assertion loosened without a reason, no step dropped from `ci/run` or the workflow, no `--no-verify`;
- consistent with the [README](../README.md) and the deliverable's docs, and they are updated where the change makes them wrong;
- no window ends up where its user can't reach it;
- for an expansion: each new implementation issue has a scope, acceptance criteria naming its e2e test, `Depends on #n` lines including `Depends on #<the expansion issue>`, and an `agent:` label; the pull request's dependency table ([Builder](../pipeline/jobs/builder.md#builder-steps), step 3) is complete and correct, checked against the issues themselves; each of them is `status:blocked` until the expansion is merged, never `status:ready` or `status:in-progress`.

Never build, run or test the app on the Mac for a review, not even one test or a mutation ([No runs on the Mac](pipeline.md#no-runs-on-the-mac)). What the checks on GitHub don't show is judged by reading.

## First review or re-review

Only the first review of a pull request is a full review. It reports every finding it has, graded by the [phase bar](#phase-bars), and puts the most important first.

A pull request with an earlier `Review-by:` comment gets a *re-review*, not a fresh one, whatever that comment's verdict. This includes a pull request that passed but has to be reviewed again because its head or the dev base moved before the merge. A re-review after a `pass` gets that comment and the changes since the head it reviewed. If the only new commit is the merge of `dev` that `ci/pipeline-checks update` made and checked, it looks at the checks of the new head and at whether the change still works with what `dev` brought in: what moved, was renamed or now behaves differently. It is short, but it is a review with a record of its own; the old record never merges the new head.

A pull request whose last `Review-by:` comment asked for changes gets a re-review as follows. Give the reviewer that comment, the `Fixed-by:` comment after it, and the changes since the head it reviewed (`git diff <Reviewed-head>..<head>`, leaving out what merging the captured dev base brought in; an older review without a `Reviewed-head:` line names its head in the text). Regrade earlier findings under the [phase bar](#phase-bars) that applies now. Verify that every finding still graded blocking is fixed with the requested tests, and check the new changes for blocking defects.

If an earlier blocker is now non-blocking, it no longer needs a fix. Name it in the summary and report it as non-blocking so it goes into the `Follow-ups from #<pr>` issue if unfixed. The reviewer job opens that issue [after every merge](../pipeline/jobs/reviewer.md#follow-ups-after-every-merge), whoever merged.

A re-review blocks only on:

- an earlier blocking finding that is not fixed, or fixed without the requested tests;
- a blocking defect in code changed since the reviewed head (the fixes themselves);
- a red check on the head, unless every failure is [outside the change](#ci-failures-outside-the-change).

A new finding in code that has not changed since the reviewed head is non-blocking, however it would be graded in a first review: the first review had its chance to find it. It goes into the `Follow-ups from #<pr>` issue. The one exception is a defect that makes an acceptance criterion fail; name the criterion in the finding.

## Severity

Every finding is `blocking` or `non-blocking`. A test that would still pass if what it claims to test were broken is blocking. The [phase bar](#phase-bars) says which rules grade the rest.

### Full bar

- *Blocking:* a required check fails on the head and the failure is not [outside the change](#ci-failures-outside-the-change); an acceptance criterion is not met or its named e2e test is missing or does not drive the outermost interface; a test level is missing; a check is weakened; the change goes beyond the issue's scope; or the change is wrong at what it is for: it does something the README or the deliverable's docs rule out, can lose or hide a user's window, breaks behaviour that worked, or (for an expansion) leaves a design that contradicts itself or the docs, can deadlock or lose work, or an issue that cannot be built as written.
- *Non-blocking:* everything else, such as a case that ends in a clear message rather than in a wrong layout, edge cases beyond the acceptance criteria, missing extra tests, naming, wording and style.

When in doubt, ask whether merging as is would let a later issue build on something wrong. If yes, it is blocking.

### Phase bars

| Milestone | Bar |
|---|---|
| any other | full |

The table names only exceptions above its last row, and there are none: every milestone has the full bar, and so does a pull request that closes no issue or an issue without a milestone. The owner sets a milestone's bar.

## Findings

A review returns a `summary`, its `findings` and its `process_notes` in the shape of [pipeline-verdict.schema.json](pipeline-verdict.schema.json): each finding has its `severity`, `file`, `line`, `problem` and `fix`. The verdict is not part of it.

## Process notes

A process note is an observation about how the work reached review, not about the code: the pull request is too large to review reliably in one pass, the issue's scope or acceptance criteria are unclear or missing something, the rounds keep finding new mistakes in the previous round's fixes, the review bar does not fit the milestone, a rule in `docs/pipeline.md`, a job file or this file got in the way. Give at most three, one or two sentences each, with the evidence (sizes, rounds, links); return an empty list when there is nothing to say.

A process note is never a finding. It has no severity, does not affect the verdict, and is no reason to withhold a `pass`. A problem in the code that must be fixed is a finding, even if its cause is a process problem. Process notes go to the owner through the retrospective, which reads every one ([Retrospective](../pipeline/jobs/retro.md#retrospective-daily-full-run-after-a-release)).

## Verdict

The verdict follows from the findings and CI, not from the reviewer's overall impression: `changes` if CI failed or any finding is blocking, otherwise `pass`. A `pass` may come with non-blocking findings.

CI failed if its last run on the reviewed head failed, whatever the cause: nothing merges without green checks. A review that asks for changes only because of failures outside the change does not count toward the [three-review limit](../pipeline/jobs/reviewer.md#reviewer-steps).

## CI failures outside the change

A CI failure that the change did not cause gets a second run, a record and no review round. There are three outcomes of a CI run:

| Outcome | How it is told | What the reviewer does |
|---|---|---|
| CI did not run | the check is missing, or not finished after 45 minutes | No review: nothing is known about the commit ([pipeline](pipeline.md#who-implements-who-reviews)) |
| Every failure is outside the change | the evidence below, for each failure | The failed jobs once more, if the review has no blocking finding |
| Any other failure | — | A blocking finding for each failure the change may have caused: `changes`, and it counts |

**Evidence.** The reviewer's opinion is not enough. Each failure outside the change needs one of these, named in the record as `why`:

| `why` | Holds if |
|---|---|
| `untouched` | The failing test is one of the app's, under `Tests/`, and the pull request, on either side of a rename, changes none of the files such a test is built from or run by: `Sources/`, `Tests/`, `Resources/`, `Package.swift`, `Package.resolved`, `Makefile`, `AppInfo.plist`, `ci/run`, `.github/` |
| `recorded` | An issue already names the same test with the same error, from a CI run without this change (another pull request, or `dev`), and its fix is not in the tested base |
| `host` | The run ended with no failing test, lint or build error, and its log ends with an error of GitHub or the runner (the runner was lost, an action or toolchain could not be fetched). The job's time limit is not `host`: the change may be what takes the time |

- Passing on a rerun is no evidence. A race that the change itself brought in passes on a rerun too.
- A failure that takes other tests down with it is one failure: the record names the first test, and the comment says how many followed.

**Always recorded,** also when the second run passes. Before posting the review, look through all issues, open and closed, for the test's name. Comment the new sighting on an open one, or on a closed one whose fix is not in the tested base. Otherwise open an issue labelled `bug`, without a `plan:` label, with the test, the error, the step, the runner image, the head and base, and the link of the run. If a closed issue's fix is in the tested base, the failure is a new one and gets a new issue that links the old.

**The second run.** At most one per review, on the same head, with `gh run rerun <run> --failed`, and only when every failure of the first run is outside the change and the review found nothing blocking. If it passes, CI passed. If it fails, its failures are judged by the same evidence.

A failure outside the change is no finding: it is only in the record's `ci_runs` and in the comment's CI line. The merge guard checks the record's form, the named issues and, for `untouched`, the pull request's changed files. It cannot check that the failing test is one `untouched` covers, that an issue describes the same failure, or what a log says; the reviewer does that.

## Review comment

The review comment holds `Review-by: <reviewer model> (review job)`, a line `Reviewed-head: <head SHA>`, the verdict, every finding with its severity, file, line, problem and fix, and a CI line that names every run, its result and the issues of its failures, so that a rerun is always visible. Post the findings and severities as given; do not soften, drop or re-grade them.

Include one machine-readable line `Pipeline-review: <JSON>` after the `Review-by:` line. Its JSON object has exactly `head` (full reviewed head SHA), `base` (the `dev` commit that head contains, `base_sha`), `ci` (the result of the last CI run on that head: `"pass"` only if `ci/pipeline-checks wait` said green in this run), `ci_runs`, `summary` and `findings` (the unchanged array in `pipeline-verdict.schema.json`). Process notes are not part of it: the merge guard accepts exactly those six fields. Record the CI results as the reviewer read them from GitHub, never from the PR body.

`ci_runs` has one entry per CI run of this review, in order: one, or two after a [second run](#ci-failures-outside-the-change). Each has its `result` (`"pass"` or `"fail"`) and its `failures`, an empty list for a passed run and at least one entry for a failed one:

- `test`: the file and name of the failing test, or the step if no test failed;
- `error`: what it reported;
- `issue`: the number of the issue that records it, and `why`: its [evidence](#ci-failures-outside-the-change). Both are `null` for a failure the change may have caused, which is also a blocking finding.

For example, after a failure outside the change and a passed second run:

```text
Review-by: Claude <model> (review job)
Pipeline-review: {"head":"<40 hex digits>","base":"<40 hex digits>","ci":"pass","ci_runs":[{"result":"fail","failures":[{"test":"Tests/TilingLayoutTests/StackOrderTests.swift: testAWindowThatIsGoneLeavesTheOrder","error":"XCTAssertEqual failed","issue":329,"why":"untouched"}]},{"result":"pass","failures":[]}],"summary":"Reviewed against issue #n.","findings":[]}
```

Each process note goes on a line of its own, `Process-note: <text>`, after the findings, as given. A review without process notes has no such line. An implementer may add `Process-note:` lines to its `Fixed-by:` comment by the same rules, so that both vendors' view of a round reaches the retrospective.

A report in chat, a builder’s CI report, an owner-decision comment and a label are not recorded review evidence. A change that touches only texts needs the same checks and a review like any other.
