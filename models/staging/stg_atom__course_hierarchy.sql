with source as (

    select * from {{ source('atom', 'course_hierarchy') }}

),

renamed as (

    select
        -- ids
        lower(trim(question_id))                        as question_id,
        lower(trim(atom_id))                            as atom_id,
        lower(trim(subtopic_id))                        as subtopic_id,
        lower(trim(topic_id))                           as topic_id,
        lower(trim(subject_id))                         as subject_id,

        -- attributes (display name: case kept, whitespace tidied)
        nullif(regexp_replace(trim(subject_name), r'\s+', ' '), '') as subject_name

    from source

)

select * from renamed
