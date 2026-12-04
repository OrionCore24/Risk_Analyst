-- =====================================================================
-- 06_views.sql
-- View untuk dashboard Tableau dan pelaporan
--
-- Urutan dependensi:
--   vw_loan_enriched  (dasar, level pinjaman)
--     |-- vw_kpi_summary
--     |-- vw_portfolio_monthly
--     |-- vw_portfolio_yearly
--     |-- vw_grade_risk
--     |-- vw_segment_risk
--     |-- vw_exposure_concentration
--
-- Definisi KPI dan keterbatasan data sama dengan 03 s/d 05:
--   - "Outstanding" dan delinquency tidak tersedia, default = Charged Off
--   - Vintage terakhir (2016) belum matang
-- Kolom emp_title dan title tidak dimasukkan ke vw_loan_enriched agar ekstrak Tableau ringan.
-- =====================================================================

SET search_path TO risk, public;

-- hapus view lama (urutan terbalik dari dependensi) agar script bisa dijalankan ulang
DROP VIEW IF EXISTS vw_exposure_concentration;
DROP VIEW IF EXISTS vw_segment_risk;
DROP VIEW IF EXISTS vw_grade_risk;
DROP VIEW IF EXISTS vw_portfolio_yearly;
DROP VIEW IF EXISTS vw_portfolio_monthly;
DROP VIEW IF EXISTS vw_kpi_summary;
DROP VIEW IF EXISTS vw_loan_enriched;


-- ---------------------------------------------------------------------
-- V1. vw_loan_enriched: 1 baris = 1 pinjaman, sudah digabung dengan semua dimensi
--     dan diberi band segmentasi (sama dengan CTE banded di 05_segmentation.sql)
-- ---------------------------------------------------------------------
CREATE VIEW vw_loan_enriched AS
SELECT f.loan_id,
       f.issue_d                                  AS issue_month,
       m.year_num                                 AS issue_year,
       m.year_num || '-Q' || m.quarter_num        AS issue_quarter,
       f.earliest_cr_line,
       g.grade,
       g.sub_grade,
       f.term,
       p.purpose,
       h.home_ownership,
       v.verification_status,
       a.application_type,
       l.initial_list_status,
       s.loan_status,
       s.is_default,
       CASE WHEN s.is_default THEN 1 ELSE 0 END   AS default_flag,
       f.loan_amnt,
       CASE WHEN s.is_default THEN f.loan_amnt ELSE 0 END AS charged_off_amount,
       f.int_rate,
       f.installment,
       f.annual_inc,
       f.dti,
       f.emp_length,
       f.open_acc,
       f.pub_rec,
       f.revol_bal,
       f.revol_util,
       f.total_acc,
       f.mort_acc,
       f.pub_rec_bankruptcies,
       CASE WHEN f.annual_inc <  40000  THEN '1. < 40K'
            WHEN f.annual_inc <  60000  THEN '2. 40K - 60K'
            WHEN f.annual_inc <  80000  THEN '3. 60K - 80K'
            WHEN f.annual_inc < 100000  THEN '4. 80K - 100K'
            WHEN f.annual_inc < 150000  THEN '5. 100K - 150K'
            ELSE '6. >= 150K' END                 AS income_band,
       CASE WHEN f.dti < 10 THEN '1. < 10'
            WHEN f.dti < 20 THEN '2. 10 - 20'
            WHEN f.dti < 30 THEN '3. 20 - 30'
            ELSE '4. >= 30' END                   AS dti_band,
       CASE WHEN f.loan_amnt <  5000  THEN '1. < 5K'
            WHEN f.loan_amnt < 10000  THEN '2. 5K - 10K'
            WHEN f.loan_amnt < 20000  THEN '3. 10K - 20K'
            WHEN f.loan_amnt < 30000  THEN '4. 20K - 30K'
            ELSE '5. >= 30K' END                  AS loan_amnt_band,
       CASE WHEN f.emp_length IS NULL THEN '0. Unknown'
            WHEN f.emp_length < 1     THEN '1. < 1 tahun'
            WHEN f.emp_length < 5     THEN '2. 1 - 4 tahun'
            WHEN f.emp_length < 10    THEN '3. 5 - 9 tahun'
            ELSE '4. 10+ tahun' END               AS emp_length_band,
       CASE WHEN f.revol_util < 30 THEN '1. < 30%'
            WHEN f.revol_util < 60 THEN '2. 30% - 60%'
            WHEN f.revol_util < 90 THEN '3. 60% - 90%'
            ELSE '4. >= 90%' END                  AS revol_util_band,
       CASE WHEN f.int_rate <  8 THEN '1. < 8%'
            WHEN f.int_rate < 12 THEN '2. 8% - 12%'
            WHEN f.int_rate < 16 THEN '3. 12% - 16%'
            WHEN f.int_rate < 20 THEN '4. 16% - 20%'
            ELSE '5. >= 20%' END                  AS int_rate_band
FROM fact_loan f
JOIN dim_month               m ON m.month_start             = f.issue_d
JOIN dim_grade               g ON g.grade_key               = f.grade_key
JOIN dim_purpose             p ON p.purpose_key             = f.purpose_key
JOIN dim_home_ownership      h ON h.home_ownership_key      = f.home_ownership_key
JOIN dim_verification_status v ON v.verification_status_key = f.verification_status_key
JOIN dim_application_type    a ON a.application_type_key    = f.application_type_key
JOIN dim_listing_status      l ON l.listing_status_key      = f.listing_status_key
JOIN dim_loan_status         s ON s.loan_status_key         = f.loan_status_key;


-- ---------------------------------------------------------------------
-- V2. vw_kpi_summary: KPI utama portofolio (1 baris)
-- ---------------------------------------------------------------------
CREATE VIEW vw_kpi_summary AS
SELECT COUNT(*)                                                         AS total_loans,
       SUM(loan_amnt)                                                   AS total_originated_amount,
       ROUND(AVG(loan_amnt), 2)                                         AS avg_loan_size,
       ROUND(SUM(int_rate * loan_amnt) / SUM(loan_amnt), 2)             AS wavg_int_rate_pct,
       SUM(default_flag)                                                AS charged_off_loans,
       ROUND(100.0 * SUM(default_flag) / COUNT(*), 2)                   AS default_rate_pct,
       SUM(charged_off_amount)                                          AS charged_off_amount,
       ROUND(100.0 * SUM(charged_off_amount) / SUM(loan_amnt), 2)       AS charged_off_amount_rate_pct,
       MIN(issue_month)                                                 AS first_issue_month,
       MAX(issue_month)                                                 AS last_issue_month
FROM vw_loan_enriched;


-- ---------------------------------------------------------------------
-- V3. vw_portfolio_monthly: volume dan risiko per bulan penerbitan (BQ01, BQ05)
-- ---------------------------------------------------------------------
CREATE VIEW vw_portfolio_monthly AS
WITH monthly AS (
    SELECT issue_month,
           COUNT(*)                AS total_loans,
           SUM(loan_amnt)          AS originated_amount,
           SUM(default_flag)       AS defaults,
           SUM(charged_off_amount) AS charged_off_amount
    FROM vw_loan_enriched
    GROUP BY issue_month
)
SELECT issue_month,
       total_loans,
       originated_amount,
       SUM(originated_amount) OVER (ORDER BY issue_month)                                   AS cumulative_amount,
       ROUND(AVG(originated_amount) OVER w3, 2)                                             AS amount_3m_moving_avg,
       defaults,
       charged_off_amount,
       ROUND(100.0 * defaults / total_loans, 2)                                             AS default_rate_pct,
       ROUND(100.0 * SUM(defaults) OVER w3 / SUM(total_loans) OVER w3, 2)                   AS default_rate_3m_pct,
       CASE WHEN total_loans < 500 THEN 'Volume kecil' ELSE 'OK' END                        AS volume_flag
FROM monthly
WINDOW w3 AS (ORDER BY issue_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW);


-- ---------------------------------------------------------------------
-- V4. vw_portfolio_yearly: pertumbuhan vs risiko per tahun (BQ01, BQ06)
-- ---------------------------------------------------------------------
CREATE VIEW vw_portfolio_yearly AS
WITH yearly AS (
    SELECT issue_year,
           COUNT(*)                AS total_loans,
           SUM(loan_amnt)          AS amount,
           SUM(default_flag)       AS defaults,
           SUM(CASE WHEN grade IN ('D', 'E', 'F', 'G') THEN loan_amnt ELSE 0 END) AS amount_grade_d_g,
           SUM(CASE WHEN term = 60 THEN loan_amnt ELSE 0 END)                    AS amount_term_60
    FROM vw_loan_enriched
    GROUP BY issue_year
),
calc AS (
    SELECT issue_year,
           total_loans,
           amount,
           100.0 * (total_loans - LAG(total_loans) OVER w) / LAG(total_loans) OVER w AS loans_growth_pct,
           100.0 * (amount - LAG(amount) OVER w) / LAG(amount) OVER w                AS amount_growth_pct,
           100.0 * defaults / total_loans                                            AS default_rate,
           100.0 * defaults / total_loans
             - LAG(100.0 * defaults / total_loans) OVER w                            AS default_rate_change,
           100.0 * amount_grade_d_g / amount                                         AS grade_d_g_share,
           100.0 * amount_term_60 / amount                                           AS term_60_share
    FROM yearly
    WINDOW w AS (ORDER BY issue_year)
)
SELECT issue_year,
       total_loans,
       amount                                AS originated_amount,
       ROUND(loans_growth_pct, 2)            AS loans_growth_yoy_pct,
       ROUND(amount_growth_pct, 2)           AS amount_growth_yoy_pct,
       ROUND(default_rate, 2)                AS default_rate_pct,
       ROUND(default_rate_change, 2)         AS default_rate_change_pp,
       ROUND(grade_d_g_share, 2)             AS grade_d_g_share_pct,
       ROUND(term_60_share, 2)               AS term_60_share_pct,
       CASE WHEN amount_growth_pct IS NULL                         THEN 'Tahun dasar'
            WHEN amount_growth_pct > 0 AND default_rate_change > 0 THEN 'Tumbuh, risiko naik'
            WHEN amount_growth_pct > 0                             THEN 'Tumbuh, risiko stabil / turun'
            WHEN default_rate_change > 0                           THEN 'Menyusut, risiko naik'
            ELSE 'Menyusut, risiko stabil / turun' END             AS growth_vs_risk_signal,
       CASE WHEN issue_year = MAX(issue_year) OVER ()
            THEN 'Vintage terakhir belum matang: default rate dan pertumbuhan tidak sebanding'
            WHEN total_loans < 10000 THEN 'Volume kecil'
            ELSE '' END                      AS data_note
FROM calc;


-- ---------------------------------------------------------------------
-- V5. vw_grade_risk: risiko dan bunga per grade (BQ03, BQ04)
-- ---------------------------------------------------------------------
CREATE VIEW vw_grade_risk AS
WITH g AS (
    SELECT grade,
           COUNT(*)                AS total_loans,
           SUM(default_flag)       AS defaults,
           SUM(loan_amnt)          AS amount,
           SUM(charged_off_amount) AS charged_off_amount,
           SUM(int_rate * loan_amnt) / SUM(loan_amnt) AS wavg_int_rate
    FROM vw_loan_enriched
    GROUP BY grade
),
port AS (
    SELECT 100.0 * SUM(defaults) / SUM(total_loans) AS portfolio_default_rate,
           SUM(charged_off_amount)                  AS total_charged_off_amount
    FROM g
)
SELECT g.grade,
       g.total_loans,
       g.amount                                                              AS originated_amount,
       ROUND(100.0 * g.defaults / g.total_loans, 2)                          AS default_rate_pct,
       ROUND(100.0 * g.charged_off_amount / g.amount, 2)                     AS charged_off_amount_rate_pct,
       ROUND(g.wavg_int_rate, 2)                                             AS wavg_int_rate_pct,
       ROUND((100.0 * g.defaults / g.total_loans) / port.portfolio_default_rate, 2) AS risk_index,
       ROUND(100.0 * g.charged_off_amount / port.total_charged_off_amount, 2) AS share_of_total_charged_off_pct
FROM g
CROSS JOIN port;


-- ---------------------------------------------------------------------
-- V6. vw_segment_risk: risiko semua segmen dalam format long (BQ04)
--     risk_flag: High risk >= 1.25, Low risk <= 0.80, Volume kecil < 1.000 pinjaman
-- ---------------------------------------------------------------------
CREATE VIEW vw_segment_risk AS
WITH stacked AS (
    SELECT 'grade' AS dimension, grade AS segment, loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'term',                CAST(term AS TEXT) || ' bulan', loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'purpose',             purpose,             loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'home_ownership',      home_ownership,      loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'verification_status', verification_status, loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'application_type',    application_type,    loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'initial_list_status', initial_list_status, loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'annual_inc',          income_band,         loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'dti',                 dti_band,            loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'loan_amnt',           loan_amnt_band,      loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'emp_length',          emp_length_band,     loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'revol_util',          revol_util_band,     loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'int_rate',            int_rate_band,       loan_amnt, default_flag, charged_off_amount FROM vw_loan_enriched
),
seg AS (
    SELECT dimension,
           segment,
           COUNT(*)                AS total_loans,
           SUM(loan_amnt)          AS amount,
           SUM(default_flag)       AS defaults,
           SUM(charged_off_amount) AS charged_off_amount
    FROM stacked
    GROUP BY dimension, segment
),
port AS (
    SELECT 100.0 * SUM(default_flag) / COUNT(*) AS portfolio_default_rate
    FROM vw_loan_enriched
)
SELECT seg.dimension,
       seg.segment,
       seg.total_loans,
       seg.amount,
       seg.charged_off_amount,
       ROUND(100.0 * seg.defaults / seg.total_loans, 2)                                 AS default_rate_pct,
       ROUND(100.0 * seg.charged_off_amount / seg.amount, 2)                            AS charged_off_amount_rate_pct,
       ROUND((100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate, 2) AS risk_index,
       CASE WHEN seg.total_loans < 1000 THEN 'Volume kecil'
            WHEN (100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate >= 1.25 THEN 'High risk'
            WHEN (100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate <= 0.80 THEN 'Low risk'
            ELSE 'Normal' END                                                           AS risk_flag
FROM seg
CROSS JOIN port;


-- ---------------------------------------------------------------------
-- V7. vw_exposure_concentration: porsi exposure vs porsi Charged Off per segmen (BQ07)
-- ---------------------------------------------------------------------
CREATE VIEW vw_exposure_concentration AS
WITH stacked AS (
    SELECT 'purpose' AS dimension, purpose AS segment, loan_amnt, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'grade',               grade,               loan_amnt, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'term',                CAST(term AS TEXT) || ' bulan', loan_amnt, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'home_ownership',      home_ownership,      loan_amnt, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'verification_status', verification_status, loan_amnt, charged_off_amount FROM vw_loan_enriched
    UNION ALL SELECT 'application_type',    application_type,    loan_amnt, charged_off_amount FROM vw_loan_enriched
),
seg AS (
    SELECT dimension,
           segment,
           COUNT(*)                AS total_loans,
           SUM(loan_amnt)          AS exposure,
           SUM(charged_off_amount) AS charged_off_amount
    FROM stacked
    GROUP BY dimension, segment
)
SELECT dimension,
       segment,
       total_loans,
       exposure,
       charged_off_amount,
       ROUND(100.0 * exposure / SUM(exposure) OVER (PARTITION BY dimension), 2)                      AS exposure_share_pct,
       ROUND(100.0 * charged_off_amount / SUM(charged_off_amount) OVER (PARTITION BY dimension), 2)  AS charged_off_share_pct,
       ROUND(100.0 * charged_off_amount / SUM(charged_off_amount) OVER (PARTITION BY dimension)
           - 100.0 * exposure / SUM(exposure) OVER (PARTITION BY dimension), 2)                      AS loss_share_gap_pp,
       RANK() OVER (PARTITION BY dimension ORDER BY exposure DESC)                                   AS exposure_rank
FROM seg;
