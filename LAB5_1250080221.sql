--1.1
CREATE OR REPLACE VIEW vw_prerequisite_check AS
SELECT s.MaSV,
s.Ho || ' ' || s.Ten AS ho_ten,
co.TenMon AS ten_mon,
co.MaMon,
tq.TenMon AS ten_mon_tq,
tq.MaMon AS MaMon_tq
FROM DANG_KY_HOC e
JOIN SINH_VIEN s ON e.MaSV = s.MaSV
JOIN LOP_HOC cl ON e.MaLopID = cl.MaLopID
JOIN MON_HOC co ON cl.MaMon = co.MaMon
JOIN MON_HOC tq ON co.MonTienQuyet = tq.MaMon
WHERE co.MonTienQuyet IS NOT NULL
AND NOT EXISTS (
    SELECT 1
    FROM DANG_KY_HOC e2
    JOIN LOP_HOC cl2 ON e2.MaLopID = cl2.MaLopID
    WHERE e2.MaSV = s.MaSV
    AND cl2.MaMon = co.MonTienQuyet
    AND e2.DiemTongKet IS NOT NULL
);

-- Dem truong hop hoc vuot theo tung mon:
SELECT ten_mon, MaMon, COUNT(*) AS so_sv_hoc_vuot
FROM vw_prerequisite_check
GROUP BY ten_mon, MaMon
ORDER BY so_sv_hoc_vuot DESC;

--1.2
CREATE OR REPLACE VIEW vw_instructor_performance AS
SELECT MaGV, ho_ten, so_lop, tong_sv,
sv_co_diem, diem_tb, diem_max, diem_min,
ROUND(sv_dat * 100 / NULLIF(sv_co_diem, 0), 1) AS ty_le_dat_pct,
DENSE_RANK() OVER (ORDER BY diem_tb DESC NULLS LAST) AS hang_diem_tb,
RANK() OVER (ORDER BY tong_sv DESC) AS hang_so_sv
FROM (
    SELECT i.MaGV,
    i.Ho || ' ' || i.Ten AS ho_ten,
    COUNT(DISTINCT cl.MaLopID) AS so_lop,
    COUNT(e.MaSV) AS tong_sv,
    COUNT(e.DiemTongKet) AS sv_co_diem,
    ROUND(AVG(e.DiemTongKet), 2) AS diem_tb,
    MAX(e.DiemTongKet) AS diem_max,
    MIN(e.DiemTongKet) AS diem_min,
    SUM(CASE WHEN e.DiemTongKet >= 50 THEN 1 ELSE 0 END) AS sv_dat
    FROM GIAO_VIEN i
    LEFT JOIN LOP_HOC cl ON i.MaGV = cl.MaGV
    LEFT JOIN DANG_KY_HOC e ON cl.MaLopID = e.MaLopID
    GROUP BY i.MaGV, i.Ho, i.Ten
);

-- Top 3 giao vien ty le SV dat cao nhat:
SELECT ho_ten, ty_le_dat_pct, sv_co_diem, diem_tb
FROM vw_instructor_performance
WHERE hang_diem_tb <= 3
ORDER BY hang_diem_tb;

--1.3
CREATE OR REPLACE VIEW vw_monthly_enrollment_stats AS
SELECT nam, thang, so_dang_ky, so_sv_moi, so_mon, diem_tb_thang,
SUM(so_dang_ky) OVER (
    ORDER BY nam, thang
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
) AS luy_ke_dang_ky
FROM (
    SELECT TO_CHAR(e.NgayDK, 'YYYY') AS nam,
    TO_CHAR(e.NgayDK, 'MM') AS thang,
    COUNT(*) AS so_dang_ky,
    COUNT(DISTINCT e.MaSV) AS so_sv_moi,
    COUNT(DISTINCT cl.MaMon) AS so_mon,
    ROUND(AVG(e.DiemTongKet), 2) AS diem_tb_thang
    FROM DANG_KY_HOC e
    JOIN LOP_HOC cl ON e.MaLopID = cl.MaLopID
    GROUP BY TO_CHAR(e.NgayDK, 'YYYY'), TO_CHAR(e.NgayDK, 'MM')
)
ORDER BY nam DESC, thang ASC;

SELECT * FROM vw_monthly_enrollment_stats;

--1.4
-- Bước 1 - Tạo view:
CREATE OR REPLACE VIEW vw_enrollment_full AS
SELECT e.MaSV, e.MaLopID, e.NgayDK, e.DiemTongKet,
s.Ho || ' ' || s.Ten AS ten_sv,
co.TenMon AS ten_mon,
i.Ho || ' ' || i.Ten AS ten_gv
FROM DANG_KY_HOC e
JOIN SINH_VIEN s ON e.MaSV = s.MaSV
JOIN LOP_HOC cl ON e.MaLopID = cl.MaLopID
JOIN MON_HOC co ON cl.MaMon = co.MaMon
JOIN GIAO_VIEN i ON cl.MaGV = i.MaGV;

-- Bước 2 - INSTEAD OF INSERT trigger:
CREATE OR REPLACE TRIGGER trg_iot_enrollment_full
INSTEAD OF INSERT ON vw_enrollment_full
FOR EACH ROW
DECLARE
    v_sv_check NUMBER;
    v_cl_check NUMBER;
    v_capacity NUMBER;
    v_enrolled NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_sv_check FROM SINH_VIEN WHERE MaSV = :NEW.MaSV;
    IF v_sv_check = 0 THEN
        RAISE_APPLICATION_ERROR(-20050, 'Sinh vien khong ton tai!');
        RETURN;
    END IF;

    SELECT COUNT(*) INTO v_cl_check FROM LOP_HOC WHERE MaLopID = :NEW.MaLopID;
    IF v_cl_check = 0 THEN
        RAISE_APPLICATION_ERROR(-20051, 'Lop hoc khong ton tai!');
        RETURN;
    END IF;

    SELECT SiSoToiDa INTO v_capacity FROM LOP_HOC WHERE MaLopID = :NEW.MaLopID;
    SELECT COUNT(*) INTO v_enrolled FROM DANG_KY_HOC WHERE MaLopID = :NEW.MaLopID;
    IF v_enrolled >= v_capacity THEN
        RAISE_APPLICATION_ERROR(-20052, 'Lop da day!');
        RETURN;
    END IF;

    INSERT INTO DANG_KY_HOC
    (MaSV, MaLopID, NgayDK, NguoiTao, NgayTao, NguoiSua, NgaySua)
    VALUES
    (:NEW.MaSV, :NEW.MaLopID, NVL(:NEW.NgayDK, SYSDATE),
    USER, SYSDATE, USER, SYSDATE);

    DBMS_OUTPUT.PUT_LINE('[OK] Da dang ky: SV ' || :NEW.MaSV || ' -> Lop ' || :NEW.MaLopID);
END trg_iot_enrollment_full;
/

-- Kiem tra INSERT qua view:
INSERT INTO vw_enrollment_full (MaSV, MaLopID)
VALUES (101, 3);
COMMIT;

--1.5
CREATE OR REPLACE VIEW vw_grade_distribution AS
SELECT MaLopID, MaMon, TenMon,
sv_A, sv_B, sv_C, sv_D, sv_F, sv_chua_co,
p25, p50_median, p75,
ROUND(std_dev, 2) AS do_lech_chuan,
ROUND((std_dev / NULLIF(diem_tb,0)) * 100, 2) AS he_so_bt
FROM (
    SELECT cl.MaLopID,
    cl.MaMon,
    co.TenMon,
    SUM(CASE WHEN e.DiemTongKet >= 90 THEN 1 ELSE 0 END) AS sv_A,
    SUM(CASE WHEN e.DiemTongKet >= 80 AND e.DiemTongKet < 90 THEN 1 ELSE 0 END) AS sv_B,
    SUM(CASE WHEN e.DiemTongKet >= 70 AND e.DiemTongKet < 80 THEN 1 ELSE 0 END) AS sv_C,
    SUM(CASE WHEN e.DiemTongKet >= 50 AND e.DiemTongKet < 70 THEN 1 ELSE 0 END) AS sv_D,
    SUM(CASE WHEN e.DiemTongKet < 50 AND e.DiemTongKet IS NOT NULL THEN 1 ELSE 0 END) AS sv_F,
    SUM(CASE WHEN e.DiemTongKet IS NULL THEN 1 ELSE 0 END) AS sv_chua_co,
    PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY e.DiemTongKet) AS p25,
    PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY e.DiemTongKet) AS p50_median,
    PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY e.DiemTongKet) AS p75,
    STDDEV(e.DiemTongKet) AS std_dev,
    AVG(e.DiemTongKet) AS diem_tb
    FROM LOP_HOC cl
    JOIN MON_HOC co ON cl.MaMon = co.MaMon
    LEFT JOIN DANG_KY_HOC e ON cl.MaLopID = e.MaLopID
    GROUP BY cl.MaLopID, cl.MaMon, co.TenMon
    HAVING COUNT(e.DiemTongKet) >= 2
);

SELECT * FROM vw_grade_distribution ORDER BY MaLopID;

-- 1.6
CREATE OR REPLACE VIEW vw_student_grade_pivot AS
SELECT MaSV,
ho_ten,
MAX(CASE WHEN MaLopID = 1 THEN DiemTongKet END) AS diem_lop_1,
MAX(CASE WHEN MaLopID = 2 THEN DiemTongKet END) AS diem_lop_2,
MAX(CASE WHEN MaLopID = 3 THEN DiemTongKet END) AS diem_lop_3,
MAX(CASE WHEN MaLopID = 4 THEN DiemTongKet END) AS diem_lop_4,
ROUND(AVG(DiemTongKet), 2) AS diem_tb_chung,
COUNT(MaLopID) AS tong_lop
FROM (
    SELECT e.MaSV,
    s.Ho || ' ' || s.Ten AS ho_ten,
    e.MaLopID,
    e.DiemTongKet
    FROM DANG_KY_HOC e 
    JOIN SINH_VIEN s ON e.MaSV = s.MaSV
)
GROUP BY MaSV, ho_ten
ORDER BY MaSV;

SELECT * FROM vw_student_grade_pivot;

-- Cach 2: Dung menh de PIVOT (Oracle 11g+)
SELECT * FROM (
    SELECT e.MaSV, e.MaLopID, e.DiemTongKet
    FROM DANG_KY_HOC e
)
PIVOT (MAX(DiemTongKet) FOR MaLopID IN (
    1 AS diem_lop_1, 2 AS diem_lop_2,
    3 AS diem_lop_3, 4 AS diem_lop_4
));

-- 1.7
CREATE OR REPLACE VIEW vw_data_integrity_check AS
-- Loi 1: SV trong DANG_KY_HOC khong ton tai trong SINH_VIEN
SELECT 'LOI_1: SV_KHONG_TON_TAI' AS loai_van_de,
TO_CHAR(e.MaSV) AS ma_tham_chieu,
'MaSV ' || e.MaSV || ' co trong DANG_KY_HOC nhung khong co trong SINH_VIEN' AS mo_ta
FROM DANG_KY_HOC e
WHERE NOT EXISTS (SELECT 1 FROM SINH_VIEN s WHERE s.MaSV = e.MaSV)

UNION ALL
-- Loi 2: Lop trong LOP_HOC thieu giao vien
SELECT 'LOI_2: LOP_THIEU_GIAO_VIEN',
TO_CHAR(cl.MaLopID),
'MaLopID ' || cl.MaLopID || ' khong co MaGV hop le'
FROM LOP_HOC cl
WHERE NOT EXISTS (SELECT 1 FROM GIAO_VIEN i WHERE i.MaGV = cl.MaGV)

UNION ALL
-- Loi 3: Diem trong DIEM_SO khong khop voi DANG_KY_HOC
SELECT 'LOI_3: DIEM_KHONG_KHOP',
TO_CHAR(g.MaSV) || '-' || TO_CHAR(g.MaLopID),
'DIEM_SO.Diem=' || g.Diem || ' khac DANG_KY_HOC.DiemTongKet=' || e.DiemTongKet
FROM DIEM_SO g
JOIN DANG_KY_HOC e ON g.MaSV = e.MaSV AND g.MaLopID = e.MaLopID
WHERE g.Diem != NVL(e.DiemTongKet, -999)

UNION ALL
-- Loi 4: SV dang ky qua 3 lop
SELECT 'LOI_4: DANG_KY_QUA_3_LOP',
TO_CHAR(MaSV),
'MaSV ' || MaSV || ' dang ky ' || COUNT(*) || ' lop (toi da 3)'
FROM DANG_KY_HOC
GROUP BY MaSV
HAVING COUNT(*) > 3;

SELECT * FROM vw_data_integrity_check;

--2.1
-- Thủ tục trả về cursor:
CREATE OR REPLACE PROCEDURE get_students_by_class
(p_classid IN NUMBER,
p_result OUT SYS_REFCURSOR)
IS
    v_check NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_check FROM LOP_HOC WHERE MaLopID = p_classid;
    IF v_check = 0 THEN
        p_result := NULL;
        DBMS_OUTPUT.PUT_LINE('Lop ' || p_classid || ' khong ton tai!');
        RETURN;
    END IF;

    OPEN p_result FOR
    SELECT s.MaSV,
    s.Ho || ' ' || s.Ten AS ho_ten,
    e.DiemTongKet,
    CASE
        WHEN e.DiemTongKet >= 90 THEN 'A'
        WHEN e.DiemTongKet >= 80 THEN 'B'
        WHEN e.DiemTongKet >= 70 THEN 'C'
        WHEN e.DiemTongKet >= 50 THEN 'D'
        WHEN e.DiemTongKet IS NULL THEN 'Chua co'
        ELSE 'F'
    END AS xep_loai,
    RANK() OVER (ORDER BY e.DiemTongKet DESC NULLS LAST) AS thu_hang
    FROM DANG_KY_HOC e
    JOIN SINH_VIEN s ON e.MaSV = s.MaSV
    WHERE e.MaLopID = p_classid
    ORDER BY thu_hang;
END get_students_by_class;
/

-- Thủ tục in kết quả:
CREATE OR REPLACE PROCEDURE print_class_result
(p_classid IN NUMBER)
IS
    v_cur SYS_REFCURSOR;
    v_sid NUMBER;
    v_ten VARCHAR2(50);
    v_diem NUMBER;
    v_xep VARCHAR2(10);
    v_hang NUMBER;
BEGIN
    get_students_by_class(p_classid, v_cur);
    IF v_cur IS NULL THEN RETURN; END IF;

    DBMS_OUTPUT.PUT_LINE('=== KET QUA LOP ' || p_classid || ' ===');
    DBMS_OUTPUT.PUT_LINE(RPAD('Hang', 5) || RPAD('Ho Ten', 22) || LPAD('Diem', 6) || ' Xep loai');
    DBMS_OUTPUT.PUT_LINE(RPAD('-',45,'-'));
    
    LOOP
        FETCH v_cur INTO v_sid, v_ten, v_diem, v_xep, v_hang;
        EXIT WHEN v_cur%NOTFOUND;
        DBMS_OUTPUT.PUT_LINE(
            LPAD(v_hang, 4) || ' ' || RPAD(v_ten, 22)
            || LPAD(NVL(TO_CHAR(v_diem), '--'), 6) || ' ' || v_xep
        );
    END LOOP;
    CLOSE v_cur;
END print_class_result;
/

BEGIN print_class_result(1); END;
/

-- 2.2
CREATE OR REPLACE PROCEDURE validate_enrollment
(p_studentid IN NUMBER, p_classid IN NUMBER)
IS
    ex_sv_not_found EXCEPTION; PRAGMA EXCEPTION_INIT(ex_sv_not_found, -20101);
    ex_class_not_found EXCEPTION; PRAGMA EXCEPTION_INIT(ex_class_not_found, -20102);
    ex_class_full EXCEPTION; PRAGMA EXCEPTION_INIT(ex_class_full, -20103);
    ex_already_enrolled EXCEPTION; PRAGMA EXCEPTION_INIT(ex_already_enrolled, -20104);
    
    v_check NUMBER; v_cap NUMBER; v_enr NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_check FROM SINH_VIEN WHERE MaSV = p_studentid;
    IF v_check = 0 THEN
        RAISE_APPLICATION_ERROR(-20101, 'Sinh vien ' || p_studentid || ' khong ton tai!');
    END IF;

    SELECT COUNT(*) INTO v_check FROM LOP_HOC WHERE MaLopID = p_classid;
    IF v_check = 0 THEN
        RAISE_APPLICATION_ERROR(-20102, 'Lop hoc ' || p_classid || ' khong ton tai!');
    END IF;

    SELECT SiSoToiDa INTO v_cap FROM LOP_HOC WHERE MaLopID = p_classid;
    SELECT COUNT(*) INTO v_enr FROM DANG_KY_HOC WHERE MaLopID = p_classid;
    IF v_enr >= v_cap THEN
        RAISE_APPLICATION_ERROR(-20103, 'Lop ' || p_classid || ' da day (' || v_enr || '/' || v_cap || ')!');
    END IF;

    SELECT COUNT(*) INTO v_check FROM DANG_KY_HOC
    WHERE MaSV = p_studentid AND MaLopID = p_classid;
    IF v_check > 0 THEN
        RAISE_APPLICATION_ERROR(-20104, 'SV ' || p_studentid || ' da dang ky lop nay roi!');
    END IF;

    DBMS_OUTPUT.PUT_LINE('[OK] Tat ca dieu kien deu thoa man!');
EXCEPTION
    WHEN ex_sv_not_found THEN DBMS_OUTPUT.PUT_LINE('[KHONG TON TAI] ' || SQLERRM);
    WHEN ex_class_not_found THEN DBMS_OUTPUT.PUT_LINE('[LOP SAI] ' || SQLERRM);
    WHEN ex_class_full THEN DBMS_OUTPUT.PUT_LINE('[DAY LOP] ' || SQLERRM);
    WHEN ex_already_enrolled THEN DBMS_OUTPUT.PUT_LINE('[TRUNG LAP] ' || SQLERRM);
    WHEN OTHERS THEN DBMS_OUTPUT.PUT_LINE('[LOI KHAC] ' || SQLERRM);
END validate_enrollment;
/

-- 2.3
CREATE OR REPLACE PROCEDURE calc_total_prerequisite_cost
(p_courseno IN NUMBER,
p_total OUT NUMBER,
p_depth IN NUMBER DEFAULT 0)
IS
    v_cost NUMBER;
    v_prereq NUMBER;
    v_desc VARCHAR2(50);
    v_sub_total NUMBER := 0;
    v_indent VARCHAR2(40);
BEGIN
    IF p_depth >= 10 THEN
        DBMS_OUTPUT.PUT_LINE('CANH BAO: Dat gioi han do sau (10)!');
        p_total := 0; RETURN;
    END IF;

    BEGIN
        SELECT HocPhi, MonTienQuyet, TenMon
        INTO v_cost, v_prereq, v_desc
        FROM MON_HOC WHERE MaMon = p_courseno;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            p_total := 0; RETURN;
    END;

    v_indent := LPAD(' ', p_depth*4);

    IF v_prereq IS NOT NULL THEN
        calc_total_prerequisite_cost(v_prereq, v_sub_total, p_depth+1);
    END IF;

    p_total := NVL(v_cost,0) + v_sub_total;
    DBMS_OUTPUT.PUT_LINE(v_indent || 'Cap ' || p_depth || ': ' || p_courseno || ' ' || v_desc || ' (phi: ' || NVL(v_cost,0) || ')');
END calc_total_prerequisite_cost;
/

-- Kiem tra:
DECLARE v_total NUMBER;
BEGIN
    calc_total_prerequisite_cost(30, v_total);
    DBMS_OUTPUT.PUT_LINE('Tong hoc phi can thiet: ' || v_total);
END;
/

-- 2.4
-- Package SPEC:
CREATE OR REPLACE PACKAGE pkg_student_mgmt AS
    c_max_classes CONSTANT NUMBER := 3;
    PROCEDURE enroll(p_sid NUMBER, p_cid NUMBER);
    PROCEDURE withdraw(p_sid NUMBER, p_cid NUMBER);
    FUNCTION get_student_gpa(p_sid NUMBER) RETURN NUMBER;
    PROCEDURE print_transcript(p_sid NUMBER);
    FUNCTION count_enrolled(p_sid NUMBER) RETURN NUMBER;
END pkg_student_mgmt;
/

-- Package BODY:
CREATE OR REPLACE PACKAGE BODY pkg_student_mgmt AS
    -- Bien noi bo: dem so lan goi
    g_call_count NUMBER := 0;

    FUNCTION count_enrolled(p_sid NUMBER) RETURN NUMBER IS
        v_cnt NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_cnt FROM DANG_KY_HOC WHERE MaSV = p_sid;
        RETURN v_cnt;
    END;

    PROCEDURE enroll(p_sid NUMBER, p_cid NUMBER) IS
        v_check NUMBER; v_cap NUMBER; v_enr NUMBER;
    BEGIN
        g_call_count := g_call_count + 1;
        
        SELECT COUNT(*) INTO v_check FROM SINH_VIEN WHERE MaSV = p_sid;
        IF v_check = 0 THEN DBMS_OUTPUT.PUT_LINE('[LOI] SV khong ton tai'); RETURN; END IF;

        SELECT COUNT(*) INTO v_check FROM LOP_HOC WHERE MaLopID = p_cid;
        IF v_check = 0 THEN DBMS_OUTPUT.PUT_LINE('[LOI] Lop khong ton tai'); RETURN; END IF;

        IF count_enrolled(p_sid) >= c_max_classes THEN
            DBMS_OUTPUT.PUT_LINE('[LOI] SV da dk max ' || c_max_classes || ' lop'); RETURN;
        END IF;

        SELECT SiSoToiDa INTO v_cap FROM LOP_HOC WHERE MaLopID = p_cid;
        SELECT COUNT(*) INTO v_enr FROM DANG_KY_HOC WHERE MaLopID = p_cid;
        IF v_enr >= v_cap THEN DBMS_OUTPUT.PUT_LINE('[LOI] Lop day'); RETURN; END IF;

        INSERT INTO DANG_KY_HOC 
        (MaSV, MaLopID, NgayDK, NguoiTao, NgayTao, NguoiSua, NgaySua)
        VALUES (p_sid, p_cid, SYSDATE, USER, SYSDATE, USER, SYSDATE);
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('[OK] Dang ky: SV ' || p_sid || ' -> Lop ' || p_cid);
    END enroll;

    PROCEDURE withdraw(p_sid NUMBER, p_cid NUMBER) IS
        v_check NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_check FROM DANG_KY_HOC
        WHERE MaSV = p_sid AND MaLopID = p_cid;
        IF v_check = 0 THEN DBMS_OUTPUT.PUT_LINE('[LOI] SV chua dang ky lop nay'); RETURN; END IF;

        DELETE FROM DANG_KY_HOC WHERE MaSV = p_sid AND MaLopID = p_cid;
        COMMIT;
        DBMS_OUTPUT.PUT_LINE('[OK] Da huy dang ky: SV ' || p_sid || ' khoi Lop ' || p_cid);
    END withdraw;

    FUNCTION get_student_gpa(p_sid NUMBER) RETURN NUMBER IS
        v_gpa NUMBER; v_check NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_check FROM SINH_VIEN WHERE MaSV = p_sid;
        IF v_check = 0 THEN RETURN NULL; END IF;

        SELECT ROUND(AVG(DiemTongKet), 2) INTO v_gpa
        FROM DANG_KY_HOC WHERE MaSV = p_sid AND DiemTongKet IS NOT NULL;
        RETURN v_gpa;
    END;

    PROCEDURE print_transcript(p_sid NUMBER) IS
    BEGIN
        DBMS_OUTPUT.PUT_LINE('=== BANG DIEM SV: ' || p_sid || ' ===');
        FOR rec IN (
            SELECT co.TenMon, co.MaMon, e.DiemTongKet, cl.MaLopID
            FROM DANG_KY_HOC e
            JOIN LOP_HOC cl ON e.MaLopID = cl.MaLopID
            JOIN MON_HOC co ON cl.MaMon = co.MaMon
            WHERE e.MaSV = p_sid ORDER BY co.MaMon
        ) LOOP
            DBMS_OUTPUT.PUT_LINE(' ' || rec.MaMon || ' ' || RPAD(rec.TenMon, 25)
            || ' ' || NVL(TO_CHAR(rec.DiemTongKet), 'Chua co diem'));
        END LOOP;
        DBMS_OUTPUT.PUT_LINE(' GPA: ' || NVL(TO_CHAR(get_student_gpa(p_sid)), 'N/A'));
    END;
END pkg_student_mgmt;
/

-- Kiem tra package:
BEGIN
    pkg_student_mgmt.enroll(101, 5);
    pkg_student_mgmt.print_transcript(101);
END;
/

-- 2.5
CREATE OR REPLACE PROCEDURE bulk_update_grades IS
    TYPE t_num IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
    v_sids t_num;
    v_cids t_num;
    v_grades t_num;
    v_start NUMBER;
    v_end NUMBER;
    v_rows NUMBER := 0;
BEGIN
    v_start := DBMS_UTILITY.GET_TIME;
    
    -- Doc du lieu vao mang nhanh
    SELECT MaSV, MaLopID, DiemTongKet
    BULK COLLECT INTO v_sids, v_cids, v_grades
    FROM DANG_KY_HOC WHERE DiemTongKet IS NOT NULL;
    
    DBMS_OUTPUT.PUT_LINE('Doc duoc ' || v_sids.COUNT || ' ban ghi...');
    
    -- Cap nhat hang loat vao DIEM_SO (MERGE thay the INSERT+UPDATE)
    FORALL i IN 1..v_sids.COUNT SAVE EXCEPTIONS
        MERGE INTO DIEM_SO g
        USING (SELECT v_sids(i) AS sid, v_cids(i) AS cid, v_grades(i) AS gr FROM DUAL) src
        ON (g.MaSV = src.sid AND g.MaLopID = src.cid)
        WHEN MATCHED THEN
            UPDATE SET g.Diem = src.gr, g.NguoiSua = USER, g.NgaySua = SYSDATE
        WHEN NOT MATCHED THEN
            INSERT (MaSV, MaLopID, Diem, NguoiTao, NgayTao, NguoiSua, NgaySua)
            VALUES (src.sid, src.cid, src.gr, USER, SYSDATE, USER, SYSDATE);
            
    v_rows := SQL%ROWCOUNT;
    COMMIT;
    
    v_end := DBMS_UTILITY.GET_TIME;
    DBMS_OUTPUT.PUT_LINE('Xu ly: ' || v_rows || ' hang | Thoi gian: ' || ROUND((v_end-v_start)/100, 2) || ' giay');
EXCEPTION
    WHEN OTHERS THEN
        FOR j IN 1..SQL%BULK_EXCEPTIONS.COUNT LOOP
            DBMS_OUTPUT.PUT_LINE('Loi hang ' || SQL%BULK_EXCEPTIONS(j).ERROR_INDEX
            || ': ' || SQLERRM(-SQL%BULK_EXCEPTIONS(j).ERROR_CODE));
        END LOOP;
        ROLLBACK;
END bulk_update_grades;
/

BEGIN bulk_update_grades; END;
/

--2.6
CREATE OR REPLACE PROCEDURE generate_course_report
(p_courseno IN NUMBER)
IS
    v_check NUMBER; 
    v_desc VARCHAR2(50);
    v_cost NUMBER; 
    v_prereq NUMBER;
    v_tong_sv NUMBER := 0; 
    v_sum_d NUMBER := 0; 
    v_co_d NUMBER := 0;
    v_sep VARCHAR2(70) := RPAD('=', 60, '=');
    v_sep2 VARCHAR2(70) := RPAD('-', 60, '-');
BEGIN
    SELECT COUNT(*) INTO v_check FROM MON_HOC WHERE MaMon = p_courseno;
    IF v_check = 0 THEN
        DBMS_OUTPUT.PUT_LINE('Mon hoc ' || p_courseno || ' khong ton tai!');
        RETURN;
    END IF;

    SELECT TenMon, HocPhi, MonTienQuyet INTO v_desc, v_cost, v_prereq
    FROM MON_HOC WHERE MaMon = p_courseno;

    DBMS_OUTPUT.PUT_LINE(v_sep);
    DBMS_OUTPUT.PUT_LINE('BAO CAO MON HỌC: ' || p_courseno);
    DBMS_OUTPUT.PUT_LINE(v_sep2);
    DBMS_OUTPUT.PUT_LINE('Ten mon: ' || v_desc);
    DBMS_OUTPUT.PUT_LINE('Hoc phi: ' || TO_CHAR(NVL(v_cost,0), '999,990.00') || ' VND');
    DBMS_OUTPUT.PUT_LINE('Mon tien q: ' || NVL(TO_CHAR(v_prereq), 'Khong co'));
    DBMS_OUTPUT.PUT_LINE(v_sep2);
    DBMS_OUTPUT.PUT_LINE(RPAD('Lop', 5) || RPAD('Giao vien', 20)
    || LPAD('SVDK', 6) || LPAD('DTB', 7) || ' Trang thai');
    DBMS_OUTPUT.PUT_LINE(v_sep2);

    FOR rec IN (
        SELECT cl.MaLopID, cl.SiSoToiDa,
        i.Ho || ' ' || i.Ten AS ten_gv,
        COUNT(e.MaSV) AS so_sv,
        ROUND(AVG(e.DiemTongKet), 1) AS dtb
        FROM LOP_HOC cl
        JOIN GIAO_VIEN i ON cl.MaGV = i.MaGV
        LEFT JOIN DANG_KY_HOC e ON cl.MaLopID = e.MaLopID
        WHERE cl.MaMon = p_courseno
        GROUP BY cl.MaLopID, cl.SiSoToiDa, i.Ho, i.Ten
        ORDER BY cl.MaLopID
    ) LOOP
        v_tong_sv := v_tong_sv + rec.so_sv;
        IF rec.dtb IS NOT NULL THEN
            v_sum_d := v_sum_d + rec.dtb; v_co_d := v_co_d + 1;
        END IF;
        
        DBMS_OUTPUT.PUT_LINE(
            LPAD(rec.MaLopID, 4) || ' ' || RPAD(rec.ten_gv, 20)
            || LPAD(rec.so_sv, 5) || LPAD(NVL(TO_CHAR(rec.dtb), '--'), 7)
            || ' ' || CASE WHEN rec.SiSoToiDa - rec.so_sv > 0
                           THEN 'Con ' || (rec.SiSoToiDa - rec.so_sv) || ' cho'
                           ELSE 'Het cho' END
        );
    END LOOP;
    
    DBMS_OUTPUT.PUT_LINE(v_sep2);
    DBMS_OUTPUT.PUT_LINE('Tong SV dang ky: ' || v_tong_sv);
    IF v_co_d > 0 THEN
        DBMS_OUTPUT.PUT_LINE('Diem TB toan mon: ' || ROUND(v_sum_d/v_co_d, 2));
    END IF;
    DBMS_OUTPUT.PUT_LINE(v_sep);
END generate_course_report;
/

BEGIN generate_course_report(10); END; 
/

-- 2.7

CREATE OR REPLACE FUNCTION convert_to_gpa_40
(p_studentid IN NUMBER) RETURN NUMBER
IS
    v_check NUMBER; v_gpa NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_check FROM SINH_VIEN WHERE MaSV = p_studentid;
    IF v_check = 0 THEN RETURN NULL; END IF;
    
    SELECT ROUND(
        SUM(CASE
            WHEN DiemTongKet >= 90 THEN 4.0
            WHEN DiemTongKet >= 85 THEN 3.7
            WHEN DiemTongKet >= 80 THEN 3.3
            WHEN DiemTongKet >= 75 THEN 3.0
            WHEN DiemTongKet >= 70 THEN 2.7
            WHEN DiemTongKet >= 65 THEN 2.3
            WHEN DiemTongKet >= 60 THEN 2.0
            WHEN DiemTongKet >= 50 THEN 1.0
            ELSE 0.0
        END * 3) / 
        NULLIF(SUM(CASE WHEN DiemTongKet IS NOT NULL THEN 3 ELSE 0 END), 0)
    , 2) INTO v_gpa
    FROM DANG_KY_HOC WHERE MaSV = p_studentid;
    
    RETURN v_gpa;
END convert_to_gpa_40;
/

CREATE OR REPLACE PROCEDURE print_gpa_report IS
BEGIN
    DBMS_OUTPUT.PUT_LINE(RPAD('MaSV', 12) || RPAD('Ho Ten', 25) || LPAD('GPA (4.0)', 10));
    DBMS_OUTPUT.PUT_LINE(RPAD('-', 48, '-'));
    
    FOR rec IN (
        SELECT MaSV, Ho || ' ' || Ten AS ho_ten
        FROM SINH_VIEN ORDER BY MaSV
    ) LOOP
        DECLARE v_gpa NUMBER;
        BEGIN
            v_gpa := convert_to_gpa_40(rec.MaSV);
            IF v_gpa IS NOT NULL THEN
                DBMS_OUTPUT.PUT_LINE(
                    LPAD(rec.MaSV, 10) || ' ' || RPAD(rec.ho_ten, 25)
                    || LPAD(v_gpa, 9)
                );
            END IF;
        END;
    END LOOP;
END print_gpa_report;
/

BEGIN print_gpa_report; END;
/

--2.8

CREATE TABLE nhat_ky_thong_bao (
    log_id NUMBER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    nguoi_nhan VARCHAR2(50),
    noi_dung VARCHAR2(500),
    loai VARCHAR2(20),
    thoi_gian DATE DEFAULT SYSDATE,
    trang_thai VARCHAR2(10) DEFAULT 'SENT'
);
/

CREATE OR REPLACE PROCEDURE log_notification
(p_nguoi_nhan VARCHAR2,
p_noi_dung VARCHAR2,
p_loai VARCHAR2 DEFAULT 'INFO')
IS
    PRAGMA AUTONOMOUS_TRANSACTION; -- Doc lap khoi transaction cha
BEGIN
    INSERT INTO nhat_ky_thong_bao (nguoi_nhan, noi_dung, loai)
    VALUES (p_nguoi_nhan, SUBSTR(p_noi_dung, 1, 500), p_loai);
    COMMIT; -- Commit ngay, khong phu thuoc transaction cha
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK; -- Chi rollback autonomous transaction nay
END log_notification;
/

-- Kiem tra tinh doc lap:
BEGIN
    INSERT INTO SINH_VIEN (MaSV, Ho, Ten, NgayTao)
    VALUES (9999, 'Test', 'Test', SYSDATE);
    
    log_notification('Admin', 'Da them SV 9999', 'ENROLL');
    ROLLBACK; -- Rollback INSERT sinh vien, nhung log van con!
END;
/
SELECT * FROM nhat_ky_thong_bao; -- Ban ghi log van con du da ROLLBACK


--3.1
-- Chạy trước đoạn này nếu bảng LOP_HOC chưa có trường so_sv
-- ALTER TABLE LOP_HOC ADD so_sv NUMBER DEFAULT 0;

CREATE OR REPLACE TRIGGER trg_update_class_count
FOR INSERT OR UPDATE OR DELETE ON DANG_KY_HOC
COMPOUND TRIGGER
    TYPE t_ids IS TABLE OF NUMBER INDEX BY PLS_INTEGER;
    v_ids t_ids;
    v_idx PLS_INTEGER := 0;

    BEFORE STATEMENT IS
    BEGIN
        v_idx := 0;
        v_ids.DELETE;
    END BEFORE STATEMENT;

    AFTER EACH ROW IS
    BEGIN
        v_idx := v_idx + 1;
        v_ids(v_idx) := CASE
            WHEN INSERTING OR UPDATING THEN :NEW.MaLopID
            ELSE :OLD.MaLopID
        END;
    END AFTER EACH ROW;

    AFTER STATEMENT IS
    BEGIN
        FOR i IN 1..v_idx LOOP
            UPDATE LOP_HOC
            SET so_sv = (SELECT COUNT(*) FROM DANG_KY_HOC WHERE MaLopID = v_ids(i))
            WHERE MaLopID = v_ids(i);
        END LOOP;
    END AFTER STATEMENT;
END trg_update_class_count;
/

-- Kiem tra:
INSERT INTO DANG_KY_HOC (MaSV, MaLopID, NgayDK, NguoiTao, NgayTao, NguoiSua, NgaySua)
VALUES (101, 1, SYSDATE, USER, SYSDATE, USER, SYSDATE);
COMMIT;
SELECT MaLopID, so_sv FROM LOP_HOC WHERE MaLopID = 1;

--3.2

CREATE OR REPLACE VIEW vw_class_enrollment_detail AS
SELECT cl.MaLopID, e.MaSV,
s.Ho || ' ' || s.Ten AS ten_sv,
co.TenMon AS ten_mon,
e.DiemTongKet,
i.Ho || ' ' || i.Ten AS ten_gv
FROM DANG_KY_HOC e
JOIN SINH_VIEN s ON e.MaSV = s.MaSV
JOIN LOP_HOC cl ON e.MaLopID = cl.MaLopID
JOIN MON_HOC co ON cl.MaMon = co.MaMon
JOIN GIAO_VIEN i ON cl.MaGV = i.MaGV;

CREATE OR REPLACE TRIGGER trg_iot_update_grade
INSTEAD OF UPDATE ON vw_class_enrollment_detail
FOR EACH ROW
DECLARE
    v_old_grade NUMBER;
BEGIN
    IF :NEW.DiemTongKet IS NOT NULL AND (:NEW.DiemTongKet < 0 OR :NEW.DiemTongKet > 100) THEN
        RAISE_APPLICATION_ERROR(-20060, 'Diem khong hop le (0-100)!');
    END IF;

    SELECT DiemTongKet INTO v_old_grade FROM DANG_KY_HOC
    WHERE MaSV = :OLD.MaSV AND MaLopID = :OLD.MaLopID;

    UPDATE DANG_KY_HOC
    SET DiemTongKet = :NEW.DiemTongKet,
        NguoiSua = USER, NgaySua = SYSDATE
    WHERE MaSV = :OLD.MaSV AND MaLopID = :OLD.MaLopID;

    MERGE INTO DIEM_SO g
    USING (SELECT :OLD.MaSV AS sid, :OLD.MaLopID AS cid FROM DUAL) src
    ON (g.MaSV = src.sid AND g.MaLopID = src.cid)
    WHEN MATCHED THEN
        UPDATE SET g.Diem = :NEW.DiemTongKet,
                   g.NguoiSua = USER, g.NgaySua = SYSDATE
    WHEN NOT MATCHED THEN
        INSERT (MaSV, MaLopID, Diem, NguoiTao, NgayTao, NguoiSua, NgaySua)
        VALUES (:OLD.MaSV, :OLD.MaLopID, :NEW.DiemTongKet, USER, SYSDATE, USER, SYSDATE);

    log_notification('System',
        'Cap nhat diem SV ' || :OLD.MaSV || ' lop ' || :OLD.MaLopID
        || ': ' || NVL(TO_CHAR(v_old_grade), 'NULL') || '->' || :NEW.DiemTongKet,
        'GRADE');
END trg_iot_update_grade;
/

-- Kiem tra:
UPDATE vw_class_enrollment_detail SET DiemTongKet = 88
WHERE MaSV = 101 AND MaLopID = 1;
COMMIT;

--3.3
CREATE TABLE ddl_audit_log (
    log_id NUMBER GENERATED ALWAYS AS IDENTITY,
    event_type VARCHAR2(30),
    object_type VARCHAR2(30),
    object_name VARCHAR2(128),
    owner VARCHAR2(30),
    event_time DATE,
    current_usr VARCHAR2(30)
);
/

CREATE OR REPLACE TRIGGER trg_ddl_audit
AFTER DDL ON SCHEMA
DECLARE
    PRAGMA AUTONOMOUS_TRANSACTION;
BEGIN
    INSERT INTO ddl_audit_log
    (event_type, object_type, object_name, owner, event_time, current_usr)
    VALUES
    (ORA_SYSEVENT,
     ORA_DICT_OBJ_TYPE,
     ORA_DICT_OBJ_NAME,
     ORA_DICT_OBJ_OWNER,
     SYSDATE,
     ORA_LOGIN_USER);
    COMMIT;
EXCEPTION
    WHEN OTHERS THEN ROLLBACK;
END trg_ddl_audit;
/

-- Kiem tra:
CREATE TABLE test_ddl_track (id NUMBER);
DROP TABLE test_ddl_track;
SELECT * FROM ddl_audit_log ORDER BY log_id DESC;

--3.4

-- Trigger 1: BEFORE DELETE tren SINH_VIEN Kiem tra
CREATE OR REPLACE TRIGGER trg_prevent_student_delete
BEFORE DELETE ON SINH_VIEN FOR EACH ROW
DECLARE v_count NUMBER;
BEGIN
    SELECT COUNT(*) INTO v_count FROM DANG_KY_HOC WHERE MaSV = :OLD.MaSV;
    IF v_count > 0 THEN
        RAISE_APPLICATION_ERROR(-20030,
        'Khong the xoa SV ' || :OLD.MaSV || ' dang co ' || v_count || ' lop dang ky! Huy dang ky truoc.');
    END IF;
END;
/

-- Trigger 2: AFTER DELETE tren SINH_VIEN Cascade xoa DIEM_SO
CREATE OR REPLACE TRIGGER trg_cascade_delete_grade
AFTER DELETE ON SINH_VIEN FOR EACH ROW
BEGIN
    DELETE FROM DIEM_SO WHERE MaSV = :OLD.MaSV;
    DBMS_OUTPUT.PUT_LINE('Da xoa ' || SQL%ROWCOUNT || ' ban ghi DIEM_SO cua SV ' || :OLD.MaSV);
END;
/

-- Trigger 3: AFTER DELETE tren DANG_KY_HOC
-- Cap nhat so_sv trong LOP_HOC
-- (Compound Trigger o cau 3.1 da xu ly dieu nay! Neu chua co compound trigger, viet them:)
CREATE OR REPLACE TRIGGER trg_update_count_on_delete
AFTER DELETE ON DANG_KY_HOC FOR EACH ROW
BEGIN
    UPDATE LOP_HOC SET so_sv = so_sv - 1 WHERE MaLopID = :OLD.MaLopID AND so_sv > 0;
END;
/

-- Kiem tra chuoi trigger:
-- Thu xoa SV co dang ky hoc (bi chan):
DELETE FROM SINH_VIEN WHERE MaSV = 101;

-- Xoa dang ky hoc truoc, sau do xoa SV (thanh cong):
DELETE FROM DANG_KY_HOC WHERE MaSV = 101;
DELETE FROM SINH_VIEN WHERE MaSV = 101;
ROLLBACK;

--3.5

CREATE TABLE chung_chi (
    cert_id NUMBER GENERATED ALWAYS AS IDENTITY,
    MaSV NUMBER(8),
    MaMon NUMBER(8),
    cap_cc DATE,
    loai VARCHAR2(20)
);
/

CREATE OR REPLACE TRIGGER trg_auto_certificate
AFTER UPDATE OF DiemTongKet ON DANG_KY_HOC
FOR EACH ROW
WHEN (NEW.DiemTongKet >= 50) -- Chi chay khi diem >= 50
DECLARE
    v_courseno NUMBER;
    v_check NUMBER;
    v_loai VARCHAR2(20);
    v_ten_sv VARCHAR2(50);
    v_ten_mon VARCHAR2(50);
BEGIN
    -- Lay thong tin
    SELECT cl.MaMon, co.TenMon, s.Ho || ' ' || s.Ten
    INTO v_courseno, v_ten_mon, v_ten_sv
    FROM LOP_HOC cl 
    JOIN MON_HOC co ON cl.MaMon = co.MaMon
    JOIN SINH_VIEN s ON s.MaSV = :NEW.MaSV
    WHERE cl.MaLopID = :NEW.MaLopID;

    -- Kiem tra da co chung chi chua
    SELECT COUNT(*) INTO v_check FROM chung_chi
    WHERE MaSV = :NEW.MaSV AND MaMon = v_courseno;
    IF v_check > 0 THEN RETURN; END IF; -- Da co roi, bo qua

    -- Xac dinh loai chung chi
    v_loai := CASE
        WHEN :NEW.DiemTongKet >= 90 THEN 'HIGH DISTINCTION'
        WHEN :NEW.DiemTongKet > 75 THEN 'DISTINCTION'
        ELSE 'PASS'
    END;

    -- Cap chung chi
    INSERT INTO chung_chi (MaSV, MaMon, cap_cc, loai)
    VALUES (:NEW.MaSV, v_courseno, SYSDATE, v_loai);
    
    DBMS_OUTPUT.PUT_LINE('Chuc mung ' || v_ten_sv || ' da hoan thanh mon ' || v_ten_mon || ' voi ' || v_loai || '!');
END trg_auto_certificate;
/

-- Kiem tra:
UPDATE DANG_KY_HOC SET DiemTongKet = 92 WHERE MaSV = 101 AND MaLopID = 1;
COMMIT;
SELECT * FROM chung_chi;


-- 4.1
-- View vw_enrollment_dashboard:
CREATE OR REPLACE VIEW vw_bang_dieu_khien_dang_ky AS
SELECT
    (SELECT COUNT(*) FROM LOP_HOC) AS so_lop_mo,
    (SELECT SUM(cl.SiSoToiDa - NVL(ec.sv, 0))
     FROM LOP_HOC cl
     LEFT JOIN (SELECT MaLopID, COUNT(*) sv FROM DANG_KY_HOC GROUP BY MaLopID) ec
     ON cl.MaLopID = ec.MaLopID) AS tong_cho_trong,
    ROUND(
        (SELECT COUNT(*) FROM DANG_KY_HOC) * 100.0 /
        NULLIF((SELECT SUM(SiSoToiDa) FROM LOP_HOC), 0)
    , 1) AS ty_le_lap_day_pct,
    (SELECT MaLopID || ' (' || sv || ' SV)'
     FROM (SELECT MaLopID, COUNT(*) sv FROM DANG_KY_HOC GROUP BY MaLopID ORDER BY sv DESC FETCH FIRST 1 ROW ONLY)) AS lop_dong_nhat,
    (SELECT MaLopID || ' (' || sv || ' SV)'
     FROM (SELECT MaLopID, COUNT(*) sv FROM DANG_KY_HOC GROUP BY MaLopID ORDER BY sv ASC FETCH FIRST 1 ROW ONLY)) AS lop_it_nhat
FROM DUAL;

SELECT * FROM vw_bang_dieu_khien_dang_ky;

-- Package pkg_enrollment_system (rút gọn phần chính):
CREATE OR REPLACE PACKAGE pkg_enrollment_system AS
    FUNCTION is_eligible(p_sid NUMBER, p_cid NUMBER) RETURN BOOLEAN;
    PROCEDURE do_enroll(p_sid NUMBER, p_cid NUMBER);
    PROCEDURE do_withdraw(p_sid NUMBER, p_cid NUMBER);
    FUNCTION get_waitlist_position(p_sid NUMBER, p_cid NUMBER) RETURN NUMBER;
END pkg_enrollment_system;
/

CREATE OR REPLACE PACKAGE BODY pkg_enrollment_system AS
    FUNCTION is_eligible(p_sid NUMBER, p_cid NUMBER) RETURN BOOLEAN IS
        v_sv NUMBER; v_cl NUMBER; v_cap NUMBER; v_enr NUMBER; v_dup NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_sv FROM SINH_VIEN WHERE MaSV = p_sid;
        IF v_sv = 0 THEN RETURN FALSE; END IF;

        SELECT COUNT(*) INTO v_cl FROM LOP_HOC WHERE MaLopID = p_cid;
        IF v_cl = 0 THEN RETURN FALSE; END IF;

        SELECT SiSoToiDa INTO v_cap FROM LOP_HOC WHERE MaLopID = p_cid;
        SELECT COUNT(*) INTO v_enr FROM DANG_KY_HOC WHERE MaLopID = p_cid;
        IF v_enr >= v_cap THEN RETURN FALSE; END IF;

        SELECT COUNT(*) INTO v_dup FROM DANG_KY_HOC WHERE MaSV = p_sid AND MaLopID = p_cid;
        IF v_dup > 0 THEN RETURN FALSE; END IF;

        SELECT COUNT(*) INTO v_enr FROM DANG_KY_HOC WHERE MaSV = p_sid;
        IF v_enr >= 3 THEN RETURN FALSE; END IF;

        RETURN TRUE;
    END is_eligible;

    PROCEDURE do_enroll(p_sid NUMBER, p_cid NUMBER) IS
    BEGIN
        IF NOT is_eligible(p_sid, p_cid) THEN
            DBMS_OUTPUT.PUT_LINE('[TU CHOI] Khong du dieu kien dang ky!');
            RETURN;
        END IF;

        INSERT INTO DANG_KY_HOC 
        (MaSV, MaLopID, NgayDK, NguoiTao, NgayTao, NguoiSua, NgaySua)
        VALUES (p_sid, p_cid, SYSDATE, USER, SYSDATE, USER, SYSDATE);
        COMMIT;

        log_notification(USER, 'Dang ky: SV ' || p_sid || ' -> Lop ' || p_cid, 'ENROLL');
        DBMS_OUTPUT.PUT_LINE('[OK] Dang ky thanh cong!');
    END do_enroll;

    PROCEDURE do_withdraw(p_sid NUMBER, p_cid NUMBER) IS
        v_check NUMBER;
    BEGIN
        SELECT COUNT(*) INTO v_check FROM DANG_KY_HOC WHERE MaSV = p_sid AND MaLopID = p_cid;
        IF v_check = 0 THEN
            DBMS_OUTPUT.PUT_LINE('[LOI] SV chua dang ky lop nay!'); RETURN;
        END IF;

        DELETE FROM DANG_KY_HOC WHERE MaSV = p_sid AND MaLopID = p_cid;
        COMMIT;

        log_notification(USER, 'Huy dk: SV ' || p_sid || ' khoi Lop ' || p_cid, 'WITHDRAW');
        DBMS_OUTPUT.PUT_LINE('[OK] Huy dang ky thanh cong!');
    END do_withdraw;

    FUNCTION get_waitlist_position(p_sid NUMBER, p_cid NUMBER) RETURN NUMBER IS
        v_cap NUMBER; v_enr NUMBER;
    BEGIN
        SELECT SiSoToiDa INTO v_cap FROM LOP_HOC WHERE MaLopID = p_cid;
        SELECT COUNT(*) INTO v_enr FROM DANG_KY_HOC WHERE MaLopID = p_cid;
        IF v_enr < v_cap THEN RETURN 0; END IF;
        RETURN v_enr - v_cap + 1;
    END;
END pkg_enrollment_system;
/

-- Kiem tra:
BEGIN
    pkg_enrollment_system.do_enroll(101, 3);
    pkg_enrollment_system.do_enroll(999, 1); -- SV khong ton tai
END;
/

--4.2
-- Phần A - Phân tích hiệu năng với EXPLAIN PLAN:
-- Xem execution plan cua view
EXPLAIN PLAN FOR SELECT * FROM vw_tong_quan_mon_hoc;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);

-- Tao INDEX tren cac cot hay dung trong JOIN/WHERE:
CREATE INDEX idx_enrollment_classid ON DANG_KY_HOC(MaLopID);
CREATE INDEX idx_enrollment_studentid ON DANG_KY_HOC(MaSV);
CREATE INDEX idx_class_courseno ON LOP_HOC(MaMon);
CREATE INDEX idx_class_instructorid ON LOP_HOC(MaGV);

-- Chay lai EXPLAIN PLAN sau khi tao INDEX de so sanh
EXPLAIN PLAN FOR SELECT * FROM vw_tong_quan_mon_hoc;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);


-- Phần B - Refactor cursor bằng BULK COLLECT:
CREATE OR REPLACE PROCEDURE report_class_detail_v2
(p_classid IN NUMBER)
IS
    TYPE t_rec IS RECORD (
        ho_ten VARCHAR2(50),
        finalgrade NUMBER
    );
    TYPE t_recs IS TABLE OF t_rec INDEX BY PLS_INTEGER;
    v_data t_recs;
    v_stt NUMBER := 0;
BEGIN
    -- BULK COLLECT thay vi cursor tung hang
    SELECT s.Ho || ' ' || s.Ten, e.DiemTongKet
    BULK COLLECT INTO v_data
    FROM DANG_KY_HOC e JOIN SINH_VIEN s ON e.MaSV = s.MaSV
    WHERE e.MaLopID = p_classid
    ORDER BY s.Ten;

    DBMS_OUTPUT.PUT_LINE('So SV: ' || v_data.COUNT);
    FOR i IN 1..v_data.COUNT LOOP
        v_stt := v_stt + 1;
        DBMS_OUTPUT.PUT_LINE(LPAD(v_stt, 3) || ' ' || RPAD(v_data(i).ho_ten, 22)
        || LPAD(NVL(TO_CHAR(v_data(i).finalgrade), '--'), 6));
    END LOOP;
END report_class_detail_v2;
/


-- Phần C - Thủ tục chạy test tự động:
CREATE OR REPLACE PROCEDURE run_all_tests IS
    v_pass NUMBER := 0; 
    v_fail NUMBER := 0;
    v_cnt NUMBER;

    PROCEDURE assert(p_test VARCHAR2, p_cond BOOLEAN) IS
    BEGIN
        IF p_cond THEN
            v_pass := v_pass + 1;
            DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_test);
        ELSE
            v_fail := v_fail + 1;
            DBMS_OUTPUT.PUT_LINE('[FAIL] ' || p_test);
        END IF;
    END;
BEGIN
    DBMS_OUTPUT.PUT_LINE('=== BAT DAU TEST ===');
    
    -- Test 1: enroll SV ton tai vao lop ton tai
    BEGIN
        pkg_enrollment_system.do_enroll(102, 2);
        SELECT COUNT(*) INTO v_cnt FROM DANG_KY_HOC WHERE MaSV = 102 AND MaLopID = 2;
        assert('Enroll hop le', v_cnt > 0);
        ROLLBACK;
    EXCEPTION WHEN OTHERS THEN 
        assert('Enroll hop le', FALSE);
    END;

    -- Test 2: enroll SV khong ton tai -> phai that bai
    BEGIN
        pkg_enrollment_system.do_enroll(99999, 1);
        SELECT COUNT(*) INTO v_cnt FROM DANG_KY_HOC WHERE MaSV = 99999;
        assert('Chon SV khong ton tai', v_cnt = 0);
    END;

    DBMS_OUTPUT.PUT_LINE('=== KET QUA: PASS=' || v_pass || ' FAIL=' || v_fail || ' ===');
END run_all_tests;
/

BEGIN run_all_tests; END;
/