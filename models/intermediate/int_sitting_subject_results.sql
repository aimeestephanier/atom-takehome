{{
    config(
        materialized='incremental',
        incremental_strategy='merge',
        unique_key=['session_id', 'subject_id'],
        partition_by={
            'field': 'sitting_completed_at',
            'data_type': 'timestamp',
            'granularity': 'day'
        },
        cluster_by=['pupil_id', 'subject_id']
    )
}}

-- One row per (session, subject): how many scored questions the pupil answered
-- in that sitting and subject, and how many they got right.
--
-- Incremental: each run reprocesses every sitting completed within 3 days of
-- the latest row already loaded, to pick up late-arriving responses. The
-- cutoff comes from the data, not the clock, so a run is deterministic.
-- No incremental_predicates on the merge: a late response can move a
-- sitting's completed time forward, so its existing row may sit in an older
-- partition than the new one.

{% set lookback_days = 3 %}

with

{% if is_incremental() %}
cutoff as (

    select timestamp_sub(max(sitting_completed_at), interval {{ lookback_days }} day) as reprocess_from
    from {{ this }}

),
{% endif %}

-- Sittings to (re)compute. session_event_at is the same on every row of a
-- session, so this picks whole sittings.
sessions_to_process as (

    select distinct session_id
    from {{ ref('int_assessment_responses') }}
    {% if is_incremental() %}
    where session_event_at >= (select coalesce(reprocess_from, timestamp '1900-01-01') from cutoff)
    {% endif %}

),

-- Every response of each selected sitting, so a reprocessed sitting is always
-- recomputed in full and the merge never writes a partial count.
responses as (

    select responses.*
    from {{ ref('int_assessment_responses') }} as responses
    inner join sessions_to_process
        on responses.session_id = sessions_to_process.session_id

),

sittings as (

    select session_id, year_group_at_sitting
    from {{ ref('stg_atom__assessment_sittings') }}

),

aggregated as (

    select
        responses.session_id,
        responses.subject_id,

        -- constant within a (session, subject)
        any_value(responses.pupil_id)               as pupil_id,
        any_value(responses.subject_name)           as subject_name,
        any_value(responses.has_sitting_record)     as has_sitting_record,
        any_value(sittings.year_group_at_sitting)   as year_group_at_sitting,
        any_value(responses.session_event_at)       as sitting_completed_at,

        count(*)                                    as n_questions,
        countif(responses.is_correct)               as n_correct

    from responses
    left join sittings
        on responses.session_id = sittings.session_id
    group by responses.session_id, responses.subject_id

)

select * from aggregated
