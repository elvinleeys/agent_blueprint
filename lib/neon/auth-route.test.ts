import { describe, expect, it, vi } from "vitest";

vi.mock("server-only", () => ({}));
const createNeonAuth = vi.hoisted(() => vi.fn(() => ({ handler: () => ({ GET: () => "get", POST: () => "post" }) })));
vi.mock("@neondatabase/auth/next/server", () => ({ createNeonAuth }));

// Vercel 빌드는 환경변수 없이 라우트 모듈을 불러온다. 불러올 때 Neon Auth를 만들면 빌드가 실패했다(2026-12-06)
describe("/api/auth/[...path]", () => {
  it("모듈을 불러올 때는 Neon Auth를 만들지 않고, 요청 때 만든다", async () => {
    const route = await import("../../app/api/auth/[...path]/route");
    expect(createNeonAuth).not.toHaveBeenCalled();
    const context = { params: Promise.resolve({ path: ["get-session"] }) };
    expect(route.GET(new Request("http://localhost/api/auth/get-session"), context)).toBe("get");
    expect(createNeonAuth).toHaveBeenCalledTimes(1);
  });
});
