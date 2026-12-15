-- Fails unless each official test scores exactly 100 at its 2025
-- expected-standard mark: maths 58/110, reading 28/50, gps 35/70.
-- The percentage is the mark as a share of the max, rounded to the nearest
-- tenth of a percent; it must convert back to the same raw mark.

with expected_standard as (

    select 'mathematics' as sats_test, 58 as raw_mark, 110 as max_raw_mark union all
    select 'reading',                  28,             50                  union all
    select 'gps',                      35,             70

),

expected as (

    select
        sats_test,
        raw_mark,
        cast(round(cast(raw_mark as numeric) * 1000 / max_raw_mark) as int64) as pct_permille
    from expected_standard

)

select
    expected.sats_test,
    expected.pct_permille,
    expected.raw_mark            as expected_raw_mark,
    conversion.equivalent_raw_mark   as actual_raw_mark,
    conversion.scaled_score          as actual_scaled_score
from expected
left join {{ ref('int_sats_conversion_lookup') }} as conversion
    on expected.sats_test = conversion.sats_test
    and expected.pct_permille = conversion.pct_permille
where conversion.sats_test is null
    or conversion.equivalent_raw_mark != expected.raw_mark
    or conversion.scaled_score is distinct from 100
