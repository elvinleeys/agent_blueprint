import { neonAuth } from "@/lib/neon/server";

// 브라우저의 로그인·로그아웃·세션 요청을 Neon Auth 서버로 넘긴다(lib/neon/client의 authClient가 부른다).
// 요청 때 만든다: 모듈을 불러올 때 만들면 환경변수가 없는 빌드(Vercel 미리보기 등)에서 페이지 정보 수집이 실패한다
type Context = { params: Promise<{ path: string[] }> };

export function GET(request: Request, context: Context) {
  return neonAuth().handler().GET(request, context);
}

export function POST(request: Request, context: Context) {
  return neonAuth().handler().POST(request, context);
}
