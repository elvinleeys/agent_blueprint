import { redirect } from "next/navigation";
import { connection } from "next/server";
import { listProjects } from "../../lib/db/projects";
import { createDb, getUser } from "../../lib/neon/server";
import NewProjectForm from "./NewProjectForm";
import ProjectList from "./ProjectList";

// 세션을 읽으므로 호출하는 쪽에서 Suspense로 감싼다. Proxy를 거치지 않은 경우를 대비해 여기서도 확인한다
export default async function ProjectsContent() {
  // 세션 확인이 요청 시점의 쿠키·시각에 달려 있으므로, 요청 시점에 렌더링되도록 먼저 connection()을 부른다(Next.js 16 Cache Components)
  await connection();
  if (!(await getUser())) redirect("/?next=%2Fprojects");

  const projects = await listProjects(createDb());
  return (
    <div className="flex flex-col gap-8">
      <section aria-labelledby="new-project">
        <h2 id="new-project" className="mb-3 text-lg font-semibold text-foreground">
          새 프로젝트
        </h2>
        <NewProjectForm />
      </section>
      <section aria-labelledby="my-projects">
        <h2 id="my-projects" className="mb-3 text-lg font-semibold text-foreground">
          내 프로젝트
        </h2>
        {projects.ok ? (
          <ProjectList projects={projects.data} />
        ) : (
          <p role="alert" className="text-sm text-destructive">
            {projects.message}
          </p>
        )}
      </section>
    </div>
  );
}
