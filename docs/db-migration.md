# DB 마이그레이션 적용 절차 (표 4개 + RLS)

## Neon (2026-12-06부터 사용)

**Neon 콘솔의 SQL Editor**로 직접 실행한다(추가 설치·DB 비밀번호 필요 없음). Claude는 DB에 아무것도 적용하지 않는다.
이미 적용한 마이그레이션 파일은 고치지 않는다. 바꿀 것이 생기면 번호를 이어 새 파일을 만든다(보호 훅이 막는다).

| 순서 | 파일 | 내용 |
| --- | --- | --- |
| 1 | `db/migrations/20261206120000_neon_core_tables.sql` | 표 4개·트리거·RLS·정책 15개·GRANT. Supabase 두 파일(아래)을 합친 것. FK는 `neon_auth."user"(id) on delete cascade`, 권한 회수 대상은 `anonymous`·`authenticated` |
| 2 | `db/migrations/20261206130000_current_user_id.sql` | `public.current_user_id()`(security definer, `select auth.uid()`)를 만들고 정책·`projects.user_id` 기본값이 이 함수를 쓰게 바꿈 |
| 확인 | `db/tests/rls-isolation.sql` | 격리·이력 규칙·권한 확인. 끝에 rollback이라 데이터가 남지 않음. 오류 없이 끝나고 마지막 2행(fk, fn)이 모두 ok면 통과 |

Supabase와 다른 점:
- 이 Neon 프로젝트는 `authenticated` 역할에 `auth` 스키마 사용 권한이 없고 부여도 할 수 없다. 그래서 정책이 `auth.uid()`를 직접 부르지 못하고 2번의 함수를 거친다(함수 소유자 권한으로 `auth.uid()`를 읽고, 실행은 `authenticated`만).
- SQL Editor에서는 `request.jwt.claims` 설정으로 로그인 사용자를 흉내 낼 수 없다(`auth.uid()`는 서명된 JWT로 시작한 세션만 읽음). 확인 스크립트는 트랜잭션 안에서만 함수를 시험용으로 바꿔 끼운다. 실제 JWT 경로는 앱에서 로그인해 확인한다.
- `neon_auth.account`에는 GitHub 토큰이 들어 있다. 앱 역할(`authenticated`·`anonymous`)에 이 표 권한을 주지 않는다(확인 스크립트가 검사).
- 데이터 이전 SQL: `db/data-migration/`(`docs/deploy-checklist.md` 7절).

## Supabase (이전 기록, 프로젝트 정지 전까지 남김)

대상 SQL: `supabase/migrations/20261029120000_create_core_tables.sql` (projects, spec_inputs, blueprints, prompt_exports)
이 절차는 **대시보드 SQL 편집기**로 직접 실행하는 방법이다(추가 설치·DB 비밀번호 필요 없음). 이 작업에서 Claude는 DB에 아무것도 적용하지 않는다.

## 실행 순서 요약
0. 사전 확인 → 1. 마이그레이션 실행 → 2. 확인 쿼리 4개 → 3. 격리 확인 스크립트 → (문제가 있으면) 4. 롤백

## 0. 사전 확인
- Supabase 공지 [표가 Data API에 자동 노출되지 않음](https://supabase.com/changelog/45329-breaking-change-tables-not-exposed-to-data-and-graphql-api-automatically)의 날짜·동작이 이 문서와 같은지 확인한다(기존 프로젝트는 2026-10-30부터 새 기본값이라고 안내됨).
- 프로젝트 생성 시점: 정확한 날짜는 확인하지 못했지만, 첫 로그인 사용자 생성 시각이 2026-10-29 10:35:59 UTC이므로 프로젝트는 그보다 먼저, 즉 **2026-10-30 이전**에 만들어졌다. 따라서 이 프로젝트는 **옛 기본값(새 표에 `anon`·`authenticated`·`service_role` 권한 자동 부여)** 일 가능성이 높고, 공지대로라면 기본값 변경은 2026-10-30부터 적용된다. SQL은 어느 기본값이어도 같은 권한이 되도록 먼저 회수(`revoke`)한 뒤 필요한 것만 부여(`grant`)한다.
- 옛 기본값에서는 `service_role`에도 자동으로 권한이 붙는다(이 마이그레이션은 `service_role`을 건드리지 않음). 이 작업 이후에 만드는 **다른 표도 같은 방식**(RLS + 명시적 revoke/grant)을 따라야 `anon` 접근이 열리지 않는다.
- 이미 같은 이름의 표가 있으면 마이그레이션이 실패한다(전체가 `begin/commit`이라 아무것도 남지 않음). 이 프로젝트에 `projects` 등 기존 표가 있는지 Table Editor에서 먼저 본다.

## 1. 마이그레이션 실행
1. 대시보드 → 프로젝트 선택 → **SQL Editor** → New query
2. `supabase/migrations/20261029120000_create_core_tables.sql` 전체를 붙여넣고 **Run**
3. 오류 없이 "Success"가 나오면 완료. 오류가 나면 메시지를 Claude에게 전달한다(전체가 취소되어 부분 적용 상태는 없다)

## 2. 확인 쿼리 (하나씩 따로 실행: 편집기는 마지막 쿼리 결과만 보여 준다)
**2-1. RLS 활성** — 4행 모두 `relrowsecurity = true`여야 한다.
```sql
select c.relname, c.relrowsecurity
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname in ('projects', 'spec_inputs', 'blueprints', 'prompt_exports')
order by c.relname;
```

**2-2. 정책** — 15행(projects 4, spec_inputs 4, blueprints 4, prompt_exports 3), 모든 `roles`가 `{authenticated}`.
```sql
select tablename, policyname, cmd, roles
from pg_policies
where schemaname = 'public' and tablename in ('projects', 'spec_inputs', 'blueprints', 'prompt_exports')
order by tablename, policyname;
```

**2-3. 권한** — `anon` 행이 **없어야** 하고, `authenticated`는 아래와 같아야 한다.
- projects·spec_inputs: DELETE, INSERT, SELECT, UPDATE
- blueprints: DELETE, INSERT, SELECT, UPDATE
- prompt_exports: DELETE, INSERT, SELECT
```sql
select table_name, grantee, string_agg(privilege_type, ', ' order by privilege_type) as privileges
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('projects', 'spec_inputs', 'blueprints', 'prompt_exports')
  and grantee in ('anon', 'authenticated')
group by table_name, grantee
order by table_name, grantee;
```

**2-4. 열 목록** — 이미지·코드 원본을 담는 열이 없는지 눈으로 확인한다(`image_count` 숫자만 있어야 한다).
```sql
select table_name, column_name, data_type
from information_schema.columns
where table_schema = 'public' and table_name in ('projects', 'spec_inputs', 'blueprints', 'prompt_exports')
order by table_name, ordinal_position;
```

## 3. 사용자 A·B 격리·이력 규칙 확인 스크립트
1. SQL Editor → New query에 `supabase/tests/rls-isolation.sql` 전체를 붙여넣고 **Run**
2. **오류 없이 끝나면 통과**다. 임시 사용자·행은 스크립트 끝의 `rollback`으로 모두 취소되어 남지 않는다.
3. `CHECK FAILED: ...` 오류가 나면 그 메시지를 Claude에게 전달한다.
4. 편집기 기본 역할(postgres)은 RLS를 우회한다. 그래서 스크립트가 `set local role authenticated`·`anon`으로 역할을 바꿔 검사한다. 편집기에서 `select * from projects`를 그냥 실행해 "내 것만 보인다"를 확인하려는 방식은 RLS 검증이 되지 않는다.
5. 스크립트가 `auth.users`에 임시 행을 넣는 부분에서 오류가 나면(필수 열 차이 등) 그 오류를 알려 달라. 데이터가 바뀌지 않았으므로 안전하다.

검사 항목:
- 격리: user_id 자동 채움 / B에게 A의 프로젝트·설계도·지시서가 안 보임 / B의 A 프로젝트·설계도 수정·삭제는 0행 / B가 A의 `project_id`로 하위 행 생성 거부 / 다른 프로젝트의 설계도를 지시서에 연결 거부 / anon 접근 거부
- 제약: revision 자동 부여(클라이언트 값 무시)·수정 불가 / nodes 0개·201개 거부 / blueprint 출처 지시서는 `blueprint_id` 필수
- **이력 규칙**: 과거 판 수정 거부(BP001), 최신 판 수정 허용 / 최신 판 삭제 거부(BP002) / 지시서와 연결된 판 삭제 거부(BP003) / 연결 없는 과거 판 삭제 허용
- **연쇄 삭제(중요)**: 프로젝트를 지우면 최신 판·지시서 연결 판을 포함해 하위 데이터가 모두 삭제됨, 사용자(회원 탈퇴)를 지우면 프로젝트와 모든 하위 데이터가 즉시 삭제됨. 이 두 검사가 실패하면 탈퇴·프로젝트 삭제가 막힐 수 있으므로 결과를 꼭 알려 달라.

## 4. 롤백 (파괴적: 표와 데이터가 모두 삭제됨. 확인 쿼리·스크립트에 문제가 있어 처음부터 다시 할 때만)
```sql
begin;
drop table if exists public.prompt_exports, public.blueprints, public.spec_inputs, public.projects cascade;
drop function if exists public.blueprints_before_write();
drop function if exists public.set_updated_at();
commit;
```

## 참고: CLI로 적용하려면 (이번에는 사용하지 않음)
`supabase/` 폴더는 이미 마이그레이션 위치(`supabase/migrations/`)를 따른다. CLI를 쓰려면 `npx supabase init`(설정 파일 생성), `npx supabase login`, `npx supabase link --project-ref <ref>`, `npx supabase db push` 순서이며 DB 비밀번호가 필요하다. 새 도구 도입이므로 쓰기 전에 Claude에게 먼저 알려 달라(승인 필요 항목).

## 5. 추가 마이그레이션: spec_inputs.route (2026-10-30)
대상 SQL: `supabase/migrations/20261030120000_spec_inputs_route.sql` — `spec_inputs`에 화면 주소 열 `route`(text, 선택, `/`로 시작하는 공백 없는 200자 이하)를 추가한다. RLS 정책·GRANT는 표 단위라 그대로 적용된다.
1. SQL Editor → New query에 파일 전체를 붙여넣고 **Run** (오류 없이 Success)
2. 확인: `select column_name, data_type, is_nullable from information_schema.columns where table_schema = 'public' and table_name = 'spec_inputs' and column_name = 'route';` → 1행(text, YES)
3. 적용 전에는 초안 생성 시 스펙 입력 저장이 실패한다(서버 로그 `specSaved: false`). 초안 생성과 설계도 저장에는 영향이 없다.
4. 롤백: `alter table public.spec_inputs drop column route;`
