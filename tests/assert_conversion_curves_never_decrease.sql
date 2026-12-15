-- Fails if any conversion curve goes down as the percentage rises.
-- A row fails when its scaled score is lower than the highest score at any
-- lower percentage, or when it is null after a score has already appeared
-- (nulls are only allowed at the bottom of the curve, for raw marks 0-2).

with curve as (

    select
        sats_test,
        pct_permille,
        scaled_score,
        max(scaled_score) over (
            partition by sats_test
            order by pct_permille
            rows between unbounded preceding and 1 preceding
        ) as highest_score_so_far
    from {{ ref('int_sats_conversion_lookup') }}

)

select *
from curve
where highest_score_so_far is not null
    and (scaled_score is null or scaled_score < highest_score_so_far)
