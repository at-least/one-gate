import { useRef, useState } from "react";
import { fetchNotes, saveTitle } from "./api.ts";
import { type Action, type Filter, type Note, reduce, shown } from "./notes.ts";

export interface NotesState {
  readonly notes: readonly Note[];
  readonly count: number;
  readonly failure: string | undefined;
  readonly saving: boolean;
  readonly filter: Filter;
  setFilter: (filter: Filter) => void;
  dispatch: (action: Action) => void;
  load: (query: string) => void;
  save: (id: string, title: string) => void;
}

export function useNotes(): NotesState {
  const [notes, setNotes] = useState<readonly Note[]>([]);
  const [failure, setFailure] = useState<string | undefined>(undefined);
  const [saving, setSaving] = useState(false);
  const [filter, setFilter] = useState<Filter>("all");
  const latest = useRef(0);
  const busy = useRef(false);

  function dispatch(action: Action): void {
    setNotes((before) => reduce(before, action));
  }

  async function run(work: () => Promise<void>): Promise<void> {
    busy.current = true;
    setSaving(true);
    try {
      await work();
      setFailure(undefined);
    } catch (error) {
      setFailure(error instanceof Error ? error.message : String(error));
    } finally {
      busy.current = false;
      setSaving(false);
    }
  }

  return {
    notes: shown(notes, filter),
    count: notes.length,
    failure,
    saving,
    filter,
    setFilter,
    dispatch,
    load(query: string): void {
      latest.current += 1;
      const turn = latest.current;
      void run(async () => {
        const loaded = await fetchNotes(query);
        if (turn === latest.current) {
          dispatch({ kind: "loaded", notes: loaded });
        }
      });
    },
    save(id: string, title: string): void {
      if (busy.current) {
        return;
      }
      void run(async () => {
        await saveTitle(id, title);
        dispatch({ kind: "renamed", id, title });
      });
    },
  };
}
