import { DocsPage, DocsTitle, DocsBody } from "fumadocs-ui/layouts/docs/page";
import components from "fumadocs-ui/mdx";
import { notFound } from "next/navigation";
import { source } from "../docs";
import Completion from "../completion";

export const dynamicParams = false;
export function generateStaticParams() {
  return source.generateParams();
}
type Props = { params: Promise<{ slug?: string[] }> };
async function getPage({ params }: Props) {
  return source.getPage((await params).slug) ?? notFound();
}
export async function generateMetadata(props: Props) {
  return { title: (await getPage(props)).data.title };
}
function Demo({ src, alt }: { src: string; alt: string }) {
  // Preserve the original animated frames.
  // oxlint-disable-next-line nextjs/no-img-element
  return <img src={"/autopilot.nvim/demos/" + src} alt={alt} loading="lazy" />;
}
export default async function Page(props: Props) {
  const { data, slugs } = await getPage(props);
  const Content = data.body;
  return (
    <DocsPage toc={data.toc}>
      <DocsBody>
        <Content
          components={{
            ...components,
            Completion,
            Demo,
            h1: DocsTitle,
            table: (props: React.ComponentProps<"table">) => (
              <components.table
                {...props}
                className={
                  slugs[0] === "configuration" ? "settings" : undefined
                }
              />
            ),
          }}
        />
      </DocsBody>
    </DocsPage>
  );
}
