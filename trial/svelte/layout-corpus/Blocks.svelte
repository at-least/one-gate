<script lang="ts" module>
  export interface Entry { id: string; tags: string[] }
</script>
<script lang="ts" generics="T extends Entry">
  import { slide } from "svelte/transition";
  import type { Snippet } from "svelte";
  let { entries, row, children }: { entries: T[]; row?: Snippet<[T, number]>; children: Snippet } = $props();
  const total = $derived.by(() => { let n = 0; for (const e of entries) { n += e.tags.length } return n });
  const draw = (node: HTMLElement) => { node.title = "x"; return () => {} };
</script>

<svelte:window onkeydown={(event) => { if (event.key === "Escape") { console.log("closed") } }} />
<svelte:head><title>{total}</title></svelte:head>

{#key total}<b transition:slide={{ duration: 200 }}>{total}</b>{/key}
{#each entries as { id, tags }, i (id)}
{@const joined = tags.join(", ")}
<p class="a {i % 2 === 0 ? 'even' : 'odd'} long long long long long long long long" style:color={i ? "red" : undefined} {@attach draw}>{joined} <a href="/x/{id}">go</a>, <em>then</em>.</p>
{:else}<p>none</p>{/each}
{#await Promise.resolve(1)}<i>wait</i>{:then value}<i>{value}</i>{:catch error}<i>{error.message}</i>{/await}
{#if total > 1 && entries.length > 0 && entries.some((entry) => entry.tags.includes("a very long tag indeed"))}{@render children()}{:else if row && entries[0]}{@render row(entries[0], 0)}{/if}
<pre>
  kept   as   it is {total}
</pre>
<textarea>
 a
</textarea>
<span>a</span><span>b</span> <span>c</span>

<style>
  p { color: red; &:hover { color: blue } }
  :global(.outer) .inner{margin:0}
</style>
