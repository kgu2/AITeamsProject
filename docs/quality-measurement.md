# Quality measurement

December 31, 2026 · Sprint 9, step 9.2

Ten fixed requirements show how well AgentOps works, and whether a new prompt or model makes it better or worse.

## Result

**7 of 10 succeeded without human help.** The target is 8 of 10, so the first measurement missed it. After one correction the two failed requests ran again and both succeeded. Together that is 9 of 10, see [below](#after-the-correction).

### Baseline

| ID  | Request                                  | Run        | Result                                                 | Tokens  | Minutes |
| --- | ---------------------------------------- | ---------- | ------------------------------------------------------ | ------- | ------- |
| B01 | New: welcome card                        | RUN-000048 | Success                                                | 79,252  | 5.7     |
| B02 | New: character counter                   | RUN-000050 | Success                                                | 103,820 | 7.0     |
| B03 | New: phone link                          | RUN-000051 | Success                                                | 89,531  | 6.0     |
| B04 | New: checklist                           | RUN-000052 | **Failed.** Lint error, and the repair stopped         | 136,160 | 7.4     |
| B05 | New: button that asks for a second click | RUN-000053 | Success                                                | 89,170  | 5.7     |
| B06 | New: discount calculator                 | RUN-000054 | **Failed.** Lint error, and the repair stopped         | 146,118 | 7.6     |
| B07 | Change: second line of text              | RUN-000049 | Success                                                | 60,230  | 5.1     |
| B08 | Change: title set in the page builder    | RUN-000055 | Success                                                | 82,450  | 5.1     |
| B09 | Change: loading text                     | RUN-000056 | Finished, but **a person had to ask for a correction** | 158,049 | 7.7     |
| B10 | Change: bold text                        | RUN-000057 | Success                                                | 78,656  | 5.8     |

The average is 102,000 tokens and 6.3 minutes. Waiting for approvals is not included in the time. All ten returned a usable change at the first attempt, and no run needed the automatic second attempt. Before Sprint 8, 8 of 16 failed runs ended because the Developer returned none.

### After the correction

Only the instruction for the error analysis changed. The two requests that had failed ran again:

| ID  | Run        | Result                                                              | Tokens  | Minutes |
| --- | ---------- | ------------------------------------------------------------------- | ------- | ------- |
| B04 | RUN-000058 | Success. A lint error was found on GitHub and repaired              | 276,791 | 18.0    |
| B06 | RUN-000059 | Success. A component test failed for a real reason and was repaired | 266,181 | 12.8    |

- **9 of 10 is a combined figure:** 7 from the baseline and 2 from the second run. The ten were not all repeated, so the target of 8 is met only in this combined form. The other eight never reach the changed instruction.
- **A repair is expensive.** It costs about 2.7 times the tokens of a run without one, and a second approval of the corrected code.
- RUN-000058 stood still for about 4 minutes, because its chain of background jobs was limited to 64. The limit is now 1,000.
- RUN-000059 was merged and reached Salesforce.

The target stays at 8 of 10.

## What it showed

**The repair never repaired anything.** In B04 and B06 a test on GitHub failed because of one line. The analysis found the line and the right correction, and then stopped the run because "the tests have not passed yet". They cannot pass before the correction exists. The instruction now says when to continue and when to stop, and the second run shows that it works.

**A defect that no agent saw.** B09 showed its loading text only when a value was `undefined`. In Salesforce that value is an empty object, so the text would never have appeared. QA, the Code Reviewer and the tests all accepted it. A person who reads the code remains necessary.

**Reviewers object too easily.** In 2 of the 8 correct results the Code Reviewer asked for changes that were not needed, for example for prices above 10²¹.

## How success is counted

A run succeeds when all of these are true:

1. It reaches **Completed**, which includes the tests on GitHub.
2. Every file holds the text that the requirement asks for.
3. Nobody asked for a correction at the final approval.

Automatic repairs are allowed and counted separately.

Claude read the code of each run and gave the final approvals, because the owner had delegated them. The two earlier approvals of each run were given automatically, so this does not measure the quality of requirements or designs.

One measurement is a small sample. Models vary, so do not judge a change by a difference of one run.

## Run it again

You need the Salesforce CLI, signed in as `agentops-dev`. Ten runs use about 1 million tokens and 70 of the 2,500 Files a day. Do not merge anything into the sandbox until they are finished.

```bash
node scripts/benchmark/benchmark.mjs start            # all ten, or for example: start B04 B06
node scripts/benchmark/benchmark.mjs watch 30         # approves the first two gates, saves the code
node scripts/benchmark/show.mjs B04                   # read the code before you decide
node scripts/benchmark/benchmark.mjs approve B04 "Reviewed."
node scripts/benchmark/benchmark.mjs changes B09 "Say what is wrong."
node scripts/benchmark/benchmark.mjs watch 30         # follows the tests and repairs
node scripts/benchmark/benchmark.mjs report
```

Set `BENCHMARK_DIR` to a new folder for each measurement. Copy its `results.json` to `scripts/benchmark/` to keep it, and compare it with the [baseline](../scripts/benchmark/baseline-2026-12-31.json) and the [second run](../scripts/benchmark/repair-2026-12-31.json).

Do not change the [requirements](../scripts/benchmark/requirements.json). If one has to change, raise `version` in that file and measure a new baseline. Close the pull requests afterwards.
