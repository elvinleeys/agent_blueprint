import "server-only";
import { createNeonAuth } from "@neondatabase/auth/next/server";
import { fetchWithToken, NeonPostgrestClient } from "@neondatabase/postgrest-js";
import { z } from "zod";

/** Data API 클라이언트(PostgREST 형식: from().select().eq()…). lib/db 함수들이 받는 타입 */
export type Db = NeonPostgrestClient;

export type ServerUser = { id: string; email: string | null; name: string | null; image: string | null };

let instance: ReturnType<typeof createNeonAuth> | null = null;

/**
 * Neon Auth 서버 인스턴스(로그인 쿠키 읽기·갱신, Neon Auth 서버로 요청 전달).
 * 처음 쓸 때 만든다: createNeonAuth가 쿠키 비밀값(32자 이상)을 바로 검사하므로 모듈을 불러오기만 하는 빌드·테스트가 깨지지 않게 한다
 */
export function neonAuth() {
  instance ??= createNeonAuth({
    baseUrl: process.env.NEON_AUTH_BASE_URL!,
    cookies: { secret: process.env.NEON_AUTH_COOKIE_SECRET! },
  });
  return instance;
}

// 패키지(beta)의 서버 함수는 반환 타입이 any라서 받은 값을 여기서 검증한다
const SessionSchema = z.object({
  user: z.object({ id: z.uuid(), email: z.string().nullish(), name: z.string().nullish(), image: z.string().nullish() }),
});
const TokenSchema = z.object({ token: z.string().min(1) });

/** 로그인한 사용자. 로그인하지 않았거나 세션을 확인하지 못하면 null. getSession은 서명된 쿠키나 Neon Auth 서버로 확인한다 */
export async function getUser(): Promise<ServerUser | null> {
  const { data, error } = await neonAuth().getSession();
  if (error || !data) return null;
  const parsed = SessionSchema.safeParse(data);
  if (!parsed.success) return null;
  const u = parsed.data.user;
  return { id: u.id, email: u.email ?? null, name: u.name ?? null, image: u.image ?? null };
}

async function fetchToken(): Promise<string> {
  const { data, error } = await neonAuth().token();
  const parsed = TokenSchema.safeParse(data);
  if (error || !parsed.success) throw new Error("neon auth token unavailable");
  return parsed.data.token;
}

/**
 * 로그인 사용자의 JWT를 붙여 Data API를 부르는 클라이언트. RLS가 이 JWT의 사용자 기준으로 적용된다.
 * JWT는 첫 DB 요청 때 한 번만 받아 이 클라이언트(요청 하나) 안에서 다시 쓴다. 받지 못하면 DB 요청이 오류로 끝난다(lib/db가 사용자용 문구로 바꿈)
 */
export function createDb(): Db {
  let token: Promise<string> | null = null;
  return new NeonPostgrestClient({
    dataApiUrl: process.env.NEON_DATA_API_URL!,
    options: { global: { fetch: fetchWithToken(() => (token ??= fetchToken())) } },
  });
}
