-- =====================================================================
-- 01_schema.sql
-- Risk Portfolio Analysis - Struktur database (PostgreSQL, star schema)
-- Sumber  : loan_clean.csv (396.022 baris, 26 kolom)
-- GRAIN   : 1 baris fact_loan = 1 pinjaman (loan)
-- Isi     : 1) schema  2) dimensi  3) fact  4) index  5) staging + load
-- Pengecekan setelah load ada di 02_data_quality.sql
-- =====================================================================

-- DROP SCHEMA IF EXISTS risk CASCADE;   -- aktifkan jika ingin mengulang dari nol
CREATE SCHEMA IF NOT EXISTS risk;
SET search_path TO risk, public;


-- =====================================================================
-- 1. DIMENSI
-- =====================================================================

-- Grain: 1 baris = 1 bulan kalender.
-- Dipakai dua kali oleh fact_loan (role-playing): issue_d & earliest_cr_line
CREATE TABLE dim_month (
    month_start  DATE     PRIMARY KEY,
    year_num     SMALLINT NOT NULL,
    quarter_num  SMALLINT NOT NULL CHECK (quarter_num BETWEEN 1 AND 4),
    month_num    SMALLINT NOT NULL CHECK (month_num BETWEEN 1 AND 12),
    month_name   TEXT     NOT NULL,
    CHECK (EXTRACT(DAY FROM month_start) = 1)
);

-- Grain: 1 baris = 1 sub_grade (grade adalah induk dari sub_grade)
CREATE TABLE dim_grade (
    grade_key  SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    sub_grade  CHAR(2)  NOT NULL UNIQUE,
    grade      CHAR(1)  NOT NULL,
    CHECK (grade ~ '^[A-G]$'),
    CHECK (sub_grade ~ '^[A-G][1-5]$'),
    CHECK (LEFT(sub_grade, 1) = grade)
);

CREATE TABLE dim_home_ownership (
    home_ownership_key  SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    home_ownership      TEXT NOT NULL UNIQUE
);

CREATE TABLE dim_verification_status (
    verification_status_key  SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    verification_status      TEXT NOT NULL UNIQUE
);

CREATE TABLE dim_loan_status (
    loan_status_key  SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    loan_status      TEXT    NOT NULL UNIQUE,
    is_default       BOOLEAN NOT NULL   -- Charged Off = gagal bayar (bisa dihapus jika tidak dipakai)
);

CREATE TABLE dim_purpose (
    purpose_key  SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    purpose      TEXT NOT NULL UNIQUE
);

CREATE TABLE dim_listing_status (
    listing_status_key   SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    initial_list_status  CHAR(1) NOT NULL UNIQUE CHECK (initial_list_status IN ('W', 'F'))
);

CREATE TABLE dim_application_type (
    application_type_key  SMALLINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    application_type      TEXT NOT NULL UNIQUE
);


-- =====================================================================
-- 2. FACT
-- =====================================================================
-- Dataset tidak punya ID pinjaman -> loan_id adalah surrogate key.
-- Tidak ada natural key yang praktis (hanya gabungan seluruh kolom yang unik).
-- emp_title & title (teks bebas, kardinalitas tinggi) disimpan di fact karena
-- tidak ada ID peminjam, sehingga dim_borrower akan selalu 1:1 dengan pinjaman.
CREATE TABLE fact_loan (
    loan_id  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,

    -- foreign key ke dimensi
    issue_d                  DATE     NOT NULL REFERENCES dim_month (month_start),
    earliest_cr_line         DATE     NOT NULL REFERENCES dim_month (month_start),
    grade_key                SMALLINT NOT NULL REFERENCES dim_grade (grade_key),
    home_ownership_key       SMALLINT NOT NULL REFERENCES dim_home_ownership (home_ownership_key),
    verification_status_key  SMALLINT NOT NULL REFERENCES dim_verification_status (verification_status_key),
    loan_status_key          SMALLINT NOT NULL REFERENCES dim_loan_status (loan_status_key),
    purpose_key              SMALLINT NOT NULL REFERENCES dim_purpose (purpose_key),
    listing_status_key       SMALLINT NOT NULL REFERENCES dim_listing_status (listing_status_key),
    application_type_key     SMALLINT NOT NULL REFERENCES dim_application_type (application_type_key),

    -- ketentuan pinjaman
    loan_amnt     NUMERIC(10,2) NOT NULL,
    term          SMALLINT      NOT NULL,          -- bulan (36 / 60)
    int_rate      NUMERIC(5,2)  NOT NULL,
    installment   NUMERIC(8,2)  NOT NULL,

    -- profil peminjam
    annual_inc    NUMERIC(12,2) NOT NULL,
    dti           NUMERIC(5,2)  NOT NULL,
    emp_length    SMALLINT,                        -- satu-satunya kolom yang boleh NULL
    emp_title     TEXT          NOT NULL,          -- 'unknown' = tidak diketahui
    title         TEXT          NOT NULL,          -- 'unknown' = tidak diketahui

    -- riwayat kredit
    open_acc              SMALLINT      NOT NULL,
    pub_rec               SMALLINT      NOT NULL,
    revol_bal             NUMERIC(12,2) NOT NULL,
    revol_util            NUMERIC(6,2)  NOT NULL,
    total_acc             SMALLINT      NOT NULL,
    mort_acc              SMALLINT      NOT NULL,
    pub_rec_bankruptcies  SMALLINT      NOT NULL,

    -- aturan validasi (sama dengan check di notebook)
    CONSTRAINT ck_loan_amnt     CHECK (loan_amnt > 0),
    CONSTRAINT ck_term          CHECK (term IN (36, 60)),
    CONSTRAINT ck_int_rate      CHECK (int_rate > 0 AND int_rate <= 40),
    CONSTRAINT ck_installment   CHECK (installment > 0),
    CONSTRAINT ck_annual_inc    CHECK (annual_inc > 0),
    CONSTRAINT ck_dti           CHECK (dti BETWEEN 0 AND 100),
    CONSTRAINT ck_emp_length    CHECK (emp_length BETWEEN 0 AND 10),
    CONSTRAINT ck_open_acc      CHECK (open_acc >= 0 AND open_acc <= total_acc),
    CONSTRAINT ck_pub_rec       CHECK (pub_rec >= 0),
    CONSTRAINT ck_revol_bal     CHECK (revol_bal >= 0),
    CONSTRAINT ck_revol_util    CHECK (revol_util >= 0),
    CONSTRAINT ck_mort_acc      CHECK (mort_acc >= 0),
    CONSTRAINT ck_bankruptcies  CHECK (pub_rec_bankruptcies >= 0 AND pub_rec_bankruptcies <= pub_rec),
    CONSTRAINT ck_dates         CHECK (earliest_cr_line <= issue_d)
);

COMMENT ON TABLE fact_loan IS 'Grain: 1 baris = 1 pinjaman. loan_id = surrogate key (urutan baris di loan_clean.csv).';
COMMENT ON COLUMN fact_loan.emp_length IS 'Lama bekerja (tahun), 0 = <1 tahun, 10 = 10+ tahun. NULL = tidak diketahui.';


-- =====================================================================
-- 3. INDEX (PostgreSQL tidak membuat index otomatis untuk foreign key)
-- =====================================================================
CREATE INDEX ix_fact_loan_issue_d          ON fact_loan (issue_d);
CREATE INDEX ix_fact_loan_grade_key        ON fact_loan (grade_key);
CREATE INDEX ix_fact_loan_loan_status_key  ON fact_loan (loan_status_key);
CREATE INDEX ix_fact_loan_purpose_key      ON fact_loan (purpose_key);
CREATE INDEX ix_fact_loan_home_key         ON fact_loan (home_ownership_key);


-- =====================================================================
-- 4. STAGING + LOAD
-- =====================================================================
CREATE TABLE stg_loan_clean (
    stg_id                BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,  -- menjaga urutan baris CSV
    loan_amnt             NUMERIC,
    term                  SMALLINT,
    int_rate              NUMERIC,
    installment           NUMERIC,
    grade                 TEXT,
    sub_grade             TEXT,
    emp_title             TEXT,
    emp_length            SMALLINT,
    home_ownership        TEXT,
    annual_inc            NUMERIC,
    verification_status   TEXT,
    issue_d               DATE,
    loan_status           TEXT,
    purpose               TEXT,
    title                 TEXT,
    dti                   NUMERIC,
    earliest_cr_line      DATE,
    open_acc              INTEGER,
    pub_rec               INTEGER,
    revol_bal             NUMERIC,
    revol_util            NUMERIC,
    total_acc             INTEGER,
    initial_list_status   TEXT,
    application_type      TEXT,
    mort_acc              INTEGER,
    pub_rec_bankruptcies  INTEGER
);

-- Jalankan di psql (satu baris). Ubah path sesuai lokasi file kamu.
-- Di pgAdmin / DBeaver: gunakan menu Import Data ke tabel stg_loan_clean
-- (abaikan kolom stg_id, header = true, sel kosong = NULL).
-- \copy stg_loan_clean (loan_amnt, term, int_rate, installment, grade, sub_grade, emp_title, emp_length, home_ownership, annual_inc, verification_status, issue_d, loan_status, purpose, title, dti, earliest_cr_line, open_acc, pub_rec, revol_bal, revol_util, total_acc, initial_list_status, application_type, mort_acc, pub_rec_bankruptcies) FROM 'C:/Users/Lenovo/Documents/github/Personal/Risk_Analyst/data/output/loan_cleaned.csv' WITH (FORMAT csv, HEADER true)

-- -- ---- isi dimensi dari data staging ----

-- dim_month: semua bulan dari tanggal paling awal sampai paling akhir
INSERT INTO dim_month (month_start, year_num, quarter_num, month_num, month_name)
SELECT m::date,
       EXTRACT(YEAR    FROM m)::smallint,
       EXTRACT(QUARTER FROM m)::smallint,
       EXTRACT(MONTH   FROM m)::smallint,
       TO_CHAR(m, 'FMMonth')
FROM generate_series(
        (SELECT LEAST(MIN(issue_d), MIN(earliest_cr_line))    FROM stg_loan_clean)::timestamp,
        (SELECT GREATEST(MAX(issue_d), MAX(earliest_cr_line)) FROM stg_loan_clean)::timestamp,
        INTERVAL '1 month'
     ) AS m;

INSERT INTO dim_grade (sub_grade, grade)
SELECT DISTINCT sub_grade, grade FROM stg_loan_clean ORDER BY sub_grade;

INSERT INTO dim_home_ownership (home_ownership)
SELECT DISTINCT home_ownership FROM stg_loan_clean ORDER BY home_ownership;

INSERT INTO dim_verification_status (verification_status)
SELECT DISTINCT verification_status FROM stg_loan_clean ORDER BY verification_status;

INSERT INTO dim_loan_status (loan_status, is_default)
SELECT DISTINCT loan_status, (loan_status = 'Charged Off') FROM stg_loan_clean ORDER BY loan_status;

INSERT INTO dim_purpose (purpose)
SELECT DISTINCT purpose FROM stg_loan_clean ORDER BY purpose;

INSERT INTO dim_listing_status (initial_list_status)
SELECT DISTINCT initial_list_status FROM stg_loan_clean ORDER BY initial_list_status;

INSERT INTO dim_application_type (application_type)
SELECT DISTINCT application_type FROM stg_loan_clean ORDER BY application_type;

-- ---- isi fact_loan ----
INSERT INTO fact_loan (
    issue_d, earliest_cr_line,
    grade_key, home_ownership_key, verification_status_key, loan_status_key,
    purpose_key, listing_status_key, application_type_key,
    loan_amnt, term, int_rate, installment,
    annual_inc, dti, emp_length, emp_title, title,
    open_acc, pub_rec, revol_bal, revol_util, total_acc, mort_acc, pub_rec_bankruptcies
)
SELECT
    s.issue_d, s.earliest_cr_line,
    g.grade_key, h.home_ownership_key, v.verification_status_key, ls.loan_status_key,
    p.purpose_key, l.listing_status_key, a.application_type_key,
    s.loan_amnt, s.term, s.int_rate, s.installment,
    s.annual_inc, s.dti, s.emp_length, s.emp_title, s.title,
    s.open_acc, s.pub_rec, s.revol_bal, s.revol_util, s.total_acc, s.mort_acc, s.pub_rec_bankruptcies
FROM stg_loan_clean s
JOIN dim_grade               g  ON g.sub_grade             = s.sub_grade
JOIN dim_home_ownership      h  ON h.home_ownership        = s.home_ownership
JOIN dim_verification_status v  ON v.verification_status   = s.verification_status
JOIN dim_loan_status         ls ON ls.loan_status          = s.loan_status
JOIN dim_purpose             p  ON p.purpose               = s.purpose
JOIN dim_listing_status      l  ON l.initial_list_status   = s.initial_list_status
JOIN dim_application_type    a  ON a.application_type      = s.application_type
ORDER BY s.stg_id;

ANALYZE;