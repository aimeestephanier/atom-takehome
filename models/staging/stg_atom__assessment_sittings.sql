with source as (

    select * from {{ source('atom', 'assessment_sittings') }}

),

renamed as (

    select
        -- ids
        lower(trim(session_id))                         as session_id,
        lower(trim(pupil_id))                           as pupil_id,
        lower(trim(assessment_id))                      as assessment_id,

        -- attributes
        nullif(lower(trim(session_type)), '')           as session_type,
        nullif(lower(trim(style)), '')                  as session_style,
        if(year_group_at_sitting between 1 and 13, year_group_at_sitting, null) as year_group_at_sitting,
        coalesce(year_group_at_sitting not between 1 and 13, false)             as has_invalid_year_group,
        cast(total_questions as int64)                  as total_questions,

        -- flags
        -- null = completion unknown; kept so only known-incomplete sittings are dropped downstream
        cast(is_complete as bool)                       as is_complete,
        coalesce(is_deleted, false)                     as is_deleted,

        -- timestamps (UTC)
        cast(started_at as timestamp)                   as started_at,
        cast(finished_at as timestamp)                  as finished_at

    from source

)

select * from renamed
