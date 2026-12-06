import { neonAuth } from "@/lib/neon/server";

// 브라우저의 로그인·로그아웃·세션 요청을 Neon Auth 서버로 넘긴다(lib/neon/client의 authClient가 부른다)
export const { GET, POST } = neonAuth().handler();
