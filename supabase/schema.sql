-- ============================================================
--  Anchor Master Board — Supabase 스키마
--  제주한라대학교 앵커사업 통합 성과관리
--  Supabase 대시보드 → SQL Editor 에 전체 붙여넣고 RUN
-- ============================================================

-- ── 0. 확장 ────────────────────────────────────────────────
create extension if not exists "uuid-ossp";

-- ── 1. 회원(프로필) ────────────────────────────────────────
--  auth.users 와 1:1. 가입 시 자동 생성되고, 총관리자가 승인/권한 부여.
create table if not exists public.profiles (
  id           uuid primary key references auth.users(id) on delete cascade,
  email        text,
  name         text,
  phone        text,
  role         text not null default 'viewer',   -- admin | manager | member | viewer
  division_id  text,                             -- d1..d5 (manager/member 소속 본부)
  approved     boolean not null default false,   -- 총관리자 승인 여부
  photo        text,                             -- 얼굴 사진(data URI 또는 URL)
  created_at   timestamptz default now(),
  updated_at   timestamptz default now()
);
comment on column public.profiles.role is 'admin=전체관리, manager=본부관리자, member=팀원(자기업무), viewer=열람전용';

-- 신규 가입 시 프로필 자동 생성
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, name)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'name', split_part(new.email,'@',1)))
  on conflict (id) do nothing;
  return new;
end; $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 권한 판별 헬퍼 (RLS 재귀 방지를 위해 security definer)
create or replace function public.my_role()
returns text language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;

create or replace function public.my_division()
returns text language sql stable security definer set search_path = public as $$
  select division_id from public.profiles where id = auth.uid();
$$;

create or replace function public.is_approved()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce(approved,false) from public.profiles where id = auth.uid();
$$;

-- ── 2. 본부별 데이터 ───────────────────────────────────────
--  프로그램/성과지표/예산 등 본부 단위 데이터. RLS로 본부별 쓰기 제한.
create table if not exists public.division_state (
  division_id text primary key,                 -- d1..d5
  data        jsonb not null default '{}'::jsonb,
  updated_by  uuid references auth.users(id),
  updated_at  timestamptz default now()
);

-- ── 3. 전역 설정 ───────────────────────────────────────────
--  비전, 배너 사진, 연차 일정(D-Day) 등. 총관리자만 수정.
create table if not exists public.app_meta (
  id         int primary key default 1,
  data       jsonb not null default '{}'::jsonb,
  updated_at timestamptz default now(),
  constraint app_meta_singleton check (id = 1)
);
insert into public.app_meta (id, data) values (1, '{}'::jsonb) on conflict (id) do nothing;

-- ── 4. 업무 스케줄 (누가 · 언제까지 · 무엇을) ──────────────
create table if not exists public.tasks (
  id           uuid primary key default uuid_generate_v4(),
  division_id  text not null,
  program      text,                             -- 연결된 프로그램명(선택)
  title        text not null,
  detail       text,
  assignee_id  uuid references public.profiles(id) on delete set null,
  assignee_name text,                            -- 계정 미보유자 대비 이름 표기
  start_date   date,
  due_date     date,
  status       text not null default 'todo',     -- todo | doing | done | hold
  priority     text not null default 'normal',   -- high | normal | low
  progress     int  not null default 0,
  done_at      timestamptz,
  created_by   uuid references auth.users(id),
  created_at   timestamptz default now(),
  updated_at   timestamptz default now()
);
create index if not exists tasks_div_idx      on public.tasks(division_id);
create index if not exists tasks_assignee_idx on public.tasks(assignee_id);
create index if not exists tasks_due_idx      on public.tasks(due_date);

-- ── 5. 예산 세목 (엑셀식 통합 관리) ────────────────────────
--  본부 → 프로그램 → 항목(인건비/운영비/기자재…) 단위 계획·집행
create table if not exists public.budget_lines (
  id          uuid primary key default uuid_generate_v4(),
  division_id text not null,
  program     text,                              -- 프로그램명(선택)
  category    text not null,                     -- 인건비 | 교육연구프로그램개발운영비 | 실험실습기자재 | ...
  item        text,                              -- 세부 항목
  planned     numeric(14,2) not null default 0,  -- 배정(계획)
  executed    numeric(14,2) not null default 0,  -- 집행
  exec_date   date,
  note        text,
  created_by  uuid references auth.users(id),
  created_at  timestamptz default now(),
  updated_at  timestamptz default now()
);
create index if not exists budget_div_idx on public.budget_lines(division_id);

-- 본부별 예산 집계 뷰 (엑셀 합계처럼 자동 롤업)
create or replace view public.budget_rollup as
select division_id,
       sum(planned)  as planned_total,
       sum(executed) as executed_total,
       sum(planned) - sum(executed) as remaining_total,
       case when sum(planned) > 0
            then round(sum(executed)/sum(planned)*100, 1) else 0 end as exec_rate
from public.budget_lines
group by division_id;

-- ── 6. 변경 이력 ───────────────────────────────────────────
create table if not exists public.audit_log (
  id         bigserial primary key,
  actor_id   uuid references auth.users(id),
  actor_name text,
  action     text,                               -- update_division | update_task | ...
  target     text,
  detail     jsonb,
  created_at timestamptz default now()
);
create index if not exists audit_created_idx on public.audit_log(created_at desc);

-- ============================================================
--  RLS (Row Level Security) — 회원별 · 본부별 접근 권한
-- ============================================================
alter table public.profiles       enable row level security;
alter table public.division_state enable row level security;
alter table public.app_meta       enable row level security;
alter table public.tasks          enable row level security;
alter table public.budget_lines   enable row level security;
alter table public.audit_log      enable row level security;

-- 1) profiles ------------------------------------------------
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles
  for select to authenticated
  using ( true );                                   -- 구성원 명단은 로그인 사용자 모두 조회

drop policy if exists profiles_update_self on public.profiles;
create policy profiles_update_self on public.profiles
  for update to authenticated
  using ( id = auth.uid() )
  with check ( id = auth.uid() );                   -- 본인 정보(이름/사진)만 수정

drop policy if exists profiles_admin_all on public.profiles;
create policy profiles_admin_all on public.profiles
  for all to authenticated
  using ( public.my_role() = 'admin' )
  with check ( public.my_role() = 'admin' );        -- 총관리자: 승인·권한·소속 변경

-- 2) division_state ------------------------------------------
drop policy if exists division_read on public.division_state;
create policy division_read on public.division_state
  for select to authenticated
  using ( public.is_approved() );                   -- 승인된 회원은 전 본부 열람

drop policy if exists division_write on public.division_state;
create policy division_write on public.division_state
  for all to authenticated
  using (
    public.is_approved() and (
      public.my_role() = 'admin' or
      (public.my_role() in ('manager','member') and division_id = public.my_division())
    )
  )
  with check (
    public.is_approved() and (
      public.my_role() = 'admin' or
      (public.my_role() in ('manager','member') and division_id = public.my_division())
    )
  );                                                -- 자기 본부만 수정 (admin은 전체)

-- 3) app_meta ------------------------------------------------
drop policy if exists meta_read on public.app_meta;
create policy meta_read on public.app_meta
  for select to authenticated using ( true );

drop policy if exists meta_write on public.app_meta;
create policy meta_write on public.app_meta
  for all to authenticated
  using ( public.my_role() = 'admin' )
  with check ( public.my_role() = 'admin' );

-- 4) tasks ---------------------------------------------------
drop policy if exists tasks_read on public.tasks;
create policy tasks_read on public.tasks
  for select to authenticated using ( public.is_approved() );

drop policy if exists tasks_write on public.tasks;
create policy tasks_write on public.tasks
  for all to authenticated
  using (
    public.is_approved() and (
      public.my_role() = 'admin'
      or (public.my_role() = 'manager' and division_id = public.my_division())
      or assignee_id = auth.uid()                   -- 팀원은 자기 업무 상태 갱신 가능
    )
  )
  with check (
    public.is_approved() and (
      public.my_role() = 'admin'
      or (public.my_role() = 'manager' and division_id = public.my_division())
      or assignee_id = auth.uid()
    )
  );

-- 5) budget_lines --------------------------------------------
drop policy if exists budget_read on public.budget_lines;
create policy budget_read on public.budget_lines
  for select to authenticated using ( public.is_approved() );

drop policy if exists budget_write on public.budget_lines;
create policy budget_write on public.budget_lines
  for all to authenticated
  using (
    public.is_approved() and (
      public.my_role() = 'admin' or
      (public.my_role() = 'manager' and division_id = public.my_division())
    )
  )
  with check (
    public.is_approved() and (
      public.my_role() = 'admin' or
      (public.my_role() = 'manager' and division_id = public.my_division())
    )
  );                                                -- 예산은 본부관리자 이상만

-- 6) audit_log -----------------------------------------------
drop policy if exists audit_read on public.audit_log;
create policy audit_read on public.audit_log
  for select to authenticated
  using ( public.my_role() = 'admin' );             -- 이력 열람은 총관리자

drop policy if exists audit_insert on public.audit_log;
create policy audit_insert on public.audit_log
  for insert to authenticated
  with check ( actor_id = auth.uid() );

-- ============================================================
--  실시간 동기화 (여러 본부 동시 접속 반영)
-- ============================================================
alter publication supabase_realtime add table public.division_state;
alter publication supabase_realtime add table public.tasks;
alter publication supabase_realtime add table public.budget_lines;
alter publication supabase_realtime add table public.profiles;

-- ============================================================
--  최초 총관리자 지정 (본인 이메일로 가입 후 아래 실행)
-- ============================================================
-- update public.profiles
--    set role = 'admin', approved = true, division_id = null
--  where email = 'inbumsfamily@gmail.com';
