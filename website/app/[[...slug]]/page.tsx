import { DocsPage, DocsTitle, DocsBody } from "fumadocs-ui/layouts/docs/page";
import { ServerCodeBlock } from "fumadocs-ui/components/codeblock.rsc";
import Markdown from "react-markdown";
import gfm from "remark-gfm";
import slugify from "rehype-slug";
import GithubSlugger from "github-slugger";
import Link from "next/link";
import { notFound } from "next/navigation";
import { pages } from "../docs";
import Completion from "../completion";

export const dynamicParams = false;
export function generateStaticParams() {
  return pages.map((p) => ({ slug: p.id === "index" ? [] : [p.id] }));
}
type Props = { params: Promise<{ slug?: string[] }> };
async function getPage({ params }: Props) {
  const id = (await params).slug?.join("/") || "index";
  return pages.find((p) => p.id === id) ?? notFound();
}
export async function generateMetadata(props: Props) {
  return { title: (await getPage(props)).name };
}
export default async function Page(props: Props) {
  const { body, id } = await getPage(props);
  const slugger = new GithubSlugger();
  const toc = Array.from(
    body.matchAll(/^(#{2,3}) (.+)$/gm),
    ([, level, heading]) => {
      const title = heading.replaceAll("`", "");
      return {
        title,
        depth: level.length,
        url: "#" + slugger.slug(title),
      };
    },
  );
  return (
    <DocsPage toc={toc}>
      <DocsBody>
        <Markdown
          remarkPlugins={[gfm]}
          rehypePlugins={[slugify]}
          components={{
            h1: ({ children, id }) => <DocsTitle id={id}>{children}</DocsTitle>,
            a: ({ href = "", children }) => {
              if (href.startsWith("https:") || href.startsWith("#"))
                return <a href={href}>{children}</a>;
              const path = href
                .replace(/^\.\//, "")
                .replace(/\.md(?=#|$)/, "/");
              return <Link href={"/" + path}>{children}</Link>;
            },
            img: ({ src, alt }) => (
              // Animated Markdown demos have varying dimensions and must retain their original frames.
              // oxlint-disable-next-line nextjs/no-img-element
              <img src={"/autopilot.nvim/" + src} alt={alt} loading="lazy" />
            ),
            pre: ({ node }) => {
              const el = node?.children[0];
              if (el?.type !== "element") return null;
              const text = el.children[0];
              const lang = String(el.properties.className ?? "").replace(
                "language-",
                "",
              );
              return (
                <ServerCodeBlock
                  code={text?.type === "text" ? text.value.trimEnd() : ""}
                  lang={lang || "text"}
                />
              );
            },
            p: ({ children }) =>
              children === "AUTOPILOT_DEMO" ? (
                <Completion />
              ) : (
                <p>{children}</p>
              ),
            table: ({ children }) => (
              <div className="overflow-x-auto">
                <table
                  className={id === "configuration" ? "settings" : undefined}
                >
                  {children}
                </table>
              </div>
            ),
          }}
        >
          {body.replace("<Completion />", "AUTOPILOT_DEMO")}
        </Markdown>
      </DocsBody>
    </DocsPage>
  );
}
