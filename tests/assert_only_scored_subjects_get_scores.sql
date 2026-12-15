-- Fails if a subject marked is_scored = false in subject_sats_mapping
-- (Wellbeing, Screeners) ever appears in the score history or final scores.

with scores as (

    select 'ct_pupil_subject_sats_score_history' as model, subject_id
    from {{ ref('ct_pupil_subject_sats_score_history') }}

    union all

    select 'pupil_subject_sats_score' as model, subject_id
    from {{ ref('pupil_subject_sats_score') }}

)

select scores.model, mapping.subject_name, count(*) as n_rows
from scores
inner join {{ ref('subject_sats_mapping') }} as mapping
    on scores.subject_id = mapping.subject_id
where not mapping.is_scored
group by scores.model, mapping.subject_name
