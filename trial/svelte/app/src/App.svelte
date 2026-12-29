<script lang="ts">
  import { onMount } from "svelte";
  import NoteRow from "./NoteRow.svelte";
  import { createNotes } from "./notes.svelte.ts";
  import type { Filter } from "./notes.ts";

  const filters: readonly Filter[] = ["all", "open", "done"];
  const list = createNotes();
  let query = $state("");

  onMount(() => {
    list.load("");
  });
</script>

{#snippet empty(text: string)}
  <p>{text}</p>
{/snippet}

<div class="page">
  <h1>Notes ({list.count})</h1>
  <form
    onsubmit={(event) => {
      event.preventDefault();
      list.load(query);
    }}
  >
    <input type="search" aria-label="Search" bind:value={query} />
    <button type="submit" disabled={list.saving}>Search</button>
  </form>
  <select aria-label="Filter" bind:value={list.filter}>
    {#each filters as filter (filter)}
      <option value={filter}>{filter}</option>
    {/each}
  </select>
  {#if list.failure !== undefined}
    <p class="failure" role="alert">{list.failure}</p>
  {/if}
  <ul>
    {#each list.notes as note, index (note.id)}
      <NoteRow
        {note}
        position={index + 1}
        onsave={list.save}
        onremove={(id) => {
          list.dispatch({ kind: "removed", id });
        }}
      />
    {:else}
      {@render empty("No notes")}
    {/each}
  </ul>
</div>
