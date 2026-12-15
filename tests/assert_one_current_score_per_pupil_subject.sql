-- Fails unless every (pupil, subject) has exactly one current score row.

select
    pupil_id,
    subject_id,
    countif(is_current) as current_rows
from {{ ref('ct_pupil_subject_sats_score_history') }}
group by pupil_id, subject_id
having countif(is_current) != 1
