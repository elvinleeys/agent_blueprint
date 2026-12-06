# GitHub 로그인 설정과 확인 (F-015)

## 1. 설정 체크리스트 (코드 밖)
로그인은 Neon Auth(Managed Better Auth)가 맡는다(2026-12-06 Supabase에서 이전). 자세한 내용과 증상은 `docs/deploy-checklist.md` 3절·5절.
- Neon 콘솔 → Auth → GitHub provider에 자기 GitHub OAuth App의 Client ID·Client secret 입력
- GitHub OAuth App의 Authorization callback URL: **Neon Auth 주소 + `/callback/github`** (앱 주소가 아님, 끝부분은 자동으로 붙지 않음)
- Neon Auth 허용 도메인에 배포 주소, 로컬은 allow localhost
- `.env.local`에 `NEON_AUTH_BASE_URL`, `NEON_AUTH_COOKIE_SECRET`(32자 이상, 비밀), `NEON_DATA_API_URL`

## 2. 동작
홈(`/`)이 서비스 소개와 로그인("GitHub로 시작하기" 버튼 하나, 첫 로그인이 곧 회원가입)을 맡는다. 이동 판단은 `core/auth/redirect.ts`의 `decideRedirect`, 실행은 `proxy.ts`. 로그인 요청은 `app/api/auth/[...path]`가 Neon Auth로 넘기고, GitHub에서 돌아온 직후의 처리(세션 쿠키)는 `lib/neon/proxy.ts`가 한다.

| 상황 | 결과 |
| --- | --- |
| 비로그인으로 `/projects`, `/account` 접근 | `/?next=<원래 경로>`로 이동 (`proxy.ts`) |
| 로그인 성공 | `next`(같은 사이트 안의 경로만 허용, 없으면 `/projects`)로 이동 |
| 로그인 실패·취소 | Neon Auth가 `/login?error=auth`(LoginButton의 `errorCallbackURL`)로 보내고, `/login`이 `/?error=auth`로 넘겨 홈에 안내 문구 |
| 비로그인 `/login` | 쿼리(`next`, `error`)를 유지한 채 `/`로 이동 (`app/login/page.tsx`는 같은 이동을 하는 안전망) |
| 로그인 상태에서 `/` 또는 `/login` | `next` 또는 `/projects`로 이동(`next`가 홈 자신이면 `/projects`) |
| 로그아웃 | `authClient.signOut()` → `/` 이동 + `router.refresh()` |

## 3. 로컬 확인
1. `npm run dev` 후 로그아웃 상태에서 `http://localhost:3000/projects` → `/?next=%2Fprojects`, 소개와 "GitHub로 시작하기" 버튼
2. `http://localhost:3000/?next=//evil.com` 에서 로그인 → `/projects`로 도착(외부로 나가지 않음)
3. 로그인 상태에서 `/`, `/login` 접근 → `/projects`
4. `/account`에서 이메일·GitHub 이름 확인 → 로그아웃 → `/` 도착, `/projects` 접근 시 다시 `/?next=…`

## 4. `/api/draft` 브라우저 콘솔 확인
로그인한 탭의 개발자 도구 콘솔에서 실행한다.

```js
// 1) 비용 없는 확인: spec이 비어 있으면 OpenAI 호출 전에 400이 난다
//    (로그아웃 상태 → 401, 로그인 상태 → 400 invalid_input)
const f = new FormData();
f.set("stack", JSON.stringify({ framework: "next", styling: "tailwind", architecture: "feature-based" }));
f.set("spec", JSON.stringify({}));
const r = await fetch("/api/draft", { method: "POST", body: f });
console.log(r.status, await r.json());

// 2) 실제 초안 생성 (OpenAI 호출, 1회 약 $0.01~0.02, 약 15~30초). 직접 실행할 때만
//    예시 1과 별개로 단독 실행된다(FormData를 새로 만든다)
const g = new FormData();
g.set("stack", JSON.stringify({ framework: "next", styling: "tailwind", architecture: "feature-based" }));
g.set("spec", JSON.stringify({ overview: "상품 상세 페이지: 갤러리, 정보, 장바구니 담기" }));
const r2 = await fetch("/api/draft", { method: "POST", body: g });
console.log(r2.status, await r2.json());
```
