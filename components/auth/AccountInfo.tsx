import { redirect } from "next/navigation";
import { connection } from "next/server";
import { getUser } from "../../lib/neon/server";
import LogoutButton from "./LogoutButton";

// 세션을 읽으므로 호출하는 쪽에서 Suspense로 감싼다. Proxy를 거치지 않은 경우를 대비해 여기서도 확인한다
export default async function AccountInfo() {
  // 세션 확인이 요청 시점의 쿠키·시각에 달려 있으므로, 요청 시점에 렌더링되도록 먼저 connection()을 부른다(Next.js 16 Cache Components)
  await connection();
  const user = await getUser();
  if (!user) redirect("/?next=%2Faccount");

  return (
    <div className="flex flex-col items-center gap-4">
      <h1 className="text-2xl font-bold">계정</h1>
      <dl>
        <dt className="font-semibold">이메일</dt>
        <dd>{user.email ?? "-"}</dd>
        <dt className="mt-2 font-semibold">GitHub 이름</dt>
        <dd>{user.name ?? "-"}</dd>
      </dl>
      <LogoutButton />
    </div>
  );
}
