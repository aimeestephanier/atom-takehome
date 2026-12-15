{{ config(materialized='table') }}

-- Current SATs score for every active pupil x every scored subject.
-- This is the table that syncs to the production application database:
-- flat, explicitly typed (enforced contract) and keyed on (pupil_id, subject_id).
-- Every pair gets a row, even with no data, so the app never has to infer a
-- missing score from a missing row.

{% set low_confidence_questions = 20 %}

with pupils as (

    select pupil_id
    from {{ ref('stg_atom__pupils') }}
    where not is_deleted

),

scored_subjects as (

    select subject_id, subject_name, sats_test
    from {{ ref('subject_sats_mapping') }}
    where is_scored

),

current_scores as (

    select *
    from {{ ref('ct_pupil_subject_sats_score_history') }}
    where is_current

),

joined as (

    select
        pupils.pupil_id,
        scored_subjects.subject_id,
        scored_subjects.subject_name,
        scored_subjects.sats_test,
        current_scores.sats_scaled_score,
        current_scores.pct_correct,
        current_scores.questions_used,
        current_scores.is_at_expected_standard,
        current_scores.valid_from,
        current_scores.pupil_id is not null as has_history
    from pupils
    cross join scored_subjects
    left join current_scores
        on pupils.pupil_id = current_scores.pupil_id
        and scored_subjects.subject_id = current_scores.subject_id

)

select
    cast(pupil_id as string)                    as pupil_id,
    cast(subject_id as string)                  as subject_id,
    cast(subject_name as string)                as subject_name,
    cast(sats_test as string)                   as sats_test,
    -- README: every score carries the official/proxy flag, whatever its status
    cast(
        case sats_test when 'generic' then 'proxy' else 'official' end
    as string)                                  as score_type,
    cast(sats_scaled_score as int64)            as sats_scaled_score,
    cast(pct_correct as float64)                as pct_correct,
    cast(questions_used as int64)               as n_questions_used,
    cast(is_at_expected_standard as bool)       as is_at_expected_standard,
    cast(
        case
            when not has_history then 'no_data'
            when questions_used < {{ low_confidence_questions }} then 'low_confidence'
            when sats_test = 'generic' then 'proxy_scale'
            else 'scored'
        end
    as string)                                  as score_status,
    cast(valid_from as timestamp)               as score_as_of
from joined
