-- Fails if two score rows for the same pupil and subject are valid at the same
-- time, or if any row's window is empty or runs backwards.
-- A null valid_to means the window is still open.

with history as (

    select
        score_id,
        pupil_id,
        subject_id,
        valid_from,
        coalesce(valid_to, timestamp '9999-12-31') as valid_until
    from {{ ref('ct_pupil_subject_sats_score_history') }}

)

select
    a.pupil_id,
    a.subject_id,
    a.score_id  as score_id_a,
    a.valid_from as valid_from_a,
    a.valid_until as valid_until_a,
    b.score_id  as score_id_b,
    b.valid_from as valid_from_b,
    b.valid_until as valid_until_b
from history as a
inner join history as b
    on a.pupil_id = b.pupil_id
    and a.subject_id = b.subject_id
    and a.score_id < b.score_id
where a.valid_from < b.valid_until
    and b.valid_from < a.valid_until

union all

select
    pupil_id,
    subject_id,
    score_id, valid_from, valid_until,
    cast(null as string), cast(null as timestamp), cast(null as timestamp)
from history
where valid_until <= valid_from
