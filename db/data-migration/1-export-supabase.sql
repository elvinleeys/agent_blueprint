-- Supabase SQL Editor에서 실행: public 표 4개를 JSON 한 덩어리로 내보낸다(읽기만 함).
-- 결과의 payload 칸 값을 그대로 복사해 2-import-neon.sql의 붙여 넣는 자리에 넣는다.
-- 결과(설계도·지시서 내용)는 개인 데이터이므로 파일로 저장해 커밋하지 않는다.
--
-- 사용자는 한 명이라고 가정한다. 프로젝트 주인이 둘 이상이면 멈춘다.

do $$
begin
  if (select count(distinct user_id) from public.projects) > 1 then
    raise exception 'STOP: 프로젝트 주인이 둘 이상입니다. 사용자별 대응표 방식으로 바꿔야 합니다';
  end if;
end $$;

with doc as (
  select jsonb_build_object(
    -- 프로젝트 주인의 GitHub 숫자 id. Neon에서 같은 GitHub 계정의 사용자 id로 바꿔 넣는 데 쓴다
    'github_id', (
      select i.provider_id from auth.identities i
      where i.provider = 'github' and i.user_id = (select user_id from public.projects limit 1)
    ),
    'projects',       (select coalesce(jsonb_agg(to_jsonb(p) - 'user_id' order by p.created_at), '[]') from public.projects p),
    'spec_inputs',    (select coalesce(jsonb_agg(to_jsonb(s)), '[]') from public.spec_inputs s),
    'blueprints',     (select coalesce(jsonb_agg(to_jsonb(b) order by b.project_id, b.revision), '[]') from public.blueprints b),
    'prompt_exports', (select coalesce(jsonb_agg(to_jsonb(e) order by e.created_at), '[]') from public.prompt_exports e)
  ) as payload
)
select
  jsonb_array_length(payload->'projects')       as projects,
  jsonb_array_length(payload->'spec_inputs')    as spec_inputs,
  jsonb_array_length(payload->'blueprints')     as blueprints,
  jsonb_array_length(payload->'prompt_exports') as prompt_exports,
  payload->>'github_id'                         as github_id,
  length(payload::text)                         as chars,
  -- 넣기 SQL이 $data$로 감싸므로, 내용에 이 표시가 있으면 false (그때는 알려 주세요)
  position('$data$' in payload::text) = 0       as paste_safe,
  payload
from doc;
