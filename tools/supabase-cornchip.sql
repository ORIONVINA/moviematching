-- CORN CHIP "Hôm nay xem gì?" → Supabase (dùng chung dự án Supabase với XO Game)
-- Dán toàn bộ file này vào Supabase: SQL Editor → New query → Run. Chạy lại nhiều lần cũng không sao (không mất data).
-- Mọi bảng và hàm của Corn Chip đều có chữ cc_ ở đầu, không đụng tới bảng và hàm của XO Game.
-- Game KHÔNG đọc hay ghi thẳng vào bảng. Nó chỉ gọi hàm cc_ghi(); trang báo cáo chỉ gọi cc_bao_cao() và phải đúng mật khẩu.
-- Sau khi chạy file này lần đầu, đặt mật khẩu xem báo cáo bằng lệnh ở cuối file (đoạn "ĐẶT MẬT KHẨU").

create table if not exists public.cc_khao_sat (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  rid text unique,              -- mã của từng dòng, để gửi lại không bị trùng
  uid text, sid text, src text, device text,
  age text, gender text,
  rate_bo text, rate_cay text,  -- điểm Corn Chip Bắp Bơ / Bắp Cay: '1'..'5' hoặc 'chưa thử'
  vi_chon text                  -- vị người đó chọn trong game lúc trả lời (butter / spicy)
);
create table if not exists public.cc_luot_quay (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  rid text unique,
  uid text, sid text, src text, device text,
  flavor text, mood text, watch text, era text, title text,
  lan int                       -- lần quay thứ mấy trong lượt vào đó
);
create table if not exists public.cc_su_kien (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  rid text unique,
  uid text, sid text, src text, device text,
  event text, role text,
  seconds int                   -- với sự kiện 'phien': số giây trang đang mở trên màn hình
);
create index if not exists cc_khao_sat_created_at on public.cc_khao_sat (created_at);
create index if not exists cc_luot_quay_created_at on public.cc_luot_quay (created_at);
create index if not exists cc_su_kien_created_at on public.cc_su_kien (created_at);

-- Khóa các bảng: người ngoài không đọc, không sửa, không xóa được
alter table public.cc_khao_sat  enable row level security;
alter table public.cc_luot_quay enable row level security;
alter table public.cc_su_kien   enable row level security;

-- Chuyển chữ thành số an toàn (rỗng hoặc sai thì để trống)
create or replace function public.cc_so_(t text) returns int language sql immutable as $$
  select case when t ~ '^[0-9]{1,7}$' then t::int else null end
$$;

-- Game gọi hàm này để gửi một loạt sự kiện. Trả về 'ok' khi đã lưu xong.
create or replace function public.cc_ghi(rows jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare r jsonb;
begin
  if rows is null or jsonb_typeof(rows) <> 'array' then return 'bad'; end if;
  for r in select value from jsonb_array_elements(rows) limit 200 loop
    if r->>'event' = 'khao_sat' then
      insert into cc_khao_sat (rid, uid, sid, src, device, age, gender, rate_bo, rate_cay, vi_chon)
      values (left(r->>'rid',60), left(r->>'uid',40), left(r->>'sid',40), left(r->>'src',100), left(r->>'device',20),
              left(r->>'age',10), left(r->>'gender',10), left(r->>'rateBo',12), left(r->>'rateCay',12), left(r->>'flavor',10))
      on conflict (rid) do nothing;
    elsif r->>'event' = 'quay' then
      insert into cc_luot_quay (rid, uid, sid, src, device, flavor, mood, watch, era, title, lan)
      values (left(r->>'rid',60), left(r->>'uid',40), left(r->>'sid',40), left(r->>'src',100), left(r->>'device',20),
              left(r->>'flavor',10), left(r->>'mood',20), left(r->>'watch',20), left(r->>'era',20), left(r->>'title',120), cc_so_(r->>'lan'))
      on conflict (rid) do nothing;
    else
      insert into cc_su_kien (rid, uid, sid, src, device, event, role, seconds)
      values (left(r->>'rid',60), left(r->>'uid',40), left(r->>'sid',40), left(r->>'src',100), left(r->>'device',20),
              left(r->>'event',30), left(r->>'role',30), cc_so_(r->>'seconds'))
      on conflict (rid) do nothing;
    end if;
  end loop;
  return 'ok';
end $$;

revoke all on function public.cc_ghi(jsonb) from public;
grant execute on function public.cc_ghi(jsonb) to anon, authenticated;


-- =====================================================================
-- BÁO CÁO (trang bao-cao/ trên link game gọi hàm cc_bao_cao, cần mật khẩu)
-- =====================================================================
create table if not exists public.cc_bao_cao_khoa (
  id int primary key default 1 check (id = 1),
  muoi text not null,           -- chuỗi ngẫu nhiên trộn vào mật khẩu
  bam text not null             -- mật khẩu đã băm, không lưu mật khẩu thật
);
create table if not exists public.cc_bao_cao_thu (          -- ghi lại các lần nhập sai mật khẩu để chặn đoán mò
  id bigint generated always as identity primary key,
  luc timestamptz not null default now()
);
alter table public.cc_bao_cao_khoa enable row level security;
alter table public.cc_bao_cao_thu  enable row level security;

-- Đặt hoặc đổi mật khẩu xem báo cáo. Chỉ chạy được từ SQL Editor của bạn, game và người ngoài không gọi được.
create or replace function public.cc_dat_mat_khau_bao_cao(mk text) returns text
language plpgsql security definer set search_path = public as $$
declare m text := md5(random()::text || clock_timestamp()::text);
begin
  if mk is null or length(mk) < 8 then raise exception 'Mật khẩu cần ít nhất 8 ký tự'; end if;
  insert into cc_bao_cao_khoa (id, muoi, bam) values (1, m, encode(sha256(convert_to(m || mk, 'UTF8')), 'hex'))
  on conflict (id) do update set muoi = excluded.muoi, bam = excluded.bam;
  delete from cc_bao_cao_thu;
  return 'ok';
end $$;

-- Mọi dấu vết của một người: mở trang, quay reel, trả lời khảo sát.
create or replace function public.cc_da_thay_() returns table(uid text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select uid, created_at from cc_su_kien   where event = 'vao_game' and coalesce(uid,'') <> ''
  union all select uid, created_at from cc_luot_quay where coalesce(uid,'') <> ''
  union all select uid, created_at from cc_khao_sat  where coalesce(uid,'') <> ''
$$;
revoke all on function public.cc_da_thay_() from public, anon, authenticated;

-- tu: chỉ tính từ ngày này trở đi (giờ Việt Nam), để trống là tính từ đầu.
create or replace function public.cc_bao_cao(mat_khau text, tu date default null) returns json
language plpgsql security definer set search_path = public as $$
declare
  k record; thu int; kq json;
  tz text := 'Asia/Ho_Chi_Minh';
  hom date := (now() at time zone 'Asia/Ho_Chi_Minh')::date;
  t0 timestamptz; d0 date;
  j_tong json; j_ngay json; j_gio json; j_nguon json; j_thietbi json; j_matran json;
  j_diem json; j_tuoi json; j_gioi json; j_quay json;
  j_vi json; j_mood json; j_watch json; j_era json; j_phim json; j_vi_tuoi json;
begin
  select * into k from cc_bao_cao_khoa where id = 1;
  if not found then return json_build_object('loi', 'chua_dat_mat_khau'); end if;
  delete from cc_bao_cao_thu where luc < now() - interval '1 day';
  select count(*) into thu from cc_bao_cao_thu where luc > now() - interval '15 minutes';
  if thu >= 30 then return json_build_object('loi', 'khoa'); end if;
  if mat_khau is null or encode(sha256(convert_to(k.muoi || mat_khau, 'UTF8')), 'hex') <> k.bam then
    insert into cc_bao_cao_thu default values;
    return json_build_object('loi', 'sai_mat_khau');
  end if;

  t0 := (coalesce(tu, date '2000-01-01')::timestamp at time zone tz);
  d0 := greatest(coalesce(tu, hom - 29), hom - 29);          -- biểu đồ theo ngày: tối đa 30 ngày gần nhất

  -- 1. Tổng quan
  select json_build_object(
    'luot_vao',   (select count(*) from cc_su_kien where event = 'vao_game' and created_at >= t0),
    'nguoi_vao',  (select count(distinct uid) from public.cc_da_thay_() where created_at >= t0),
    'nguoi_moi',  (select count(*) from (select uid, min(created_at) as f from public.cc_da_thay_() group by uid) x where f >= t0),
    'nguoi_quay', (select count(distinct uid) from cc_luot_quay where created_at >= t0 and coalesce(uid,'') <> ''),
    'luot_quay',  (select count(*) from cc_luot_quay where created_at >= t0),
    'luu_ve',     (select count(*) from cc_su_kien where event = 'luu_ve' and created_at >= t0),
    'tra_loi_khao_sat', (select count(*) from cc_khao_sat where created_at >= t0),
    'tb_phien_giay', (select round(avg(s)) from (select least(max(seconds), 3600) s from cc_su_kien
                       where event = 'phien' and sid is not null and seconds > 0 and created_at >= t0 group by sid) x),
    'trung_vi_phien_giay', (select round(percentile_cont(0.5) within group (order by s)::numeric) from (select least(max(seconds), 3600) s from cc_su_kien
                       where event = 'phien' and sid is not null and seconds > 0 and created_at >= t0 group by sid) x),
    'so_phien_do_duoc', (select count(distinct sid) from cc_su_kien where event = 'phien' and sid is not null and seconds > 0 and created_at >= t0),
    'tb_quay_moi_nguoi', (select round(avg(n)::numeric, 1) from (select count(*) n from cc_luot_quay
                       where created_at >= t0 and coalesce(uid,'') <> '' group by uid) x),
    'nguoi_quay_tu_3_lan', (select count(*) from (select uid from cc_luot_quay where created_at >= t0 and coalesce(uid,'') <> '' group by uid having count(*) >= 3) x)
  ) into j_tong;

  -- 2. Theo ngày (30 ngày gần nhất) và theo giờ (24 giờ gần nhất), giờ Việt Nam
  with s as materialized (select (created_at at time zone tz)::date as d, count(distinct uid) as n from public.cc_da_thay_() group by 1)
  select json_agg(json_build_object('ngay', to_char(g.d, 'YYYY-MM-DD'),
      'nguoi_vao', coalesce((select n from s where s.d = g.d), 0),
      'nguoi_quay', (select count(distinct uid) from cc_luot_quay where (created_at at time zone tz)::date = g.d and coalesce(uid,'') <> ''),
      'luot_quay', (select count(*) from cc_luot_quay where (created_at at time zone tz)::date = g.d)) order by g.d)
    into j_ngay from generate_series(d0, hom, interval '1 day') as g(d);
  with sh as materialized (select date_trunc('hour', created_at at time zone tz) as hr, count(distinct uid) as n from public.cc_da_thay_() group by 1)
  select json_agg(json_build_object('gio', to_char(h.t, 'DD/MM HH24"h"'),
      'nguoi_vao', coalesce((select n from sh where sh.hr = h.t), 0)) order by h.t)
    into j_gio from generate_series(date_trunc('hour', now() at time zone tz) - interval '23 hours', date_trunc('hour', now() at time zone tz), interval '1 hour') as h(t);

  -- 3. Nguồn vào và thiết bị
  select json_agg(x) into j_nguon from (select lower(coalesce(nullif(src,''),'direct')) as nguon, count(distinct uid) as nguoi, count(*) as luot
    from cc_su_kien where event = 'vao_game' and created_at >= t0 group by 1 order by 2 desc, 3 desc limit 12) x;
  select json_agg(x) into j_thietbi from (select coalesce(nullif(device,''),'khac') as thiet_bi, count(distinct uid) as nguoi
    from cc_su_kien where event = 'vao_game' and created_at >= t0 group by 1 order by 2 desc) x;

  -- 4. Khảo sát: ma trận tuổi x giới tính, điểm Bắp Bơ / Bắp Cay
  select json_agg(x) into j_matran from (select coalesce(age,'?') as tuoi, coalesce(gender,'?') as gioi, count(*) as n
    from cc_khao_sat where created_at >= t0 group by 1, 2) x;
  select json_build_object(
    'bo', json_build_object(
        'n', count(*) filter (where rate_bo ~ '^[1-5]$'), 'chua_thu', count(*) filter (where rate_bo = 'chưa thử'),
        'tb', round(avg(rate_bo::numeric) filter (where rate_bo ~ '^[1-5]$'), 2),
        'phan_bo', json_build_array(count(*) filter (where rate_bo = '1'), count(*) filter (where rate_bo = '2'), count(*) filter (where rate_bo = '3'),
                                    count(*) filter (where rate_bo = '4'), count(*) filter (where rate_bo = '5'))),
    'cay', json_build_object(
        'n', count(*) filter (where rate_cay ~ '^[1-5]$'), 'chua_thu', count(*) filter (where rate_cay = 'chưa thử'),
        'tb', round(avg(rate_cay::numeric) filter (where rate_cay ~ '^[1-5]$'), 2),
        'phan_bo', json_build_array(count(*) filter (where rate_cay = '1'), count(*) filter (where rate_cay = '2'), count(*) filter (where rate_cay = '3'),
                                    count(*) filter (where rate_cay = '4'), count(*) filter (where rate_cay = '5')))
  ) into j_diem from cc_khao_sat where created_at >= t0;
  select json_agg(x) into j_tuoi from (select coalesce(age,'?') as nhom, count(*) as n,
      round(avg(rate_bo::numeric) filter (where rate_bo ~ '^[1-5]$'), 2) as tb_bo, round(avg(rate_cay::numeric) filter (where rate_cay ~ '^[1-5]$'), 2) as tb_cay
    from cc_khao_sat where created_at >= t0 group by 1) x;
  select json_agg(x) into j_gioi from (select coalesce(gender,'?') as nhom, count(*) as n,
      round(avg(rate_bo::numeric) filter (where rate_bo ~ '^[1-5]$'), 2) as tb_bo, round(avg(rate_cay::numeric) filter (where rate_cay ~ '^[1-5]$'), 2) as tb_cay
    from cc_khao_sat where created_at >= t0 group by 1) x;

  -- 5. Người chơi chọn gì khi quay reel (mỗi người tính lựa chọn ở lần quay đầu tiên của họ trong khoảng đang xem)
  with dau as (
    select distinct on (coalesce(nullif(uid,''), rid)) flavor, mood, watch, era
    from cc_luot_quay where created_at >= t0 order by coalesce(nullif(uid,''), rid), created_at
  )
  select json_build_object(
    'vi',    (select json_agg(x) from (select coalesce(flavor,'?') as k, count(*) as n from dau group by 1 order by 2 desc) x),
    'mood',  (select json_agg(x) from (select coalesce(mood,'?') as k, count(*) as n from dau group by 1 order by 2 desc) x),
    'watch', (select json_agg(x) from (select coalesce(nullif(watch,''),'khong_chon') as k, count(*) as n from dau group by 1 order by 2 desc) x),
    'era',   (select json_agg(x) from (select coalesce(era,'all') as k, count(*) as n from dau group by 1 order by 2 desc) x)
  ) into j_vi;
  select json_agg(x) into j_phim from (select title as k, count(*) as n from cc_luot_quay
    where created_at >= t0 and coalesce(title,'') <> '' group by 1 order by 2 desc, 1 limit 10) x;
  -- vị chọn trong game, theo nhóm tuổi (chỉ người đã trả lời khảo sát)
  select json_agg(x) into j_vi_tuoi from (select coalesce(age,'?') as tuoi,
      count(*) filter (where vi_chon = 'butter') as bo, count(*) filter (where vi_chon = 'spicy') as cay
    from cc_khao_sat where created_at >= t0 group by 1) x;

  -- 6. Quay lại: một "người" là một trình duyệt trên một thiết bị
  with hd as (
    select distinct uid, (created_at at time zone tz)::date as d from public.cc_da_thay_() where created_at >= t0
  ), dau as (select uid, min(d) as f, count(distinct d) as so_ngay from hd group by uid)
  select json_build_object(
    'tong_nguoi', (select count(*) from dau),
    'nhieu_ngay', (select count(*) from dau where so_ngay >= 2),
    'd1_mau',  (select count(*) from dau where f <= hom - 1),
    'd1',      (select count(*) from dau where f <= hom - 1 and exists (select 1 from hd where hd.uid = dau.uid and hd.d = dau.f + 1)),
    'd7_mau',  (select count(*) from dau where f <= hom - 7),
    'd7',      (select count(*) from dau where f <= hom - 7 and exists (select 1 from hd where hd.uid = dau.uid and hd.d between dau.f + 1 and dau.f + 7))
  ) into j_quay;

  select json_build_object('cap_nhat', now(), 'tu', tu, 'hom_nay', hom, 'tong', j_tong,
    'ngay', coalesce(j_ngay, '[]'::json), 'gio', coalesce(j_gio, '[]'::json),
    'nguon', coalesce(j_nguon, '[]'::json), 'thiet_bi', coalesce(j_thietbi, '[]'::json),
    'ma_tran', coalesce(j_matran, '[]'::json), 'diem', j_diem,
    'diem_theo_tuoi', coalesce(j_tuoi, '[]'::json), 'diem_theo_gioi', coalesce(j_gioi, '[]'::json),
    'lua_chon', j_vi, 'phim', coalesce(j_phim, '[]'::json), 'vi_theo_tuoi', coalesce(j_vi_tuoi, '[]'::json),
    'quay_lai', j_quay) into kq;
  return kq;
end $$;

-- Hàm quản trị chỉ chạy từ SQL Editor; trang báo cáo chỉ gọi được cc_bao_cao() và phải đúng mật khẩu
revoke all on function public.cc_dat_mat_khau_bao_cao(text) from public, anon, authenticated;
revoke all on function public.cc_bao_cao(text, date) from public;
grant execute on function public.cc_bao_cao(text, date) to anon, authenticated;


-- =====================================================================
-- ĐẶT MẬT KHẨU XEM BÁO CÁO CORN CHIP (làm một lần, rồi chạy lại khi muốn đổi)
-- Mật khẩu này riêng cho Corn Chip, không đổi mật khẩu báo cáo XO Game.
-- Xóa dấu -- ở đầu dòng dưới, thay chữ trong ngoặc kép bằng mật khẩu bạn muốn (ít nhất 8 ký tự), rồi bấm Run riêng dòng đó.
-- =====================================================================
-- select public.cc_dat_mat_khau_bao_cao('THAY-BANG-MAT-KHAU-CUA-BAN');
