{{
    config(
        materialized='table',
        partition_by={
            'field': 'valid_from',
            'data_type': 'timestamp',
            'granularity': 'month'
        },
        cluster_by=['pupil_id', 'subject_id']
    )
}}

-- Type-2 history of each pupil's SATs score per subject.
-- One row per (pupil, subject, assessment event). The score holds from
-- valid_from until valid_to; valid_to is null for the current score.
--
-- The score uses the pupil's last 3 events in the subject (a ROWS window),
-- not a time window: see the README for why.

{% set events_in_window = 3 %}

with sitting_results as (

    select * from {{ ref('int_sitting_subject_results') }}

),

-- One event per (pupil, subject, completion time), in case two sittings
-- finish at the same moment.
events as (

    select
        pupil_id,
        subject_id,
        any_value(subject_name)     as subject_name,
        sitting_completed_at        as valid_from,
        sum(n_questions)            as n_questions,
        sum(n_correct)              as n_correct
    from sitting_results
    group by pupil_id, subject_id, sitting_completed_at

),

rolling as (

    select
        pupil_id,
        subject_id,
        subject_name,
        valid_from,
        sum(n_correct)   over last_events   as n_correct_used,
        sum(n_questions) over last_events   as n_questions_used,
        lead(valid_from) over by_time       as valid_to
    from events
    window
        by_time as (
            partition by pupil_id, subject_id
            order by valid_from
        ),
        last_events as (
            partition by pupil_id, subject_id
            order by valid_from
            rows between {{ events_in_window - 1 }} preceding and current row
        )

),

scored as (

    select
        rolling.*,
        mapping.sats_test,
        -- weighted by questions answered; NUMERIC so the permille rounds exactly
        cast(rolling.n_correct_used as numeric) / rolling.n_questions_used as pct_correct,
        cast(round(cast(rolling.n_correct_used as numeric) * 1000 / rolling.n_questions_used) as int64)
            as pct_permille
    from rolling
    inner join {{ ref('subject_sats_mapping') }} as mapping
        on rolling.subject_id = mapping.subject_id

),

final as (

    select
        to_hex(md5(concat(
            scored.pupil_id, '|',
            scored.subject_id, '|',
            format_timestamp('%Y-%m-%dT%H:%M:%E6SZ', scored.valid_from, 'UTC')
        )))                                             as score_id,
        scored.pupil_id,
        scored.subject_id,
        scored.subject_name,
        scored.sats_test,
        -- generic is the flagged proxy curve for subjects with no KS2 test;
        -- mathematics and english come from the official GOV.UK tables.
        case scored.sats_test
            when 'generic' then 'proxy'
            else 'official'
        end                                             as score_type,
        cast(scored.pct_correct as float64)             as pct_correct,
        scored.n_questions_used                         as questions_used,
        conversion.scaled_score                         as sats_scaled_score,
        -- Null score = below the bottom of the conversion curve, so not at standard.
        coalesce(conversion.scaled_score >= 100, false) as is_at_expected_standard,
        scored.valid_from,
        scored.valid_to,
        scored.valid_to is null                         as is_current
    from scored
    left join {{ ref('int_sats_conversion_lookup') }} as conversion
        on scored.sats_test = conversion.sats_test
        and scored.pct_permille = conversion.pct_permille

)

select * from final
