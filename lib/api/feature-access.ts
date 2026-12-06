import "server-only";
import { z } from "zod";
import { decideAccess, parseFeatureConfig, type Access, type FeatureConfig, type FeatureId } from "../../core/auth/feature-access";
import { neonAuth } from "../neon/server";

/** 기능별 서버 설정(환경변수 이름). 새 기능은 여기에 한 줄 */
const FEATURE_ENV: Record<FeatureId, { enabled: string; allowed: string }> = {
  repoCheck: { enabled: "REPO_CHECK_ENABLED", allowed: "REPO_CHECK_ALLOWED_USERS" },
  ai: { enabled: "AI_SUGGEST_ENABLED", allowed: "AI_SUGGEST_ALLOWED_USERS" },
};

export function featureConfig(feature: FeatureId, env: Record<string, string | undefined> = process.env): FeatureConfig {
  const names = FEATURE_ENV[feature];
  return parseFeatureConfig(env[names.enabled], env[names.allowed]);
}

// Neon Auth(Better Auth)의 연결된 계정 목록. 패키지 반환 타입이 any라 필요한 필드만 검증한다
const AccountsSchema = z.array(z.object({ providerId: z.string(), accountId: z.string() }).loose());

/**
 * 로그인한 사용자의 GitHub 숫자 id. Neon Auth 서버의 연결된 계정 목록(listAccounts)에서 providerId가 github인 항목의 accountId만 쓴다.
 * 이 값은 GitHub 로그인 때 GitHub가 준 id로 정해지고 사용자가 바꿀 수 없다. 이름 등 사용자가 바꿀 수 있는 값은 쓰지 않는다.
 * 확인하지 못하면 null(허용 안 함).
 */
export async function githubIdOf(): Promise<string | null> {
  try {
    const { data, error } = await neonAuth().listAccounts();
    const parsed = AccountsSchema.safeParse(data);
    if (error || !parsed.success) return null;
    const id = parsed.data.find((a) => a.providerId === "github")?.accountId;
    return id !== undefined && /^\d+$/.test(id) ? id : null;
  } catch {
    return null;
  }
}

/** 서버 라우트·서버 컴포넌트 공용(로그인한 요청 안에서 부른다). 꺼져 있거나 모두 허용("*")이면 인증 서버를 부르지 않는다 */
export async function checkFeature(feature: FeatureId, env: Record<string, string | undefined> = process.env): Promise<Access> {
  const config = featureConfig(feature, env);
  if (!config.enabled || config.allowAll) return decideAccess(config, null);
  return decideAccess(config, await githubIdOf());
}
