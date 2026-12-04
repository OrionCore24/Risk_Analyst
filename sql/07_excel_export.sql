-- =====================================================================
-- 07_excel_export.sql
-- Query untuk mengambil hasil view analitik ke Excel (Risk_Portfolio_Analysis.xlsx)
--
-- Cara pemakaian:
--   1. Jalankan bagian A sekali (membuat vw_portfolio_cube).
--   2. Jalankan tiap query di bagian B, lalu ekspor hasilnya ke Excel:
--        pgAdmin : Query Tool -> hasil query -> ikon "Save results to file" (CSV),
--                  lalu tempel ke sheet SQL_* yang sesuai (mulai sel A1, header ikut).
--        Excel   : Data -> Get Data -> From Database -> From PostgreSQL database
--                  (membutuhkan driver Npgsql), pilih view lalu Load.
--   3. Di Excel: Data -> Refresh All, supaya PivotTable dan rumus ikut diperbarui.
--
-- Nama sheet di workbook = nama view, diawali SQL_ (contoh: vw_grade_risk -> SQL_grade_risk).
-- =====================================================================

SET search_path TO risk, public;

-- ---------------------------------------------------------------------
-- A. View tambahan: vw_portfolio_cube
--    Grain: bulan penerbitan x grade x tenor x tujuan pinjaman.
--    Dipakai sebagai sumber PivotTable dan rumus SUMIFS di Excel, sehingga
--    seluruh KPI (jumlah pinjaman, default, nilai pinjaman) bisa dihitung ulang
--    tanpa memuat 396.022 baris pinjaman ke Excel.
-- ---------------------------------------------------------------------
DROP VIEW IF EXISTS vw_portfolio_cube;

CREATE VIEW vw_portfolio_cube AS
SELECT issue_month,
       issue_year,
       grade,
       term,
       purpose,
       COUNT(*)                    AS loans,
       SUM(default_flag)           AS defaults,
       SUM(loan_amnt)              AS originated_amount,
       SUM(charged_off_amount)     AS charged_off_amount,
       SUM(int_rate * loan_amnt)   AS rate_x_amount      -- untuk rata-rata suku bunga berbobot
FROM vw_loan_enriched
GROUP BY issue_month, issue_year, grade, term, purpose;


-- ---------------------------------------------------------------------
-- B. Query ekspor (satu query = satu sheet SQL_* di Excel)
-- ---------------------------------------------------------------------

-- B1. Sheet SQL_kpi_summary
SELECT * FROM vw_kpi_summary;

-- B2. Sheet SQL_portfolio_yearly
SELECT * FROM vw_portfolio_yearly ORDER BY issue_year;

-- B3. Sheet SQL_portfolio_monthly
SELECT * FROM vw_portfolio_monthly ORDER BY issue_month;

-- B4. Sheet SQL_grade_risk
SELECT * FROM vw_grade_risk ORDER BY grade;

-- B5. Sheet SQL_segment_risk
SELECT * FROM vw_segment_risk ORDER BY dimension, segment;

-- B6. Sheet SQL_exposure_conc
SELECT * FROM vw_exposure_concentration ORDER BY dimension, exposure_rank;

-- B7. Sheet SQL_portfolio_cube
SELECT * FROM vw_portfolio_cube ORDER BY issue_month, grade, term, purpose;
