import type { Note } from "./notes.ts";

function textOf(value: object, name: string): string {
  const found: unknown = Reflect.get(value, name);
  if (typeof found !== "string") {
    throw new TypeError(`a note's ${name} is no string`);
  }
  return found;
}

function noteOf(value: unknown): Note {
  if (typeof value !== "object" || value === null) {
    throw new TypeError("a note is no object");
  }
  return {
    id: textOf(value, "id"),
    title: textOf(value, "title"),
    summary: textOf(value, "summary"),
    image: "image" in value ? textOf(value, "image") : undefined,
    done: "done" in value && value.done === true,
  };
}

export async function fetchNotes(query: string): Promise<readonly Note[]> {
  const response = await fetch(`/api/notes?query=${encodeURIComponent(query)}`);
  if (!response.ok) {
    throw new Error(`the server answered ${String(response.status)}`);
  }
  const body: unknown = await response.json();
  if (!Array.isArray(body)) {
    throw new TypeError("the notes are no list");
  }
  return body.map(noteOf);
}

export async function saveTitle(id: string, title: string): Promise<void> {
  const response = await fetch(`/api/notes/${id}`, { method: "PUT", body: title });
  if (!response.ok) {
    throw new Error(`the server answered ${String(response.status)}`);
  }
}
