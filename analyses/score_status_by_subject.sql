-- Per subject: how many pupils fall in each score_status, plus the median
-- scaled score (over pupils who have a score).

select
    subject_name,
    sats_test,
    count(*)                                        as pupils,
    countif(score_status = 'scored')                as scored,
    countif(score_status = 'proxy_scale')           as proxy_scale,
    countif(score_status = 'low_confidence')        as low_confidence,
    countif(score_status = 'no_data')               as no_data,
    approx_quantiles(sats_scaled_score, 2)[offset(1)] as median_scaled_score
from {{ ref('pupil_subject_sats_score') }}
group by subject_name, sats_test
order by subject_name
