-- One row per (session, question): the clean, de-duplicated responses that
-- count towards a SATs score. Rules are explained in the README.

with responses as (

    select
        *,
        -- Event time per session: when the pupil gave their last attempted answer.
        -- Worked out over every response in the session, before any filtering,
        -- so dropping unscored subjects can't move it. Uses response times rather
        -- than sittings.finished_at because orphaned responses have no sitting.
        -- No-attempt rows are ignored: the system writes them for unanswered
        -- questions when a test closes, sometimes weeks later (see README).
        -- Falls back to the last row if nothing in the session was attempted.
        coalesce(
            max(if(not is_no_attempt, answered_at, null)) over (partition by session_id),
            max(answered_at) over (partition by session_id)
        ) as session_event_at
    from {{ ref('stg_atom__responses') }}

),

pupils as (

    select pupil_id
    from {{ ref('stg_atom__pupils') }}
    where not is_deleted

),

scored_questions as (

    select
        hierarchy.question_id,
        hierarchy.subject_id,
        hierarchy.subject_name,
        mapping.sats_test
    from {{ ref('stg_atom__course_hierarchy') }} as hierarchy
    inner join {{ ref('subject_sats_mapping') }} as mapping
        on hierarchy.subject_id = mapping.subject_id
    where mapping.is_scored

),

sittings as (

    select session_id, is_complete, is_deleted
    from {{ ref('stg_atom__assessment_sittings') }}

),

joined as (

    select
        responses.*,
        scored_questions.subject_id,
        scored_questions.subject_name,
        scored_questions.sats_test,
        sittings.session_id is not null as has_sitting_record
    from responses
    inner join pupils
        on responses.pupil_id = pupils.pupil_id
    inner join scored_questions
        on responses.question_id = scored_questions.question_id
    left join sittings
        on responses.session_id = sittings.session_id
    -- Drop only sittings known to be incomplete or deleted. Responses with no
    -- sitting record, or a sitting whose completion is unknown (null), are kept.
    where not coalesce(sittings.is_complete = false, false)
        and not coalesce(sittings.is_deleted, false)

),

deduplicated as (

    select
        session_id,
        question_id,

        -- constant within a (session, question) group (checked in profiling)
        any_value(pupil_id)                 as pupil_id,
        any_value(subject_id)               as subject_id,
        any_value(subject_name)             as subject_name,
        any_value(sats_test)                as sats_test,
        any_value(session_type)             as session_type,
        any_value(question_number)          as question_number,
        any_value(seconds_taken)            as seconds_taken,
        any_value(is_no_attempt)            as is_no_attempt,
        any_value(answered_at)              as answered_at,
        any_value(session_event_at)         as session_event_at,
        any_value(has_sitting_record)       as has_sitting_record,

        -- Conservative rule: correct only if every copy is marked correct.
        logical_and(is_correct)             as is_correct,

        count(*)                            as response_count,
        count(distinct is_correct) > 1      as has_conflicting_marks

    from joined
    group by session_id, question_id

)

select * from deduplicated
