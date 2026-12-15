# 01 · Data profiling and README assumptions

_Claude Code session `c398ef22`. Exported from the local transcript: user prompts, Claude's replies, and the tools it called. Tool output is left out._


---

### 🧑 User (08:07)

here's the context of this take home task. Currently profiling the data, and found when checking everything joins that there are 1433 responses out of 63707, that don't point to a sitting. help me decide if this is a big enough error to do something about


**🤖 Claude:**

That's about **2.25% of responses**. Whether to act depends less on the size and more on two other things: what the orphans look like, and whether your score actually needs the sitting.

## Why 2.25% isn't automatically ignorable

- **It may not be spread evenly.** If the orphans pile up on a few pupils or one subject, those pupils could lose a big share of their responses. Their score moves even though the overall total looks small.
- **Production volumes.** The brief expects 100m+ more rows. At 2% that's about 2m orphaned responses. A model meant to last should handle orphans on purpose, not by accident through whichever join you happen to write.
- **They're assessing judgement.** Spotting this, measuring it and making a documented call is exactly what the README's "data quality issues" section is for. Doing that is worth more than whichever way you decide.

## Run these checks first (about 10 minutes)

I've guessed the column names, so adjust them to your schema.

```sql
-- 1. Is the key missing, or does it point to a sitting that doesn't exist?
--    (null = upstream logging gap; dangling = missing/late sittings load)
SELECT
  COUNTIF(r.sitting_id IS NULL)                         AS null_key,
  COUNTIF(r.sitting_id IS NOT NULL AND s.sitting_id IS NULL) AS dangling_key
FROM `atom-analytics-candidates.de_raw.responses` r
LEFT JOIN `atom-analytics-candidates.de_raw.assessment_sittings` s USING (sitting_id);

-- 2. Concentration: how much of each affected pupil's data is orphaned?
SELECT
  r.pupil_id,
  COUNT(*) AS total_responses,
  COUNTIF(s.sitting_id IS NULL) AS orphaned,
  ROUND(COUNTIF(s.sitting_id IS NULL) / COUNT(*), 3) AS pct_orphaned
FROM `atom-analytics-candidates.de_raw.responses` r
LEFT JOIN `atom-analytics-candidates.de_raw.assessment_sittings` s USING (sitting_id)
GROUP BY 1
HAVING orphaned > 0
ORDER BY pct_orphaned DESC;

-- 3. Is it clustered by subject or by time? (join course_hierarchy for subject;
--    use the response timestamp, if there is one, for the date)
```

Also check whether the orphans still have a valid `pupil_id`, `question_id` and a timestamp of their own.

## How to decide

The key question is whether you need the sitting to compute the score.

- **You don't need it** if responses carry their own pupil, question and timestamp. The score is pupil × subject % correct, which comes from `responses` plus `course_hierarchy`, and point-in-time can filter on the response's own timestamp. In that case, keep the orphans in the score and add an `has_valid_sitting` flag in your staging model. You lose no real answers, and the issue is visible and testable.
- **You do need it** if the sitting is your only source of the date (which you need for point-in-time) or of the pupil. Then exclude the orphans from the score, but don't delete them. Send them to a quarantine/audit model so they can be counted and come back in if the sittings arrive late.

Either way:

1. Never drop them silently. Filter or flag them in one named place, such as `stg_responses`, not as a side effect of an inner join further down.
2. Add a data test (dbt `relationships`, or an assertion query) with a **warn threshold** of about 5%. 2% is a known issue to document, and a jump to 20% means something broke upstream.
3. Write it up in the README: the count, the null-vs-dangling split, any clustering you found, what you did and why.

My guess is that this is mock data with planted flaws, and that the orphans still carry pupil and question IDs. If so, the strongest answer is to keep, flag, test and document them. If you paste back what the checks return, I can help you settle it.


---

### 🧑 User (08:19)

add to readme: profiling found no duplciate rows, but found 1433  (2.2%) responses  56 MOCK_TEST sessions and 44 pupils have no sitting record. These are mock tests spread over seven months, not stray rows. i'm keeoping them, because dropping a pupil's mock tests over missing metadata would make their score worse, and flag them as has_sitting_record = false. Known incomplete sittings (31 responses) are excluded; deleted sittings would be too (none currently). In future: find out from the source system why these sitting records are missing, but not going to invesitage further now


> 🔧 `Bash` — Show current README


> 🔧 `Bash` — Append data quality section to README


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


**🤖 Claude:**

I've added a **Data quality issues** section to [README.md](README.md#L9-L21), with a sub-section on responses that have no sitting record.

I made two wording changes you should check:
- I wrote "would make their score **less accurate**" instead of "worse". "Worse" could be read as "lower", and your point is that the score would rest on less of the pupil's work.
- I fixed the typos and set the numbers in a consistent style.

I haven't committed anything.


---

### 🧑 User (08:22)

can you also create a chat-logs folder to store this for evidence of my ai usage


> 🔧 `Bash` — Create chat-logs folder with placeholder file


**🤖 Claude:**

I've created [chat-logs/](chat-logs/) with an empty `.gitkeep` file inside. Git doesn't track empty folders, so without that file the folder wouldn't be committed.

I can't save this conversation into the folder myself, because `/export` is a command only you can run. To save it, type:

```
/export chat-logs/01-data-profiling-orphan-responses.md
```

Numbering the files keeps each session's log in order as you add more.


---

### 🧑 User (08:35)

Reasoning on subjects for readme: 
seven distinct subjects found: 
non-verbal reasoning, verbal reasoning, screeners, maths, science, wellbeing and english. Science has zero responses so each pupil will get no_data for this. the official UK gov website (https://www.gov.uk/guidance/understanding-scaled-scores-at-key-stage-2#scaled-score-conversion-tables) only has english grammar, english reading and maths as official tests. Wellbeing, non-verbal reasoning and verbal reasoning will get proxy scores and i will flag as such to differentiate them from the scores that are backed by official scaling. English scores in the table arent split by grammar vs reading so i will take an average of the two


> 🔧 `Bash` — Show current README


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


**🤖 Claude:**

I've added an **Assumptions** section to [README.md](README.md#L9-L28), placed before the data quality section. It has a table showing how each subject is scored.

You haven't said how **screeners** will be scored, so its row says _TBC_ for now. Two more points you may want to cover in the README:

- **Screeners:** they sound like diagnostic checks rather than a subject. If so, you could reasonably leave them out of the SATs output and say that's why, rather than give them a proxy score.
- **Wellbeing:** it probably measures how a pupil feels, not attainment, so an 80–120 score that reads like a SATs result could mislead teachers. A reviewer may ask about this. Consider leaving it out or giving it a separate measure, or at least add a sentence explaining why you're putting it on the SATs scale.

Tell me how you're handling screeners and I'll fill in the row.


---

### 🧑 User (08:35)

screen ers will be excluded


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


**🤖 Claude:**

I've changed the screeners row in the [README.md](README.md#L28) table to **Excluded**.

That row doesn't yet say *why* screeners are excluded. A reviewer will look for the reason. For example: screeners are diagnostic checks rather than attainment in a subject, and no KS2 test matches them. Give me your reason and I'll add it.


---

### 🧑 User (08:36)

also exclude wellbeing for now with the reasoning it could mislead teachers


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


**🤖 Claude:**

I've changed the wellbeing row in the [README.md](README.md#L25) table to **Excluded (for now)**. The reason given is that wellbeing isn't an attainment measure, so a SATs-style score could mislead teachers into reading it as an academic result.

That leaves verbal reasoning and non-verbal reasoning as the only proxy scores. The paragraph above the table still makes sense as written.


---

### 🧑 User (08:36)

screeners are excluded as they are diagnostic checks and there is no matching test


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


**🤖 Claude:**

I've added your reason to the screeners row in [README.md](README.md#L28): screeners are diagnostic checks, and no KS2 test matches them.

The subjects table now covers all seven subjects:
- **Official scaling:** maths and English.
- **Proxy scores:** verbal reasoning and non-verbal reasoning.
- **`no_data`:** science, which has zero responses.
- **Excluded:** wellbeing and screeners.


---

### 🧑 User (08:45)

I found 2,411 duplicate responses: the same session, question, timestamp, seconds taken and question number, but different response_ids (random v4 UUIDs, so they can't be ordered). 965 of the 2,082 duplicated questions disagree on is_correct, which looks like re-marking without a way to identify the latest mark. Decision made is to follow one row per (session, question), correct only if every copy is correct


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


> 🔧 `Bash` — Append duplicate responses section to README


**🤖 Claude:**

I've added a **Duplicate responses** sub-section to [README.md](README.md#L41-L47), covering what you found and the rule you chose. I also added that the rule doesn't depend on row order, which supports the brief's re-runnability requirement.

The earlier section said "Profiling found no duplicate rows", which would have contradicted the new one. I changed it to **"no exact duplicate rows"** and linked it to the new section.

The README doesn't yet say why you chose "correct only if every copy is correct". The rule can only ever mark an answer wrong. It changes 965 questions, which may push some pupils' scores down. A reviewer will probably notice the contrast with your orphan-responses decision, where you kept data so as not to make scores less accurate. If you have a reason, add it in one line. For example: you'd rather understate attainment than overstate it until the source system confirms which mark is the latest. Tell me your reason and I'll add it.


---

### 🧑 User (08:46)

as these are mocks I'd rather understate attainment


> 🔧 `Edit` — ~/atom-takehome/atom-takehome/README.md


**🤖 Claude:**

I've added your reasoning to the decision in [README.md](README.md#L47): because these are mock tests, you'd rather understate attainment.

I also added a short explanation of *why* understating is the safer error. A pupil scored too low gets extra attention before the real SATs, while a pupil scored too high might be missed. That ties back to the brief's point about helping teachers focus their attention. Remove it if it goes further than you'd say yourself.


---

### 🧑 User (08:52)

Create a dbt seed file at seeds/ref_ks2_scaled_score_conversion.csv containing the scaled score conversion tables - https://www.gov.uk/government/publications/key-stage-2-tests-2025-scaled-scores/2025-key-stage-2-scaled-score-conversion-tables . use only this source, not third-party sites.

format: header test_year,sats_test,raw_score,scaled_score, one row per raw score.
write it with a small Python script (scripts/build_conversion_seed.py) that holds the values and writes the CSV, so the data is reviewable. the script must assert these before writing:

Row counts: mathematics 111, reading 51, gps 71 (233 in total).
Scaled scores are between 80 and 120 and never go down as the raw score goes up.
The 2025 expected-standard marks give exactly 100, and one mark fewer gives less than 100: mathematics 58, reading 28, gps 35.
Each test reaches 120 at its maximum raw score.

Run the script, show me the assertion results, and print the rows for raw scores 55–60 in mathematics so I can spot-check them against the GOV.UK page.


> 🔧 `Agent` — Fetch KS2 2025 conversion tables


> 🔧 `Bash` — List repo contents and create folders


> 🔧 `Write` — ~/atom-takehome/atom-takehome/scripts/build_conversion_seed.py


> 🔧 `Bash` — Run seed builder and spot-check maths rows


**🤖 Claude:**

The script ran, every check passed, and it wrote all 233 rows to [seeds/ref_ks2_scaled_score_conversion.csv](seeds/ref_ks2_scaled_score_conversion.csv).

**Check results:**

| Check | Mathematics | Reading | GPS |
|---|---|---|---|
| Row count | 111 ✅ | 51 ✅ | 71 ✅ |
| Scaled scores between 80 and 120 | ✅ | ✅ | ✅ |
| Never goes down as raw score goes up | ✅ | ✅ | ✅ |
| Expected standard gives 100 | raw 58 → 100 ✅ | raw 28 → 100 ✅ | raw 35 → 100 ✅ |
| One mark fewer gives less than 100 | raw 57 → 99 ✅ | raw 27 → 99 ✅ | raw 34 → 99 ✅ |
| Maximum raw score gives 120 | raw 110 → 120 ✅ | raw 50 → 120 ✅ | raw 70 → 120 ✅ |

The total is 233 rows, as expected.

**Mathematics, raw scores 55–60, for your spot-check:**
```
2025,mathematics,55,99
2025,mathematics,56,99
2025,mathematics,57,99
2025,mathematics,58,100
2025,mathematics,59,100
2025,mathematics,60,100
```

Things to know:

- **Raw scores 0–2:** the GOV.UK page says these get "No scaled score". Your row counts only work if they're included, so each test has rows for raw 0–2 with an empty `scaled_score`, which loads as NULL in BigQuery. The range and never-goes-down checks skip those rows, and an extra check confirms that only raw 0–2 are empty. This affects scoring: a pupil scoring 0–2 on a test would get no SATs score, so you'll need to decide how to handle that (perhaps `no_data`, or 80).
- **How the values were copied:** a web-fetch tool read the GOV.UK page (published 8 July 2025), and I typed the values into the script. The checks catch structural mistakes, but not a wrong value inside a run of equal scores, for example a 96 typed where the page says 97 in the middle of the table. Spot-checking a few more rows against the page, especially reading and GPS, would be worth it.
- **Checks instead of `assert`:** the script uses explicit pass/fail checks rather than Python's `assert`. That way every result is printed, it stops without writing the CSV if anything fails, and the checks still run under `python -O`, which turns `assert` off.
