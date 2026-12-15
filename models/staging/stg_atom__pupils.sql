with source as (

    select * from {{ source('atom', 'pupils') }}

),

renamed as (

    select
        -- ids
        lower(trim(pupil_id))                           as pupil_id,

        -- flags
        cast(is_deleted as bool)                        as is_deleted

    from source

)

select * from renamed
