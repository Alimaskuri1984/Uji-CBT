-- =====================================================================
-- SKEMA DATABASE — CBT SMK MINTHUL
-- SMKS Minhajut Thulab Muncar
-- PostgreSQL 14+ / kompatibel Supabase
-- =====================================================================
-- Tahap 3: Database & Manajemen Pengguna
-- Pola otentikasi: satu tabel `users` sebagai akar identitas & login,
-- lalu tabel peran (`admins`, `teachers`, `students`) menyimpan profil
-- spesifik masing-masing peran, terhubung 1-ke-1 lewat user_id.
-- =====================================================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

-- ---------------------------------------------------------------------
-- ENUM TYPES
-- ---------------------------------------------------------------------
CREATE TYPE user_role AS ENUM ('admin', 'teacher', 'student');
CREATE TYPE question_type AS ENUM ('pg', 'pg_kompleks', 'benar_salah', 'isian', 'uraian');
CREATE TYPE exam_status AS ENUM ('draft', 'terjadwal', 'aktif', 'selesai');
CREATE TYPE question_source_method AS ENUM ('bank_soal', 'import_langsung', 'campuran');
CREATE TYPE session_status AS ENUM ('belum_mulai', 'mengerjakan', 'terputus', 'terindikasi', 'selesai');
CREATE TYPE violation_type AS ENUM ('keluar_fullscreen', 'pindah_tab', 'kehilangan_fokus', 'copy_paste', 'login_ganda', 'koneksi_terputus');
CREATE TYPE activity_type AS ENUM ('login', 'logout', 'mulai_ujian', 'keluar_fullscreen', 'pindah_tab', 'kehilangan_fokus', 'koneksi_terputus', 'login_perangkat_lain', 'kirim_jawaban', 'selesai_ujian');

-- =====================================================================
-- 1. users — akar identitas & kredensial login (semua peran)
-- =====================================================================
CREATE TABLE users (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  role            user_role NOT NULL,
  username        VARCHAR(100) UNIQUE,              -- dipakai admin & guru
  email           VARCHAR(150) UNIQUE,
  password_hash   TEXT NOT NULL,
  is_active       BOOLEAN NOT NULL DEFAULT TRUE,
  last_login_at   TIMESTAMPTZ,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 2. admins — profil admin (Waka HUMAS dkk.)
-- =====================================================================
CREATE TABLE admins (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  full_name   VARCHAR(150) NOT NULL,
  position    VARCHAR(150),                          -- mis. "Waka Bidang HUMAS"
  photo_url   TEXT
);

-- =====================================================================
-- 3. teachers — profil guru
-- =====================================================================
CREATE TABLE teachers (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  nip         VARCHAR(50),
  full_name   VARCHAR(150) NOT NULL,
  photo_url   TEXT
);

-- =====================================================================
-- 4. classes — rombel (kelas)
-- =====================================================================
CREATE TABLE classes (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name            VARCHAR(50) NOT NULL,               -- "XI TKJ 1"
  grade_level     VARCHAR(10) NOT NULL,                -- "X" / "XI" / "XII"
  major           VARCHAR(100) NOT NULL,               -- "Teknik Jaringan Komputer dan Telekomunikasi"
  academic_year   VARCHAR(20) NOT NULL,                -- "2026/2027"
  homeroom_teacher_id UUID REFERENCES teachers(id),
  UNIQUE (name, academic_year)
);

-- =====================================================================
-- 5. students — profil siswa
-- =====================================================================
CREATE TABLE students (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID NOT NULL UNIQUE REFERENCES users(id) ON DELETE CASCADE,
  nis         VARCHAR(30) UNIQUE NOT NULL,
  nisn        VARCHAR(30) UNIQUE,
  full_name   VARCHAR(150) NOT NULL,
  class_id    UUID REFERENCES classes(id),
  photo_url   TEXT,
  is_active   BOOLEAN NOT NULL DEFAULT TRUE
);

-- =====================================================================
-- 6. subjects — mata pelajaran (per kelas/semester/tahun ajaran)
-- =====================================================================
CREATE TABLE subjects (
  id                      UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name                    VARCHAR(150) NOT NULL,       -- "Keamanan Jaringan dan Pengkabelan"
  teacher_id              UUID REFERENCES teachers(id),
  class_id                UUID REFERENCES classes(id),
  semester                VARCHAR(10) NOT NULL,         -- "Ganjil" / "Genap"
  academic_year           VARCHAR(20) NOT NULL,
  default_exam_duration   INTEGER DEFAULT 90            -- menit
);

-- =====================================================================
-- 7. question_banks — kelompok/bank soal per mapel & materi
-- =====================================================================
CREATE TABLE question_banks (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  subject_id  UUID NOT NULL REFERENCES subjects(id),
  name        VARCHAR(150) NOT NULL,                   -- nama materi/topik
  created_by  UUID REFERENCES users(id),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 8. questions — butir soal
-- =====================================================================
CREATE TABLE questions (
  id                UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  question_bank_id  UUID NOT NULL REFERENCES question_banks(id) ON DELETE CASCADE,
  type              question_type NOT NULL,
  question_text     TEXT NOT NULL,
  image_url         TEXT,
  weight            NUMERIC(5,2) NOT NULL DEFAULT 1,
  explanation       TEXT,                              -- pembahasan
  material_topic    VARCHAR(150),
  answer_key_text   TEXT,                              -- untuk isian/uraian (kunci/rubrik)
  is_duplicate_of   UUID REFERENCES questions(id),      -- hasil deteksi duplikat saat import
  created_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 9. question_options — opsi jawaban (A–E) untuk soal PG/PG Kompleks/Benar-Salah
--    CATATAN KEAMANAN: is_correct TIDAK PERNAH dikirim ke client siswa;
--    hanya dibaca oleh service penilaian di backend.
-- =====================================================================
CREATE TABLE question_options (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  question_id   UUID NOT NULL REFERENCES questions(id) ON DELETE CASCADE,
  option_label  CHAR(1) NOT NULL,                      -- 'A'..'E'
  option_text   TEXT NOT NULL,
  is_correct    BOOLEAN NOT NULL DEFAULT FALSE,
  UNIQUE (question_id, option_label)
);

-- =====================================================================
-- 10. exams — definisi ujian
-- =====================================================================
CREATE TABLE exams (
  id                      UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name                    VARCHAR(200) NOT NULL,
  subject_id              UUID NOT NULL REFERENCES subjects(id),
  class_id                UUID NOT NULL REFERENCES classes(id),
  academic_year           VARCHAR(20) NOT NULL,
  semester                VARCHAR(10) NOT NULL,
  exam_date               DATE NOT NULL,
  start_time              TIMESTAMPTZ NOT NULL,
  end_time                TIMESTAMPTZ NOT NULL,
  duration_minutes        INTEGER NOT NULL,
  question_count          INTEGER NOT NULL,
  passing_grade           NUMERIC(5,2) DEFAULT 75,
  max_attempts            INTEGER NOT NULL DEFAULT 1,
  source_method           question_source_method NOT NULL DEFAULT 'bank_soal',
  randomize_questions     BOOLEAN NOT NULL DEFAULT TRUE,
  randomize_options       BOOLEAN NOT NULL DEFAULT TRUE,
  auto_grading            BOOLEAN NOT NULL DEFAULT TRUE,
  status                  exam_status NOT NULL DEFAULT 'draft',
  created_by              UUID REFERENCES users(id),
  created_at              TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- =====================================================================
-- 11. exam_questions — soal mana saja yang masuk dalam satu ujian
-- =====================================================================
CREATE TABLE exam_questions (
  id              UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  exam_id         UUID NOT NULL REFERENCES exams(id) ON DELETE CASCADE,
  question_id     UUID NOT NULL REFERENCES questions(id),
  display_order   INTEGER,                              -- dipakai jika randomize_questions = FALSE
  weight_override NUMERIC(5,2),
  UNIQUE (exam_id, question_id)
);

-- =====================================================================
-- 12. exam_tokens — token akses ujian
-- =====================================================================
CREATE TABLE exam_tokens (
  id          UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  exam_id     UUID NOT NULL REFERENCES exams(id) ON DELETE CASCADE,
  token_code  VARCHAR(20) NOT NULL,
  valid_from  TIMESTAMPTZ NOT NULL,
  valid_until TIMESTAMPTZ NOT NULL,
  max_uses    INTEGER,                                   -- NULL = tak terbatas
  used_count  INTEGER NOT NULL DEFAULT 0,
  UNIQUE (exam_id, token_code)
);

-- =====================================================================
-- 13. exam_sessions — satu sesi pengerjaan ujian oleh satu siswa
-- =====================================================================
CREATE TABLE exam_sessions (
  id                        UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  exam_id                   UUID NOT NULL REFERENCES exams(id),
  student_id                UUID NOT NULL REFERENCES students(id),
  attempt_number            INTEGER NOT NULL DEFAULT 1,
  status                    session_status NOT NULL DEFAULT 'belum_mulai',
  started_at                TIMESTAMPTZ,
  finished_at               TIMESTAMPTZ,
  server_time_remaining_sec INTEGER,                     -- acuan waktu SELALU dari server
  randomized_question_order JSONB,                       -- urutan soal hasil acak utk sesi ini
  randomized_option_map     JSONB,                       -- pemetaan acak opsi per soal
  device_info               TEXT,
  extra_time_sec            INTEGER NOT NULL DEFAULT 0,  -- tambahan waktu dari admin
  UNIQUE (exam_id, student_id, attempt_number)
);

-- =====================================================================
-- 14. student_answers — jawaban siswa per soal per sesi
-- =====================================================================
CREATE TABLE student_answers (
  id                UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  exam_session_id   UUID NOT NULL REFERENCES exam_sessions(id) ON DELETE CASCADE,
  question_id       UUID NOT NULL REFERENCES questions(id),
  selected_option_id UUID REFERENCES question_options(id),
  answer_text       TEXT,                                -- isian/uraian
  is_marked_doubtful BOOLEAN NOT NULL DEFAULT FALSE,
  is_correct        BOOLEAN,                              -- NULL sampai dinilai (uraian manual)
  score_awarded     NUMERIC(5,2),
  answered_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (exam_session_id, question_id)
);

-- =====================================================================
-- 15. exam_results — rekap nilai akhir per sesi ujian
-- =====================================================================
CREATE TABLE exam_results (
  id                UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  exam_session_id   UUID NOT NULL UNIQUE REFERENCES exam_sessions(id) ON DELETE CASCADE,
  total_score       NUMERIC(5,2) NOT NULL,
  correct_count     INTEGER NOT NULL DEFAULT 0,
  wrong_count       INTEGER NOT NULL DEFAULT 0,
  is_passed         BOOLEAN,
  graded_by         UUID REFERENCES users(id),             -- diisi jika ada penilaian manual
  graded_at         TIMESTAMPTZ,
  rank_in_class     INTEGER
);

-- =====================================================================
-- 16. violation_logs — indikasi pelanggaran selama ujian
-- =====================================================================
CREATE TABLE violation_logs (
  id                UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  exam_session_id   UUID NOT NULL REFERENCES exam_sessions(id) ON DELETE CASCADE,
  violation_type    violation_type NOT NULL,
  occurred_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  details           JSONB,
  reviewed_by_admin BOOLEAN NOT NULL DEFAULT FALSE
);

-- =====================================================================
-- 17. activity_logs — jejak aktivitas semua pengguna (login, dsb.)
-- =====================================================================
CREATE TABLE activity_logs (
  id            UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id       UUID REFERENCES users(id),
  activity_type activity_type NOT NULL,
  occurred_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  ip_address    INET,
  device_info   TEXT
);

-- =====================================================================
-- 18. school_settings — pengaturan identitas & keamanan sekolah
--     (baris tunggal / singleton)
-- =====================================================================
CREATE TABLE school_settings (
  id                  INTEGER PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  school_name         VARCHAR(200) NOT NULL DEFAULT 'SMKS Minhajut Thulab Muncar',
  logo_url            TEXT,
  address             TEXT,
  academic_year       VARCHAR(20),
  semester            VARCHAR(10),
  principal_name      VARCHAR(150),
  app_identity        JSONB,                             -- nama app, warna, dsb.
  token_settings      JSONB,                              -- panjang token, masa berlaku default
  security_settings   JSONB                               -- ambang batas peringatan anti-cheat, dsb.
);

-- =====================================================================
-- INDEX PENDUKUNG PERFORMA
-- =====================================================================
CREATE INDEX idx_students_class ON students(class_id);
CREATE INDEX idx_subjects_teacher ON subjects(teacher_id);
CREATE INDEX idx_subjects_class ON subjects(class_id);
CREATE INDEX idx_questions_bank ON questions(question_bank_id);
CREATE INDEX idx_options_question ON question_options(question_id);
CREATE INDEX idx_exams_class_subject ON exams(class_id, subject_id);
CREATE INDEX idx_examq_exam ON exam_questions(exam_id);
CREATE INDEX idx_sessions_exam_student ON exam_sessions(exam_id, student_id);
CREATE INDEX idx_answers_session ON student_answers(exam_session_id);
CREATE INDEX idx_violations_session ON violation_logs(exam_session_id);
CREATE INDEX idx_activity_user_time ON activity_logs(user_id, occurred_at);

-- =====================================================================
-- CATATAN KEAMANAN PENTING
-- =====================================================================
-- 1. `question_options.is_correct` dan `questions.answer_key_text` TIDAK
--    BOLEH ikut dikirim pada endpoint yang diakses siswa saat mengerjakan
--    ujian — filter kolom ini di lapisan API/service, bukan di frontend.
-- 2. `exam_sessions.server_time_remaining_sec` adalah SATU-SATUNYA acuan
--    sisa waktu; client hanya menampilkan, tidak pernah menghitung sendiri
--    waktu yang dipakai untuk validasi akhir.
-- 3. Penilaian (is_correct, score_awarded) dihitung & divalidasi di server
--    saat jawaban diterima, bukan dipercaya dari payload client.
-- 4. Terapkan Row Level Security (RLS) jika memakai Supabase: siswa hanya
--    boleh membaca/menulis baris exam_sessions & student_answers miliknya
--    sendiri (student_id = auth.uid() yang dipetakan lewat tabel students).
