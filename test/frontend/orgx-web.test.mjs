import assert from "node:assert/strict";
import { test } from "node:test";
import {
  initialState,
  formatTargetPill,
  applySessionMeta,
  setActiveSession,
  renderRecent,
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
    removeAttribute(k) { attrs.delete(k); },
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
  assert.strictEqual(st.tab, "shell");
  assert.strictEqual(st.filter, "all");
  assert.strictEqual(st.template, "task");
});

test("formats target pill with basename, headline, and template", () => {
  assert.strictEqual(
    formatTargetPill("/home/u/agentic.org", "Tasks", "task"),
    "agentic.org:Tasks [task]",
  );
  assert.strictEqual(formatTargetPill("", "", "note"), "none [note]");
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
  assert.strictEqual(nodeMatches(tree[0].children[0], "TODO", "tests"), true);
  assert.strictEqual(nodeMatches(tree[0].children[1], "TODO", ""), false);
  const captured = filterTree(tree, "captured", "");
  assert.strictEqual(captured.length, 1);
  assert.strictEqual(captured[0].children.length, 1);
  assert.strictEqual(captured[0].children[0].title, "Write tests");
});

test("validates and builds form payloads", () => {
  assert.strictEqual(buildFormPayload({ title: "   " }, "s1").error, "Title is required.");
  const payload = buildFormPayload(
    { title: "  Fix bug ", template: "task", file: " /tmp/a.org ", headline: " Tasks ", body: "details" },
    "orgx-1"
  );
  assert.deepStrictEqual(payload, {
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
  assert.strictEqual(els.titleEl, titleEl);
  assert.strictEqual(els.bodyEl, bodyEl);

  seedForm(doc, { title: "New title" });
  assert.strictEqual(titleEl.value, "New title");
  assert.strictEqual(tplEl.value, "note");
  assert.strictEqual(fileEl.value, "/tmp/keep.org");
  assert.strictEqual(hlEl.value, "Existing");
  assert.strictEqual(bodyEl.value, "keep me");
  assert.notStrictEqual(bodyEl.value, "undefined");

  seedForm(doc, { body: "", headline: "" });
  assert.strictEqual(bodyEl.value, "");
  assert.strictEqual(hlEl.value, "");

  const vals = readFormValues(doc);
  assert.strictEqual(vals.title, "New title");
  assert.strictEqual(vals.file, "/tmp/keep.org");
  assert.strictEqual(vals.body, "");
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
  assert.strictEqual(submitBtn.disabled, true);
  await Promise.resolve();
  await Promise.resolve();
  assert.strictEqual(submitBtn.disabled, false);
  assert.strictEqual(statusEl.textContent, "Path is outside allowed Org roots");
  assert.deepStrictEqual(activations, []);
  assert.strictEqual(titleEl.value, "Bad item");
  assert.strictEqual(bodyEl.value, "Keep body on failure");
  assert.strictEqual(refreshed, 0);

  let resolvePost;
  const pendingHttp = {
    postJson() {
      return new Promise((resolve) => { resolvePost = resolve; });
    }
  };
  submitCaptureForm(doc, "/capture", state, pendingHttp, submitBtn, statusEl, mobile, () => { refreshed++; });
  assert.strictEqual(submitBtn.disabled, true);
  resolvePost({ message: "Captured." });
  await Promise.resolve();
  await Promise.resolve();
  assert.strictEqual(submitBtn.disabled, false);
  assert.strictEqual(statusEl.textContent, "Captured.");
  assert.strictEqual(titleEl.value, "");
  assert.strictEqual(bodyEl.value, "");
  assert.strictEqual(refreshed, 1);
  assert.deepStrictEqual(activations, ["shell"]);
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
  assert.strictEqual(state.session, "s1");
  assert.deepStrictEqual(calls, [["setSession", "s1"], ["sub", "shell:s1"]]);

  calls.length = 0;
  setActiveSession("s1", state, shellState, wsClient);
  assert.deepStrictEqual(calls, []);

  setActiveSession("s2", state, shellState, wsClient);
  assert.strictEqual(state.session, "s2");
  assert.deepStrictEqual(calls, [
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
  assert.strictEqual(state.file, "/tmp/orig.org");
  assert.strictEqual(state.headline, "Inbox");
  assert.strictEqual(state.template, "note");

  applySessionMeta(state, { id: "s2", meta: { file: "/tmp/m.org", headline: "", template: "task" } });
  assert.strictEqual(state.file, "/tmp/m.org");
  assert.strictEqual(state.headline, "");
  assert.strictEqual(state.template, "task");

  applySessionMeta(state, { id: "s3", file: "/tmp/top.org", headline: "Tasks", template: "idea" });
  assert.strictEqual(state.file, "/tmp/top.org");
  assert.strictEqual(state.headline, "Tasks");
  assert.strictEqual(state.template, "idea");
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
  assert.strictEqual(appended.length, 0);

  // Other session output filtered out
  handleWsEvent(JSON.stringify({ type: "shell:output", session: "s2", text: "nope" }), ctx);
  assert.strictEqual(appended.length, 0);

  // Matching session output rendered
  handleWsEvent(JSON.stringify({ type: "shell:output", session: "s1", text: "ok" }), ctx);
  assert.strictEqual(appended.length, 1);
  assert.strictEqual(rendered.length, 1);

  // Switch replaces transcript and reads session.meta
  handleWsEvent(JSON.stringify({
    type: "shell:switched",
    session: { id: "s2", meta: { file: "/tmp/b.org", headline: "Work", template: "note" } },
    transcript: [{ kind: "output", text: "hello" }]
  }), ctx);
  assert.strictEqual(state.session, "s2");
  assert.strictEqual(state.file, "/tmp/b.org");
  assert.strictEqual(state.headline, "Work");
  assert.strictEqual(state.template, "note");
  assert.strictEqual(cleared, 1);
  assert.deepStrictEqual(replaced, [{ kind: "output", text: "hello" }]);
  assert.strictEqual(rendered.length, 2);
  assert.strictEqual(refreshed, 1);
  assert.strictEqual(pills, 1);
  assert.ok(wsCalls.some((c) => c[0] === "unsub" && c[1] === "shell:s1"));
  assert.ok(wsCalls.some((c) => c[0] === "sub" && c[1] === "shell:s2"));

  // shell:sessions changing active clears transcript and refreshes tasks
  handleWsEvent(JSON.stringify({
    type: "shell:sessions",
    active: "s3",
    sessions: [{ id: "s3", meta: { file: "/tmp/c.org", headline: "Log", template: "task" } }]
  }), ctx);
  assert.strictEqual(state.session, "s3");
  assert.strictEqual(state.file, "/tmp/c.org");
  assert.strictEqual(cleared, 2);
  assert.strictEqual(refreshed, 2);
  assert.strictEqual(sessionsRendered, 1);
});

test("renderRecent hides when empty and triggers delete callback", () => {
  const doc = makeFakeDoc();
  const panel = makeFakeElement("details");
  const summary = makeFakeElement("summary");
  const list = makeFakeElement("ul");
  const state = initialState();
  let deleted = null;

  renderRecent(doc, panel, summary, list, state, (rec, idx) => { deleted = [rec, idx]; });
  assert.strictEqual(panel.getAttribute("hidden"), "hidden");
  assert.strictEqual(list.children.length, 0);

  state.recent = [{ index: 0, title: "Milk", fileName: "inbox.org", file: "/tmp/inbox.org", pos: 12 }];
  renderRecent(doc, panel, summary, list, state, (rec, idx) => { deleted = [rec, idx]; });
  assert.strictEqual(panel.getAttribute("hidden"), null);
  assert.strictEqual(summary.textContent, "Recent captures (1)");
  assert.strictEqual(list.children.length, 1);
  const delBtn = list.children[0].children[1];
  delBtn.click();
  assert.strictEqual(deleted[1], 0);
  assert.strictEqual(deleted[0].title, "Milk");
});

test("renderCompletions clears completions when a chip is clicked", () => {
  const completionsEl = makeFakeElement("div");
  const inputEl = makeFakeElement("input");
  const doc = makeFakeDoc();
  renderCompletions(doc, completionsEl, inputEl, ["/target ", "/template "]);
  assert.strictEqual(completionsEl.children.length, 2);
  completionsEl.children[0].click();
  assert.strictEqual(inputEl.value, "/target ");
  assert.strictEqual(completionsEl.textContent, "");
  assert.strictEqual(inputEl.focused, true);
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
  assert.ok(customElCalls > 0);
  const rootNode = container.children[0].children[1];
  const rootToggle = rootNode.children[0].children[0];
  const childBox = rootNode.children[1];
  assert.strictEqual(rootToggle.textContent, "▾");
  assert.strictEqual(rootToggle.getAttribute("aria-label"), "Collapse");
  assert.strictEqual(childBox.hidden, false);

  // Clicking toggle updates aria-label and glyph
  rootToggle.click();
  assert.strictEqual(rootToggle.textContent, "▸");
  assert.strictEqual(rootToggle.getAttribute("aria-label"), "Expand");
  assert.strictEqual(childBox.hidden, true);

  // Unfiltered view: leaf with body gets arrow; empty leaf gets dot and disabled
  renderTaskExplorer(doc, container, snapshot, "all", "", collapsedStore, { el: customEl });
  const rootNode2 = container.children[0].children[1];
  const rootToggle2 = rootNode2.children[0].children[0];
  rootToggle2.click(); // expand root
  const leafWithBody = rootNode2.children[1].children[0];
  const bodyToggle = leafWithBody.children[0].children[0];
  assert.strictEqual(bodyToggle.textContent, "▸");
  assert.strictEqual(bodyToggle.disabled, false);
  bodyToggle.click();
  assert.strictEqual(bodyToggle.textContent, "▾");
  assert.strictEqual(bodyToggle.getAttribute("aria-label"), "Collapse");

  const emptyLeaf = rootNode2.children[1].children[1];
  const emptyToggle = emptyLeaf.children[0].children[0];
  assert.strictEqual(emptyToggle.textContent, "·");
  assert.strictEqual(emptyToggle.disabled, true);
});

test("appendOrgTextWithLinks renders safe Org, Denote, internal links, and inline tags without XSS", () => {
  assert.strictEqual(resolveOrgLinkHref("https://example.com", ""), "https://example.com");
  assert.strictEqual(
    resolveOrgLinkHref("denote:20261226T100000::#anchor", "/denote"),
    "/denote/n/20261226T100000#anchor",
  );
  assert.strictEqual(resolveOrgLinkHref("denote:20261226T100000", ""), null);
  assert.strictEqual(resolveOrgLinkHref("javascript:alert(1)", "/denote"), null);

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
  assert.strictEqual(links.length, 2);
  assert.strictEqual(links[0].href, "/denote/n/20261226T100000");
  assert.strictEqual(links[0].textContent, "Root");
  assert.strictEqual(links[0].getAttribute("title"), "Open in Denote: 20261226T100000");
  assert.strictEqual(links[1].href, "https://example.com/a");
  assert.strictEqual(links[1].getAttribute("target"), "_blank");
  const fileSpan = box.children.find((c) => c.className === "ox-link-file");
  assert.strictEqual(fileSpan.textContent, "a.org");
  const internalSpan = box.children.find((c) => c.className === "ox-link-internal");
  assert.strictEqual(internalSpan.textContent, "Task");
  assert.strictEqual(internalSpan.getAttribute("title"), "Org link: id:abc-1");
  const tagGroup = box.children.find((c) => c.className === "ox-tag-group");
  assert.ok(tagGroup);
  assert.deepStrictEqual(tagGroup.children.map((c) => c.textContent), [":work:", ":emacs:"]);
  assert.strictEqual(box.children.some((c) => c.tagName === "SCRIPT"), false);

  // When denote-web is unavailable, denote: links render as unresolved spans with tooltip.
  const box2 = makeFakeElement("div");
  appendOrgTextWithLinks(doc, box2, "Ref [[denote:20261226T100000][Root]]", "");
  assert.strictEqual(box2.children.filter((c) => c.tagName === "A").length, 0);
  const unresolved = box2.children.find((c) => c.className === "ox-link-denote ox-link-unresolved");
  assert.ok(unresolved);
  assert.ok(unresolved.getAttribute("title").includes("denote-web not available"));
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
  assert.strictEqual(visible.length, 1);
  assert.deepStrictEqual(visible[0].children.map((c) => c.title), ["Open task"]);
  const withDone = filterTree(tree, "all", "", false);
  assert.strictEqual(withDone[0].children.length, 3);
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
  assert.strictEqual(rootNode.getAttribute("data-level"), "1");
  assert.strictEqual(rootNode.children[0].children.some((c) => c.className === "ox-node-stars"), false);
  const targetBtn = rootNode.children[0].children.find((c) => c.className === "ox-target-btn");
  assert.strictEqual(targetBtn.textContent, "◎");
  assert.strictEqual(targetBtn.getAttribute("aria-label"), "Set as capture target");
  const childNode = rootNode.children[1].children[0];
  assert.strictEqual(childNode.getAttribute("data-level"), "2");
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
  assert.strictEqual(items.some((i) => i.kind === "shell" && i.sessionId === "s1" && i.meta === "active"), true);
  assert.strictEqual(items.some((i) => i.kind === "action" && i.command === "/new"), true);
  assert.strictEqual(items.some((i) => i.kind === "template" && i.command === "/template note"), true);
  const undo = items.find((i) => i.id === "cmd:undo");
  assert.ok(undo.preview.includes("Last captured item"));
  assert.strictEqual(items.some((i) => i.command === "/escape" || i.command === "/capture"), false);
  const targets = items.filter((i) => i.kind === "target");
  assert.deepStrictEqual(targets.map((t) => t.label), ["inbox.org:Inbox", "inbox.org:Inbox/Subtask"]);
});
