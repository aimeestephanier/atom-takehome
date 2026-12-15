-- One row per raw response, duplicates included.
-- De-duplication and sitting exclusions are business rules, so they live in
-- the intermediate layer, not here.

with source as (

    select * from {{ source('atom', 'responses') }}

),

renamed as (

    select
        -- ids
        lower(trim(response_id))                        as response_id,
        lower(trim(pupil_id))                           as pupil_id,
        lower(trim(session_id))                         as session_id,
        lower(trim(question_id))                        as question_id,

        -- attributes
        -- raw is upper case (MOCK_TEST); lower-cased to match the
        -- snake_case codes used in assessment_sittings
        nullif(lower(trim(session_type)), '')           as session_type,
        cast(question_number as int64)                  as question_number,
        cast(seconds_taken as int64)                    as seconds_taken,

        -- flags
        cast(is_correct as bool)                        as is_correct,
        cast(is_no_attempt as bool)                     as is_no_attempt,

        -- timestamps (UTC)
        cast(answered_at as timestamp)                  as answered_at

    from source

)

select * from renamed
