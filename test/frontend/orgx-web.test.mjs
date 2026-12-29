import { test, expect } from "bun:test";
import { initialState, formatTargetPill, wsUrlForLocation } from "../../assets/dist/capture-app.mjs";
import { nodeMatches, filterTree } from "../../assets/dist/tasks.mjs";
import { buildFormPayload } from "../../assets/dist/form.mjs";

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

test("builds websocket URL matching protocol", () => {
  expect(wsUrlForLocation({ protocol: "https:", host: "box.ts.net" }))
    .toBe("wss://box.ts.net/ws");
  expect(wsUrlForLocation({ protocol: "http:", host: "127.0.0.1:8787" }))
    .toBe("ws://127.0.0.1:8787/ws");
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
