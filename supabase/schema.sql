-- ============================================================
-- Skema Tahap 2. Jalankan sekali di Supabase > SQL Editor.
-- Prinsip: tabel TERTUTUP untuk publik. Tamu dan pelanggan
-- hanya lewat fungsi (RPC) di bawah; admin lewat login.
-- ============================================================
create table public.profiles(
  id uuid primary key references auth.users on delete cascade,
  role text not null default 'customer' check(role in('admin','customer')));

create table public.customers(            -- data pelanggan: HANYA admin
  id uuid primary key default gen_random_uuid(),
  name text not null, phone text, email text, notes text,
  created_at timestamptz default now());

create table public.invitations(
  id uuid primary key default gen_random_uuid(),
  customer_id uuid references public.customers on delete set null,
  slug text unique not null check(slug ~ '^[a-z0-9-]{3,60}$'),
  theme text not null default 'elegant' check(theme in('elegant','jawa','modern','glass')),
  status text not null default 'draft' check(status in('draft','published','expired')),
  config jsonb not null default '{}',
  manage_token text not null default replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-',''),
  created_at timestamptz default now());

create table public.rsvps(
  id bigint generated always as identity primary key,
  invitation_id uuid not null references public.invitations on delete cascade,
  name text not null check(char_length(name) between 1 and 60),
  status text not null check(status in('hadir','tidak')),
  guests int not null default 1 check(guests between 1 and 10),
  created_at timestamptz default now());

create table public.wishes(
  id bigint generated always as identity primary key,
  invitation_id uuid not null references public.invitations on delete cascade,
  name text not null check(char_length(name) between 1 and 60),
  message text not null check(char_length(message) between 1 and 300),
  created_at timestamptz default now());

create index on public.rsvps(invitation_id);
create index on public.wishes(invitation_id);

-- ---------- Keamanan: RLS aktif, tanpa akses anonim ke tabel ----------
alter table public.profiles    enable row level security;
alter table public.customers   enable row level security;
alter table public.invitations enable row level security;
alter table public.rsvps       enable row level security;
alter table public.wishes      enable row level security;

create function public.is_admin() returns boolean
language sql security definer stable set search_path=public as
$$ select exists(select 1 from profiles where id=auth.uid() and role='admin') $$;

create policy "admin semua" on public.profiles    for all using(is_admin()) with check(is_admin());
create policy "profil sendiri" on public.profiles for select using(id=auth.uid());
create policy "admin semua" on public.customers   for all using(is_admin()) with check(is_admin());
create policy "admin semua" on public.invitations for all using(is_admin()) with check(is_admin());
create policy "admin semua" on public.rsvps       for all using(is_admin()) with check(is_admin());
create policy "admin semua" on public.wishes      for all using(is_admin()) with check(is_admin());

-- ---------- Fungsi publik (tamu) ----------
create function public.get_invitation(p_slug text) returns jsonb
language sql security definer stable set search_path=public as
$$ select jsonb_build_object('theme',theme,'config',config)
   from invitations where slug=p_slug and status='published' $$;

create function public.submit_rsvp(p_slug text,p_name text,p_status text,p_count int) returns void
language plpgsql security definer set search_path=public as $$
declare v uuid;
begin
  select id into v from invitations where slug=p_slug and status='published';
  if v is null then raise exception 'undangan tidak ditemukan'; end if;
  if (select count(*) from rsvps where invitation_id=v and lower(name)=lower(trim(p_name)))>=3
    then raise exception 'terlalu banyak kiriman'; end if;
  insert into rsvps(invitation_id,name,status,guests)
  values(v,trim(p_name),p_status,greatest(1,least(coalesce(p_count,1),10)));
end $$;

create function public.submit_wish(p_slug text,p_name text,p_msg text) returns void
language plpgsql security definer set search_path=public as $$
declare v uuid;
begin
  select id into v from invitations where slug=p_slug and status='published';
  if v is null then raise exception 'undangan tidak ditemukan'; end if;
  if (select count(*) from wishes where invitation_id=v and lower(name)=lower(trim(p_name)))>=5
    then raise exception 'terlalu banyak kiriman'; end if;
  insert into wishes(invitation_id,name,message) values(v,trim(p_name),trim(p_msg));
end $$;

create function public.list_wishes(p_slug text) returns table(name text,message text,created_at timestamptz)
language sql security definer stable set search_path=public as
$$ select w.name,w.message,w.created_at from wishes w join invitations i on i.id=w.invitation_id
   where i.slug=p_slug and i.status='published' order by w.created_at desc limit 50 $$;

-- ---------- Fungsi pelanggan (link rahasia, hanya baca RSVP) ----------
create function public.get_rsvps(p_slug text,p_token text) returns jsonb
language sql security definer stable set search_path=public as
$$ select coalesce(jsonb_agg(jsonb_build_object('name',r.name,'status',r.status,'guests',r.guests,'at',r.created_at)
        order by r.created_at desc),'[]'::jsonb)
   from rsvps r join invitations i on i.id=r.invitation_id
   where i.slug=p_slug and i.manage_token=p_token $$;

-- ---------- Jadikan dirimu admin (ganti email, setelah daftar di Authentication > Users) ----------
-- insert into public.profiles(id,role) select id,'admin' from auth.users where email='emailmu@contoh.com';