-- Neon SQL Editor에서 실행: 1-export-supabase.sql의 payload를 넣는다.
-- 붙여 넣은 상태로 이 파일을 저장·커밋하지 않는다(개인 데이터). 편집기 안에서만 붙여 넣는다.
--
-- ── A. 먼저 이 한 줄만 실행해 확인 ──────────────────────────────────────────
--   select a."userId", a."providerId", a."accountId" from neon_auth.account a where a."providerId" = 'github';
--   → 한 행, accountId가 보내기 결과의 github_id와 같아야 한다(다르면 멈추고 알려 주세요).
--
-- ── B. 아래 전체를 실행 ────────────────────────────────────────────────────
-- 한 트랜잭션이다. 중간에 STOP 오류가 나면 아무것도 들어가지 않는다(편집기가 rollback).
-- 사용자 id: Supabase uuid → 같은 GitHub 계정의 Neon 사용자 uuid. 나머지 표는 project_id로 따라온다.
-- 판 번호: blueprints_before_write 트리거가 INSERT 때 번호를 다시 매기므로 넣는 동안만 끈다(같은 트랜잭션에서 다시 켬).

begin;

create temp table _in (doc jsonb) on commit drop;
insert into _in values ($data$여기에_payload_붙여_넣기$data$::jsonb);

create temp table _owner on commit drop as
select a."userId"::uuid as user_id
from neon_auth.account a, _in
where a."providerId" = 'github' and a."accountId" = _in.doc->>'github_id';

do $$
begin
  if (select count(*) from _owner) <> 1 then
    raise exception 'STOP: github_id에 맞는 Neon 사용자가 하나가 아님(새 앱에 GitHub로 먼저 로그인했는지 확인)';
  end if;
  if exists (
    select 1 from _in, jsonb_populate_recordset(null::public.projects, _in.doc->'projects') r
    join public.projects p on p.id = r.id
  ) then
    raise exception 'STOP: 이미 들어간 프로젝트가 있음(두 번 실행한 것으로 보임)';
  end if;
end $$;

insert into public.projects (id, user_id, name, framework, styling, architecture, created_at, updated_at)
select r.id, (select user_id from _owner), r.name, r.framework, r.styling, r.architecture, r.created_at, r.updated_at
from _in, jsonb_populate_recordset(null::public.projects, _in.doc->'projects') r;

insert into public.spec_inputs
select r.* from _in, jsonb_populate_recordset(null::public.spec_inputs, _in.doc->'spec_inputs') r;

alter table public.blueprints disable trigger blueprints_before_write;
insert into public.blueprints
select r.* from _in, jsonb_populate_recordset(null::public.blueprints, _in.doc->'blueprints') r
order by r.project_id, r.revision;
alter table public.blueprints enable trigger blueprints_before_write;

insert into public.prompt_exports
select r.* from _in, jsonb_populate_recordset(null::public.prompt_exports, _in.doc->'prompt_exports') r;

-- 확인: 행 수, 판 번호, 설계도 노드·지시서 내용이 보낸 것과 같아야 한다. 하나라도 다르면 전체를 되돌린다
do $$
declare
  doc jsonb := (select doc from _in);
begin
  if (select count(*) from jsonb_populate_recordset(null::public.projects, doc->'projects') r
      join public.projects p on p.id = r.id and p.name = r.name and p.user_id = (select user_id from _owner))
     <> jsonb_array_length(doc->'projects') then
    raise exception 'STOP: projects가 다름';
  end if;
  if (select count(*) from jsonb_populate_recordset(null::public.spec_inputs, doc->'spec_inputs') r
      join public.spec_inputs s on s.id = r.id and s.project_id = r.project_id)
     <> jsonb_array_length(doc->'spec_inputs') then
    raise exception 'STOP: spec_inputs가 다름';
  end if;
  if (select count(*) from jsonb_populate_recordset(null::public.blueprints, doc->'blueprints') r
      join public.blueprints b on b.id = r.id and b.project_id = r.project_id and b.revision = r.revision and b.nodes = r.nodes)
     <> jsonb_array_length(doc->'blueprints') then
    raise exception 'STOP: blueprints(판 번호 또는 노드)가 다름';
  end if;
  if (select count(*) from jsonb_populate_recordset(null::public.prompt_exports, doc->'prompt_exports') r
      join public.prompt_exports e on e.id = r.id and e.blueprint_id is not distinct from r.blueprint_id and e.content = r.content)
     <> jsonb_array_length(doc->'prompt_exports') then
    raise exception 'STOP: prompt_exports가 다름';
  end if;
  if not exists (
    select 1 from pg_trigger
    where tgname = 'blueprints_before_write' and tgrelid = 'public.blueprints'::regclass and tgenabled = 'O'
  ) then
    raise exception 'STOP: blueprints_before_write 트리거가 다시 켜지지 않음';
  end if;
end $$;

select
  jsonb_array_length(doc->'projects')       as projects,
  jsonb_array_length(doc->'spec_inputs')    as spec_inputs,
  jsonb_array_length(doc->'blueprints')     as blueprints,
  jsonb_array_length(doc->'prompt_exports') as prompt_exports,
  'ok'                                      as result
from _in;

commit;
