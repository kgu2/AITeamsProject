# Quality and speed

How well and how fast AgentOps works, measured on January 2, 2027 after Sprint 10, and how to measure it again.

## Result

- **9 of the 10 original requests succeeded without human help.** The target is 8. On December 31, 2026 it was 7.
- **3 of the 4 new, harder requests succeeded.** They are two larger ones with five files each and two Apex ones.
- **36% fewer tokens** for the original ten: 657,340 instead of 1,023,436. The target was 30%. A build now uses about 66,000 tokens.
- **No check on GitHub failed after publishing.** The [early tests](REFERENCE.md#tests-before-the-approval) found two problems before, a failing test in B02 and a broken code rule in B04. The Developer corrected both without a person.
- A build takes **about 5 to 6 minutes** of work, with seven to fourteen running at the same time. The early tests add 1 to 2 minutes.

| ID  | Request                                             | Run        | Result                                                              | Tokens  | Tokens before | Minutes |
| --- | --------------------------------------------------- | ---------- | ------------------------------------------------------------------- | ------- | ------------- | ------- |
| B01 | New: welcome card                                   | RUN-000077 | Success                                                             | 44,392  | 79,252        | 5.5     |
| B02 | New: character counter                              | RUN-000078 | Success. The early tests found an error, the Developer corrected it | 78,756  | 103,820       | 6.9     |
| B03 | New: phone link                                     | RUN-000079 | Success                                                             | 69,586  | 89,531        | 5.3     |
| B04 | New: checklist                                      | RUN-000080 | Success. The early tests found an error, the Developer corrected it | 97,220  | 136,160       | 6.6     |
| B05 | New: button that asks for a second click            | RUN-000081 | Success                                                             | 55,633  | 89,170        | 4.9     |
| B06 | New: price calculator                               | RUN-000082 | **Needed a person.** The price field did not accept cents           | 108,732 | 146,118       | 8.0     |
| B07 | Change: second line of text                         | RUN-000083 | Success                                                             | 44,384  | 60,230        | 4.9     |
| B08 | Change: title set in the page builder               | RUN-000084 | Success                                                             | 50,926  | 82,450        | 4.2     |
| B09 | Change: loading text                                | RUN-000085 | Success                                                             | 56,565  | 158,049       | 4.6     |
| B10 | Change: bold text                                   | RUN-000086 | Success                                                             | 51,146  | 78,656        | 4.3     |
| B11 | Larger change: two components, five files           | RUN-000087 | Success                                                             | 94,539  | –             | 4.8     |
| B12 | Larger new component with a style sheet, five files | RUN-000088 | Success                                                             | 91,735  | –             | 5.5     |
| B13 | Apex change: add working days                       | RUN-000089 | Success                                                             | 57,886  | –             | 5.0     |
| B14 | New Apex class: initials of a name                  | RUN-000090 | **Needed a person.** One test expected a wrong value                | 102,117 | –             | 7.7     |

"Before" is the [first measurement](#first-measurement). Waiting for approvals is not included in the minutes.

After the measurement, the results of all 14 were installed in Salesforce as a dry run. It succeeded, and the 9 Apex tests passed. Nothing was merged.

**What this does not show**

- **B05 and B06 are not identical to before.** Their components exist in the sandbox now, so both requests use a new name, and the agents can copy the existing component. Without these two, the saving is 37%.
- **The wording of B11 was made clearer** after a trial build, before this measurement. In the trial the property got a different name than intended.
- **Each request ran once.** Models vary, so one success more or less is not a trend.

## What it showed

- **Read the code, and read the objections.** In B14 a test expected "AGH" instead of "AH". QA and the Code Reviewer both said so. The early tests could not, because they [do not run Apex](HISTORY.md#accepted-limits).
- **Tests and agents miss what only happens in Salesforce.** In B06 a price of 19.99 would have shown an error, because a number field accepts only whole numbers by default. All agents and tests accepted it. The price calculator of December 31 has the same error, and nobody noticed it then.
- **The Code Reviewer still objects too easily.** In B06 it asked for changes because of prices above 10²¹, and did not see the cents.

## First measurement

December 31, 2026, before Sprint 10: **7 of 10** succeeded without help.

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

Again after the correction of the repair, before the speed changes:

| ID  | Run        | Result                                                              | Tokens  | Minutes |
| --- | ---------- | ------------------------------------------------------------------- | ------- | ------- |
| B04 | RUN-000058 | Success. A lint error was found on GitHub and repaired              | 276,791 | 18.0    |
| B06 | RUN-000059 | Success. A component test failed for a real reason and was repaired | 266,181 | 12.8    |

Waiting for approvals is not included in the minutes.

What it showed:

- **Read the code.** B09 showed its loading text only when a value was `undefined`. In Salesforce that value is an empty object, so the text would never have appeared. QA, the Code Reviewer and the tests all accepted it.
- **Instructions matter.** In B04 and B06 the analysis found the right correction and then stopped, because "the tests have not passed yet". One changed instruction solved it.
- **Reviewers object too easily.** In 2 of the 8 correct results the Code Reviewer asked for changes that were not needed.

## Speed

The engine was made faster after Sprint 9, before the early tests were added. The same two requests before and after:

| Request | Before                 | First version          | With complete file lists |
| ------- | ---------------------- | ---------------------- | ------------------------ |
| B01     | 5.7 min, 79,252 tokens | 3.3 min, 91,736 tokens | 2.6 min, 88,347 tokens   |
| B07     | 5.1 min, 60,230 tokens | 2.5 min, 88,348 tokens | 2.8 min, 74,225 tokens   |

| Part                       | Before     | After      |
| -------------------------- | ---------- | ---------- |
| One agent step, on average | 43 to 54 s | 12 to 28 s |
| Waiting for GitHub checks  | 71 s       | 22 to 32 s |
| All Apex tests             | 20 min     | 4 min      |

What changed:

1. **One job does several things.** Before, every model request and every file read had its own background job, and each waited in the queue.
2. **Checks on GitHub are polled without delay at first.** Before, the first look came after a minute.
3. **`list_files` returns all files of a small repository.** The Business Analyst needed 8 requests to walk through the folders and now needs 3.
4. **The changing text is at the end of each prompt,** so OpenAI can reuse the beginning. About half of the input was reused in the last two builds. It was not measured before, so the gain is unknown.
5. **The Build tab refreshes every 5 seconds** instead of 10.
6. **Tests no longer wait for each other** to assign the same permission set.

**What this does not show.** These are four builds of two requests, all without a repair. **Tokens did not go down:** both requests used more than in their one earlier measurement, although less than the average of 102,000. Models vary, so this may be chance, but it was not proven.

Publishing (about 30 s) was left as it is, because it saves its progress after every write to GitHub. The deployment (about 90 s) was left as it is for [security](ARCHITECTURE.md#decisions-and-their-reasons).

## How success is counted

A run succeeds when all of these are true:

1. It reaches **Completed**, which includes the checks on GitHub.
2. Every file holds the text that the request asks for.
3. Nobody asked for a correction at the final approval.

Automatic repairs are allowed and counted separately.

In both measurements, Claude read the code of each run and gave the final approvals, because the owner had delegated them. The two earlier approvals were given automatically, so this does not measure the quality of requirements or designs.

## Measure again

Do this after a change to an agent, the model or the engine. All 14 runs use about 1 million tokens of the monthly budget. Do not merge anything into the sandbox until they are finished.

```bash
node scripts/benchmark/benchmark.mjs start            # all 14, or for example: start B04 B06
node scripts/benchmark/benchmark.mjs watch 30         # approves the first two gates, saves the code
node scripts/benchmark/show.mjs B04                   # read the code before you decide
node scripts/benchmark/benchmark.mjs approve B04 "Reviewed."
node scripts/benchmark/benchmark.mjs changes B09 "Say what is wrong."
node scripts/benchmark/benchmark.mjs watch 30         # follows the checks and repairs
node scripts/benchmark/benchmark.mjs report
```

Set `BENCHMARK_DIR` to a new folder for each measurement, and start several requests with one command. Do not start more in a folder while `watch` runs there. Use a second folder instead. Check Apex results with a dry run, because the early tests do not run them. Copy `results.json` to `scripts/benchmark/` to keep it. Close the pull requests afterwards.

Saved results: [Sprint 10](../scripts/benchmark/sprint10-2027-01-02.json), [first measurement](../scripts/benchmark/baseline-2026-12-31.json), [after the correction](../scripts/benchmark/repair-2026-12-31.json), [faster engine](../scripts/benchmark/fast-2026-12-31.json), [complete file lists](../scripts/benchmark/listing-2026-12-31.json).

Do not change the [requirements](../scripts/benchmark/requirements.json). If one has to change, raise `version` in that file and measure all of them again. One run more or less is not a trend, because models vary.
