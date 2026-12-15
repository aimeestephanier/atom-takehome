-- Fails if any SATs scaled score falls outside the KS2 scale of 80-120.
-- Null scores (below the bottom of the conversion curve) are allowed.

select *
from {{ ref('ct_pupil_subject_sats_score_history') }}
where sats_scaled_score is not null
    and sats_scaled_score not between 80 and 120
