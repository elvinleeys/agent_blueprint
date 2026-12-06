-- 로그인 사용자 id를 public 스키마의 함수로 읽는다.
-- 이유: 이 Neon 프로젝트에서 auth 스키마(주인 cloud_admin)는 앱 역할 authenticated에 사용 권한이 없고(has_schema_privilege = false),
--       편집기 역할(neondb_owner)은 그 권한을 줄 수 없다("No privileges were granted for auth", 2026-12-06 확인).
--       그래서 정책에서 auth.uid()를 직접 부르면 "permission denied for schema auth"로 모든 요청이 실패한다.
-- 방법: auth를 쓸 수 있는 neondb_owner 권한으로 auth.uid()만 대신 부르는 함수를 둔다(security definer).
--       입력이 없고 요청한 사람 자신의 id만 돌려주므로 남의 정보는 나오지 않는다. search_path는 비워 고정한다.
-- 20261206120000_neon_core_tables.sql의 정책·기본값을 이 함수로 바꾼다(정책 이름·대상 역할·명령은 그대로).
-- Neon 콘솔 SQL Editor에서 한 번에 실행하며 실패하면 전체가 취소된다(begin/commit).

begin;

create function public.current_user_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select auth.uid()
$$;

-- 함수는 기본으로 모두(PUBLIC)가 실행할 수 있으므로 회수하고 로그인 역할에만 준다
revoke execute on function public.current_user_id() from public;
grant execute on function public.current_user_id() to authenticated;

-- projects.user_id 기본값: 로그인 사용자
alter table public.projects alter column user_id set default public.current_user_id();

-- projects
alter policy "projects_select_own" on public.projects
  using (user_id = (select public.current_user_id()));
alter policy "projects_insert_own" on public.projects
  with check (user_id = (select public.current_user_id()));
alter policy "projects_update_own" on public.projects
  using (user_id = (select public.current_user_id()))
  with check (user_id = (select public.current_user_id()));
alter policy "projects_delete_own" on public.projects
  using (user_id = (select public.current_user_id()));

-- spec_inputs
alter policy "spec_inputs_select_own" on public.spec_inputs
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "spec_inputs_insert_own" on public.spec_inputs
  with check (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "spec_inputs_update_own" on public.spec_inputs
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())))
  with check (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "spec_inputs_delete_own" on public.spec_inputs
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));

-- blueprints
alter policy "blueprints_select_own" on public.blueprints
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "blueprints_insert_own" on public.blueprints
  with check (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "blueprints_update_own" on public.blueprints
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())))
  with check (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "blueprints_delete_own" on public.blueprints
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));

-- prompt_exports
alter policy "prompt_exports_select_own" on public.prompt_exports
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "prompt_exports_insert_own" on public.prompt_exports
  with check (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));
alter policy "prompt_exports_delete_own" on public.prompt_exports
  using (exists (select 1 from public.projects p where p.id = project_id and p.user_id = (select public.current_user_id())));

commit;

-- 확인: 정책·기본값에 auth.uid()가 남아 있지 않아야 한다(결과 0행)
select tablename, policyname from pg_policies
 where schemaname = 'public' and (coalesce(qual, '') like '%auth.uid%' or coalesce(with_check, '') like '%auth.uid%');
