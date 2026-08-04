-- ============================================================
--  공개 열람 허용 (로그인 없이 보기 / 수정은 로그인 필요)
--  Supabase → SQL Editor 에 붙여넣고 RUN
-- ============================================================

-- 본부 데이터: 누구나 조회 가능
drop policy if exists division_public_read on public.division_state;
create policy division_public_read on public.division_state
  for select to anon using ( true );

-- 전역 설정(비전·배너): 누구나 조회 가능
drop policy if exists meta_public_read on public.app_meta;
create policy meta_public_read on public.app_meta
  for select to anon using ( true );

-- 업무 스케줄: 누구나 조회 가능
drop policy if exists tasks_public_read on public.tasks;
create policy tasks_public_read on public.tasks
  for select to anon using ( true );

-- 예산 세목: 누구나 조회 가능
drop policy if exists budget_public_read on public.budget_lines;
create policy budget_public_read on public.budget_lines
  for select to anon using ( true );

-- ⚠️ profiles(회원 이메일)는 공개하지 않습니다.
--    로그인한 사용자만 조회 가능하도록 그대로 둡니다.

-- 확인용: 아래 실행 시 rls_enabled=true 이고 정책이 보이면 정상
-- select tablename, policyname, roles, cmd
--   from pg_policies where schemaname='public' order by tablename, policyname;
