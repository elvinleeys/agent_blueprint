import { processAuthMiddleware } from "@neondatabase/auth/server";
import { NextResponse, type NextRequest } from "next/server";

// 로그인 화면으로 보내는 판단은 우리 쪽(core/auth/redirect의 decideRedirect)이 한다.
// Neon은 같은 사이트의 로그인 주소에 해당하는 경로를 세션 확인 없이 통과시키므로, 쓰이지 않는 외부 주소를 줘서
// 모든 경로에서 세션을 확인하게 하고 그 결과(allow = 로그인, redirect_login = 비로그인)만 쓴다. 이 주소로 이동하는 일은 없다
const UNUSED_LOGIN_URL = "https://login.invalid/";

export type SessionResult =
  // GitHub 로그인에서 막 돌아온 요청: Neon이 세션 쿠키를 만들고 확인용 쿼리를 뗀 같은 주소로 보낸다. 이 응답을 그대로 돌려준다
  | { kind: "oauth_redirect"; response: NextResponse }
  | { kind: "next"; response: NextResponse; isAuthed: boolean };

/** Proxy에서 세션을 확인·갱신한다. 갱신된 쿠키는 응답의 Set-Cookie에 담긴다(Neon의 Next.js 미들웨어와 같은 방식) */
export async function updateSession(request: NextRequest): Promise<SessionResult> {
  const result = await processAuthMiddleware({
    request,
    pathname: request.nextUrl.pathname,
    skipRoutes: [],
    loginUrl: UNUSED_LOGIN_URL,
    baseUrl: process.env.NEON_AUTH_BASE_URL!,
    cookieSecret: process.env.NEON_AUTH_COOKIE_SECRET!,
  });

  if (result.action === "redirect_oauth") {
    const headers = new Headers();
    result.cookies.forEach((c) => headers.append("Set-Cookie", c));
    return { kind: "oauth_redirect", response: NextResponse.redirect(result.redirectUrl, { headers }) };
  }

  const isAuthed = result.action === "allow";
  const requestHeaders = new Headers(request.headers);
  if (result.action === "allow") for (const [k, v] of Object.entries(result.headers ?? {})) requestHeaders.set(k, v);
  const response = NextResponse.next({ request: { headers: requestHeaders } });
  result.cookies?.forEach((c) => response.headers.append("Set-Cookie", c));
  return { kind: "next", response, isAuthed };
}
