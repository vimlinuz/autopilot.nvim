import Image from "next/image";
import "./style.css";
import { DocsLayout } from "fumadocs-ui/layouts/docs";
import { source } from "./docs";
import Providers from "./providers";
import ThemeToggle from "./theme-toggle";

export const metadata = {
  icons: { icon: "/autopilot.nvim/mark.svg" },
  title: { default: "autopilot.nvim", template: "%s · autopilot.nvim" },
  description:
    "Inline AI completions for Neovim with Ollama and hosted models.",
};
export default function Layout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" suppressHydrationWarning>
      <body>
        <Providers
          index={source.getPages().map(({ data, url }) => ({
            name: data.title,
            url,
            body: [
              ...data.structuredData.headings,
              ...data.structuredData.contents,
            ]
              .map((item) => item.content)
              .join(" "),
          }))}
        >
          <DocsLayout
            tree={source.pageTree}
            themeSwitch={{ enabled: false }}
            nav={{
              children: <ThemeToggle />,
              title: (
                <span className="flex items-center gap-2 font-mono">
                  <Image
                    width="26"
                    height="26"
                    src="/autopilot.nvim/mark.svg"
                    alt=""
                  />
                  autopilot.nvim
                </span>
              ),
            }}
            githubUrl="https://github.com/vimlinuz/autopilot.nvim"
          >
            {children}
          </DocsLayout>
        </Providers>
      </body>
    </html>
  );
}
