<script lang="ts">
  import { createDraft } from "./notes.svelte.ts";
  import type { Note } from "./notes.ts";

  interface Props {
    note: Note;
    position: number;
    label?: string;
    onsave: (id: string, title: string) => void;
    onremove: (id: string) => void;
  }

  let { note, position, label = "Title", onsave, onremove }: Props = $props();
  const draft = createDraft();
  const changed = $derived(draft.isChanged(note.title));
</script>

<li class={["row", note.done && "done"]}>
  <span>{position}. {note.title}</span>
  {#if note.image !== undefined}
    <img src={note.image} alt={note.title} />
  {/if}
  <label>
    {label}
    <input bind:this={draft.field} bind:value={draft.text} placeholder={note.title} />
  </label>
  <button
    type="button"
    disabled={!changed}
    onclick={() => {
      draft.save(note.id, onsave);
    }}>Save</button
  >
  <button
    type="button"
    onclick={() => {
      onremove(note.id);
    }}>Remove</button
  >
  <p>{note.summary}</p>
</li>

<style>
  .row {
    display: flex;
  }

  .done {
    opacity: 0.5;
  }
</style>
