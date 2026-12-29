import { test, expect } from "bun:test";
import {
  initialState,
  formatTargetPill,
  applySessionMeta,
  setActiveSession,
  renderCompletions,
  handleWsEvent,
  submitCaptureForm,
  buildCommanderItems
} from "../../assets/dist/capture-app.mjs";
import {
  nodeMatches,
  filterTree,
  renderTaskExplorer,
  appendOrgTextWithLinks,
  resolveOrgLinkHref
} from "../../assets/dist/tasks.mjs";
import { buildFormPayload, formElements, seedForm, readFormValues } from "../../assets/dist/form.mjs";

function makeFakeElement(tag = "div") {
  const attrs = new Map();
  const listeners = new Map();
  const styleMap = new Map();
  let textVal = "";
  const el = {
    tagName: tag.toUpperCase(),
    className: "",
    get textContent() { return textVal; },
    set textContent(v) {
      textVal = v == null ? "" : String(v);
      if (textVal === "") el.children.length = 0;
    },
    value: "",
    type: "",
    hidden: false,
    disabled: false,
    scrollTop: 0,
    scrollHeight: 0,
    focused: false,
    children: [],
    style: {
      setProperty(k, v) { styleMap.set(k, v); },
      getPropertyValue(k) { return styleMap.get(k) || ""; }
    },
    setAttribute(k, v) { attrs.set(k, String(v)); },
    getAttribute(k) { return attrs.get(k) ?? null; },
    appendChild(child) { el.children.push(child); return child; },
    addEventListener(type, fn) {
      if (!listeners.has(type)) listeners.set(type, []);
      listeners.get(type).push(fn);
    },
    click() {
      for (const fn of listeners.get("click") || []) fn({});
    },
    focus() { el.focused = true; }
  };
  return el;
}

function makeFakeDoc(idMap = {}) {
  return {
    getElementById(id) { return idMap[id] ?? null; },
    createElement(tag) { return makeFakeElement(tag); },
    createTextNode(text) { return { nodeType: 3, textContent: String(text) }; }
  };
}

test("initial state defaults to shell tab and all filter", () => {
  const st = initialState();
  expect(st.tab).toBe("shell");
  expect(st.filter).toBe("all");
  expect(st.template).toBe("task");
});

test("formats target pill with basename, headline, and template", () => {
  expect(formatTargetPill("/home/u/agentic.org", "Tasks", "task"))
    .toBe("agentic.org:Tasks [task]");
  expect(formatTargetPill("", "", "note"))
    .toBe("none [note]");
});

test("filters nested task tree preserving matching ancestors", () => {
  const tree = [
    {
      title: "Projects",
      todo: "",
      tags: [],
      body: "",
      sessionCaptured: false,
      children: [
        { title: "Write tests", todo: "TODO", tags: ["dev"], body: "", sessionCaptured: true, children: [] },
        { title: "Ship release", todo: "DONE", tags: ["ops"], body: "", sessionCaptured: false, children: [] }
      ]
    }
  ];
  expect(nodeMatches(tree[0].children[0], "TODO", "tests")).toBe(true);
  expect(nodeMatches(tree[0].children[1], "TODO", "")).toBe(false);
  const captured = filterTree(tree, "captured", "");
  expect(captured.length).toBe(1);
  expect(captured[0].children.length).toBe(1);
  expect(captured[0].children[0].title).toBe("Write tests");
});

test("validates and builds form payloads", () => {
  expect(buildFormPayload({ title: "   " }, "s1").error).toBe("Title is required.");
  const payload = buildFormPayload(
    { title: "  Fix bug ", template: "task", file: " /tmp/a.org ", headline: " Tasks ", body: "details" },
    "orgx-1"
  );
  expect(payload).toEqual({
    session: "orgx-1",
    title: "Fix bug",
    template: "task",
    file: "/tmp/a.org",
    headline: "Tasks",
    body: "details"
  });
});

test("seedForm ignores undefined values and reuses formElements", () => {
  const titleEl = makeFakeElement("input");
  const tplEl = makeFakeElement("select");
  const fileEl = makeFakeElement("input");
  const hlEl = makeFakeElement("input");
  const bodyEl = makeFakeElement("textarea");
  titleEl.value = "Old title";
  tplEl.value = "note";
  fileEl.value = "/tmp/keep.org";
  hlEl.value = "Existing";
  bodyEl.value = "keep me";

  const doc = makeFakeDoc({
    "ox-form-title": titleEl,
    "ox-form-template": tplEl,
    "ox-form-file": fileEl,
    "ox-form-headline": hlEl,
    "ox-form-body": bodyEl
  });

  const els = formElements(doc);
  expect(els.titleEl).toBe(titleEl);
  expect(els.bodyEl).toBe(bodyEl);

  seedForm(doc, { title: "New title" });
  expect(titleEl.value).toBe("New title");
  expect(tplEl.value).toBe("note");
  expect(fileEl.value).toBe("/tmp/keep.org");
  expect(hlEl.value).toBe("Existing");
  expect(bodyEl.value).toBe("keep me");
  expect(bodyEl.value).not.toBe("undefined");

  seedForm(doc, { body: "", headline: "" });
  expect(bodyEl.value).toBe("");
  expect(hlEl.value).toBe("");

  const vals = readFormValues(doc);
  expect(vals.title).toBe("New title");
  expect(vals.file).toBe("/tmp/keep.org");
  expect(vals.body).toBe("");
});

test("submitCaptureForm handles 403/400 errors and resets form on success", async () => {
  const titleEl = makeFakeElement("input");
  const tplEl = makeFakeElement("select");
  const fileEl = makeFakeElement("input");
  const hlEl = makeFakeElement("input");
  const bodyEl = makeFakeElement("textarea");
  const submitBtn = makeFakeElement("button");
  const statusEl = makeFakeElement("div");
  const doc = makeFakeDoc({
    "ox-form-title": titleEl,
    "ox-form-template": tplEl,
    "ox-form-file": fileEl,
    "ox-form-headline": hlEl,
    "ox-form-body": bodyEl
  });
  const state = initialState();
  state.session = "orgx-1";
  const activations = [];
  let refreshed = 0;
  const mobile = { activate(tab) { activations.push(tab); } };

  titleEl.value = "Bad item";
  bodyEl.value = "Keep body on failure";
  tplEl.value = "task";
  fileEl.value = "/tmp/outside.org";

  const failingHttp = {
    postJson() {
      return Promise.reject(new Error("Path is outside allowed Org roots"));
    }
  };
  submitCaptureForm(doc, "/capture", state, failingHttp, submitBtn, statusEl, mobile, () => { refreshed++; });
  expect(submitBtn.disabled).toBe(true);
  await Promise.resolve();
  await Promise.resolve();
  expect(submitBtn.disabled).toBe(false);
  expect(statusEl.textContent).toBe("Path is outside allowed Org roots");
  expect(activations).toEqual([]);
  expect(titleEl.value).toBe("Bad item");
  expect(bodyEl.value).toBe("Keep body on failure");
  expect(refreshed).toBe(0);

  let resolvePost;
  const pendingHttp = {
    postJson() {
      return new Promise((resolve) => { resolvePost = resolve; });
    }
  };
  submitCaptureForm(doc, "/capture", state, pendingHttp, submitBtn, statusEl, mobile, () => { refreshed++; });
  expect(submitBtn.disabled).toBe(true);
  resolvePost({ message: "Captured." });
  await Promise.resolve();
  await Promise.resolve();
  expect(submitBtn.disabled).toBe(false);
  expect(statusEl.textContent).toBe("Captured.");
  expect(titleEl.value).toBe("");
  expect(bodyEl.value).toBe("");
  expect(refreshed).toBe(1);
  expect(activations).toEqual(["shell"]);
});

test("setActiveSession unsubscribes previous and subscribes next", () => {
  const state = initialState();
  const calls = [];
  const shellState = { setSession(id) { calls.push(["setSession", id]); } };
  const wsClient = {
    subscribe(topic) { calls.push(["sub", topic]); },
    unsubscribe(topic) { calls.push(["unsub", topic]); }
  };

  setActiveSession("s1", state, shellState, wsClient);
  expect(state.session).toBe("s1");
  expect(calls).toEqual([["setSession", "s1"], ["sub", "shell:s1"]]);

  calls.length = 0;
  setActiveSession("s1", state, shellState, wsClient);
  expect(calls).toEqual([]);

  setActiveSession("s2", state, shellState, wsClient);
  expect(state.session).toBe("s2");
  expect(calls).toEqual([
    ["unsub", "shell:s1"],
    ["setSession", "s2"],
    ["sub", "shell:s2"]
  ]);
});

test("applySessionMeta reads meta or top-level without clobbering omitted fields", () => {
  const state = initialState();
  state.file = "/tmp/orig.org";
  state.headline = "Inbox";
  state.template = "note";

  applySessionMeta(state, { id: "s1" });
  expect(state.file).toBe("/tmp/orig.org");
  expect(state.headline).toBe("Inbox");
  expect(state.template).toBe("note");

  applySessionMeta(state, { id: "s2", meta: { file: "/tmp/m.org", headline: "", template: "task" } });
  expect(state.file).toBe("/tmp/m.org");
  expect(state.headline).toBe("");
  expect(state.template).toBe("task");

  applySessionMeta(state, { id: "s3", file: "/tmp/top.org", headline: "Tasks", template: "idea" });
  expect(state.file).toBe("/tmp/top.org");
  expect(state.headline).toBe("Tasks");
  expect(state.template).toBe("idea");
});

test("handleWsEvent filters output by session, handles switch, and ignores control frames", () => {
  const state = initialState();
  state.session = "s1";
  const appended = [];
  const rendered = [];
  const wsCalls = [];
  let replaced = null;
  let cleared = 0;
  let refreshed = 0;
  let pills = 0;
  let sessionsRendered = 0;

  const ctx = {
    ws: {
      parseWSMessage(raw) {
        try { return JSON.parse(raw); } catch { return null; }
      },
      isControlMessage(msg) {
        return msg.type === "subscribed" || msg.type === "pong";
      }
    },
    state,
    shellState: {
      setSession(id) { wsCalls.push(["setSession", id]); },
      appendEntry(m) { appended.push(m); },
      replaceTranscript(items) { replaced = items; }
    },
    shellApi: {
      renderEntry(m) { rendered.push(m); },
      clearTranscript() { cleared++; }
    },
    wsClient: {
      subscribe(t) { wsCalls.push(["sub", t]); },
      unsubscribe(t) { wsCalls.push(["unsub", t]); }
    },
    transcriptEl: makeFakeElement("div"),
    updatePill() { pills++; },
    renderCompletions() {},
    renderSessions() { sessionsRendered++; },
    refreshTasks() { refreshed++; },
    openForm() {}
  };

  // Invalid JSON and control message ignored
  handleWsEvent("{bad", ctx);
  handleWsEvent(JSON.stringify({ type: "subscribed", topic: "tasks" }), ctx);
  expect(appended.length).toBe(0);

  // Other session output filtered out
  handleWsEvent(JSON.stringify({ type: "shell:output", session: "s2", text: "nope" }), ctx);
  expect(appended.length).toBe(0);

  // Matching session output rendered
  handleWsEvent(JSON.stringify({ type: "shell:output", session: "s1", text: "ok" }), ctx);
  expect(appended.length).toBe(1);
  expect(rendered.length).toBe(1);

  // Switch replaces transcript and reads session.meta
  handleWsEvent(JSON.stringify({
    type: "shell:switched",
    session: { id: "s2", meta: { file: "/tmp/b.org", headline: "Work", template: "note" } },
    transcript: [{ kind: "output", text: "hello" }]
  }), ctx);
  expect(state.session).toBe("s2");
  expect(state.file).toBe("/tmp/b.org");
  expect(state.headline).toBe("Work");
  expect(state.template).toBe("note");
  expect(cleared).toBe(1);
  expect(replaced).toEqual([{ kind: "output", text: "hello" }]);
  expect(rendered.length).toBe(2);
  expect(refreshed).toBe(1);
  expect(pills).toBe(1);
  expect(wsCalls).toContainEqual(["unsub", "shell:s1"]);
  expect(wsCalls).toContainEqual(["sub", "shell:s2"]);

  // shell:sessions changing active clears transcript and refreshes tasks
  handleWsEvent(JSON.stringify({
    type: "shell:sessions",
    active: "s3",
    sessions: [{ id: "s3", meta: { file: "/tmp/c.org", headline: "Log", template: "task" } }]
  }), ctx);
  expect(state.session).toBe("s3");
  expect(state.file).toBe("/tmp/c.org");
  expect(cleared).toBe(2);
  expect(refreshed).toBe(2);
  expect(sessionsRendered).toBe(1);
});

test("renderCompletions clears completions when a chip is clicked", () => {
  const completionsEl = makeFakeElement("div");
  const inputEl = makeFakeElement("input");
  const doc = makeFakeDoc();
  renderCompletions(doc, completionsEl, inputEl, ["/target ", "/template "]);
  expect(completionsEl.children.length).toBe(2);
  completionsEl.children[0].click();
  expect(inputEl.value).toBe("/target ");
  expect(completionsEl.textContent).toBe("");
  expect(inputEl.focused).toBe(true);
});

test("renderTaskExplorer shows toggle for body leaves, updates aria-label, and auto-expands on filter", () => {
  const doc = makeFakeDoc();
  const container = makeFakeElement("div");
  let customElCalls = 0;
  const customEl = (d, tag, cls, text) => {
    customElCalls++;
    const n = d.createElement(tag);
    if (cls) n.className = cls;
    if (text != null) n.textContent = text;
    return n;
  };
  const snapshot = {
    files: [
      {
        fileName: "a.org",
        headings: [
          {
            id: "root",
            title: "Root",
            todo: "",
            tags: [],
            body: "",
            drawers: [],
            children: [
              { id: "leaf-body", title: "Has body", todo: "TODO", tags: [], body: "details", drawers: [], children: [] },
              { id: "leaf-empty", title: "Empty leaf", todo: "DONE", tags: [], body: "", drawers: [], children: [] }
            ]
          }
        ]
      }
    ]
  };
  const collapsedStore = {
    isOpen() { return false; },
    toggle(_id, open) { return !open; }
  };

  // Filtered view auto-expands even when collapseStore returns false
  renderTaskExplorer(doc, container, snapshot, "TODO", "", collapsedStore, { el: customEl });
  expect(customElCalls).toBeGreaterThan(0);
  const rootNode = container.children[0].children[1];
  const rootToggle = rootNode.children[0].children[0];
  const childBox = rootNode.children[1];
  expect(rootToggle.textContent).toBe("▾");
  expect(rootToggle.getAttribute("aria-label")).toBe("Collapse");
  expect(childBox.hidden).toBe(false);

  // Clicking toggle updates aria-label and glyph
  rootToggle.click();
  expect(rootToggle.textContent).toBe("▸");
  expect(rootToggle.getAttribute("aria-label")).toBe("Expand");
  expect(childBox.hidden).toBe(true);

  // Unfiltered view: leaf with body gets arrow; empty leaf gets dot and disabled
  renderTaskExplorer(doc, container, snapshot, "all", "", collapsedStore, { el: customEl });
  const rootNode2 = container.children[0].children[1];
  const rootToggle2 = rootNode2.children[0].children[0];
  rootToggle2.click(); // expand root
  const leafWithBody = rootNode2.children[1].children[0];
  const bodyToggle = leafWithBody.children[0].children[0];
  expect(bodyToggle.textContent).toBe("▸");
  expect(bodyToggle.disabled).toBe(false);
  bodyToggle.click();
  expect(bodyToggle.textContent).toBe("▾");
  expect(bodyToggle.getAttribute("aria-label")).toBe("Collapse");

  const emptyLeaf = rootNode2.children[1].children[1];
  const emptyToggle = emptyLeaf.children[0].children[0];
  expect(emptyToggle.textContent).toBe("·");
  expect(emptyToggle.disabled).toBe(true);
});

test("appendOrgTextWithLinks renders safe Org, Denote, internal links, and inline tags without XSS", () => {
  expect(resolveOrgLinkHref("https://example.com", "")).toBe("https://example.com");
  expect(resolveOrgLinkHref("denote:20261226T100000::#anchor", "/denote")).toBe("/denote/n/20261226T100000#anchor");
  expect(resolveOrgLinkHref("denote:20261226T100000", "")).toBe(null);
  expect(resolveOrgLinkHref("javascript:alert(1)", "/denote")).toBe(null);

  // When denote-web is available, denote: links become clickable anchors.
  const doc = makeFakeDoc();
  const box = makeFakeElement("div");
  appendOrgTextWithLinks(
    doc,
    box,
    "See [[denote:20261226T100000][Root]] and https://example.com/a, plus [[javascript:alert(1)][bad]], [[file:/tmp/a.org][a.org]], and [[id:abc-1][Task]] :work:emacs:",
    "/denote"
  );
  const links = box.children.filter((c) => c.tagName === "A");
  expect(links.length).toBe(2);
  expect(links[0].href).toBe("/denote/n/20261226T100000");
  expect(links[0].textContent).toBe("Root");
  expect(links[0].getAttribute("title")).toBe("Open in Denote: 20261226T100000");
  expect(links[1].href).toBe("https://example.com/a");
  expect(links[1].getAttribute("target")).toBe("_blank");
  const fileSpan = box.children.find((c) => c.className === "ox-link-file");
  expect(fileSpan.textContent).toBe("a.org");
  const internalSpan = box.children.find((c) => c.className === "ox-link-internal");
  expect(internalSpan.textContent).toBe("Task");
  expect(internalSpan.getAttribute("title")).toBe("Org link: id:abc-1");
  const tagGroup = box.children.find((c) => c.className === "ox-tag-group");
  expect(tagGroup).toBeTruthy();
  expect(tagGroup.children.map((c) => c.textContent)).toEqual([":work:", ":emacs:"]);
  expect(box.children.some((c) => c.tagName === "SCRIPT")).toBe(false);

  // When denote-web is unavailable, denote: links render as unresolved spans with tooltip.
  const box2 = makeFakeElement("div");
  appendOrgTextWithLinks(doc, box2, "Ref [[denote:20261226T100000][Root]]", "");
  expect(box2.children.filter((c) => c.tagName === "A").length).toBe(0);
  const unresolved = box2.children.find((c) => c.className === "ox-link-denote ox-link-unresolved");
  expect(unresolved).toBeTruthy();
  expect(unresolved.getAttribute("title")).toContain("denote-web not available");
});

test("filterTree hides DONE and cancelled tasks when hideDone is true", () => {
  const tree = [
    {
      title: "Project",
      todo: "",
      tags: [],
      body: "",
      children: [
        { title: "Open task", todo: "TODO", todoType: "todo", tags: [], body: "", children: [] },
        { title: "Finished task", todo: "DONE", todoType: "done", tags: [], body: "", children: [] },
        { title: "Cancelled task", todo: "CANCELLED", todoType: "done", tags: [], body: "", children: [] }
      ]
    }
  ];
  const visible = filterTree(tree, "all", "", true);
  expect(visible.length).toBe(1);
  expect(visible[0].children.map((c) => c.title)).toEqual(["Open task"]);
  const withDone = filterTree(tree, "all", "", false);
  expect(withDone[0].children.length).toBe(3);
});

test("renderTaskExplorer sets data-level, omits stars, and uses target icon button", () => {
  const doc = makeFakeDoc();
  const container = makeFakeElement("div");
  const snapshot = {
    denotePrefix: "/denote",
    files: [
      {
        fileName: "a.org",
        headings: [
          {
            id: "h1",
            level: 1,
            title: "Top",
            todo: "",
            tags: ["work"],
            body: "",
            drawers: [],
            children: [
              { id: "h2", level: 2, title: "Sub", todo: "TODO", tags: [], body: "", drawers: [], children: [] }
            ]
          }
        ]
      }
    ]
  };
  renderTaskExplorer(doc, container, snapshot, "all", "", null, {});
  const rootNode = container.children[0].children[1];
  expect(rootNode.getAttribute("data-level")).toBe("1");
  expect(rootNode.children[0].children.some((c) => c.className === "ox-node-stars")).toBe(false);
  const targetBtn = rootNode.children[0].children.find((c) => c.className === "ox-target-btn");
  expect(targetBtn.textContent).toBe("◎");
  expect(targetBtn.getAttribute("aria-label")).toBe("Set as capture target");
  const childNode = rootNode.children[1].children[0];
  expect(childNode.getAttribute("data-level")).toBe("2");
});

test("buildCommanderItems includes shells, templates, commands, and flattened targets", () => {
  const state = initialState();
  state.session = "s1";
  state.sessions = [
    { id: "s1", title: "inbox-shell", fileName: "inbox.org", headline: "Inbox", template: "task", count: 3 }
  ];
  state.templates = [{ value: "note", label: "Note", description: "Quick note" }];
  state.recent = [{ title: "Last captured item" }];
  state.snapshot = {
    files: [
      {
        file: "/tmp/inbox.org",
        fileName: "inbox.org",
        headings: [
          {
            title: "Inbox",
            headlinePath: "Inbox",
            todo: "",
            tags: ["home"],
            body: "Parent body",
            children: [
              { title: "Subtask", headlinePath: "Inbox/Subtask", todo: "TODO", tags: [], body: "Detail", children: [] }
            ]
          }
        ]
      }
    ]
  };
  const items = buildCommanderItems(state);
  expect(items.some((i) => i.kind === "shell" && i.sessionId === "s1" && i.meta === "active")).toBe(true);
  expect(items.some((i) => i.kind === "action" && i.command === "/new")).toBe(true);
  expect(items.some((i) => i.kind === "template" && i.command === "/template note")).toBe(true);
  const undo = items.find((i) => i.id === "cmd:undo");
  expect(undo.preview).toContain("Last captured item");
  expect(items.some((i) => i.command === "/escape" || i.command === "/capture")).toBe(false);
  const targets = items.filter((i) => i.kind === "target");
  expect(targets.map((t) => t.label)).toEqual(["inbox.org:Inbox", "inbox.org:Inbox/Subtask"]);
});
