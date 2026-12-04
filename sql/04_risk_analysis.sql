-- =====================================================================
-- 04_risk_analysis.sql
-- Menjawab: BQ03 (kualitas portofolio), BQ04 (segmen berisiko tinggi),
--           BQ05 (tren risiko bulanan), BQ06 (pertumbuhan vs risiko)
--
-- DEFINISI KPI
--   default_rate_pct               = pinjaman Charged Off / total pinjaman x 100
--   charged_off_amount_rate_pct    = nilai loan_amnt Charged Off / total loan_amnt x 100
--                                    (default rate berbobot nilai pinjaman)
--   risk_index                     = default rate segmen / default rate portofolio
--                                    (1.00 = sama dengan portofolio, > 1 = lebih berisiko)
--
-- KETERBATASAN DATA
--   1. Delinquency (keterlambatan bayar / DPD) TIDAK tersedia. Dataset hanya punya
--      status akhir pinjaman, jadi "default" = Charged Off sebagai pengganti.
--   2. Nilai kerugian sebenarnya (recovery, pembayaran yang sudah diterima) tidak
--      ada. charged_off_amount adalah nilai pinjaman yang gagal, BUKAN kerugian bersih.
--   3. Tren risiko dihitung per bulan penerbitan (vintage), bukan per bulan kejadian gagal bayar.
--   4. Vintage terbaru (2016) berisi pinjaman yang sudah selesai saja, sehingga
--      default rate-nya cenderung terlihat lebih rendah dari kenyataan.
--   5. Segmen dengan volume kecil (< 1.000 pinjaman) diberi flag agar tidak
--      disimpulkan terlalu jauh.
-- =====================================================================

SET search_path TO risk, public;


-- =====================================================================
-- BQ03. KUALITAS PORTOFOLIO KREDIT
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q1. Indikator kualitas portofolio
-- ---------------------------------------------------------------------
SELECT COUNT(*)                                                               AS total_loans,
       SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END)                          AS charged_off_loans,
       ROUND(100.0 * SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) / COUNT(*), 2)
                                                                              AS default_rate_pct,
       SUM(f.loan_amnt)                                                       AS total_originated_amount,
       SUM(CASE WHEN s.is_default THEN f.loan_amnt ELSE 0 END)                AS charged_off_amount,
       ROUND(100.0 * SUM(CASE WHEN s.is_default THEN f.loan_amnt ELSE 0 END) / SUM(f.loan_amnt), 2)
                                                                              AS charged_off_amount_rate_pct
FROM fact_loan f
JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key;


-- ---------------------------------------------------------------------
-- Q2. Komposisi status pinjaman
-- ---------------------------------------------------------------------
SELECT s.loan_status,
       COUNT(*)                                                     AS total_loans,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)           AS loans_share_pct,
       SUM(f.loan_amnt)                                             AS amount,
       ROUND(100.0 * SUM(f.loan_amnt) / SUM(SUM(f.loan_amnt)) OVER (), 2) AS amount_share_pct
FROM fact_loan f
JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
GROUP BY s.loan_status
ORDER BY total_loans DESC;


-- =====================================================================
-- BQ04. SEGMEN YANG MEMILIKI RISIKO TINGGI
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q3. Risiko per grade + bunga rata-rata + kontribusi ke total gagal bayar
-- ---------------------------------------------------------------------
WITH g AS (
    SELECT gr.grade,
           COUNT(*)                                              AS total_loans,
           SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END)         AS defaults,
           SUM(f.loan_amnt)                                      AS amount,
           SUM(CASE WHEN s.is_default THEN f.loan_amnt ELSE 0 END) AS charged_off_amount,
           SUM(f.int_rate * f.loan_amnt) / SUM(f.loan_amnt)      AS wavg_int_rate
    FROM fact_loan f
    JOIN dim_grade       gr ON gr.grade_key        = f.grade_key
    JOIN dim_loan_status s  ON s.loan_status_key   = f.loan_status_key
    GROUP BY gr.grade
),
port AS (
    SELECT 100.0 * SUM(defaults) / SUM(total_loans) AS portfolio_default_rate,
           SUM(charged_off_amount)                  AS total_charged_off_amount
    FROM g
)
SELECT g.grade,
       g.total_loans,
       ROUND(100.0 * g.defaults / g.total_loans, 2)                         AS default_rate_pct,
       ROUND(100.0 * g.charged_off_amount / g.amount, 2)                    AS charged_off_amount_rate_pct,
       ROUND(g.wavg_int_rate, 2)                                            AS wavg_int_rate_pct,
       ROUND((100.0 * g.defaults / g.total_loans) / port.portfolio_default_rate, 2) AS risk_index,
       ROUND(100.0 * g.charged_off_amount / port.total_charged_off_amount, 2) AS share_of_total_charged_off_pct
FROM g
CROSS JOIN port
ORDER BY g.grade;


-- ---------------------------------------------------------------------
-- Q4. Risiko per sub_grade (35 level)
-- ---------------------------------------------------------------------
SELECT gr.sub_grade,
       COUNT(*)                                                                    AS total_loans,
       ROUND(100.0 * SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) / COUNT(*), 2)  AS default_rate_pct,
       ROUND(AVG(f.int_rate), 2)                                                   AS avg_int_rate_pct
FROM fact_loan f
JOIN dim_grade       gr ON gr.grade_key      = f.grade_key
JOIN dim_loan_status s  ON s.loan_status_key = f.loan_status_key
GROUP BY gr.sub_grade
ORDER BY gr.sub_grade;


-- ---------------------------------------------------------------------
-- Q5. Risiko per karakteristik pinjaman dan peminjam (kategorikal)
--     risk_flag: High risk  = risk_index >= 1.25
--                Low risk   = risk_index <= 0.80
--                Volume kecil = kurang dari 1.000 pinjaman
-- ---------------------------------------------------------------------
WITH stacked AS (
    SELECT 'term' AS dimension, CAST(f.term AS TEXT) || ' bulan' AS segment, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
    UNION ALL
    SELECT 'purpose', p.purpose, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_purpose p ON p.purpose_key = f.purpose_key
    UNION ALL
    SELECT 'home_ownership', h.home_ownership, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_home_ownership h ON h.home_ownership_key = f.home_ownership_key
    UNION ALL
    SELECT 'verification_status', v.verification_status, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_verification_status v ON v.verification_status_key = f.verification_status_key
    UNION ALL
    SELECT 'application_type', a.application_type, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_application_type a ON a.application_type_key = f.application_type_key
    UNION ALL
    SELECT 'initial_list_status', l.initial_list_status, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_listing_status l ON l.listing_status_key = f.listing_status_key
),
seg AS (
    SELECT dimension,
           segment,
           COUNT(*)                                       AS total_loans,
           SUM(loan_amnt)                                 AS amount,
           SUM(CASE WHEN is_default THEN 1 ELSE 0 END)    AS defaults
    FROM stacked
    GROUP BY dimension, segment
),
port AS (
    SELECT 100.0 * SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) / COUNT(*) AS portfolio_default_rate
    FROM fact_loan f
    JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
)
SELECT seg.dimension,
       seg.segment,
       seg.total_loans,
       seg.amount,
       ROUND(100.0 * seg.defaults / seg.total_loans, 2)                                AS default_rate_pct,
       ROUND((100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate, 2) AS risk_index,
       CASE WHEN seg.total_loans < 1000 THEN 'Volume kecil'
            WHEN (100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate >= 1.25 THEN 'High risk'
            WHEN (100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate <= 0.80 THEN 'Low risk'
            ELSE 'Normal' END                                                          AS risk_flag
FROM seg
CROSS JOIN port
ORDER BY seg.dimension, default_rate_pct DESC;


-- =====================================================================
-- BQ05. TREN RISIKO SETIAP PERIODE
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q6. Tren default rate bulanan (per bulan penerbitan) + rata-rata bergerak 3 bulan
--     Rata-rata 3 bulan dihitung berbobot (total gagal / total pinjaman 3 bulan),
--     bukan rata-rata dari persentase.
-- ---------------------------------------------------------------------
WITH monthly AS (
    SELECT f.issue_d AS issue_month,
           COUNT(*)  AS total_loans,
           SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) AS defaults
    FROM fact_loan f
    JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
    GROUP BY f.issue_d
)
SELECT issue_month,
       total_loans,
       defaults,
       ROUND(100.0 * defaults / total_loans, 2) AS default_rate_pct,
       ROUND(100.0 * SUM(defaults)    OVER w3
                   / SUM(total_loans) OVER w3, 2) AS default_rate_3m_pct,
       CASE WHEN total_loans < 500 THEN 'Volume kecil' ELSE 'OK' END AS volume_flag
FROM monthly
WINDOW w3 AS (ORDER BY issue_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
ORDER BY issue_month;


-- ---------------------------------------------------------------------
-- Q7. Default rate per tahun dan grade (apakah kenaikan risiko merata di semua grade?)
-- ---------------------------------------------------------------------
SELECT m.year_num AS issue_year,
       g.grade,
       COUNT(*)   AS total_loans,
       ROUND(100.0 * SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) / COUNT(*), 2) AS default_rate_pct
FROM fact_loan f
JOIN dim_month       m ON m.month_start      = f.issue_d
JOIN dim_grade       g ON g.grade_key        = f.grade_key
JOIN dim_loan_status s ON s.loan_status_key  = f.loan_status_key
GROUP BY m.year_num, g.grade
ORDER BY m.year_num, g.grade;


-- =====================================================================
-- BQ06. APAKAH PERTUMBUHAN KREDIT DIIKUTI PENINGKATAN RISIKO?
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q8. Pertumbuhan vs risiko per tahun penerbitan
--     Kolom pendukung: porsi grade D-G dan porsi tenor 60 bulan, untuk melihat
--     apakah pertumbuhan disertai pergeseran ke segmen yang lebih berisiko.
-- ---------------------------------------------------------------------
WITH yearly AS (
    SELECT m.year_num AS issue_year,
           COUNT(*)   AS total_loans,
           SUM(f.loan_amnt) AS amount,
           SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) AS defaults,
           SUM(CASE WHEN g.grade IN ('D', 'E', 'F', 'G') THEN f.loan_amnt ELSE 0 END) AS amount_grade_d_g,
           SUM(CASE WHEN f.term = 60 THEN f.loan_amnt ELSE 0 END)                    AS amount_term_60
    FROM fact_loan f
    JOIN dim_month       m ON m.month_start      = f.issue_d
    JOIN dim_grade       g ON g.grade_key        = f.grade_key
    JOIN dim_loan_status s ON s.loan_status_key  = f.loan_status_key
    GROUP BY m.year_num
),
calc AS (
    SELECT issue_year,
           total_loans,
           amount,
           100.0 * (amount - LAG(amount) OVER w) / LAG(amount) OVER w AS amount_growth_pct,
           100.0 * defaults / total_loans                              AS default_rate,
           100.0 * defaults / total_loans
             - LAG(100.0 * defaults / total_loans) OVER w              AS default_rate_change,
           100.0 * amount_grade_d_g / amount                           AS grade_d_g_share,
           100.0 * amount_term_60 / amount                             AS term_60_share
    FROM yearly
    WINDOW w AS (ORDER BY issue_year)
)
SELECT issue_year,
       total_loans,
       amount,
       ROUND(amount_growth_pct, 2)      AS amount_growth_yoy_pct,
       ROUND(default_rate, 2)           AS default_rate_pct,
       ROUND(default_rate_change, 2)    AS default_rate_change_pp,
       ROUND(grade_d_g_share, 2)        AS grade_d_g_share_pct,
       ROUND(term_60_share, 2)          AS term_60_share_pct,
       CASE WHEN amount_growth_pct IS NULL                  THEN 'Tahun dasar'
            WHEN amount_growth_pct > 0 AND default_rate_change > 0  THEN 'Tumbuh, risiko naik'
            WHEN amount_growth_pct > 0                      THEN 'Tumbuh, risiko stabil / turun'
            WHEN default_rate_change > 0                    THEN 'Menyusut, risiko naik'
            ELSE 'Menyusut, risiko stabil / turun' END      AS growth_vs_risk_signal,
       CASE WHEN issue_year = MAX(issue_year) OVER ()
            THEN 'Vintage terakhir belum matang: default rate dan pertumbuhan tidak sebanding'
            WHEN total_loans < 10000
            THEN 'Volume kecil'
            ELSE '' END                 AS data_note
FROM calc
ORDER BY issue_year;
