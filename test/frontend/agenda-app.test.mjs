import { describe, expect, test } from "bun:test";
import {
  filterSnapshotSections,
  itemMatches,
  renderStream,
  renderTabStrip,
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
    expect(shiftIsoDate("2026-12-30", 1)).toBe("2026-12-31");
    expect(shiftIsoDate("2026-12-30", 7)).toBe("2027-01-06");
    expect(shiftIsoDate("2026-12-30", -1)).toBe("2026-12-29");
    expect(spanStepDays("day")).toBe(1);
    expect(spanStepDays("week")).toBe(7);
    expect(spanStepDays("fortnight")).toBe(14);
    expect(spanStepDays("month")).toBe(30);
    expect(viewUrl("/agenda", "dc", "week", "2026-12-30", "work")).toBe(
      "/agenda/v/dc?span=week&date=2026-12-30&q=work",
    );
  });

  test("itemMatches and filterSnapshotSections filter by quick chip and text", () => {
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
    expect(itemMatches(snap.sections[0].items[0], "priority", "ship")).toBe(true);
    expect(itemMatches(snap.sections[0].items[1], "priority", "")).toBe(false);
    expect(filterSnapshotSections(snap, "scheduled", "").totalCount).toBe(1);
    expect(filterSnapshotSections(snap, "deadline", "").totalCount).toBe(1);
    expect(filterSnapshotSections(snap, "todo", "ops").totalCount).toBe(1);
    expect(filterSnapshotSections(snap, "all", "nonexistent").totalCount).toBe(0);
  });

  test("renderTabStrip reflects pinned/open tab store and invokes onSelect", () => {
    const doc = makeDoc();
    const tabBar = doc.createElement("nav");
    const store = makeFakeTabStore(["a", "dc"]);
    const state = {
      view: "t",
      span: "week",
      date: "2026-12-30",
      query: "",
      tabStore: store,
      views: [
        { key: "a", label: "Agenda" },
        { key: "dc", label: "Combined" },
        { key: "t", label: "All TODOs" },
      ],
    };
    let picked = null;
    renderTabStrip(doc, tabBar, state, "/agenda", (k) => { picked = k; });
    expect(tabBar.children.map((n) => n.getAttribute("data-webx-tab"))).toEqual(["a", "dc", "t"]);
    expect(tabBar.children[2].getAttribute("aria-current")).toBe("page");
    tabBar.children[1].emit("click");
    expect(picked).toBe("dc");
  });

  test("renderStream shows empty state when no items match and renders Denote links safely", () => {
    const doc = makeDoc();
    const stream = doc.createElement("div");
    const emptyState = {
      snapshot: { sections: [] },
      quickFilter: "all",
      query: "",
      selectedId: "",
      denotePrefix: "/denote",
      capturePrefix: "/capture",
    };
    renderStream(doc, stream, emptyState, "/agenda", () => {});
    expect(stream.children[0].className).toBe("webx-empty-state");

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
                title: "See [[denote:123][Plan]]",
                tags: ["web"],
                category: "dev",
              },
            ],
          },
        ],
      },
    };
    let clicked = null;
    renderStream(doc, stream, populated, "/agenda", (it) => { clicked = it; });
    const sec = stream.children[0];
    expect(sec.className).toContain("oa-section--today");
    const btn = sec.children[1].children[0].children[0].children[2];
    btn.emit("click");
    expect(clicked.id).toBe("x1");
  });
});
