import { describe, expect, it, vi } from "vitest";
import { checkFeature, featureConfig, githubIdOf } from "./feature-access";

vi.mock("server-only", () => ({}));
const listAccounts = vi.hoisted(() => vi.fn());
vi.mock("../neon/server", () => ({ neonAuth: () => ({ listAccounts }) }));

const ON = { REPO_CHECK_ENABLED: "true", REPO_CHECK_ALLOWED_USERS: "111,222" };

/** Neon Auth 서버의 연결된 계정 목록 응답 모양 */
const accounts = (list: { providerId: string; accountId: string }[], error: unknown = null) =>
  listAccounts.mockResolvedValue({ data: error ? null : list.map((a) => ({ id: "acc", userId: "uuid-1", ...a })), error });
const github = (id: string) => accounts([{ providerId: "github", accountId: id }]);

// 호출 기록은 vitest 기본 설정(clearMocks)이 테스트마다 지운다. 응답은 각 테스트가 정한다.
// (여기서 mockReset·mockClear를 직접 부르면 vitest 5.0.5에서 나중에 넣은 예외 구현이 테스트 실패로 새어 나왔다.
//  githubIdOf의 try/catch는 따로 재현해 정상임을 확인, 2026-12-06)

describe("기능별 환경변수", () => {
  it("repoCheck는 REPO_CHECK_ENABLED·REPO_CHECK_ALLOWED_USERS를 읽는다", () => {
    expect(featureConfig("repoCheck", ON)).toEqual({ enabled: true, allowedGithubIds: new Set(["111", "222"]) });
    expect(featureConfig("repoCheck", {}).enabled).toBe(false);
  });

  it("ai는 AI_SUGGEST_ENABLED·AI_SUGGEST_ALLOWED_USERS를 읽고, 기본은 꺼짐", () => {
    expect(featureConfig("ai", { AI_SUGGEST_ENABLED: "true", AI_SUGGEST_ALLOWED_USERS: "333" })).toEqual({ enabled: true, allowedGithubIds: new Set(["333"]) });
    expect(featureConfig("ai", {}).enabled).toBe(false);
  });

  it("기능마다 설정이 따로다: 저장소 검사를 켜고 허용해도 AI는 꺼져 있고, 그 반대도 같다", async () => {
    const both = { ...ON, AI_SUGGEST_ENABLED: "true", AI_SUGGEST_ALLOWED_USERS: "222" };
    github("111");
    expect(await checkFeature("repoCheck", ON)).toBe("allowed");
    expect(await checkFeature("ai", ON)).toBe("disabled");
    // AI 허용 목록(222)에는 없고 저장소 허용 목록(111·222)에는 있다
    expect(await checkFeature("ai", both)).toBe("not_allowed");
    github("222");
    expect(await checkFeature("ai", both)).toBe("allowed");
  });

  it("ai도 GitHub가 아닌 계정의 id가 허용 id와 같아도 GitHub 계정 id가 다르면 통과하지 못한다", async () => {
    const env = { AI_SUGGEST_ENABLED: "true", AI_SUGGEST_ALLOWED_USERS: "333" };
    accounts([{ providerId: "github", accountId: "999" }, { providerId: "credential", accountId: "333" }]);
    expect(await checkFeature("ai", env)).toBe("not_allowed");
  });
});

describe("GitHub id는 연결된 계정 목록의 github 항목에서만", () => {
  it("github 계정의 숫자 id를 쓴다", async () => {
    github("111");
    expect(await githubIdOf()).toBe("111");
  });

  it("다른 공급자 계정의 id가 허용 id여도 통과하지 못한다(github 항목 기준)", async () => {
    accounts([{ providerId: "credential", accountId: "111" }, { providerId: "github", accountId: "999" }]);
    expect(await githubIdOf()).toBe("999");
    expect(await checkFeature("repoCheck", ON)).toBe("not_allowed");
  });

  it("github 계정이 없거나 숫자가 아니거나 목록 조회가 실패하거나 응답 모양이 다르면 null → not_allowed", async () => {
    const cases = [
      () => accounts([]),
      () => accounts([{ providerId: "credential", accountId: "111" }]),
      () => accounts([{ providerId: "github", accountId: "abc" }]),
      () => accounts([], { message: "unauthorized", status: 401 }),
      () => listAccounts.mockResolvedValue({ data: { accounts: [{ providerId: "github", accountId: "111" }] }, error: null }),
    ];
    for (const setup of cases) {
      setup();
      expect(await githubIdOf()).toBeNull();
      expect(await checkFeature("repoCheck", ON)).toBe("not_allowed");
    }
    listAccounts.mockImplementation(async () => {
      throw new Error("network");
    });
    expect(await githubIdOf()).toBeNull();
  });
});

describe("checkFeature", () => {
  it("꺼져 있으면 인증 서버를 부르지 않고 disabled", async () => {
    github("111");
    expect(await checkFeature("repoCheck", {})).toBe("disabled");
    expect(listAccounts).not.toHaveBeenCalled();
  });

  it('목록이 "*"이면 인증 서버를 부르지 않고 allowed', async () => {
    expect(await checkFeature("repoCheck", { REPO_CHECK_ENABLED: "true", REPO_CHECK_ALLOWED_USERS: "*" })).toBe("allowed");
    expect(await checkFeature("ai", { AI_SUGGEST_ENABLED: "true", AI_SUGGEST_ALLOWED_USERS: "*" })).toBe("allowed");
    expect(listAccounts).not.toHaveBeenCalled();
  });

  it("켜져 있고 목록에 있으면 allowed", async () => {
    github("222");
    expect(await checkFeature("repoCheck", ON)).toBe("allowed");
  });
});
