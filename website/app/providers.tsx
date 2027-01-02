"use client";
import { createContext, useContext, useState } from "react";
import { RootProvider } from "fumadocs-ui/provider/next";
import {
  SearchDialog,
  SearchDialogContent,
  SearchDialogOverlay,
  SearchDialogInput,
  SearchDialogHeader,
  SearchDialogList,
  SearchDialogClose,
  SearchDialogIcon,
} from "fumadocs-ui/components/dialog/search";
import type { SharedProps } from "fumadocs-ui/contexts/search";

type Index = { name: string; url: string; body: string }[];
const Pages = createContext<Index>([]);
function Search(props: SharedProps) {
  const [search, onSearchChange] = useState("");
  const query = search.trim().toLowerCase();
  const items = useContext(Pages)
    .filter((p) => (p.name + " " + p.body).toLowerCase().includes(query))
    .sort(
      (a, b) =>
        Number(b.name.toLowerCase().includes(query)) -
        Number(a.name.toLowerCase().includes(query)),
    )
    .map(({ name, url }) => ({
      type: "page" as const,
      id: url,
      url,
      content: name,
    }));
  return (
    <SearchDialog {...props} search={search} onSearchChange={onSearchChange}>
      <SearchDialogOverlay />
      <SearchDialogContent>
        <SearchDialogHeader>
          <SearchDialogIcon />
          <SearchDialogInput />
          <SearchDialogClose />
        </SearchDialogHeader>
        <SearchDialogList items={items} />
      </SearchDialogContent>
    </SearchDialog>
  );
}
export default function Providers({
  index,
  children,
}: {
  index: Index;
  children: React.ReactNode;
}) {
  return (
    <Pages.Provider value={index}>
      <RootProvider search={{ SearchDialog: Search }}>{children}</RootProvider>
    </Pages.Provider>
  );
}
