// One scripted session of a user, with the server stubbed: what the page showed after each step, and each request sent.
(() => {
  const told = [];
  const say = (line) => told.push(line);
  addEventListener("error", (e) => say(`ERROR ${String(e.message).split("\n")[0]}`));
  addEventListener("unhandledrejection", (e) => say(`UNHANDLED ${String(e.reason).split("\n")[0]}`));
  const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
  const note = (id, title, done) => ({ id, title, summary: `<b>${title}</b>`, image: "data:,", done });
  let sent = 0;
  let listeners = 0;
  let timers = 0;
  for (const target of [window, document]) {
    const add = target.addEventListener.bind(target);
    const remove = target.removeEventListener.bind(target);
    target.addEventListener = (...words) => { listeners += 1; add(...words); };
    target.removeEventListener = (...words) => { listeners -= 1; remove(...words); };
  }
  const start = window.setInterval.bind(window);
  const stop = window.clearInterval.bind(window);
  window.setInterval = (...words) => { timers += 1; return start(...words); };
  window.clearInterval = (id) => { timers -= 1; stop(id); };
  window.fetch = async (url, options) => {
    sent += 1;
    if (sent > 60) return new Promise(() => {});
    say(`SENT ${options?.method ?? "GET"} ${url} ${options?.body ?? ""}`);
    await sleep(url.includes("slow") ? 200 : 20);
    if (options?.method === "PUT") return new Response("{}");
    const all = [note("a", "one", false), note("b", "two", true), note("c", "three", false)];
    const list = url.includes("slow") ? [note("s", "slow answer", false)] : url.includes("fast") ? [note("f", "fast answer", false)] : all;
    return new Response(JSON.stringify(list));
  };
  const one = (query) => document.querySelector(query);
  const all = (query) => [...document.querySelectorAll(query)];
  const type = (field, text) => {
    if (!field) return say("no such field");
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, "value").set.call(field, text);
    field.dispatchEvent(new Event("input", { bubbles: true }));
  };
  const press = (row, text) => {
    const button = [...(all("li")[row]?.querySelectorAll("button") ?? [])].find((b) => b.textContent.trim() === text);
    if (button) button.click(); else say(`no button ${text}`);
  };
  const row = (li) => [
    li.querySelector("span")?.textContent.trim().replace(/\s+/g, " "),
    `[${li.querySelector("input")?.value}]`,
    li.querySelector("button")?.disabled ? "off" : "on",
    `alt:${li.querySelector("img")?.getAttribute("alt") ?? "none"}`,
    li.querySelector("b") ? "BOLD" : "",
  ].join(" ");
  const show = (step) => say(`${step}: ${one("h1")?.textContent} | ${all("li").map(row).join(" ; ")} | search ${one("form button")?.disabled ? "off" : "on"} | ${all("p").map((p) => p.textContent).join(",")}`);
  addEventListener("load", async () => {
    await sleep(150);
    if (all("li").length === 0) {
      say("nothing is listed yet: searches for all");
      one("form")?.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
      await sleep(100);
    }
    show("opened");
    type(all("li input")[0], "ONE");
    await sleep(30);
    show("typed in row 1");
    press(0, "Save");
    await sleep(10);
    show("while it saves");
    await sleep(110);
    show("saved row 1");
    type(all("li input")[1], "draft of two");
    await sleep(30);
    press(0, "Remove");
    await sleep(60);
    show("removed row 1");
    type(all("li input")[1], "THREE");
    await sleep(30);
    press(1, "Save");
    press(1, "Save");
    await sleep(120);
    show("pressed save twice");
    const form = one("form");
    const search = () => form?.dispatchEvent(new Event("submit", { bubbles: true, cancelable: true }));
    type(one("input[type=search]"), "slow");
    await sleep(10);
    search();
    await sleep(20);
    type(one("input[type=search]"), "fast");
    await sleep(10);
    search();
    await sleep(400);
    show("searched slow, then fast");
    say(`left: ${listeners} listeners, ${timers} timers, ${sent > 60 ? "requests without end" : `${sent} requests`}`);
    const out = document.createElement("pre");
    out.id = "told";
    out.textContent = told.join("\n");
    document.body.append(out);
  });
})();
