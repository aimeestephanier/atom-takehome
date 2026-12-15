# atom-takehome

Take-home project for Atom.

## Getting started

A dbt project on BigQuery that turns Atom's raw assessment data into a current KS2 SATs scaled score for every active pupil and scored subject, plus a full history of how each score changed.

### Prerequisites

- Python 3.12
- Google Cloud SDK (`gcloud`), with read access to `atom-analytics-candidates.de_raw` and write access to a dataset of your own in that project
- Tested with dbt-core 1.9.11 and dbt-bigquery 1.9.2

### Setup

1. Create a virtual environment and install dbt:

   ```bash
   python3.12 -m venv .venv
   source .venv/bin/activate
   pip install "dbt-core==1.9.11" "dbt-bigquery==1.9.2"
   ```

2. Sign in to Google Cloud. dbt uses your application-default credentials:

   ```bash
   gcloud auth application-default login
   ```

3. Add a profile to `~/.dbt/profiles.yml`. Set `dataset` to your own dataset: every model is built there.

   ```yaml
   atom_sats:
     target: dev
     outputs:
       dev:
         type: bigquery
         method: oauth
         project: atom-analytics-candidates
         dataset: <your_dataset>
         location: europe-west2
         threads: 4
   ```

4. Check the connection:

   ```bash
   dbt debug
   ```

### Run

Build everything (seeds, models and tests) in dependency order:

```bash
dbt build
```

The first run on a new dataset builds the incremental model from scratch automatically. The build should finish with **1 warning and no errors**. The warning is the known 1,433 responses with no sitting record (see [Responses without a sitting record](#responses-without-a-sitting-record)). It is set to warn so the issue stays visible on every run.

Other useful commands:

| Command | When |
|---|---|
| `dbt build --select pupil_subject_sats_score+` | Rebuild just the final table and its tests. |
| `dbt build --full-refresh` | After changing how session event times or results are calculated. `int_sitting_subject_results` is incremental and keeps old rows otherwise. Also worth running occasionally to pick up very late data (see below). |
| `dbt compile --select analyses/score_status_by_subject.sql` | Compiles the summary query (pupils per `score_status` and median score per subject) into `target/compiled/`, ready to paste into BigQuery. |
| `python3 scripts/build_conversion_seed.py` | Regenerates `seeds/ref_ks2_scaled_score_conversion.csv` from the 2025 GOV.UK tables, with checks. Only needed if the tables change. |

### Models

| Layer | Model | Grain | What it does |
|---|---|---|---|
| Seeds | `ref_ks2_scaled_score_conversion` | test × raw mark | 2025 GOV.UK conversion tables for maths, reading and GPS. |
| | `subject_sats_mapping` | subject | Which conversion curve scores each subject, and whether it is scored at all. |
| Staging | `stg_atom__*` (4 models) | one row per raw row | Clean copies of `pupils`, `responses`, `assessment_sittings` and `course_hierarchy`: types fixed, IDs and codes tidied, invalid values nulled and flagged. Nothing is filtered. |
| Intermediate | `int_assessment_responses` | session × question | The responses that count: deleted pupils, unscored subjects and incomplete or deleted sittings removed; duplicates collapsed. |
| | `int_sitting_subject_results` | session × subject | Questions answered and correct per sitting. Incremental (merge, 3-day lookback). |
| | `int_sats_conversion_lookup` | curve × 0.1% | Percentage correct to scaled score for every curve. |
| Marts | `ct_pupil_subject_sats_score_history` | pupil × subject × assessment | Type-2 history of each score, with `valid_from` / `valid_to`. |
| | `pupil_subject_sats_score` | pupil × subject | The current score for every active pupil and scored subject. Flat, with an enforced contract, ready to sync to the application database. |

## Assumptions

### Subjects and how each is scored

`course_hierarchy` contains seven distinct subjects. Only some of them match an official KS2 test. The [GOV.UK scaled score conversion tables](https://www.gov.uk/guidance/understanding-scaled-scores-at-key-stage-2#scaled-score-conversion-tables) cover only English grammar, punctuation and spelling, English reading, and maths.

Each score therefore carries a flag, `score_type` (`official` or `proxy`), that separates scores backed by official scaling from proxy scores.

| Subject | Score type | Reasoning |
|---|---|---|
| Maths | Official | Mapped with the GOV.UK maths conversion table. |
| English | Official | Our data doesn't split English into grammar and reading, so the score uses the average of the two GOV.UK conversion tables. |
| Verbal reasoning | Proxy | No official KS2 test. Scaled to 80–120 but flagged as a proxy. |
| Non-verbal reasoning | Proxy | No official KS2 test. Scaled to 80–120 but flagged as a proxy. |
| Wellbeing | Excluded (for now) | Not an attainment measure. Putting it on the 80–120 SATs scale could mislead teachers into reading it as an academic result. |
| Science | Proxy, currently `no_data` | No official KS2 test, so it is mapped to the proxy curve. It has zero responses so far, so every pupil gets `no_data`. |
| Screeners | Excluded | Screeners are diagnostic checks rather than attainment in a subject, and no KS2 test matches them. |

### Score history: a window of the last 3 assessments, not the last 12 months

`ct_pupil_subject_sats_score_history` is a type-2 history: each row is the pupil's score in a subject from `valid_from` until `valid_to`. A new row starts only when the pupil completes a new assessment in that subject. The score is the percentage correct across the pupil's **last 3 assessments** in the subject, weighted by questions answered, converted to a KS2 scaled score.

**Decision: a window of the last N assessments, not a time window such as the last 12 months.** With a time window, the score changes when an old assessment drops out of the window, even if the pupil has done nothing new. That change has no event behind it, so it has no `valid_from`. The history would then show a score as valid over a period when it wasn't, or need extra rows on dates when nothing happened. With a count-based window, the score can only change when a new assessment arrives, so every change lines up with an event and `valid_from`/`valid_to` stay exact.

### Other modelling decisions

- **Deleted pupils are excluded** from every score. Deleted or incomplete sittings are excluded too, but only when the source says so: a sitting whose completion status is missing is kept.
- **Converting a percentage to a scaled score.** The percentage correct is turned into the equivalent raw mark on each official test (`round(pct × max mark)`), then looked up in the 2025 GOV.UK table. Raw marks 0–2 have no official scaled score, so very low percentages get a null score. A blended curve (English, proxy) is null wherever any of its parts is null.
- **`score_status`** on the final table, checked in this order: `no_data` (no assessments in the subject), `low_confidence` (fewer than 20 questions in the scoring window), `proxy_scale` (proxy curve), otherwise `scored`. `score_type` is carried separately, so a proxy score stays marked as a proxy even when its status is `low_confidence`.
- **One row for every active pupil and scored subject** in the final table, even with no data, so the application never has to treat a missing row as a missing score.
- **Late data.** `int_sitting_subject_results` reprocesses every sitting completed within 3 days of the latest one loaded, recomputing each from all its responses. Responses arriving more than 3 days after their session's event time are only picked up by a `--full-refresh`.

## Data quality issues

### Responses without a sitting record

Profiling found no exact duplicate rows (but see [Duplicate responses](#duplicate-responses)). It did find **1,433 responses (2.2%)**, across **56 `MOCK_TEST` sessions** and **44 pupils**, that have no matching row in `assessment_sittings`. They are mock tests spread over seven months, not stray rows.

**Decision: keep them and flag them.**

- These responses are included in the SATs score and flagged `has_sitting_record = false`. Dropping a pupil's mock tests because of missing metadata would make their score less accurate.
- Responses from sittings known to be **incomplete** (31 responses) are excluded.
- Responses from **deleted** sittings would also be excluded. There are none at the moment.

**Investigation.** The orphaned sessions look like real assessments whose sitting record was never written, not bad data:

- They have the same shape as other sessions: 25.6 questions on average, numbered from 1 with no gaps (55 of 56), taken on weekdays in school hours.
- All 44 pupils also have recorded sittings (about 18 each), and none of the orphaned `session_id`s appear as any other kind of ID.
- 21 of the 56 start within 5 minutes of the same pupil's previous recorded sitting finishing, so they look like the next test in a back-to-back run.
- Orphans make up 1.5–3% of responses every month from November 2025 to June 2026, then none in July or September 2026.

16 of the 315 current scores use at least one orphaned session.

**Next step:** ask the source-system team what changed around June–July 2026. If the missing sitting records were caused by a bug that has since been fixed, they may be recoverable.

### Duplicate responses

Profiling found **2,411 duplicate responses**. They have the same session, question, timestamp, seconds taken and question number, but different `response_id`s. The IDs are random v4 UUIDs, so they can't be used to order the copies.

Of the **2,082 duplicated questions**, **965 disagree on `is_correct`**. This looks like re-marking, but nothing identifies which mark is the latest.

**Decision: keep one row per (session, question).** The answer counts as correct only if every copy is marked correct. These are mock tests, so understating attainment is the safer error: a pupil scored too low gets extra attention before the real SATs, while a pupil scored too high might be missed. The rule doesn't depend on row order, so it gives the same result on every run.

### Late "no attempt" rows

Every one of the **1,608 responses answered after their sitting's `finished_at`** is a no-attempt, all within 5 minutes of the finish, almost all taking 0 seconds. They are unanswered questions filled in by the system when a test closes, not real answers.

In **20 sessions** the filled-in row arrives much later: the last row is a 0-second no-attempt more than 3 hours after the previous answer, and up to 47 days later. For example, one pupil answered questions 1–19 in 15 minutes on 13 February 2026, and question 20 is a no-attempt dated 1 April 2026.

**Decision: date each session by its last attempted answer, not its last row.** The session's event time sets `valid_from` in the score history, so using the last row would date those score changes up to 7 weeks late. No-attempt rows still count as wrong answers in the score; only the date ignores them. A session with no attempted answers at all falls back to its last row.

### Impossible year groups

`assessment_sittings` has **15 sittings with `year_group_at_sitting` of 14 or 15** (5 in year 14, 10 in year 15), from **3 pupils**. These year groups don't exist in English schools, which run from Reception to Year 13. All 15 are `entrance_exam` sittings, and none of them have any responses.

**Decision: treat years 14 and 15 as invalid and remove the year group, not the sitting.** In staging, any year group outside 1–13 is set to null and the sitting is flagged `has_invalid_year_group = true`. The value can't be trusted, so it can't be used to place the pupil in a cohort, but keeping the row means nothing disappears silently and the issue can be counted. These sittings have no responses, so no pupil's SATs score changes.

## AI usage

I used Claude Code (Anthropic's coding assistant) throughout this task, working in this repo against the BigQuery data. The full sessions are in [`chat-logs/`](chat-logs/): my prompts, Claude's replies and the tools it ran.

- [`01-data-profiling-and-readme.md`](chat-logs/01-data-profiling-and-readme.md): profiling the raw data, deciding how to handle orphaned and duplicate responses, and building the conversion-table seed.
- [`02-dbt-pipeline-build.md`](chat-logs/02-dbt-pipeline-build.md): building the staging, intermediate and mart models, their tests, and this README.

**How I used it.** I set the design and made the decisions; Claude wrote the SQL, YAML and tests to my spec, ran the profiling queries, and built and tested every model against BigQuery before I accepted it. The decisions in this README are mine: the subject-to-curve mapping, keeping and flagging orphaned responses, the conservative rule for duplicates, the last-3-assessments window instead of a time window, nulling impossible year groups instead of dropping sittings, and the incremental design and final table shape.

**Where it added most.** Its profiling surfaced issues I then made decisions on: the late "no attempt" rows that were pushing session dates forward by up to 7 weeks, and two places where the models didn't yet match a README decision (the proxy flag missing from the final table, and unknown completion status being treated as incomplete). It also checked its own work, for example by deliberately breaking data to confirm each custom test fails when it should.

**Staying in control.** I reviewed changes as they were made and edited code directly where I wanted something different. For example, I wrote the year-group handling in the sittings staging model myself, instead of removing those sittings as first planned, and Claude updated the README and tests to match.
