-- =====================================================================
-- 02_data_quality.sql
-- Pengecekan kualitas data setelah load ke database
-- Hasil yang diharapkan: tidak ada baris berstatus FAIL
--   PASS    = tidak ada pelanggaran
--   FAIL    = ada nilai yang mustahil (harus diperbaiki)
--   WARNING = nilai janggal tapi masih mungkin benar (hanya dipantau)
--   INFO    = informasi, bukan pelanggaran
-- =====================================================================

SET search_path TO risk, public;


-- ---------------------------------------------------------------------
-- Q1. Jumlah baris setiap tabel
-- ---------------------------------------------------------------------
SELECT 'fact_loan' AS table_name, COUNT(*) AS row_count FROM fact_loan
UNION ALL SELECT 'dim_month',               COUNT(*) FROM dim_month
UNION ALL SELECT 'dim_grade',               COUNT(*) FROM dim_grade
UNION ALL SELECT 'dim_home_ownership',      COUNT(*) FROM dim_home_ownership
UNION ALL SELECT 'dim_verification_status', COUNT(*) FROM dim_verification_status
UNION ALL SELECT 'dim_loan_status',         COUNT(*) FROM dim_loan_status
UNION ALL SELECT 'dim_purpose',             COUNT(*) FROM dim_purpose
UNION ALL SELECT 'dim_listing_status',      COUNT(*) FROM dim_listing_status
UNION ALL SELECT 'dim_application_type',    COUNT(*) FROM dim_application_type;


-- ---------------------------------------------------------------------
-- Q2. Ringkasan pengecekan kualitas data
-- ---------------------------------------------------------------------
WITH checks AS (

    -- (a) kelengkapan
    SELECT 'Kelengkapan' AS category,
           'Nilai kosong di kolom wajib (semua kolom kecuali emp_length)' AS check_name,
           'FAIL' AS severity,
           COUNT(*) AS violations
    FROM fact_loan
    WHERE loan_amnt IS NULL OR term IS NULL OR int_rate IS NULL OR installment IS NULL
       OR annual_inc IS NULL OR dti IS NULL OR emp_title IS NULL OR title IS NULL
       OR open_acc IS NULL OR pub_rec IS NULL OR revol_bal IS NULL OR revol_util IS NULL
       OR total_acc IS NULL OR mort_acc IS NULL OR pub_rec_bankruptcies IS NULL
       OR issue_d IS NULL OR earliest_cr_line IS NULL
       OR grade_key IS NULL OR home_ownership_key IS NULL OR verification_status_key IS NULL
       OR loan_status_key IS NULL OR purpose_key IS NULL OR listing_status_key IS NULL
       OR application_type_key IS NULL

    UNION ALL
    SELECT 'Kelengkapan', 'emp_length kosong (diperbolehkan, lama bekerja tidak diketahui)', 'INFO', COUNT(*)
    FROM fact_loan WHERE emp_length IS NULL

    -- (b) duplikat
    UNION ALL
    SELECT 'Duplikat', 'Baris duplikat di seluruh kolom bisnis', 'FAIL', COUNT(*)
    FROM (
        SELECT 1
        FROM fact_loan
        GROUP BY issue_d, earliest_cr_line, grade_key, home_ownership_key, verification_status_key,
                 loan_status_key, purpose_key, listing_status_key, application_type_key,
                 loan_amnt, term, int_rate, installment, annual_inc, dti, emp_length,
                 emp_title, title, open_acc, pub_rec, revol_bal, revol_util, total_acc,
                 mort_acc, pub_rec_bankruptcies
        HAVING COUNT(*) > 1
    ) d

    -- (c) aturan nilai
    UNION ALL
    SELECT 'Aturan nilai', 'loan_amnt <= 0', 'FAIL', COUNT(*) FROM fact_loan WHERE loan_amnt <= 0
    UNION ALL
    SELECT 'Aturan nilai', 'term bukan 36 atau 60', 'FAIL', COUNT(*) FROM fact_loan WHERE term NOT IN (36, 60)
    UNION ALL
    SELECT 'Aturan nilai', 'int_rate di luar 0 - 40', 'FAIL', COUNT(*) FROM fact_loan WHERE int_rate <= 0 OR int_rate > 40
    UNION ALL
    SELECT 'Aturan nilai', 'installment <= 0', 'FAIL', COUNT(*) FROM fact_loan WHERE installment <= 0
    UNION ALL
    SELECT 'Aturan nilai', 'annual_inc <= 0', 'FAIL', COUNT(*) FROM fact_loan WHERE annual_inc <= 0
    UNION ALL
    SELECT 'Aturan nilai', 'dti di luar 0 - 100', 'FAIL', COUNT(*) FROM fact_loan WHERE dti < 0 OR dti > 100
    UNION ALL
    SELECT 'Aturan nilai', 'emp_length di luar 0 - 10', 'FAIL', COUNT(*) FROM fact_loan WHERE emp_length < 0 OR emp_length > 10
    UNION ALL
    SELECT 'Aturan nilai', 'open_acc > total_acc', 'FAIL', COUNT(*) FROM fact_loan WHERE open_acc > total_acc
    UNION ALL
    SELECT 'Aturan nilai', 'pub_rec_bankruptcies > pub_rec', 'FAIL', COUNT(*) FROM fact_loan WHERE pub_rec_bankruptcies > pub_rec
    UNION ALL
    SELECT 'Aturan nilai', 'Nilai negatif di kolom jumlah / saldo', 'FAIL', COUNT(*)
    FROM fact_loan
    WHERE open_acc < 0 OR pub_rec < 0 OR total_acc < 0 OR mort_acc < 0
       OR pub_rec_bankruptcies < 0 OR revol_bal < 0 OR revol_util < 0

    -- (d) tanggal
    UNION ALL
    SELECT 'Tanggal', 'earliest_cr_line lebih baru dari issue_d', 'FAIL', COUNT(*)
    FROM fact_loan WHERE earliest_cr_line > issue_d
    UNION ALL
    SELECT 'Tanggal', 'issue_d di luar periode Jun 2007 - Des 2016', 'FAIL', COUNT(*)
    FROM fact_loan WHERE issue_d < '2007-06-01' OR issue_d > '2016-12-01'
    UNION ALL
    SELECT 'Tanggal', 'Bulan tanpa pinjaman di dalam rentang issue_d (gap)', 'WARNING', COUNT(*)
    FROM dim_month m
    WHERE m.month_start BETWEEN (SELECT MIN(issue_d) FROM fact_loan) AND (SELECT MAX(issue_d) FROM fact_loan)
      AND NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.issue_d = m.month_start)

    -- (e) integritas dimensi
    UNION ALL
    SELECT 'Integritas', 'Baris fact tanpa pasangan di dimensi', 'FAIL', COUNT(*)
    FROM fact_loan f
    LEFT JOIN dim_grade               g  ON g.grade_key               = f.grade_key
    LEFT JOIN dim_home_ownership      h  ON h.home_ownership_key      = f.home_ownership_key
    LEFT JOIN dim_verification_status v  ON v.verification_status_key = f.verification_status_key
    LEFT JOIN dim_loan_status         ls ON ls.loan_status_key        = f.loan_status_key
    LEFT JOIN dim_purpose             p  ON p.purpose_key             = f.purpose_key
    LEFT JOIN dim_listing_status      l  ON l.listing_status_key      = f.listing_status_key
    LEFT JOIN dim_application_type    a  ON a.application_type_key    = f.application_type_key
    WHERE g.grade_key IS NULL OR h.home_ownership_key IS NULL OR v.verification_status_key IS NULL
       OR ls.loan_status_key IS NULL OR p.purpose_key IS NULL OR l.listing_status_key IS NULL
       OR a.application_type_key IS NULL
    UNION ALL
    SELECT 'Integritas', 'Anggota dimensi yang tidak dipakai fact (selain dim_month)', 'WARNING',
           (SELECT COUNT(*) FROM dim_grade d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.grade_key = d.grade_key))
         + (SELECT COUNT(*) FROM dim_home_ownership d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.home_ownership_key = d.home_ownership_key))
         + (SELECT COUNT(*) FROM dim_verification_status d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.verification_status_key = d.verification_status_key))
         + (SELECT COUNT(*) FROM dim_loan_status d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.loan_status_key = d.loan_status_key))
         + (SELECT COUNT(*) FROM dim_purpose d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.purpose_key = d.purpose_key))
         + (SELECT COUNT(*) FROM dim_listing_status d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.listing_status_key = d.listing_status_key))
         + (SELECT COUNT(*) FROM dim_application_type d WHERE NOT EXISTS (SELECT 1 FROM fact_loan f WHERE f.application_type_key = d.application_type_key))

    -- (f) kewajaran nilai (WARNING, bukan error)
    UNION ALL
    SELECT 'Kewajaran', 'revol_util > 100 (pemakaian melebihi limit)', 'WARNING', COUNT(*)
    FROM fact_loan WHERE revol_util > 100
    UNION ALL
    SELECT 'Kewajaran', 'installment berbeda > 1 dari rumus anuitas (loan_amnt, int_rate, term)', 'WARNING', COUNT(*)
    FROM fact_loan
    WHERE ABS(installment - loan_amnt * (int_rate / 1200)
                           / (1 - POWER(1 + int_rate / 1200, -CAST(term AS NUMERIC)))) > 1
)
SELECT category,
       check_name,
       severity,
       violations,
       CASE WHEN severity = 'INFO'  THEN 'INFO'
            WHEN violations = 0     THEN 'PASS'
            WHEN severity = 'FAIL'  THEN 'FAIL'
            ELSE 'WARNING' END AS status
FROM checks
ORDER BY CASE WHEN severity = 'INFO' THEN 3 WHEN violations = 0 THEN 2 WHEN severity = 'FAIL' THEN 0 ELSE 1 END,
         category;


-- ---------------------------------------------------------------------
-- Q3. Rekonsiliasi dengan loan_clean.csv
-- Nilai expected dihitung dari loan_clean.csv (396.022 baris).
-- Jika kamu memuat ulang dengan data berbeda, perbarui angka di CTE expected.
-- ---------------------------------------------------------------------
WITH expected AS (
    SELECT 'Jumlah pinjaman'                  AS metric, 396022            AS expected_value
    UNION ALL SELECT 'Total loan_amnt',               5589410725.00
    UNION ALL SELECT 'Jumlah pinjaman Charged Off',   77672
    UNION ALL SELECT 'Total loan_amnt Charged Off',   1174901475.00
),
actual AS (
    SELECT 'Jumlah pinjaman' AS metric, COUNT(*) AS actual_value
    FROM fact_loan
    UNION ALL SELECT 'Total loan_amnt', SUM(loan_amnt) FROM fact_loan
    UNION ALL SELECT 'Jumlah pinjaman Charged Off', COUNT(*)
        FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
        WHERE s.is_default
    UNION ALL SELECT 'Total loan_amnt Charged Off', SUM(f.loan_amnt)
        FROM fact_loan f JOIN dim_loan_status s ON s.loan_status_key = f.loan_status_key
        WHERE s.is_default
)
SELECT e.metric,
       e.expected_value,
       a.actual_value,
       CASE WHEN a.actual_value = e.expected_value THEN 'PASS' ELSE 'FAIL' END AS status
FROM expected e
JOIN actual a ON a.metric = e.metric;


-- ---------------------------------------------------------------------
-- Q4. Profil sebaran kolom numerik (cek cepat apakah rentang nilainya wajar)
-- ---------------------------------------------------------------------
SELECT 'loan_amnt' AS column_name, MIN(loan_amnt) AS min_value, ROUND(AVG(loan_amnt), 2) AS avg_value, MAX(loan_amnt) AS max_value FROM fact_loan
UNION ALL SELECT 'int_rate',    MIN(int_rate),    ROUND(AVG(int_rate), 2),    MAX(int_rate)    FROM fact_loan
UNION ALL SELECT 'installment', MIN(installment), ROUND(AVG(installment), 2), MAX(installment) FROM fact_loan
UNION ALL SELECT 'annual_inc',  MIN(annual_inc),  ROUND(AVG(annual_inc), 2),  MAX(annual_inc)  FROM fact_loan
UNION ALL SELECT 'dti',         MIN(dti),         ROUND(AVG(dti), 2),         MAX(dti)         FROM fact_loan
UNION ALL SELECT 'revol_util',  MIN(revol_util),  ROUND(AVG(revol_util), 2),  MAX(revol_util)  FROM fact_loan
UNION ALL SELECT 'revol_bal',   MIN(revol_bal),   ROUND(AVG(revol_bal), 2),   MAX(revol_bal)   FROM fact_loan;


-- ---------------------------------------------------------------------
-- Q5. (Opsional) Rekonsiliasi staging vs fact
-- Hanya bisa dijalankan jika stg_loan_clean belum dihapus.
-- ---------------------------------------------------------------------
-- SELECT (SELECT COUNT(*) FROM stg_loan_clean) AS baris_staging,
--        (SELECT COUNT(*) FROM fact_loan)      AS baris_fact,
--        (SELECT COUNT(*) FROM stg_loan_clean) - (SELECT COUNT(*) FROM fact_loan) AS selisih;
