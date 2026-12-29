export interface Note {
  readonly id: string;
  readonly title: string;
  readonly summary: string;
  readonly image: string | undefined;
  readonly done: boolean;
}

export type Filter = "all" | "open" | "done";

export const filters: readonly Filter[] = ["all", "open", "done"];

export type Action =
  | { readonly kind: "loaded"; readonly notes: readonly Note[] }
  | { readonly kind: "renamed"; readonly id: string; readonly title: string }
  | { readonly kind: "removed"; readonly id: string };

export function reduce(notes: readonly Note[], action: Action): readonly Note[] {
  switch (action.kind) {
    case "loaded":
      return action.notes;
    case "renamed":
      return notes.map((note) => (note.id === action.id ? { ...note, title: action.title } : note));
    case "removed":
      return notes.filter((note) => note.id !== action.id);
  }
}

export function shown(notes: readonly Note[], filter: Filter): readonly Note[] {
  switch (filter) {
    case "all":
      return notes;
    case "open":
      return notes.filter((note) => !note.done);
    case "done":
      return notes.filter((note) => note.done);
  }
}
