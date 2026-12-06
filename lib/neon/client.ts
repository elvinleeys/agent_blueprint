import { createAuthClient } from "@neondatabase/auth/next";

// 브라우저용 로그인 클라이언트. 같은 사이트의 /api/auth(app/api/auth/[...path])로 요청하고, 그 라우트가 Neon Auth 서버로 넘긴다.
// 비밀값·DB 주소는 쓰지 않는다
export const authClient = createAuthClient();
