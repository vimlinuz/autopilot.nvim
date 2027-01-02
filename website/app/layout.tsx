import "./style.css";
import { DocsLayout } from "fumadocs-ui/layouts/docs";
import { tree } from "./docs";
import { RootProvider } from "fumadocs-ui/provider/next";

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
        <RootProvider search={{ enabled: false }}>
          <DocsLayout
            tree={tree}
            nav={{
              title: (
                <span className="flex items-center gap-2 font-mono">
                  <img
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
        </RootProvider>
      </body>
    </html>
  );
}
