-- ===================================================
-- SQL RPC & Schema Update: Open Task Petugas (FIFO & Atomic)
-- Salin dan jalankan di Dashboard Supabase -> SQL Editor
-- ===================================================

-- 1. Tambahkan kolom id_petugas ke tabel Pickup_req jika belum ada
ALTER TABLE "Pickup_req" 
ADD COLUMN IF NOT EXISTS id_petugas BIGINT REFERENCES "User"(id_users) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_pickup_req_id_petugas ON "Pickup_req"(id_petugas);
CREATE INDEX IF NOT EXISTS idx_pickup_req_fifo ON "Pickup_req"(pickup_date ASC, id_pickup ASC);

-- 2. Fungsi RPC Atomic: claim_pickup_task
-- Mencegah double assignment, membatasi 1 tugas aktif per petugas, dan lock baris laporan.
CREATE OR REPLACE FUNCTION claim_pickup_task(p_pickup_id BIGINT, p_officer_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
DECLARE
    v_active_count INT;
    v_report RECORD;
BEGIN
    -- Validasi 1: Petugas hanya boleh memiliki maksimal 1 tugas aktif dalam satu waktu
    SELECT COUNT(*) INTO v_active_count
    FROM "Pickup_req"
    WHERE id_petugas = p_officer_id 
      AND (LOWER(status) = 'in_progress' OR LOWER(status) = 'diproses');

    IF v_active_count > 0 THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'HAS_ACTIVE_TASK',
            'message', 'Anda masih memiliki 1 tugas aktif yang sedang dikerjakan. Harap selesaikan tugas tersebut terlebih dahulu.'
        );
    END IF;

    -- Validasi 2: Kunci baris laporan (FOR UPDATE) agar tidak bisa diambil 2 petugas bersamaan
    SELECT * INTO v_report
    FROM "Pickup_req"
    WHERE id_pickup = p_pickup_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'NOT_FOUND',
            'message', 'Laporan tidak ditemukan di database.'
        );
    END IF;

    IF LOWER(v_report.status) = 'completed' OR LOWER(v_report.status) = 'selesai' THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'ALREADY_COMPLETED',
            'message', 'Tugas ini sudah diselesaikan dan tidak dapat diambil.'
        );
    END IF;

    IF (LOWER(v_report.status) = 'in_progress' OR LOWER(v_report.status) = 'diproses') 
       OR (v_report.id_petugas IS NOT NULL AND v_report.id_petugas <> p_officer_id) THEN
        RETURN jsonb_build_object(
            'success', false,
            'code', 'ALREADY_CLAIMED',
            'message', 'Tugas ini baru saja diambil oleh petugas lain.'
        );
    END IF;

    -- Validasi 3: Berhasil diklaim -> Update status dan ID petugas
    UPDATE "Pickup_req"
    SET status = 'in_progress',
        id_petugas = p_officer_id
    WHERE id_pickup = p_pickup_id;

    RETURN jsonb_build_object(
        'success', true,
        'code', 'CLAIMED',
        'message', 'Tugas berhasil diambil! Silakan selesaikan pengangkutan sampah.',
        'id_pickup', p_pickup_id,
        'id_petugas', p_officer_id
    );
END;
$$;
