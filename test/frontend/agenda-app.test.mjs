import assert from "node:assert/strict";
import { describe, test } from "node:test";
import {
  buildCommandItems,
  filterSnapshotSections,
  itemMatches,
  renderStream,
  shiftIsoDate,
  spanStepDays,
  viewUrl,
} from "../../assets/dist/agenda-app.mjs";

function makeFakeTabStore(defaults = []) {
  const pinned = [...defaults];
  const open = [];
  return {
    list() {
      const seen = new Set(pinned);
      const tabs = [...pinned];
      for (const k of open) {
        if (!seen.has(k)) tabs.push(k);
      }
      return { pinned: [...pinned], open: [...open], tabs };
    },
    ensureOpen(k) {
      if (!pinned.includes(k) && !open.includes(k)) open.push(k);
    },
  };
}

class FakeNode {
  constructor(tag) {
    this.tagName = tag;
    this.className = "";
    this._textContent = "";
    this.href = "";
    this.type = "";
    this.attrs = {};
    this.children = [];
    this.listeners = new Map();
  }
  get textContent() {
    return this._textContent;
  }
  set textContent(v) {
    this._textContent = String(v ?? "");
    if (this._textContent === "") this.children = [];
  }
  setAttribute(k, v) {
    this.attrs[k] = String(v);
  }
  getAttribute(k) {
    return this.attrs[k] ?? null;
  }
  appendChild(child) {
    this.children.push(child);
    return child;
  }
  addEventListener(k, fn) {
    if (!this.listeners.has(k)) this.listeners.set(k, []);
    this.listeners.get(k).push(fn);
  }
  emit(k, ev = {}) {
    const e = { defaultPrevented: false, preventDefault() { this.defaultPrevented = true; }, ...ev };
    for (const fn of this.listeners.get(k) || []) fn(e);
    return e;
  }
}

function makeDoc() {
  return {
    createElement: (tag) => new FakeNode(tag),
    createTextNode: (text) => ({ nodeType: 3, textContent: text }),
  };
}

describe("orgx.agendaApp", () => {
  test("shiftIsoDate, spanStepDays, and viewUrl compute shareable state", () => {
    assert.strictEqual(shiftIsoDate("2026-12-30", 1), "2026-12-31");
    assert.strictEqual(shiftIsoDate("2026-12-30", 7), "2027-01-06");
    assert.strictEqual(shiftIsoDate("2026-12-30", -1), "2026-12-29");
    assert.strictEqual(spanStepDays("day"), 1);
    assert.strictEqual(spanStepDays("week"), 7);
    assert.strictEqual(spanStepDays("fortnight"), 14);
    assert.strictEqual(spanStepDays("month"), 30);
    assert.strictEqual(
      viewUrl("/agenda", "dc", "week", "2026-12-30", "work"),
      "/agenda/v/dc?span=week&date=2026-12-30&q=work",
    );
  });

  test("itemMatches and filterSnapshotSections filter by quick chip, priority, file, and text", () => {
    const snap = {
      sections: [
        {
          title: "Today",
          isToday: true,
          count: 3,
          items: [
            { id: "1", todo: "TODO", priority: "A", type: "scheduled", title: "Ship release", tags: ["ops"], category: "work", fileName: "work.org" },
            { id: "2", todo: "", priority: "", type: "deadline", title: "Renew domain", tags: ["admin"], category: "home", fileName: "home.org" },
            { id: "3", todo: "DONE", priority: "B", type: "plain", title: "Old note", tags: [], category: "misc", fileName: "misc.org" },
          ],
        },
      ],
    };
    assert.strictEqual(itemMatches(snap.sections[0].items[0], "todo", "ship", "A", "work.org"), true);
    assert.strictEqual(itemMatches(snap.sections[0].items[0], "all", "", "B", ""), false);
    assert.strictEqual(itemMatches(snap.sections[0].items[1], "all", "", "", "work.org"), false);
    assert.strictEqual(filterSnapshotSections(snap, "scheduled", "", "", "").totalCount, 1);
    assert.strictEqual(filterSnapshotSections(snap, "deadline", "", "", "").totalCount, 1);
    assert.strictEqual(filterSnapshotSections(snap, "todo", "ops", "", "").totalCount, 1);
    assert.strictEqual(filterSnapshotSections(snap, "all", "", "B", "").totalCount, 1);
    assert.strictEqual(filterSnapshotSections(snap, "all", "", "", "home.org").totalCount, 1);
    assert.strictEqual(filterSnapshotSections(snap, "all", "nonexistent", "", "").totalCount, 0);
  });

  test("buildCommandItems includes views, filters, settings, and actions", () => {
    const state = {
      views: [{ key: "dc", label: "Denote Composite", group: "Denote", annotation: "block" }],
      detailsPane: false,
      inlineBody: true,
    };
    const noop = () => {};
    const items = buildCommandItems(state, {
      openView: noop,
      openFilter: noop,
      setQuickFilter: noop,
      clearFilters: noop,
      toggleNav: noop,
      toggleDetailsPane: noop,
      toggleInlineBody: noop,
      setTheme: noop,
      setFont: noop,
      refresh: noop,
    });
    assert.strictEqual(items.some((i) => i.kind === "view" && i.key === "dc"), true);
    assert.strictEqual(items.some((i) => i.kind === "filter"), true);
    assert.strictEqual(items.some((i) => i.kind === "setting" && i.label.includes("Show entry details")), true);
    assert.strictEqual(items.some((i) => i.kind === "setting" && i.label.includes("Disable inline entry")), true);
    assert.strictEqual(items.some((i) => i.kind === "action" && i.label.includes("Refresh")), true);
  });

  test("renderStream right-aligns tags/capture icon and filters by file click", () => {
    const doc = makeDoc();
    const stream = doc.createElement("div");
    const emptyState = {
      snapshot: { sections: [] },
      quickFilter: "all",
      priorityFilter: "",
      fileFilter: "",
      query: "",
      selectedId: "",
      pending: false,
      inlineBody: false,
      denotePrefix: "/denote",
      capturePrefix: "/capture",
      detailCache: new Map(),
      expandedInline: new Set(),
    };
    renderStream(doc, stream, emptyState, "/agenda", () => {}, () => {}, () => {});
    assert.strictEqual(stream.children[0].className, "webx-empty-state");

    const populated = {
      ...emptyState,
      snapshot: {
        sections: [
          {
            title: "Wed",
            isToday: true,
            count: 1,
            items: [
              {
                id: "x1",
                file: "/tmp/a.org",
                fileName: "a.org",
                headlinePath: "Task",
                todo: "TODO",
                priority: "A",
                title: "See [[denote:123][Plan [7a]]]",
                tags: ["web"],
                category: "dev",
              },
            ],
          },
        ],
      },
    };
    let clicked = null;
    let filteredFile = null;
    let deleted = null;
    renderStream(doc, stream, populated, "/agenda", (it) => { clicked = it; }, (f) => { filteredFile = f; }, () => {}, (it) => { deleted = it; });
    const sec = stream.children[0];
    assert.ok(sec.className.includes("oa-section--today"));
    const li = sec.children[1].children[0];
    const top = li.children[0];
    const meta = li.children[1];
    const right = top.children[top.children.length - 1];
    assert.strictEqual(right.className, "oa-item-right");
    assert.strictEqual(right.children[1].className, "oa-capture-icon");
    assert.strictEqual(right.children.some((c) => c.className === "oa-delete-icon"), false);
    top.children[2].emit("click");
    assert.strictEqual(clicked.id, "x1");
    meta.children[0].emit("click");
    assert.strictEqual(filteredFile, "a.org");

    const mutState = { ...populated, allowMutations: true };
    renderStream(doc, stream, mutState, "/agenda", () => {}, () => {}, () => {}, (it) => { deleted = it; });
    const mutRight = stream.children[0].children[1].children[0].children[0].children[3];
    const delBtn = mutRight.children.find((c) => c.className === "oa-delete-icon");
    assert.ok(delBtn);
    delBtn.emit("click", { stopPropagation() {} });
    assert.strictEqual(deleted.id, "x1");
  });
});
