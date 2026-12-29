import { onMount } from "svelte";
import { fetchNotes, saveTitle } from "./api.ts";
import { type Action, type Filter, type Note, reduce, shown } from "./notes.ts";

export interface NotesState {
  readonly notes: readonly Note[];
  readonly count: number;
  readonly failure: string | undefined;
  readonly saving: boolean;
  filter: Filter;
  dispatch: (action: Action) => void;
  load: (query: string) => void;
  save: (id: string, title: string) => void;
}

export function createNotes(): NotesState {
  let notes = $state.raw<readonly Note[]>([]);
  let failure = $state<string | undefined>(undefined);
  let saving = $state(false);
  let filter = $state<Filter>("all");
  let latest = 0;
  const visible = $derived(shown(notes, filter));

  function dispatch(action: Action): void {
    notes = reduce(notes, action);
  }

  async function run(work: () => Promise<void>): Promise<void> {
    saving = true;
    try {
      await work();
      failure = undefined;
    } catch (error) {
      failure = error instanceof Error ? error.message : String(error);
    } finally {
      saving = false;
    }
  }

  return {
    get notes(): readonly Note[] {
      return visible;
    },
    get count(): number {
      return notes.length;
    },
    get failure(): string | undefined {
      return failure;
    },
    get saving(): boolean {
      return saving;
    },
    get filter(): Filter {
      return filter;
    },
    set filter(next: Filter) {
      filter = next;
    },
    dispatch,
    load(query: string): void {
      latest += 1;
      const turn = latest;
      void run(async () => {
        const loaded = await fetchNotes(query);
        if (turn === latest) {
          dispatch({ kind: "loaded", notes: loaded });
        }
      });
    },
    save(id: string, title: string): void {
      if (saving) {
        return;
      }
      void run(async () => {
        await saveTitle(id, title);
        dispatch({ kind: "renamed", id, title });
      });
    },
  };
}

export interface PageState {
  readonly list: NotesState;
  query: string;
  search: (event: SubmitEvent) => void;
}

export function createPage(): PageState {
  const list = createNotes();
  let query = $state("");
  onMount(() => {
    list.load("");
  });
  return {
    list,
    get query(): string {
      return query;
    },
    set query(next: string) {
      query = next;
    },
    search(event: SubmitEvent): void {
      event.preventDefault();
      list.load(query);
    },
  };
}

export interface DraftState {
  text: string;
  field: HTMLInputElement | undefined;
  isChanged: (title: string) => boolean;
  save: (id: string, onsave: (id: string, title: string) => void) => void;
}

export function createDraft(): DraftState {
  let text = $state("");
  let field = $state<HTMLInputElement>();
  return {
    get text(): string {
      return text;
    },
    set text(next: string) {
      text = next;
    },
    get field(): HTMLInputElement | undefined {
      return field;
    },
    set field(next: HTMLInputElement | undefined) {
      field = next;
    },
    isChanged(title: string): boolean {
      return text !== "" && text !== title;
    },
    save(id: string, onsave: (id: string, title: string) => void): void {
      onsave(id, text);
      text = "";
      field?.focus();
    },
  };
}
