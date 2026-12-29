import { type ReactElement, useState } from "react";
import { NoteRow } from "./NoteRow.tsx";
import { useNotes } from "./useNotes.ts";

export function App(): ReactElement {
  const list = useNotes();
  const [query, setQuery] = useState("");

  return (
    <div className="page">
      <h1>Notes ({list.count})</h1>
      <form
        onSubmit={(event) => {
          event.preventDefault();
          list.load(query);
        }}
      >
        <input
          type="search"
          aria-label="Search"
          value={query}
          onChange={(event) => {
            setQuery(event.target.value);
          }}
        />
        <button type="submit" disabled={list.saving}>
          Search
        </button>
      </form>
      {list.failure !== undefined && (
        <p className="failure" role="alert">
          {list.failure}
        </p>
      )}
      <ul>
        {list.notes.map((note, index) => (
          <NoteRow
            key={note.id}
            note={note}
            position={index + 1}
            onsave={list.save}
            onremove={(id) => {
              list.dispatch({ kind: "removed", id });
            }}
          />
        ))}
      </ul>
    </div>
  );
}
