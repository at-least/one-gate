import { readFileSync } from "node:fs"; import { compile } from "svelte/compiler";
const [x,y]=process.argv.slice(2).map(f=>compile(readFileSync(f,"utf8"),{generate:"client"}).js.code.split("\n").map(l=>l.trim()));
x.forEach((l,i)=>{ if(l!==y[i]) console.log(i,JSON.stringify(l),JSON.stringify(y[i])); });
