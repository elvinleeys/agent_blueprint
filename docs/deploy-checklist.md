# 배포 체크리스트 (Vercel + Neon)

값은 이 문서에 적지 않는다. 환경변수 값은 `.env.local`(커밋 금지)과 Vercel 설정에만 둔다.
2026-12-06 Supabase에서 Neon(DB·Data API·Neon Auth)으로 옮겼다. 옮긴 과정은 7절.

## 0. 사전 점검 결과 (2026-11-02, 2026-12-06 Neon 기준으로 고침)

- `npx next build` 통과. 환경변수를 비운 채로도 빌드는 통과한다(값은 실행 때 읽는다). 지금은 `NEXT_PUBLIC_` 환경변수가 없다.
- 코드에 박힌 로컬 주소: `core/auth/redirect.ts`의 `http://localhost`뿐이고, 이동 경로가 같은 사이트 안인지 검사하려고 `URL`을 만드는 가짜 기준 주소다. 배포에서 깨지지 않는다.
- 로그인은 브라우저가 같은 사이트의 `/api/auth/*`(Neon Auth로 넘기는 경로)를 부르고, 돌아올 주소는 경로(`/projects` 등)만 넘긴다. 코드에 도메인을 적을 곳이 없다.
- `app/api/draft/route.ts`의 `maxDuration = 70`(초). 요금제의 함수 최대 실행 시간이 70초보다 짧으면 초안 생성이 중간에 끊긴다(2절 5).

## 1. 환경변수 이름

코드에서 읽는 것(`process.env`)만 찾았다. 값은 읽지 않았다.

| 이름 | 어디서 읽나 | 노출 | Vercel에 설정 |
| --- | --- | --- | --- |
| `NEON_AUTH_BASE_URL` | `lib/neon/server.ts`, `lib/neon/proxy.ts` | 서버 전용(비밀은 아님) | 필요 (Production·Preview) |
| `NEON_AUTH_COOKIE_SECRET` | 위와 같음(로그인 쿠키 암호화, 32자 이상) | 서버 전용, **비밀** | 필요. Sensitive. **Neon 콘솔·GitHub에 넣지 않는다** |
| `NEON_DATA_API_URL` | `lib/neon/server.ts`(DB 읽기·쓰기, 로그인 JWT를 붙여 RLS 적용) | 서버 전용(비밀은 아님) | 필요 (Production·Preview) |
| `DATABASE_URL` | 앱 코드는 읽지 않는다(`.env.example`에 이름만, 직접 연결용) | 비밀 | **설정하지 않는다** |
| `OPENAI_API_KEY` | `lib/ai/draft-blueprint.ts`가 `new OpenAI()`로 SDK 기본 동작에 맡겨 읽음(코드에 이름이 직접 보이지 않는다). `scripts/test-draft.ts`도 읽음 | 서버 전용 | 필요 (**`NEXT_PUBLIC_` 접두사 금지**) |
| `GITHUB_TOKEN` | `lib/code-source/github.ts`(GitHub 공개 저장소 읽기: 채점 스크립트 `--repo`, 구현 검사 API) | 서버 전용 | 선택. 권장(Production·Preview, **`NEXT_PUBLIC_` 접두사 금지**) |
| `REPO_CHECK_ENABLED` | `lib/api/feature-access.ts`(구현 검사 GitHub 저장소 입력 켜기) | 서버 전용 | 선택. 정확히 `true`일 때만 켜짐, 없으면 꺼짐 |
| `REPO_CHECK_ALLOWED_USERS` | 위와 같음(허용할 GitHub 숫자 id, 쉼표 구분) | 서버 전용 | 켤 때만. 비어 있으면 켜져도 아무도 못 씀 |
| `AI_SUGGEST_ENABLED` | `lib/api/feature-access.ts`(구현 검사의 AI 제안 켜기. OpenAI 비용 발생) | 서버 전용 | 선택. 정확히 `true`일 때만 켜짐, 없으면 꺼짐 |
| `AI_SUGGEST_ALLOWED_USERS` | 위와 같음(허용할 GitHub 숫자 id, 쉼표 구분) | 서버 전용 | 켤 때만. 비어 있으면 켜져도 아무도 못 씀 |

- 모델 이름·가격은 환경변수가 아니라 코드(`lib/ai/draft-blueprint.ts`)에 있다.
- **`GITHUB_TOKEN`**(선택):
  - 없어도 동작한다. 다만 GitHub API를 토큰 없이 부르면 서버 IP당 시간당 60번이고, 저장소 검사 한 번에 2번을 쓰므로 Vercel에서는 모든 사용자를 합쳐 시간당 약 30번 검사로 제한된다. 토큰이 있으면 시간당 5,000번.
  - **공개 저장소만 읽고 다른 권한이 없는 토큰**을 쓴다: GitHub → Settings → Developer settings → Personal access tokens → **Fine-grained tokens** → Generate new token. Repository access는 공개 저장소만 고르는 선택지(화면에 보이는 이름, 예: "Public repositories")를 고르고, **Permissions는 하나도 추가하지 않는다**(GitHub 문서: "Tokens always include read-only access to all public repositories on GitHub"). 만료일을 정하고, 만료 전에 바꾼다.
  - 코드는 토큰이 있어도 저장소 정보의 `private`가 false인지 항상 확인한다. 토큰은 `api.github.com` 요청 머리말에만 붙이고(압축 파일을 받는 codeload 요청에는 붙이지 않음) 화면·응답·로그·오류 문구에 넣지 않는다(`lib/code-source/github.test.ts`가 오류 문구에 토큰이 없는지 확인).
  - 로컬에서 채점 스크립트에 쓸 때는 `.env.local`이 아니라 셸 환경변수로 준다(`npm run score`는 `.env.local`을 읽지 않는다).
- **`REPO_CHECK_ENABLED`·`REPO_CHECK_ALLOWED_USERS`**(구현 검사의 GitHub 저장소 입력):
  - 사용자별 횟수 제한이 아직 없어서(고도화 필수 항목) 기본은 꺼 두고, 켜도 허용 목록의 사용자만 쓰게 한다. 허용되지 않은 사용자에게 화면은 "현재 제한된 기능" 안내를 보이고, 서버도 같은 판단으로 403을 돌려준다.
  - 목록에는 GitHub 로그인 이름이 아니라 **숫자 id**를 적는다(이름은 바뀔 수 있다). 확인: `https://api.github.com/users/<로그인 이름>`의 `id`.
  - **모두 허용**: 목록을 `*`로 두면 로그인한 모든 사용자가 쓴다(채용 체험처럼 id를 미리 알 수 없을 때). 사용자별 횟수 제한이 없으므로 잠시만 열고, AI 제안을 열 때는 OpenAI 월 예산 한도를 먼저 건다. 닫을 때는 목록을 id로 되돌리거나 `*_ENABLED`를 지우고 재배포.
  - 서버는 사용자가 바꿀 수 있는 프로필 값이 아니라 Neon Auth의 연결된 계정 목록(`listAccounts()`)에서 공급자가 `github`인 항목의 `accountId`를 읽는다.
  - 값을 바꾼 뒤에는 Vercel에서 다시 배포해야 반영된다.
- **`AI_SUGGEST_ENABLED`·`AI_SUGGEST_ALLOWED_USERS`**(구현 검사의 AI 제안): 저장소 검사와 같은 방식(기본 꺼짐, 켜도 허용 목록의 GitHub 숫자 id만, 연결된 계정 기준)이고 목록은 따로다. 허용되지 않은 사용자가 AI 제안을 요청하면 서버가 OpenAI를 부르기 전에 403을 돌려준다. **AI 초안 생성(`/api/draft`)에는 적용되지 않는다**(사용량 제한은 고도화 목록).
- `.env.local`은 `.gitignore`에 있고 저장소에 올라가 있지 않다(`.env.example`만 추적).

## 2. Vercel 설정

1. 저장소를 Vercel 프로젝트로 가져온다. Framework는 Next.js로 자동 인식된다. Build Command·Output은 기본값(`next build`)을 쓴다. `vercel.json`은 없다.
2. Settings → Environment Variables에 1절의 필요한 4개(`NEON_AUTH_BASE_URL`, `NEON_AUTH_COOKIE_SECRET`, `NEON_DATA_API_URL`, `OPENAI_API_KEY`)를 넣는다. `NEON_AUTH_COOKIE_SECRET`·`OPENAI_API_KEY`는 Sensitive로 둔다. 이전 전의 `NEXT_PUBLIC_SUPABASE_*`는 Supabase를 정지할 때 지운다(7절).
3. **환경변수를 넣거나 바꾼 뒤에는 재배포한다.**
4. Node.js 버전은 프로젝트 기본값을 쓴다(`package.json`에 `engines` 지정 없음).
5. 함수 실행 시간: 구현 검사(`/api/projects/[id]/implementation-check`)는 최대 60초를 요청한다(저장소 받기 최대 20초, AI 제안은 남은 시간 안에서 최대 45초). `/api/draft`는 최대 70초를 요청한다. Settings → Functions의 최대 실행 시간(요금제·Fluid Compute 설정에 따라 다름)이 70초 이상인지 확인한다. 부족하면 초안 생성이 끝나기 전에 끊기고 화면은 "연결이 끊겼습니다"를 보여 준다.
6. 요청 본문 한도: Vercel 함수는 4.5MB다. 이미지는 브라우저에서 합계 4MB 이하로 줄여 보내도록 이미 맞춰 두었다.
7. 도메인이 정해지면 Production URL을 적어 둔다(아래 Neon Auth 설정에 쓴다).

## 3. Neon 설정

1. **마이그레이션 적용 확인**: `db/migrations/`의 두 파일(`20261206120000_neon_core_tables.sql`, `20261206130000_current_user_id.sql`)이 배포에 쓰는 Neon 프로젝트(브랜치)에 적용돼 있어야 한다(절차: `docs/db-migration.md`). 표 4개(`projects`, `spec_inputs`, `blueprints`, `prompt_exports`)에 RLS가 켜져 있는지 본다.
2. **Data API**가 켜져 있고 그 주소가 `NEON_DATA_API_URL`과 같아야 한다. Data API는 Neon Auth의 JWT로 사용자를 알아보고, 정책은 `public.current_user_id()`로 그 사용자 id를 읽는다.
3. **Neon Auth 허용 도메인**(Auth 설정의 domain): 배포 주소 `https://<배포 도메인>`을 넣는다. 로컬은 "allow localhost"를 켜 두면 따로 넣지 않아도 된다. 로그인 뒤 돌아올 주소가 허용되지 않으면 Neon 쪽에서 막힌다.
   - **로그인이 필요한 화면은 로컬에서 개발 서버 3000번 포트로 확인한다**(Supabase 때부터의 관례. Neon은 allow localhost로 포트와 무관하게 허용될 수 있으나 확인하지 않았다).
   - 로그인 설정을 바꾼 뒤에는 **시크릿 창**에서 확인한다(이전 세션 쿠키와 캐시가 섞이지 않는다).
4. **GitHub 로그인**(Neon Auth → GitHub provider): 자기 GitHub OAuth App의 Client ID·**Client secret**(GitHub 앱 화면에서 만든 값)을 넣는다. `NEON_AUTH_COOKIE_SECRET`과는 다른 값이다.
5. **GitHub OAuth App**: Authorization callback URL은 앱 주소가 아니라 **Neon Auth 주소 + `/callback/github`**다. 예: `https://<엔드포인트>.neonauth.<지역>.aws.neon.tech/neondb/auth/callback/github`. Neon 콘솔이 보여 주는 주소에 `/callback/github`가 **자동으로 붙지 않으므로 끝까지 직접 붙여** 넣는다(빠뜨리면 GitHub이 "The redirect_uri is not associated with this application"을 띄운다, 2026-12-06). 배포 도메인을 바꿔도 이 값은 그대로다.
   - GitHub OAuth App 하나에는 callback URL을 하나만 넣을 수 있다. Supabase용 앱과 Neon용 앱은 따로 두고, 이름으로 구분해 둔다(예: `AgentBlueprint (Neon)`). 고칠 때는 이름이 아니라 **Client ID**로 앱을 찾는다.

## 4. 배포 후 확인 항목

OpenAI 호출은 초안 생성 한 번뿐이다(비용이 든다). 텍스트만 짧게 입력해 한 번만 확인한다.

1. **로그인**
   - 배포 주소 `/`에서 "GitHub로 시작하기" → GitHub 승인 → `/projects`로 돌아오는지.
   - 로그아웃 후 `/projects` 직접 접근 시 `/?next=%2Fprojects`로 가고, 로그인하면 원래 주소로 돌아오는지.
   - 실패하면 `/?error=auth` 안내가 뜬다(3절 3·4·5번을 먼저 의심).
2. **프로젝트 생성**: 새 프로젝트를 만들면 작업공간으로 이동하는지. 새로고침해도 유지되는지. 이것이 로그인 JWT → Data API → RLS(`current_user_id()`)가 이어졌는지의 확인이다.
3. **초안 생성 스트리밍과 하트비트**: 스펙 항목을 하나 이상 적고 "초안 생성". 진행 단계(요청 접수 → 생성 중 → 검증 …)가 차례로 바뀌고 끝나면 트리·미리보기가 나오는지. 10초마다 하트비트(`ping`)가 와서 30초 무수신으로 끊김 처리되지 않는지(브라우저 개발자 도구 Network의 `/api/draft` 응답이 완료 전에 조금씩 도착하는지). 응답이 끝까지 모아서 한 번에 오면 스트리밍이 막힌 것이다(중간에 응답을 버퍼링하는 프록시가 없는지 확인). Neon 컴퓨트가 잠들어 있으면 첫 요청이 느릴 수 있다.
4. **편집 자동 저장**: 노드 이름이나 책임을 고치면 약 1초 뒤 "저장됨"이 뜨는지. 새로고침 후 수정이 남아 있는지. 처음 수정하면 AI 초안은 그대로 두고 새 판이 생기는지(Neon `blueprints` 행).
5. **검사**: 검사 결과 카드에 오류·경고가 나오고 노드 표시가 붙는지. 노드를 고쳐 위반이 사라지면 결과가 바뀌는지.
6. **내보내기** (지시서 탭): 화면 주소 입력 → "내보내기" → 화면 규칙 파일·지시서 두 문서가 나오는지, 복사와 `.md` 내려받기가 되는지. `prompt_exports`에 행 2개가 생기는지, 같은 내용으로 다시 내보내면 행이 늘지 않는지(`recorded`가 false). 내보낸 뒤 노드를 하나 고치면 새 판이 생기는지.
7. **삭제**: 설정 탭 → 프로젝트 삭제 → 이름 입력 → 삭제 후 목록으로 이동하는지. 그 프로젝트의 `blueprints`·`spec_inputs`·`prompt_exports` 행이 함께 사라졌는지.
8. **다른 계정 격리**: 다른 GitHub 계정으로 로그인하면 첫 계정의 프로젝트가 목록에 보이지 않고, 첫 계정의 프로젝트 주소로 직접 가면 찾을 수 없다고 나오는지(RLS).

## 5. 문제가 생겼을 때 볼 곳

| 증상 | 볼 곳 |
| --- | --- |
| 빌드 실패 | Vercel → Deployments → 해당 배포 → Build Logs. 로컬에서 `npx tsc --noEmit`, `npm run lint`, `npm run build` 재현 |
| GitHub 화면에 "The redirect_uri is not associated with this application" | GitHub OAuth App의 callback URL이 Neon Auth가 보낸 `redirect_uri`와 다름(3절 5). 오류 화면 주소의 `client_id`로 앱을 찾고, `redirect_uri` 값을 디코딩해 그대로 넣는다 |
| 로그인이 `/?error=auth`로 돌아옴 | Neon Auth의 GitHub provider Client ID·secret(3절 4), 허용 도메인(3절 3) |
| 로그인했는데 곧바로 로그아웃됨, 모든 API가 401 | `NEON_AUTH_BASE_URL`·`NEON_AUTH_COOKIE_SECRET` 값과 재배포 여부. 쿠키 비밀값을 바꾸면 기존 로그인 쿠키는 모두 무효가 된다 |
| 초안 생성이 "연결이 끊겼습니다" | Vercel → Logs(Functions)에서 `/api/draft`의 실행 시간·타임아웃. 최대 실행 시간 설정(2절 5). 하트비트가 안 오면 스트리밍 버퍼링 의심 |
| 초안 생성이 502·429·504 | OpenAI 계정의 키·결제·한도·모델 접근 권한. `OPENAI_API_KEY`가 Production에 있는지. Vercel Function 로그(원문 오류는 서버 로그에만 남는다) |
| 초안이 422로 실패 | 응답의 실패 항목(화면에 표시). 같은 입력으로 다시 시도 |
| 저장·내보내기가 503 | `NEON_DATA_API_URL`, Neon 콘솔의 Data API 켜짐, 마이그레이션 적용 여부(3절 1). Vercel Function 로그의 `db error:` 줄에 오류 코드·이름만 남는다 |
| 저장·내보내기가 404 | 프로젝트 소유(RLS)나 판 없음. 로그인한 계정이 만든 프로젝트인지 |
| 새 프로젝트가 안 만들어짐·행이 안 보임 | RLS 정책·GRANT와 `current_user_id()`(마이그레이션 SQL), Data API의 JWT 설정(Neon Auth 연결) |
| 화면이 예전 값으로 동작 | 환경변수 변경 후 재배포 여부, 브라우저 캐시 |

## 6. 알려진 한계 (배포 관점)

- 경쟁 상태(동시 저장·동시 내보내기)는 처리하지 않았다(`docs/HANDOFF.md`).
- 이전 판 수정 금지 규칙의 오류 코드(BP001~003)가 Data API를 거쳐 그대로 오는지는 아직 화면에서 확인하지 못했다(DB 트리거 자체는 `db/tests/rls-isolation.sql`로 확인).
- 사용량 제한(요청 횟수·일일 한도)이 없다. 배포 주소를 공개하면 로그인한 누구나 초안 생성을 호출할 수 있어 OpenAI 비용이 늘 수 있다. OpenAI 대시보드에 월 한도를 걸어 두는 것을 권한다.
- 커스텀 도메인·미리보기 배포는 도메인마다 3절 3번(허용 도메인)을 다시 해야 한다.
- Neon Auth·Data API 패키지는 beta 버전으로 고정했다(`@neondatabase/auth@0.7.0-beta`, `@neondatabase/postgrest-js@0.2.0-beta`).

## 7. Supabase → Neon 이전 기록 (2026-12-06)

- 사용자 id가 바뀐다(Supabase uuid ≠ Neon Auth uuid). GitHub 숫자 id로 짝지어 `projects.user_id`만 바꿔 넣었다. 나머지 표는 project_id로 따라온다.
- 절차(사용자 한 명, SQL Editor만): 새 앱에 GitHub로 한 번 로그인 → Supabase에서 `db/data-migration/1-export-supabase.sql` → Neon에서 `db/data-migration/2-import-neon.sql`(payload는 편집기에만 붙여 넣고 파일에 저장하지 않음). 넣기 SQL은 한 트랜잭션에서 판 번호 트리거를 잠시 끄고, 행 수·판 번호·내용이 다르면 전체를 되돌린다.
- 전환: Vercel 환경변수를 1절대로 바꾸고 재배포 → 4절 확인. Supabase 프로젝트와 `supabase/` 폴더, Supabase용 GitHub OAuth App은 확인이 끝나고 1~2주 뒤 정지·삭제한다(되돌릴 길을 남김).
