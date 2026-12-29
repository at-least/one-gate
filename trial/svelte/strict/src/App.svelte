<script lang="ts">
  import NoteRow from "./NoteRow.svelte";
  import { createPage } from "./notes.svelte.ts";
  import { filters } from "./notes.ts";

  const page = createPage();
</script>

{#snippet empty(text: string)}
  <p>{text}</p>
{/snippet}

<div class="page">
  <h1>Notes ({page.list.count})</h1>
  <form
    onsubmit={(event) => {
      page.search(event);
    }}
  >
    <input type="search" aria-label="Search" bind:value={page.query} />
    <button type="submit" disabled={page.list.saving}>Search</button>
  </form>
  <select aria-label="Filter" bind:value={page.list.filter}>
    {#each filters as filter (filter)}
      <option value={filter}>{filter}</option>
    {/each}
  </select>
  {#if page.list.failure !== undefined}
    <p class="failure" role="alert">{page.list.failure}</p>
  {/if}
  <ul>
    {#each page.list.notes as note, index (note.id)}
      <NoteRow
        {note}
        position={index + 1}
        onsave={page.list.save}
        onremove={(id) => {
          page.list.dispatch({ kind: "removed", id });
        }}
      />
    {:else}
      {@render empty("No notes")}
    {/each}
  </ul>
</div>
