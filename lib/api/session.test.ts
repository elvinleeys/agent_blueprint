import { beforeEach, describe, expect, it, vi } from "vitest";
import { createDb, getUser } from "../neon/server";
import { requireSession } from "./session";

vi.mock("server-only", () => ({}));
vi.mock("../neon/server", () => ({ getUser: vi.fn(), createDb: vi.fn() }));

const db = { from: vi.fn() };
beforeEach(() => {
  vi.mocked(getUser).mockReset();
  vi.mocked(createDb).mockReset().mockReturnValue(db as never);
  vi.spyOn(console, "error").mockImplementation(() => {});
});

describe("requireSession", () => {
  it("로그인되어 있으면 클라이언트와 사용자 id를 돌려준다", async () => {
    vi.mocked(getUser).mockResolvedValue({ id: "u1", email: null, name: null, image: null });
    const s = await requireSession();
    expect(s).toMatchObject({ ok: true, userId: "u1" });
    if (s.ok) expect(s.db).toBe(db);
  });

  it("세션이 없으면 401 JSON이고 DB 클라이언트를 만들지 않는다", async () => {
    vi.mocked(getUser).mockResolvedValue(null);
    const s = await requireSession();
    expect(s.ok).toBe(false);
    if (!s.ok) {
      expect(s.response.status).toBe(401);
      expect((await s.response.json()).error.code).toBe("unauthorized");
    }
    expect(createDb).not.toHaveBeenCalled();
  });

  it("예외가 나면 500이고 원본 문구를 노출·로그하지 않는다", async () => {
    vi.mocked(getUser).mockRejectedValue(new Error("secret detail"));
    const s = await requireSession();
    expect(s.ok).toBe(false);
    if (!s.ok) {
      expect(s.response.status).toBe(500);
      expect(JSON.stringify(await s.response.json())).not.toContain("secret detail");
    }
    expect(vi.mocked(console.error).mock.calls.flat().join(" ")).not.toContain("secret detail");
  });
});
