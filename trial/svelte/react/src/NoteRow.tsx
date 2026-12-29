import { type ReactElement, useRef, useState } from "react";
import type { Note } from "./notes.ts";

interface Props {
  note: Note;
  position: number;
  label?: string;
  onsave: (id: string, title: string) => void;
  onremove: (id: string) => void;
}

export function NoteRow({ note, position, label = "Title", onsave, onremove }: Props): ReactElement {
  const [draft, setDraft] = useState("");
  const field = useRef<HTMLInputElement>(null);
  const changed = draft !== "" && draft !== note.title;

  function save(): void {
    onsave(note.id, draft);
    setDraft("");
    field.current?.focus();
  }

  return (
    <li className={note.done ? "row done" : "row"}>
      <span>
        {position}. {note.title}
      </span>
      {note.image !== undefined && <img src={note.image} alt={note.title} />}
      <label>
        {label}
        <input
          ref={field}
          value={draft}
          placeholder={note.title}
          onChange={(event) => {
            setDraft(event.target.value);
          }}
        />
      </label>
      <button type="button" disabled={!changed} onClick={save}>
        Save
      </button>
      <button
        type="button"
        onClick={() => {
          onremove(note.id);
        }}
      >
        Remove
      </button>
      <p>{note.summary}</p>
    </li>
  );
}
