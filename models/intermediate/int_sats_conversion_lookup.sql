{{ config(materialized='table') }}

-- Lookup from percentage correct to KS2 scaled score.
-- One row per (sats_test, pct_permille); pct_permille runs 0-1000 (tenths of a percent).
--
-- Official tests (mathematics, reading, gps):
--   equivalent raw mark = round(pct x the test's max raw mark), then the 2025
--   conversion table. Raw marks 0-2 have no official score, so scaled_score is null.
-- english = rounded average of reading and gps at each percentage.
-- generic = rounded average of all three official tests (proxy curve).
-- A blended curve is null wherever any of its components is null.
--
-- Arithmetic is NUMERIC so halves round exactly (half away from zero) rather
-- than depending on float representation.

{% set conversion_year = 2025 %}

with conversion as (

    select sats_test, raw_score, scaled_score
    from {{ ref('ref_ks2_scaled_score_conversion') }}
    where test_year = {{ conversion_year }}

),

max_marks as (

    select sats_test, max(raw_score) as max_raw_mark
    from conversion
    group by sats_test

),

percentages as (

    select pct_permille
    from unnest(generate_array(0, 1000)) as pct_permille

),

official as (

    select
        max_marks.sats_test,
        percentages.pct_permille,
        cast(round(cast(percentages.pct_permille * max_marks.max_raw_mark as numeric) / 1000) as int64)
            as equivalent_raw_mark
    from max_marks
    cross join percentages

),

official_scored as (

    select
        official.sats_test,
        official.pct_permille,
        official.equivalent_raw_mark,
        conversion.scaled_score
    from official
    inner join conversion
        on official.sats_test = conversion.sats_test
        and official.equivalent_raw_mark = conversion.raw_score

),

by_percentage as (

    select
        pct_permille,
        max(if(sats_test = 'mathematics', scaled_score, null)) as mathematics,
        max(if(sats_test = 'reading', scaled_score, null))     as reading,
        max(if(sats_test = 'gps', scaled_score, null))         as gps
    from official_scored
    group by pct_permille

),

blended as (

    select
        'english' as sats_test,
        pct_permille,
        cast(null as int64) as equivalent_raw_mark,
        cast(round(cast(reading + gps as numeric) / 2) as int64) as scaled_score
    from by_percentage

    union all

    select
        'generic' as sats_test,
        pct_permille,
        cast(null as int64) as equivalent_raw_mark,
        cast(round(cast(mathematics + reading + gps as numeric) / 3) as int64) as scaled_score
    from by_percentage

),

final as (

    select sats_test, pct_permille, equivalent_raw_mark, scaled_score from official_scored
    union all
    select sats_test, pct_permille, equivalent_raw_mark, scaled_score from blended

)

select
    {{ conversion_year }} as test_year,
    sats_test,
    pct_permille,
    equivalent_raw_mark,
    scaled_score
from final
