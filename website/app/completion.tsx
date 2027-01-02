"use client";
import { useState } from "react";

const suggestion = "  local result = x * 2\n  return result\nend";
const actions: Record<string, string> = {
  w: "Word",
  l: "Line",
  a: "Accept all",
  e: "Dismiss",
};
const button =
  "min-h-11 px-3 text-sm font-medium enabled:hover:bg-white/10 disabled:opacity-50 focus-visible:outline-2 -outline-offset-2 focus-visible:outline-emerald-300";

export default function Completion() {
  const [count, setCount] = useState(0);
  const [dismissed, setDismissed] = useState(false);
  const pending = dismissed ? "" : suggestion.slice(count);
  function act(key: string) {
    if (!pending) return;
    if (key === "e") {
      setDismissed(true);
      return;
    }
    const part =
      key === "w"
        ? pending.match(/^\s*\S+/)?.[0]
        : key === "l"
          ? pending.match(/^[^\n]*\n/)?.[0]
          : pending;
    setCount(count + (part ?? pending).length);
  }
  function handleShortcut(e: React.KeyboardEvent<HTMLButtonElement>) {
    if (e.altKey && Object.hasOwn(actions, e.key)) {
      e.preventDefault();
      act(e.key);
    }
  }
  return (
    <section
      aria-label="Lua completion simulator"
      className="not-prose my-6 overflow-hidden rounded-xl bg-[#202c35] text-slate-100"
    >
      <header className="flex items-center justify-between pl-5">
        <span className="font-mono text-sm">double.lua</span>
        <button
          className={button}
          onKeyDown={handleShortcut}
          onClick={() => {
            setDismissed(false);
            setCount(0);
          }}
        >
          ↺ Reset
        </button>
      </header>
      <div className="flex overflow-x-auto bg-[#151d24] py-6 font-mono text-xs leading-6 sm:text-sm sm:leading-7">
        <div className="select-none px-3 text-slate-400 sm:px-5" aria-hidden>
          1<br />2<br />3<br />4
        </div>
        <div className="whitespace-pre">
          <span className="text-purple-300">local function </span>
          <span className="text-sky-300">double</span>(x)
          <br />
          {suggestion.slice(0, count)}
          <span className="border-l-2 border-emerald-300 text-slate-400">
            {pending}
          </span>
        </div>
      </div>
      <div className="flex items-center gap-3 bg-[#303f49] font-mono text-xs">
        <strong className="bg-emerald-300 px-4 py-1 text-slate-950">
          INSERT
        </strong>
        <span aria-live="polite">
          {pending ? "Suggestion" : dismissed ? "Dismissed" : "Accepted"}
        </span>
        <span className="ml-auto mr-4">lua</span>
      </div>
      <div className="grid grid-cols-2 sm:grid-cols-4">
        {Object.entries(actions).map(([key, label]) => (
          <button
            className={button}
            onKeyDown={handleShortcut}
            key={key}
            aria-keyshortcuts={`Alt+${key}`}
            disabled={!pending}
            onClick={() => act(key)}
          >
            {label} <kbd className="text-xs text-emerald-200">Alt-{key}</kbd>
          </button>
        ))}
      </div>
    </section>
  );
}
