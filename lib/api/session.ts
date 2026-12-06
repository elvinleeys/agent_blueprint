import "server-only";
import { internalError, unauthorized } from "../ai/draft-http";
import { createDb, getUser, type Db } from "../neon/server";
import { respond } from "./http";

export type Session = { ok: true; db: Db; userId: string } | { ok: false; response: Response };

/** 모든 API 라우트의 첫 단계. 로그인을 확인하고, 없으면 401 응답을 돌려준다 */
export async function requireSession(): Promise<Session> {
  try {
    const user = await getUser();
    if (!user) return { ok: false, response: respond(unauthorized()) };
    return { ok: true, db: createDb(), userId: user.id };
  } catch (e) {
    console.error("session check failed:", e instanceof Error ? e.name : "unknown error");
    return { ok: false, response: respond(internalError()) };
  }
}
