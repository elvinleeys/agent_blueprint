import { fileURLToPath } from "node:url";
import { configDefaults, defineConfig } from "vitest/config";

// tsconfig의 "@/*" 경로 별칭을 테스트에서도 쓴다(컴포넌트 렌더링 스모크 테스트가 "@/..." import를 따라간다)
export default defineConfig({
  resolve: { alias: { "@": fileURLToPath(new URL(".", import.meta.url)) } },
  // .claude/hooks의 보호 훅 시험도 함께 돌린다(점으로 시작하는 폴더라 기본 대상에서 빠진다)
  test: {
    include: [...configDefaults.include, ".claude/hooks/**/*.test.mjs"],
    // @neondatabase/auth는 "next/headers"를 확장자 없이 불러와 Node가 직접 풀지 못한다. vitest가 변환하게 해서 이 모듈을 거치는 테스트가 열리게 한다
    server: { deps: { inline: ["@neondatabase/auth"] } },
  },
});
