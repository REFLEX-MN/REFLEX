import { Component, type ReactNode } from "react";
import { createRoot } from "react-dom/client";
import { BrowserRouter } from "react-router-dom";
import "./style.css";
import { App } from "./App";
import "./mobile.css";

async function service() {
  if (import.meta.env.VITE_STORE_MODE === "connected") return (await import("./connected")).connected();
  if (import.meta.env.VITE_STORE_MODE && import.meta.env.VITE_STORE_MODE !== "demo") throw Error("Unknown store mode");
  const {createDemoApi} = await import("./demo");
  const {samples} = await import("./sample");
  return createDemoApi(samples());
}

class StoreBoundary extends Component<{children:ReactNode}> {
  state = {failed:false};
  static getDerivedStateFromError() { return {failed:true}; }
  render() {
    return this.state.failed ? <main className="signin">
      <p role="alert">Хуудсыг харуулах боломжгүй байна.</p>
      <button className="secondary" onClick={() => location.reload()}>Дахин ачаалах</button>
    </main> : this.props.children;
  }
}

const root = createRoot(document.getElementById("root")!);
// The catalog checkbox and range values come directly from URL search params.
// Apply navigation synchronously so controlled inputs do not briefly revert.
service().then(api => root.render(<StoreBoundary><BrowserRouter useTransitions={false}><App api={api}/></BrowserRouter></StoreBoundary>))
  .catch(() => root.render(<p>Дэлгүүрийн тохиргоог шалгана уу.</p>));
