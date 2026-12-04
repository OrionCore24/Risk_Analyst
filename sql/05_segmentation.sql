-- =====================================================================
-- 05_segmentation.sql
-- Menjawab: BQ04 (segmen berisiko tinggi, bagian numerik dan kombinasi segmen)
--           BQ07 (konsentrasi exposure)
--
-- DEFINISI
--   exposure              = SUM(loan_amnt) (nilai pinjaman yang disalurkan, bukan saldo berjalan)
--   exposure_share_pct    = porsi exposure segmen terhadap total exposure dimensinya
--   charged_off_share_pct = porsi nilai Charged Off segmen terhadap total Charged Off dimensinya
--   loss_share_gap_pp     = charged_off_share - exposure_share
--                           (positif = segmen menyumbang kerugian lebih besar dari porsinya)
--   HHI                   = SUM(share^2) x 10.000
--                           < 1.500 terdiversifikasi, 1.500 - 2.500 terkonsentrasi, > 2.500 sangat terkonsentrasi
--                           (ambang standar HHI. Nilai HHI dipengaruhi jumlah kategori, jadi
--                            dimensi dengan 2 kategori seperti term otomatis tinggi)
--
-- KETERBATASAN DATA
--   Tidak ada konsentrasi geografis karena kolom address (zip / state) tidak dipakai.
--   Segmen dengan volume < 1.000 pinjaman diberi flag 'Volume kecil'.
--   Batas band (pendapatan, DTI, dll.) didefinisikan di CTE `banded` dan
--   dipakai juga oleh vw_loan_enriched di 06_views.sql. Ubah di kedua tempat jika diganti.
-- =====================================================================

SET search_path TO risk, public;


-- =====================================================================
-- BQ04. SEGMENTASI NASABAH DAN PINJAMAN
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q1. Risiko per band numerik: pendapatan, DTI, jumlah pinjaman, lama bekerja,
--     pemakaian kredit revolving, suku bunga
-- ---------------------------------------------------------------------
WITH banded AS (
    SELECT f.loan_amnt,
           s.is_default,
           CASE WHEN f.annual_inc <  40000  THEN '1. < 40K'
                WHEN f.annual_inc <  60000  THEN '2. 40K - 60K'
                WHEN f.annual_inc <  80000  THEN '3. 60K - 80K'
                WHEN f.annual_inc < 100000  THEN '4. 80K - 100K'
                WHEN f.annual_inc < 150000  THEN '5. 100K - 150K'
                ELSE '6. >= 150K' END AS income_band,
           CASE WHEN f.dti < 10 THEN '1. < 10'
                WHEN f.dti < 20 THEN '2. 10 - 20'
                WHEN f.dti < 30 THEN '3. 20 - 30'
                ELSE '4. >= 30' END AS dti_band,
           CASE WHEN f.loan_amnt <  5000  THEN '1. < 5K'
                WHEN f.loan_amnt < 10000  THEN '2. 5K - 10K'
                WHEN f.loan_amnt < 20000  THEN '3. 10K - 20K'
                WHEN f.loan_amnt < 30000  THEN '4. 20K - 30K'
                ELSE '5. >= 30K' END AS loan_amnt_band,
           CASE WHEN f.emp_length IS NULL THEN '0. Unknown'
                WHEN f.emp_length < 1     THEN '1. < 1 tahun'
                WHEN f.emp_length < 5     THEN '2. 1 - 4 tahun'
                WHEN f.emp_length < 10    THEN '3. 5 - 9 tahun'
                ELSE '4. 10+ tahun' END AS emp_length_band,
           CASE WHEN f.revol_util < 30 THEN '1. < 30%'
                WHEN f.revol_util < 60 THEN '2. 30% - 60%'
                WHEN f.revol_util < 90 THEN '3. 60% - 90%'
                ELSE '4. >= 90%' END AS revol_util_band,
           CASE WHEN f.int_rate <  8 THEN '1. < 8%'
                WHEN f.int_rate < 12 THEN '2. 8% - 12%'
                WHEN f.int_rate < 16 THEN '3. 12% - 16%'
                WHEN f.int_rate < 20 THEN '4. 16% - 20%'
                ELSE '5. >= 20%' END AS int_rate_band
    FROM fact_loan f
    JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
),
stacked AS (
    SELECT 'annual_inc' AS dimension, income_band AS segment, loan_amnt, is_default FROM banded
    UNION ALL SELECT 'dti',        dti_band,        loan_amnt, is_default FROM banded
    UNION ALL SELECT 'loan_amnt',  loan_amnt_band,  loan_amnt, is_default FROM banded
    UNION ALL SELECT 'emp_length', emp_length_band, loan_amnt, is_default FROM banded
    UNION ALL SELECT 'revol_util', revol_util_band, loan_amnt, is_default FROM banded
    UNION ALL SELECT 'int_rate',   int_rate_band,   loan_amnt, is_default FROM banded
),
seg AS (
    SELECT dimension,
           segment,
           COUNT(*)                                    AS total_loans,
           SUM(loan_amnt)                              AS amount,
           SUM(CASE WHEN is_default THEN 1 ELSE 0 END) AS defaults
    FROM stacked
    GROUP BY dimension, segment
),
port AS (
    SELECT 100.0 * SUM(defaults) / SUM(total_loans) AS portfolio_default_rate
    FROM seg
    WHERE dimension = 'annual_inc'
)
SELECT seg.dimension,
       seg.segment,
       seg.total_loans,
       seg.amount,
       ROUND(100.0 * seg.defaults / seg.total_loans, 2)                                 AS default_rate_pct,
       ROUND((100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate, 2) AS risk_index,
       CASE WHEN seg.total_loans < 1000 THEN 'Volume kecil'
            WHEN (100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate >= 1.25 THEN 'High risk'
            WHEN (100.0 * seg.defaults / seg.total_loans) / port.portfolio_default_rate <= 0.80 THEN 'Low risk'
            ELSE 'Normal' END                                                           AS risk_flag
FROM seg
CROSS JOIN port
ORDER BY seg.dimension, seg.segment;


-- ---------------------------------------------------------------------
-- Q2. Matriks risiko: grade x tenor
-- ---------------------------------------------------------------------
SELECT g.grade,
       f.term,
       COUNT(*)                                                                   AS total_loans,
       SUM(f.loan_amnt)                                                           AS amount,
       ROUND(100.0 * SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) / COUNT(*), 2) AS default_rate_pct
FROM fact_loan f
JOIN dim_grade       g ON g.grade_key       = f.grade_key
JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
GROUP BY g.grade, f.term
ORDER BY g.grade, f.term;


-- ---------------------------------------------------------------------
-- Q3. 10 kombinasi segmen (grade x tenor x tujuan) dengan default rate tertinggi
--     Hanya kombinasi dengan minimal 1.000 pinjaman.
-- ---------------------------------------------------------------------
WITH combo AS (
    SELECT g.grade,
           f.term,
           p.purpose,
           COUNT(*)                                       AS total_loans,
           SUM(f.loan_amnt)                               AS amount,
           SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END)  AS defaults
    FROM fact_loan f
    JOIN dim_grade       g ON g.grade_key       = f.grade_key
    JOIN dim_purpose     p ON p.purpose_key     = f.purpose_key
    JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
    GROUP BY g.grade, f.term, p.purpose
    HAVING COUNT(*) >= 1000
),
port AS (
    SELECT 100.0 * SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) / COUNT(*) AS portfolio_default_rate
    FROM fact_loan f
    JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
)
SELECT combo.grade,
       combo.term,
       combo.purpose,
       combo.total_loans,
       combo.amount,
       ROUND(100.0 * combo.defaults / combo.total_loans, 2)                                 AS default_rate_pct,
       ROUND((100.0 * combo.defaults / combo.total_loans) / port.portfolio_default_rate, 2) AS risk_index
FROM combo
CROSS JOIN port
ORDER BY default_rate_pct DESC
LIMIT 10;


-- =====================================================================
-- BQ07. KONSENTRASI EXPOSURE
-- =====================================================================

-- ---------------------------------------------------------------------
-- Q4. Porsi exposure vs porsi Charged Off per segmen
--     (apakah segmen terbesar juga penyumbang kerugian terbesar?)
-- ---------------------------------------------------------------------
WITH stacked AS (
    SELECT 'purpose' AS dimension, p.purpose AS segment, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_purpose p ON p.purpose_key = f.purpose_key
    UNION ALL
    SELECT 'grade', g.grade, f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
                     JOIN dim_grade g ON g.grade_key = f.grade_key
    UNION ALL
    SELECT 'term', CAST(f.term AS TEXT) || ' bulan', f.loan_amnt, s.is_default
    FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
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
),
seg AS (
    SELECT dimension,
           segment,
           COUNT(*)                                                AS total_loans,
           SUM(loan_amnt)                                          AS exposure,
           SUM(CASE WHEN is_default THEN loan_amnt ELSE 0 END)     AS charged_off_amount
    FROM stacked
    GROUP BY dimension, segment
)
SELECT dimension,
       segment,
       total_loans,
       exposure,
       ROUND(100.0 * exposure / SUM(exposure) OVER (PARTITION BY dimension), 2)                  AS exposure_share_pct,
       ROUND(100.0 * charged_off_amount / SUM(charged_off_amount) OVER (PARTITION BY dimension), 2) AS charged_off_share_pct,
       ROUND(100.0 * charged_off_amount / SUM(charged_off_amount) OVER (PARTITION BY dimension)
           - 100.0 * exposure / SUM(exposure) OVER (PARTITION BY dimension), 2)                  AS loss_share_gap_pp,
       RANK() OVER (PARTITION BY dimension ORDER BY exposure DESC)                               AS exposure_rank
FROM seg
ORDER BY dimension, exposure DESC;


-- ---------------------------------------------------------------------
-- Q5. Indeks konsentrasi (HHI) dan porsi 3 segmen terbesar per dimensi
-- ---------------------------------------------------------------------
WITH stacked AS (
    SELECT 'purpose' AS dimension, p.purpose AS segment, f.loan_amnt
    FROM fact_loan f JOIN dim_purpose p ON p.purpose_key = f.purpose_key
    UNION ALL
    SELECT 'grade', g.grade, f.loan_amnt
    FROM fact_loan f JOIN dim_grade g ON g.grade_key = f.grade_key
    UNION ALL
    SELECT 'term', CAST(f.term AS TEXT) || ' bulan', f.loan_amnt
    FROM fact_loan f
    UNION ALL
    SELECT 'home_ownership', h.home_ownership, f.loan_amnt
    FROM fact_loan f JOIN dim_home_ownership h ON h.home_ownership_key = f.home_ownership_key
    UNION ALL
    SELECT 'verification_status', v.verification_status, f.loan_amnt
    FROM fact_loan f JOIN dim_verification_status v ON v.verification_status_key = f.verification_status_key
    UNION ALL
    SELECT 'application_type', a.application_type, f.loan_amnt
    FROM fact_loan f JOIN dim_application_type a ON a.application_type_key = f.application_type_key
),
seg AS (
    SELECT dimension, segment, SUM(loan_amnt) AS exposure
    FROM stacked
    GROUP BY dimension, segment
),
shares AS (
    SELECT dimension,
           segment,
           exposure / SUM(exposure) OVER (PARTITION BY dimension)             AS share,
           RANK() OVER (PARTITION BY dimension ORDER BY exposure DESC)        AS exposure_rank
    FROM seg
),
hhi_calc AS (
    SELECT dimension,
           COUNT(*)                                              AS segments,
           10000 * SUM(share * share)                            AS hhi,
           100 * MAX(share)                                      AS top1_share_pct,
           100 * SUM(CASE WHEN exposure_rank <= 3 THEN share ELSE 0 END) AS top3_share_pct
    FROM shares
    GROUP BY dimension
)
SELECT dimension,
       segments,
       ROUND(hhi, 0)            AS hhi,
       ROUND(top1_share_pct, 2) AS top1_share_pct,
       ROUND(top3_share_pct, 2) AS top3_share_pct,
       CASE WHEN hhi >= 2500 THEN 'Sangat terkonsentrasi'
            WHEN hhi >= 1500 THEN 'Terkonsentrasi'
            ELSE 'Terdiversifikasi' END AS concentration_level
FROM hhi_calc
ORDER BY hhi DESC;


-- ---------------------------------------------------------------------
-- Q6. 10 sel exposure terbesar (tujuan x grade) dan kontribusi kumulatifnya
-- ---------------------------------------------------------------------
WITH cell AS (
    SELECT p.purpose,
           g.grade,
           COUNT(*)         AS total_loans,
           SUM(f.loan_amnt) AS exposure,
           SUM(CASE WHEN s.is_default THEN 1 ELSE 0 END) AS defaults
    FROM fact_loan f
    JOIN dim_purpose     p ON p.purpose_key     = f.purpose_key
    JOIN dim_grade       g ON g.grade_key       = f.grade_key
    JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
    GROUP BY p.purpose, g.grade
),
ranked AS (
    SELECT purpose,
           grade,
           total_loans,
           exposure,
           ROUND(100.0 * defaults / total_loans, 2)                              AS default_rate_pct,
           ROUND(100.0 * exposure / SUM(exposure) OVER (), 2)                    AS exposure_share_pct,
           ROUND(100.0 * SUM(exposure) OVER (ORDER BY exposure DESC)
                       / SUM(exposure) OVER (), 2)                               AS cumulative_share_pct,
           RANK() OVER (ORDER BY exposure DESC)                                  AS exposure_rank
    FROM cell
)
SELECT *
FROM ranked
WHERE exposure_rank <= 10
ORDER BY exposure_rank;
