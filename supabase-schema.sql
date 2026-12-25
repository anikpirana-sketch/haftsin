-- ============================================================================
--  سفره‌ی هفت‌سین — اسکیمای دیتابیس Supabase (PostgreSQL)
--  نسخه‌ی ۱٫۰ · نوروز ۱۴۰۶
--
--  این فایل را یک بار در SQL Editor پروژه‌ی Supabase اجرا کن (کل فایل، یک‌جا).
--  اجرای دوباره‌اش هم بی‌خطر است (همه‌چیز IF NOT EXISTS / CREATE OR REPLACE دارد).
--
--  قاعده‌ی حریم خصوصی که این اسکیما تضمین می‌کند:
--   ۱) هر کسی می‌تواند روی سفره‌ی هر کسی آرزو بگذارد (INSERT).
--   ۲) هیچ کسی — نه مهمان، نه کاربر لاگین‌شده، نه کنسول مرورگر — نمی‌تواند
--      متن پیام‌ها را بخواند؛ مگر صاحب همان سفره.
--   ۳) حتی صاحب سفره هم تا لحظه‌ی تحویل سال ۱۴۰۶
--      (۲۰۲۷-۰۳-۲۰ ۲۰:۲۴:۴۱ UTC) متن پیام‌ها را نمی‌گیرد.
--   ۴) مهمان‌ها فقط «تعداد + آیتم + رنگ + اسم فرستنده» را می‌بینند، از راه
--      viewهای عمومی که ستون message در آن‌ها وجود ندارد.
--
--  این‌ها در سطح خود دیتابیس (RLS) اعمال می‌شوند، نه در کد صفحه.
-- ============================================================================

-- ---------------------------------------------------------------------------
-- ۰) پیش‌نیازها
-- ---------------------------------------------------------------------------
create extension if not exists pgcrypto;      -- gen_random_uuid()

grant usage on schema public to anon, authenticated;

-- ---------------------------------------------------------------------------
-- ۱) لحظه‌ی تحویل سال — تنها جایی که تاریخ قفل تعریف می‌شود
--    اگر تاریخ عوض شد، فقط همین تابع را تغییر بده.
-- ---------------------------------------------------------------------------
create or replace function public.haftsin_tahvil()
returns timestamptz
language sql
immutable
as $$
  -- شنبه ۲۹ اسفند ۱۴۰۵، ساعت ۲۳:۵۴:۴۱ به وقت تهران = ۲۰:۲۴:۴۱ UTC
  select timestamptz '2027-03-20 20:24:41+00'
$$;

comment on function public.haftsin_tahvil() is
  'لحظه‌ی تحویل سال ۱۴۰۶ (UTC). تا این لحظه هیچ‌کس متن پیام‌ها را نمی‌خواند.';

-- ---------------------------------------------------------------------------
-- ۲) جدول سفره‌ها
-- ---------------------------------------------------------------------------
create table if not exists public.haftsin_tables (
  id            uuid primary key default gen_random_uuid(),
  owner_user_id uuid not null references auth.users (id) on delete cascade,
  slug          text not null,
  display_name  text not null,
  created_at    timestamptz not null default now(),

  constraint haftsin_tables_slug_format
    check (slug ~ '^[a-z0-9][a-z0-9-]{1,22}[a-z0-9]$'),
  constraint haftsin_tables_display_name_len
    check (char_length(display_name) between 1 and 40)
);

-- آیدی لینک یکتاست (بدون حساسیت به بزرگی/کوچکی حروف)
create unique index if not exists haftsin_tables_slug_key
  on public.haftsin_tables (lower(slug));

comment on table public.haftsin_tables is
  'هر ردیف یک سفره‌ی هفت‌سین است. owner_user_id هرگز به مهمان‌ها نشان داده نمی‌شود.';
comment on column public.haftsin_tables.owner_user_id is
  'صاحب سفره (auth.users). از راه view عمومی در دسترس نیست.';
comment on column public.haftsin_tables.slug is
  'آیدی لینک، مثل haftsin.ir/s/sara';

-- ---------------------------------------------------------------------------
-- ۳) جدول آرزوها (پیام‌ها)
-- ---------------------------------------------------------------------------
create table if not exists public.haftsin_wishes (
  id          uuid primary key default gen_random_uuid(),
  table_id    uuid not null references public.haftsin_tables (id) on delete cascade,
  sender_name text,                       -- خالی = ناشناس
  item_type   text not null,              -- آیتمی که مهمان انتخاب کرده
  color       text not null,              -- رنگ ایرانی آیتم
  message     text not null,              -- متن آرزو (محرمانه)
  created_at  timestamptz not null default now(),

  -- همان ۹ آیتمی که در صفحه وجود دارد
  constraint haftsin_wishes_item_type
    check (item_type in ('sabzeh','mirror','fish','sonbol','apple','coin','candle','egg','envelope')),
  -- همان ۶ رنگ ایرانی
  constraint haftsin_wishes_color
    check (color in ('lilac','anar','firouze','zaferan','sabz','nili')),
  -- سقف طول پیام و اسم، هم‌اندازه‌ی فرم صفحه
  constraint haftsin_wishes_message_len
    check (char_length(message) between 1 and 400),
  constraint haftsin_wishes_sender_len
    check (sender_name is null or char_length(sender_name) between 1 and 28)
);

create index if not exists haftsin_wishes_table_created_idx
  on public.haftsin_wishes (table_id, created_at);

comment on table public.haftsin_wishes is
  'آرزوهای مهمان‌ها. متن پیام محرمانه است: RLS هیچ راهی برای خواندنش قبل از تحویل سال نمی‌دهد.';
comment on column public.haftsin_wishes.message is
  'محتوای محرمانه — فقط صاحب سفره، بعد از لحظه‌ی تحویل سال.';
comment on column public.haftsin_wishes.sender_name is
  'اختیاری. اگر مهمان ناشناس بفرستد، NULL می‌ماند.';

-- ---------------------------------------------------------------------------
-- ۴) فعال کردن RLS
--    (بدون FORCE؛ چون viewهای عمومی باید بتوانند به‌عنوان مالکشان بخوانند)
-- ---------------------------------------------------------------------------
alter table public.haftsin_tables enable row level security;
alter table public.haftsin_wishes enable row level security;

-- ---------------------------------------------------------------------------
-- ۵) دسترسی‌های پایه (Privilege) — RLS روی این‌ها سوار می‌شود
--    نکته‌ی مهم: anon هیچ دسترسی SELECT‌ای روی هیچ‌کدام از دو جدول ندارد.
--    خواندن مهمان‌ها فقط از راه viewهای عمومی انجام می‌شود.
-- ---------------------------------------------------------------------------
revoke all on public.haftsin_tables from anon;
revoke all on public.haftsin_tables from authenticated;
grant select, insert, update, delete on public.haftsin_tables to authenticated;

revoke all on public.haftsin_wishes from anon;
revoke all on public.haftsin_wishes from authenticated;
grant insert on public.haftsin_wishes to anon, authenticated;   -- هر کسی می‌تواند آرزو بگذارد
grant select on public.haftsin_wishes to authenticated;         -- ولی RLS فقط به صاحب سفره می‌دهد

-- ---------------------------------------------------------------------------
-- ۶) سیاست‌های RLS برای جدول سفره‌ها
-- ---------------------------------------------------------------------------
drop policy if exists "tables: owner reads own"   on public.haftsin_tables;
drop policy if exists "tables: owner inserts own" on public.haftsin_tables;
drop policy if exists "tables: owner updates own" on public.haftsin_tables;
drop policy if exists "tables: owner deletes own" on public.haftsin_tables;

-- فقط صاحب سفره ردیف خودش را می‌بیند. مهمان‌ها از جدول اصلی هیچ ردیفی نمی‌بینند
-- (پس owner_user_id هم بیرون نمی‌رود).
create policy "tables: owner reads own"
  on public.haftsin_tables
  for select
  to authenticated
  using (auth.uid() = owner_user_id);

-- هر کاربر فقط می‌تواند سفره‌ای بسازد که مال خودش باشد.
create policy "tables: owner inserts own"
  on public.haftsin_tables
  for insert
  to authenticated
  with check (auth.uid() = owner_user_id);

create policy "tables: owner updates own"
  on public.haftsin_tables
  for update
  to authenticated
  using (auth.uid() = owner_user_id)
  with check (auth.uid() = owner_user_id);

create policy "tables: owner deletes own"
  on public.haftsin_tables
  for delete
  to authenticated
  using (auth.uid() = owner_user_id);

-- ---------------------------------------------------------------------------
-- ۷) تابع کمکی: آیا این سفره مال من است؟
--    با SECURITY DEFINER نوشته شده تا بدون بازکردن دسترسی جدول سفره‌ها
--    و بدون حلقه‌ی RLS، فقط یک «بله/خیر» برگرداند.
-- ---------------------------------------------------------------------------
create or replace function public.is_my_haftsin(tid uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.haftsin_tables t
    where t.id = tid
      and t.owner_user_id = auth.uid()
  )
$$;

revoke all on function public.is_my_haftsin(uuid) from public;
grant execute on function public.is_my_haftsin(uuid) to authenticated;

comment on function public.is_my_haftsin(uuid) is
  'آیا سفره‌ی داده‌شده مال کاربر لاگین‌شده است؟ (بدون افشای owner_user_id)';

-- ---------------------------------------------------------------------------
-- ۸) سیاست‌های RLS برای جدول آرزوها
-- ---------------------------------------------------------------------------
drop policy if exists "wishes: anyone can insert"    on public.haftsin_wishes;
drop policy if exists "wishes: owner reads after tahvil" on public.haftsin_wishes;

-- ★ درِ ورودی: هر کسی (حتی بدون حساب) می‌تواند آرزو بگذارد.
--   محدودیت طول و مقادیر مجاز با CHECK constraint های جدول اعمال شده است.
--   هیچ UPDATE/DELETE/DROP هم وجود ندارد؛ آرزوی گذاشته‌شده قابل ویرایش نیست.
create policy "wishes: anyone can insert"
  on public.haftsin_wishes
  for insert
  to anon, authenticated
  with check (true);

-- ★ درِ خروجی: فقط صاحب سفره — و فقط بعد از لحظه‌ی تحویل سال.
--   هیچ policy دیگری برای SELECT وجود ندارد، پس هیچ نقش دیگری (anon یا
--   کاربر لاگین‌شده‌ی دیگر) حتی یک ردیف هم نمی‌بیند؛ نه با ستون message،
--   نه بدون آن. این همان چیزی است که «خوندن پیاما صرفاً مال صاحب لینک باشه»
--   را در سطح دیتابیس تضمین می‌کند.
create policy "wishes: owner reads after tahvil"
  on public.haftsin_wishes
  for select
  to authenticated
  using (
    now() >= public.haftsin_tahvil()
    and public.is_my_haftsin(table_id)
  );

-- ---------------------------------------------------------------------------
-- ۹) viewهای عمومی — تنها راه خواندن برای مهمان‌ها
--
--    هر دو view با امتیاز مالکشان (postgres) اجرا می‌شوند تا RLS جدول‌های
--    پایه را دور بزنند؛ ولی چون خودشان فقط ستون‌های عمومی را انتخاب می‌کنند،
--    چیزی که بیرون می‌رود دقیقاً همان چیزی است که اجازه داریم.
--    ⚠ عمداً security definer هستند: اگر security_invoker باشند، RLS جدول
--      پایه اجازه‌ی هیچ خواندنی به anon نمی‌دهد.
-- ---------------------------------------------------------------------------

-- ۹٫۱) سفره‌های عمومی: بدون owner_user_id
create or replace view public.public_haftsin_tables
with (security_invoker = false) as
select
  id,
  slug,
  display_name,
  created_at
from public.haftsin_tables;

revoke all on public.public_haftsin_tables from anon, authenticated;
grant select on public.public_haftsin_tables to anon, authenticated;

comment on view public.public_haftsin_tables is
  'اطلاعات عمومی سفره برای مهمان‌ها. owner_user_id در این view وجود ندارد.';

-- ۹٫۲) آیتم‌های روی سفره: بدون ستون message
create or replace view public.public_wish_items
with (security_invoker = false) as
select
  id,
  table_id,
  sender_name,   -- اگر نمی‌خواهی اسم فرستنده هم عمومی باشد، این خط را حذف کن
  item_type,
  color,
  created_at
from public.haftsin_wishes;

revoke all on public.public_wish_items from anon, authenticated;
grant select on public.public_wish_items to anon, authenticated;

comment on view public.public_wish_items is
  'آیتم‌های روی سفره برای مهمان‌ها: شناسه، آیتم، رنگ، اسم اختیاری — بدون متن پیام.';

-- ---------------------------------------------------------------------------
-- ۱۰) به‌روزرسانی کش PostgREST تا viewهای تازه فوراً در دسترس باشند
-- ---------------------------------------------------------------------------
notify pgrst, 'reload schema';

-- ============================================================================
--  بررسی سریع بعد از اجرا (اختیاری — این بخش فقط برای تست است)
--  این چند خط را جدا اجرا کن و نتیجه را ببین:
--
--    -- باید false باشد: مهمان روی پیام‌ها SELECT ندارد
--    select has_table_privilege('anon', 'public.haftsin_wishes', 'select');
--
--    -- باید false باشد: مهمان روی جدول سفره‌ها هم SELECT ندارد
--    select has_table_privilege('anon', 'public.haftsin_tables', 'select');
--
--    -- باید هیچ ردیفی برنگردد (قبل از تحویل سال) حتی اگر صاحب سفره باشی:
--    select count(*) from public.haftsin_wishes;
--
--    -- ولی این باید ردیف‌ها را بدون متن پیام برگرداند:
--    select * from public.public_wish_items limit 5;
-- ============================================================================

-- ============================================================================
--  ساخت یک سفره‌ی نمونه برای حساب خودت (اختیاری)
--  بعد از ثبت‌نام در اپ، این بلوک را با ایمیل خودت اجرا کن:
--
--    insert into public.haftsin_tables (owner_user_id, slug, display_name)
--    select id, 'anita', 'آنیتا' from auth.users where email = 'you@example.com'
--    on conflict do nothing;
-- ============================================================================

-- ============================================================================
--  یادداشت‌های عملیاتی (برای بعد)
--
--  • اسم فرستنده عمومی است. اگر می‌خواهی کاملاً خصوصی باشد، ستون sender_name
--    را از view عمومی public_wish_items بردار؛ صفحه به‌جایش «ناشناس» نشان می‌دهد.
--  • Supabase خودش rate limit روی INSERT ندارد. برای جلوگیری از اسپم، بعداً
--    یک Edge Function بساز که آرزو را با محدودیت «هر IP هر ۱۰ دقیقه یک پیام»
--    ثبت کند و دسترسی مستقیم INSERT را ببند.
--  • پاک‌کردن یک سفره، همه‌ی آرزوهایش را هم پاک می‌کند (on delete cascade).
--  • آرزوها هیچ UPDATE/DELETEای ندارند؛ حتی خود صاحب سفره نمی‌تواند
--    متن پیام کسی را تغییر دهد.
-- ============================================================================
