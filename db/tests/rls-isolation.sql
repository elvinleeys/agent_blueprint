-- RLS·이력 규칙 확인 스크립트 (Neon. db/migrations 두 파일 적용 후 Neon 콘솔 SQL Editor에서 한 번에 실행)
-- 정책은 auth.uid() 대신 public.current_user_id()를 쓴다(20261206130000_current_user_id.sql의 이유 참고).
-- supabase/tests/rls-isolation.sql과 같은 검사이며, Neon에 맞춰 다음만 다르다.
--   - 편집기 역할(neondb_owner)은 neon_auth."user"에 행을 만들 수 없다(읽기·참조 권한만).
--     그래서 projects.user_id의 FK를 이 트랜잭션 안에서만 잠시 빼고 임의 uuid로 검사한다(끝의 rollback으로 되돌아감).
--   - "사용자 삭제 시 연쇄 삭제"는 실제 삭제 대신 FK 정의(대상 표·on delete cascade)를 확인한다.
--   - 비로그인 역할 이름은 anonymous다.
--   - 로그인 앱 역할이 neon_auth의 계정 표(GitHub 토큰이 들어 있음)를 읽을 수 없는지 확인한다.
-- 맨 끝의 rollback으로 만든 행이 모두 취소되므로 데이터가 남지 않는다.
-- 오류 없이 끝나면 통과다. 하나라도 어긋나면 "CHECK FAILED: ..." 오류로 멈춘다.
-- 오류 코드: BP001 = 과거 판 수정 거부, BP002 = 최신 판 삭제 거부, BP003 = 지시서 연결 판 삭제 거부 (마이그레이션의 blueprints 트리거)

begin;

-- 시험용 사용자를 만들 수 없으므로 이 트랜잭션 안에서만 FK를 뺀다
alter table public.projects drop constraint projects_user_id_fkey;

-- Neon의 auth.uid()(pg_session_jwt)는 서명된 JWT로 시작한 세션만 읽어 request.jwt.claims 설정으로는 사용자를 흉내 낼 수 없다
-- (2026-12-06 확인: 값 NULL). 이 스크립트는 정책·트리거·권한을 보는 것이므로, 이 트랜잭션 안에서만
-- current_user_id()를 시험용 설정값(rls_test.sub)을 읽게 바꾼다. 실제 JWT → auth.uid() 경로는 앱에서 로그인해 확인한다.
-- create or replace라 실행 권한(authenticated만)은 그대로 유지되고, 끝의 rollback으로 원래 함수가 돌아온다.
create or replace function public.current_user_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select nullif(current_setting('rls_test.sub', true), '')::uuid
$$;

do $$
declare
  a uuid := gen_random_uuid();
  b uuid := gen_random_uuid();
  pa uuid;
  pb uuid;
  ba uuid;
  n integer;
  rev integer;
begin
  -- ===== 앱 역할이 neon_auth 표(GitHub 토큰)를 읽을 수 없는지 =====
  if has_table_privilege('authenticated', 'neon_auth.account', 'select')
     or has_table_privilege('anonymous', 'neon_auth.account', 'select') then
    raise exception 'CHECK FAILED: 앱 역할이 neon_auth.account(GitHub 토큰)를 읽을 수 있음';
  end if;

  -- current_user_id()는 로그인 역할만 실행할 수 있다(비로그인 실행 불가)
  if has_function_privilege('anonymous', 'public.current_user_id()', 'execute') then
    raise exception 'CHECK FAILED: anonymous가 current_user_id()를 실행할 수 있음';
  end if;
  if not has_function_privilege('authenticated', 'public.current_user_id()', 'execute') then
    raise exception 'CHECK FAILED: authenticated가 current_user_id()를 실행할 수 없음';
  end if;

  -- ===== 사용자 A =====
  perform set_config('rls_test.sub', a::text, true);
  set local role authenticated;

  -- 시험용 사용자가 잡혔는지 먼저 확인한다(안 잡히면 아래 검사가 모두 무의미)
  if public.current_user_id() is distinct from a then
    raise exception 'CHECK FAILED: 시험용 사용자 A가 잡히지 않음(값: %)', public.current_user_id();
  end if;

  -- user_id를 보내지 않아도 로그인 사용자로 채워진다
  insert into public.projects (name, framework, styling, architecture)
    values ('A project', 'next', 'tailwind', 'feature-based') returning id into pa;
  if (select user_id from public.projects where id = pa) is distinct from a then
    raise exception 'CHECK FAILED: projects.user_id가 current_user_id()로 채워지지 않음';
  end if;

  -- revision은 DB가 부여한다(클라이언트가 99를 보내도 무시)
  insert into public.blueprints (project_id, revision, version, title, stack, source, generated_by, nodes)
    values (pa, 99, '1.2', 'bp1', '{}'::jsonb, '{}'::jsonb, 'ai', '[{"id":"x"}]'::jsonb) returning id, revision into ba, rev;
  if rev <> 1 then raise exception 'CHECK FAILED: 첫 revision이 1이 아님(%)', rev; end if;
  insert into public.blueprints (project_id, version, title, stack, source, generated_by, nodes)
    values (pa, '1.2', 'bp2', '{}'::jsonb, '{}'::jsonb, 'ai', '[{"id":"x"}]'::jsonb) returning revision into rev;
  if rev <> 2 then raise exception 'CHECK FAILED: 두 번째 revision이 2가 아님(%)', rev; end if;

  -- revision·project_id는 수정할 수 없다
  begin
    update public.blueprints set revision = 7 where id = ba;
    raise exception 'CHECK FAILED: revision 수정이 허용됨';
  exception when sqlstate 'BP001' then null;
  end;

  -- 제약: nodes가 빈 배열이면 거부, 200개 초과 거부
  begin
    insert into public.blueprints (project_id, version, title, stack, source, generated_by, nodes)
      values (pa, '1.2', 'bad', '{}'::jsonb, '{}'::jsonb, 'ai', '[]'::jsonb);
    raise exception 'CHECK FAILED: 빈 nodes가 허용됨';
  exception when check_violation then null;
  end;
  begin
    insert into public.blueprints (project_id, version, title, stack, source, generated_by, nodes)
      select pa, '1.2', 'bad', '{}'::jsonb, '{}'::jsonb, 'ai', jsonb_agg(jsonb_build_object('id', g)) from generate_series(1, 201) g;
    raise exception 'CHECK FAILED: 201개 nodes가 허용됨';
  exception when check_violation then null;
  end;

  -- 화면 주소(route) 형식 검사
  begin
    insert into public.spec_inputs (project_id, version, image_count, route) values (pa, '1.2', 0, 'no-slash');
    raise exception 'CHECK FAILED: /로 시작하지 않는 route가 허용됨';
  exception when check_violation then null;
  end;

  -- 지시서: blueprint 출처는 blueprint_id 필수
  begin
    insert into public.prompt_exports (project_id, format, source_type, content) values (pa, 'prompt', 'blueprint', 'x');
    raise exception 'CHECK FAILED: blueprint_id 없는 blueprint 지시서가 허용됨';
  exception when check_violation then null;
  end;
  -- 1판(ba)을 출처로 하는 지시서
  insert into public.prompt_exports (project_id, blueprint_id, format, source_type, content) values (pa, ba, 'prompt', 'blueprint', 'ok');

  -- ----- 과거 판 수정 거부 / 최신 판 수정 허용 -----
  begin
    update public.blueprints set title = 'edited' where id = ba;
    raise exception 'CHECK FAILED: 과거 판(1판) 수정이 허용됨';
  exception when sqlstate 'BP001' then null;
  end;
  update public.blueprints set title = 'bp2-edited' where project_id = pa and revision = 2;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'CHECK FAILED: 최신 판(2판) 수정이 막힘'; end if;

  -- ----- 삭제 규칙 -----
  -- 지시서가 연결된 판(1판)은 삭제 불가
  begin
    delete from public.blueprints where id = ba;
    raise exception 'CHECK FAILED: 지시서와 연결된 판 삭제가 허용됨';
  exception when sqlstate 'BP003' then null;
  end;
  -- 최신 판(2판)은 삭제 불가
  begin
    delete from public.blueprints where project_id = pa and revision = 2;
    raise exception 'CHECK FAILED: 최신 판 삭제가 허용됨';
  exception when sqlstate 'BP002' then null;
  end;
  -- 3판을 추가하면 2판은 "연결 없는 과거 판"이 되어 삭제된다
  insert into public.blueprints (project_id, version, title, stack, source, generated_by, nodes)
    values (pa, '1.2', 'bp3', '{}'::jsonb, '{}'::jsonb, 'user', '[{"id":"x"}]'::jsonb) returning revision into rev;
  if rev <> 3 then raise exception 'CHECK FAILED: 세 번째 revision이 3이 아님(%)', rev; end if;
  delete from public.blueprints where project_id = pa and revision = 2;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'CHECK FAILED: 연결 없는 과거 판(2판) 삭제가 거부됨'; end if;
  select count(*) into n from public.blueprints where project_id = pa;
  if n <> 2 then raise exception 'CHECK FAILED: 삭제 후 판 개수가 2가 아님(%)', n; end if;
  -- 새로 최신이 된 3판은 삭제 불가
  begin
    delete from public.blueprints where project_id = pa and revision = 3;
    raise exception 'CHECK FAILED: 새 최신 판(3판) 삭제가 허용됨';
  exception when sqlstate 'BP002' then null;
  end;

  -- ===== 사용자 B =====
  reset role;
  perform set_config('rls_test.sub', b::text, true);
  set local role authenticated;
  if public.current_user_id() is distinct from b then
    raise exception 'CHECK FAILED: 사용자 B로 바꿨는데 current_user_id()가 %임(이전 사용자 값이 남음)', public.current_user_id();
  end if;

  insert into public.projects (name, framework, styling, architecture)
    values ('B project', 'react', 'css', 'type-based') returning id into pb;

  -- B에게는 자기 프로젝트만 보인다
  select count(*) into n from public.projects;
  if n <> 1 then raise exception 'CHECK FAILED: B에게 프로젝트 %개가 보임(기대 1)', n; end if;
  select count(*) into n from public.blueprints;
  if n <> 0 then raise exception 'CHECK FAILED: B에게 A의 설계도 %개가 보임', n; end if;
  select count(*) into n from public.prompt_exports;
  if n <> 0 then raise exception 'CHECK FAILED: B에게 A의 지시서 %개가 보임', n; end if;
  select count(*) into n from public.spec_inputs;
  if n <> 0 then raise exception 'CHECK FAILED: B에게 A의 스펙 입력 %개가 보임', n; end if;

  -- B가 A의 프로젝트·설계도를 수정·삭제해도 0행에만 영향
  update public.projects set name = 'hacked' where id = pa;
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'CHECK FAILED: B가 A의 프로젝트를 수정함'; end if;
  delete from public.projects where id = pa;
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'CHECK FAILED: B가 A의 프로젝트를 삭제함'; end if;
  update public.blueprints set title = 'hacked' where project_id = pa;
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'CHECK FAILED: B가 A의 설계도를 수정함'; end if;
  delete from public.blueprints where project_id = pa;
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'CHECK FAILED: B가 A의 설계도를 삭제함'; end if;

  -- B가 user_id에 A를 적어 프로젝트를 만들면 거부
  begin
    insert into public.projects (user_id, name, framework, styling, architecture) values (a, 'fake', 'react', 'css', 'type-based');
    raise exception 'CHECK FAILED: B가 A 명의로 프로젝트를 만듦';
  exception when insufficient_privilege then null;
  end;

  -- B가 A의 project_id로 하위 행을 만들면 거부
  begin
    insert into public.blueprints (project_id, version, title, stack, source, generated_by, nodes)
      values (pa, '1.2', 'x', '{}'::jsonb, '{}'::jsonb, 'user', '[{"id":"x"}]'::jsonb);
    raise exception 'CHECK FAILED: B가 A의 프로젝트에 설계도를 만듦';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.spec_inputs (project_id, version, image_count) values (pa, '1.2', 0);
    raise exception 'CHECK FAILED: B가 A의 프로젝트에 스펙을 만듦';
  exception when insufficient_privilege then null;
  end;

  -- B가 자기 프로젝트에 A의 설계도 id를 연결하면 거부(같은 프로젝트의 설계도만 가능)
  begin
    insert into public.prompt_exports (project_id, blueprint_id, format, source_type, content) values (pb, ba, 'prompt', 'blueprint', 'x');
    raise exception 'CHECK FAILED: B가 A의 설계도를 지시서에 연결함';
  exception when foreign_key_violation then null;
  end;

  -- ===== 사용자 A: 프로젝트 삭제 시 연쇄 삭제 (최신 판·지시서 연결 판 포함) =====
  reset role;
  perform set_config('rls_test.sub', a::text, true);
  set local role authenticated;
  delete from public.projects where id = pa;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'CHECK FAILED: A가 자기 프로젝트를 삭제하지 못함(연쇄 삭제 규칙과 충돌 가능)'; end if;
  reset role;
  select count(*) into n from public.blueprints where project_id = pa;
  if n <> 0 then raise exception 'CHECK FAILED: 프로젝트 삭제 후 설계도 %개가 남음', n; end if;
  select count(*) into n from public.prompt_exports where project_id = pa;
  if n <> 0 then raise exception 'CHECK FAILED: 프로젝트 삭제 후 지시서 %개가 남음', n; end if;

  -- ===== 비로그인(anonymous) =====
  perform set_config('rls_test.sub', '', true);
  set local role anonymous;
  begin
    perform 1 from public.projects limit 1;
    raise exception 'CHECK FAILED: anonymous가 projects를 조회함';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.blueprints limit 1;
    raise exception 'CHECK FAILED: anonymous가 blueprints를 조회함';
  exception when insufficient_privilege then null;
  end;

  reset role;
  raise notice 'ALL CHECKS PASSED';
end;
$$;

-- 만든 행과 FK 제거를 모두 취소한다
rollback;

-- rollback 뒤 확인 (결과 2행, 둘 다 ok = true)
--   fk: FK가 되돌아왔고 neon_auth."user"를 on delete cascade로 가리킴(사용자 삭제 시 연쇄 삭제)
--   fn: current_user_id()가 시험용이 아닌 원래 함수(auth.uid())로 돌아옴
select 'fk' as item, conname::text || ' -> ' || confrelid::regclass::text as detail, confdeltype = 'c' as ok
  from pg_constraint
 where conrelid = 'public.projects'::regclass and contype = 'f'
union all
select 'fn', p.proname::text, p.prosrc like '%auth.uid()%' and p.prosecdef
  from pg_proc p
 where p.oid = 'public.current_user_id()'::regprocedure;
