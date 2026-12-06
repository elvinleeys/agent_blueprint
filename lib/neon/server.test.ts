import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const auth = vi.hoisted(() => ({ getSession: vi.fn(), token: vi.fn() }));
vi.mock("@neondatabase/auth/next/server", () => ({ createNeonAuth: () => auth }));

const { createDb, getUser } = await import("./server");

const UID = "8f2c1a4e-3b6d-4e9f-a1c2-5d7e8f9a0b1c";
beforeEach(() => {
  auth.getSession.mockReset();
  auth.token.mockReset();
});

describe("getUser", () => {
  it("세션의 사용자 id·이메일·이름·사진을 돌려준다", async () => {
    auth.getSession.mockResolvedValue({ data: { session: { id: "s" }, user: { id: UID, email: "a@b.c", name: "kim", image: "https://x/y.png" } }, error: null });
    expect(await getUser()).toEqual({ id: UID, email: "a@b.c", name: "kim", image: "https://x/y.png" });
  });

  it("없는 필드는 null", async () => {
    auth.getSession.mockResolvedValue({ data: { session: {}, user: { id: UID } }, error: null });
    expect(await getUser()).toEqual({ id: UID, email: null, name: null, image: null });
  });

  it.each([
    ["오류", { data: null, error: { message: "x", status: 502 } }],
    ["세션 없음", { data: null, error: null }],
    ["비로그인 응답", { data: { session: null, user: null }, error: null }],
    ["사용자 id가 uuid가 아님(RLS 기준값으로 쓸 수 없음)", { data: { session: {}, user: { id: "not-a-uuid" } }, error: null }],
  ])("%s이면 null(로그인 안 한 것으로 처리)", async (_, result) => {
    auth.getSession.mockResolvedValue(result);
    expect(await getUser()).toBeNull();
  });
});

describe("createDb", () => {
  it("첫 DB 요청 때 JWT를 한 번 받아 Authorization에 붙이고, 같은 클라이언트 안에서는 다시 받지 않는다", async () => {
    auth.token.mockResolvedValue({ data: { token: "jwt-1" }, error: null });
    const seen: (string | null)[] = [];
    vi.stubGlobal("fetch", vi.fn(async (_url: string, init?: RequestInit) => {
      seen.push(new Headers(init?.headers).get("Authorization"));
      return new Response("[]", { status: 200, headers: { "Content-Type": "application/json" } });
    }));
    vi.stubEnv("NEON_DATA_API_URL", "https://data.example.test/neondb/rest/v1");
    const db = createDb();
    await db.from("projects").select("id");
    await db.from("projects").select("id");
    expect(seen).toEqual(["Bearer jwt-1", "Bearer jwt-1"]);
    expect(auth.token).toHaveBeenCalledTimes(1);
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it("JWT를 받지 못하면 DB를 부르지 않고 오류 결과가 된다(lib/db가 사용자용 문구로 바꿈)", async () => {
    auth.token.mockResolvedValue({ data: null, error: { message: "unauthorized", status: 401 } });
    const fetchSpy = vi.fn();
    vi.stubGlobal("fetch", fetchSpy);
    vi.stubEnv("NEON_DATA_API_URL", "https://data.example.test/neondb/rest/v1");
    const { error } = await createDb().from("projects").select("id");
    expect(error).not.toBeNull();
    expect(fetchSpy).not.toHaveBeenCalled();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });
});
