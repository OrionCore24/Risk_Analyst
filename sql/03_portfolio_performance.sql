-- =====================================================================
-- 03_portfolio_performance.sql
-- Menjawab: BQ01 (perkembangan portofolio) dan BQ02 (kontribusi produk)
--
-- DEFINISI KPI
--   total_loans             = jumlah pinjaman
--   originated_amount       = SUM(loan_amnt), nilai pinjaman yang disalurkan
--
-- KETERBATASAN DATA (penting saat menyajikan hasil)
--   1. Dataset hanya berisi pinjaman yang sudah selesai (Fully Paid / Charged Off)
--      dan tidak punya saldo pokok berjalan. Jadi "outstanding" TIDAK bisa dihitung.
--      Ukuran volume yang dipakai adalah nilai pinjaman yang disalurkan (originated).
--   2. Periode dihitung berdasarkan bulan penerbitan pinjaman (issue_d).
--   3. Tahun terakhir (2016) berisi pinjaman yang sudah selesai saja, sehingga
--      volumenya lebih kecil dari kenyataan. Penurunan di 2016 bukan berarti
--      penyaluran kredit turun.
--   4. Dataset tidak punya kolom "produk". Pendekatan yang dipakai:
--      purpose (tujuan pinjaman), term (tenor), grade, dan application_type.
-- =====================================================================

SET search_path TO risk, public;


-- =====================================================================
-- BQ01. PERKEMBANGAN PORTOFOLIO KREDIT
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q1. Ringkasan portofolio
-- ---------------------------------------------------------------------
SELECT COUNT(*)                                                   AS total_loans,
       SUM(f.loan_amnt)                                           AS total_originated_amount,
       ROUND(AVG(f.loan_amnt), 2)                                 AS avg_loan_size,
       ROUND(SUM(f.int_rate * f.loan_amnt) / SUM(f.loan_amnt), 2) AS wavg_int_rate_pct,
       ROUND(AVG(f.term), 1)                                      AS avg_term_months,
       MIN(f.issue_d)                                             AS first_issue_month,
       MAX(f.issue_d)                                             AS last_issue_month
FROM fact_loan f;


-- ---------------------------------------------------------------------
-- Q2. Pertumbuhan tahunan (YoY): jumlah pinjaman dan nilai pinjaman
-- ---------------------------------------------------------------------
WITH yearly AS (
    SELECT m.year_num      AS issue_year,
           COUNT(*)        AS total_loans,
           SUM(f.loan_amnt) AS originated_amount
    FROM fact_loan f
    JOIN dim_month m ON m.month_start = f.issue_d
    GROUP BY m.year_num
)
SELECT issue_year,
       total_loans,
       originated_amount,
       ROUND(originated_amount / total_loans, 2) AS avg_loan_size,
       ROUND(100.0 * (total_loans - LAG(total_loans) OVER w) / LAG(total_loans) OVER w, 2)
                                                 AS loans_growth_yoy_pct,
       ROUND(100.0 * (originated_amount - LAG(originated_amount) OVER w) / LAG(originated_amount) OVER w, 2)
                                                 AS amount_growth_yoy_pct,
       SUM(originated_amount) OVER (ORDER BY issue_year) AS cumulative_amount,
       CASE WHEN issue_year = MAX(issue_year) OVER ()
            THEN 'Tahun terakhir: hanya pinjaman yang sudah selesai'
            ELSE '' END                          AS data_note
FROM yearly
WINDOW w AS (ORDER BY issue_year)
ORDER BY issue_year;


-- ---------------------------------------------------------------------
-- Q3. Tren bulanan: volume, kumulatif, dan rata-rata bergerak 3 bulan
-- ---------------------------------------------------------------------
WITH monthly AS (
    SELECT f.issue_d       AS issue_month,
           COUNT(*)        AS total_loans,
           SUM(f.loan_amnt) AS originated_amount
    FROM fact_loan f
    GROUP BY f.issue_d
)
SELECT issue_month,
       total_loans,
       originated_amount,
       ROUND(100.0 * (originated_amount - LAG(originated_amount) OVER w) / LAG(originated_amount) OVER w, 2)
                                                  AS amount_growth_mom_pct,
       ROUND(AVG(originated_amount) OVER (ORDER BY issue_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2)
                                                  AS amount_3m_moving_avg,
       SUM(originated_amount) OVER (ORDER BY issue_month) AS cumulative_amount
FROM monthly
WINDOW w AS (ORDER BY issue_month)
ORDER BY issue_month;


-- ---------------------------------------------------------------------
-- Q4. Pertumbuhan per kuartal (QoQ)
-- ---------------------------------------------------------------------
WITH quarterly AS (
    SELECT m.year_num                           AS issue_year,
           m.quarter_num                        AS issue_quarter,
           m.year_num * 10 + m.quarter_num      AS quarter_key,
           COUNT(*)                             AS total_loans,
           SUM(f.loan_amnt)                     AS originated_amount
    FROM fact_loan f
    JOIN dim_month m ON m.month_start = f.issue_d
    GROUP BY m.year_num, m.quarter_num
)
SELECT issue_year,
       issue_quarter,
       total_loans,
       originated_amount,
       ROUND(100.0 * (originated_amount - LAG(originated_amount) OVER w) / LAG(originated_amount) OVER w, 2)
                                                AS amount_growth_qoq_pct
FROM quarterly
WINDOW w AS (ORDER BY quarter_key)
ORDER BY quarter_key;


-- =====================================================================
-- BQ02. PRODUK / SEGMEN YANG BERKONTRIBUSI PALING BESAR
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q5. Kontribusi per tujuan pinjaman (purpose) + kumulatif (Pareto)
-- ---------------------------------------------------------------------
WITH by_purpose AS (
    SELECT p.purpose,
           COUNT(*)         AS total_loans,
           SUM(f.loan_amnt) AS originated_amount
    FROM fact_loan f
    JOIN dim_purpose p ON p.purpose_key = f.purpose_key
    GROUP BY p.purpose
)
SELECT purpose,
       total_loans,
       originated_amount,
       ROUND(100.0 * total_loans / SUM(total_loans) OVER (), 2)             AS loans_share_pct,
       ROUND(100.0 * originated_amount / SUM(originated_amount) OVER (), 2) AS amount_share_pct,
       ROUND(100.0 * SUM(originated_amount) OVER (ORDER BY originated_amount DESC)
                   / SUM(originated_amount) OVER (), 2)                     AS cumulative_amount_share_pct,
       RANK() OVER (ORDER BY originated_amount DESC)                        AS rank_by_amount
FROM by_purpose
ORDER BY originated_amount DESC;


-- ---------------------------------------------------------------------
-- Q6. Kontribusi per grade, tenor (term), dan tipe pengajuan
-- ---------------------------------------------------------------------
WITH stacked AS (
    SELECT 'grade' AS dimension, g.grade AS segment, f.loan_amnt
    FROM fact_loan f JOIN dim_grade g ON g.grade_key = f.grade_key
    UNION ALL
    SELECT 'term', CAST(f.term AS TEXT) || ' bulan', f.loan_amnt
    FROM fact_loan f
    UNION ALL
    SELECT 'application_type', a.application_type, f.loan_amnt
    FROM fact_loan f JOIN dim_application_type a ON a.application_type_key = f.application_type_key
),
seg AS (
    SELECT dimension, segment, COUNT(*) AS total_loans, SUM(loan_amnt) AS originated_amount
    FROM stacked
    GROUP BY dimension, segment
)
SELECT dimension,
       segment,
       total_loans,
       originated_amount,
       ROUND(100.0 * total_loans / SUM(total_loans) OVER (PARTITION BY dimension), 2)             AS loans_share_pct,
       ROUND(100.0 * originated_amount / SUM(originated_amount) OVER (PARTITION BY dimension), 2) AS amount_share_pct
FROM seg
ORDER BY dimension, originated_amount DESC;


-- ---------------------------------------------------------------------
-- Q7. Pergeseran komposisi tenor per tahun
-- ---------------------------------------------------------------------
WITH by_year_term AS (
    SELECT m.year_num AS issue_year,
           f.term,
           SUM(f.loan_amnt) AS originated_amount
    FROM fact_loan f
    JOIN dim_month m ON m.month_start = f.issue_d
    GROUP BY m.year_num, f.term
)
SELECT issue_year,
       term,
       originated_amount,
       ROUND(100.0 * originated_amount / SUM(originated_amount) OVER (PARTITION BY issue_year), 2) AS amount_share_in_year_pct
FROM by_year_term
ORDER BY issue_year, term;


-- ---------------------------------------------------------------------
-- Q8. Pergeseran komposisi tujuan pinjaman per tahun
-- ---------------------------------------------------------------------
WITH by_year_purpose AS (
    SELECT m.year_num AS issue_year,
           p.purpose,
           SUM(f.loan_amnt) AS originated_amount
    FROM fact_loan f
    JOIN dim_month   m ON m.month_start  = f.issue_d
    JOIN dim_purpose p ON p.purpose_key  = f.purpose_key
    GROUP BY m.year_num, p.purpose
)
SELECT issue_year,
       purpose,
       originated_amount,
       ROUND(100.0 * originated_amount / SUM(originated_amount) OVER (PARTITION BY issue_year), 2) AS amount_share_in_year_pct
FROM by_year_purpose
ORDER BY issue_year, originated_amount DESC;
