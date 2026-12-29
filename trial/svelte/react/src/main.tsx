import "./app.css";
import { createRoot } from "react-dom/client";
import { App } from "./App.tsx";

const target = document.querySelector("#app");
if (target === null) {
  throw new Error("index.html holds no element #app");
}
createRoot(target).render(<App />);
