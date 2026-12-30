import { describe, expect, test } from "bun:test";
import {
  appendOrgTextWithLinks,
  buildCaptureHref,
  renderDrawers,
  resolveOrgLinkHref,
} from "../../assets/dist/org-render.mjs";

class FakeNode {
  constructor(tag) {
    this.tagName = tag;
    this.className = "";
    this.textContent = "";
    this.href = "";
    this.attrs = {};
    this.children = [];
  }
  setAttribute(k, v) {
    this.attrs[k] = String(v);
  }
  appendChild(child) {
    this.children.push(child);
    return child;
  }
}

function makeDoc() {
  return {
    createElement: (tag) => new FakeNode(tag),
    createTextNode: (text) => ({ nodeType: 3, textContent: text }),
  };
}

describe("orgx.orgRender", () => {
  test("resolveOrgLinkHref rejects unsafe schemes and handles denote links", () => {
    expect(resolveOrgLinkHref("javascript:alert(1)", "/denote")).toBeNull();
    expect(resolveOrgLinkHref("JAVASCRIPT:alert(1)", "/denote")).toBeNull();
    expect(resolveOrgLinkHref("data:text/html,hi", "/denote")).toBeNull();
    expect(resolveOrgLinkHref("vbscript:msgbox", "/denote")).toBeNull();
    expect(resolveOrgLinkHref("https://example.com", "/denote")).toBe(
      "https://example.com",
    );
    expect(resolveOrgLinkHref("denote:20261229T131558::#sec", "/denote/")).toBe(
      "/denote/n/20261229T131558#sec",
    );
    expect(resolveOrgLinkHref("denote:20261229T131558", "")).toBeNull();
  });

  test("buildCaptureHref builds encoded capture link", () => {
    expect(buildCaptureHref("/capture/", "/tmp/a b.org", "Inbox/Sub")).toBe(
      "/capture/?file=%2Ftmp%2Fa%20b.org&headline=Inbox%2FSub",
    );
    expect(buildCaptureHref("", "/tmp/a.org", "")).toBeNull();
  });

  test("appendOrgTextWithLinks renders denote, file, and tag clusters", () => {
    const doc = makeDoc();
    const wrap = doc.createElement("div");
    appendOrgTextWithLinks(
      doc,
      wrap,
      "See [[denote:123][Spec]] and [[file:/tmp/a.org][File]] :work:urgent:",
      "/denote",
      "/capture",
    );
    const links = wrap.children.filter((n) => n.tagName === "a");
    expect(links).toHaveLength(2);
    expect(links[0].href).toBe("/denote/n/123");
    expect(links[0].className).toContain("ox-link-denote");
    expect(links[1].href).toBe("/capture/?file=%2Ftmp%2Fa.org");
    const tagGroup = wrap.children.find((n) => n.className === "ox-tag-group");
    expect(tagGroup.children.map((c) => c.textContent)).toEqual([
      ":work:",
      ":urgent:",
    ]);
  });

  test("appendOrgTextWithLinks handles bracketed series IDs and ZWSP in denote links", () => {
    const doc = makeDoc();
    const wrap = doc.createElement("div");
    appendOrgTextWithLinks(
      doc,
      wrap,
      "modex: [[denote:20261222T223315][Declarative managed minor mode macro [7a8i]\u200b]] and [[denote:1][Alpha [3b]]]!",
      "/denote",
      "/capture",
    );
    const links = wrap.children.filter((n) => n.tagName === "a");
    expect(links).toHaveLength(2);
    expect(links[0].href).toBe("/denote/n/20261222T223315");
    expect(links[0].textContent).toBe("Declarative managed minor mode macro [7a8i]\u200b");
    expect(links[1].href).toBe("/denote/n/1");
    expect(links[1].textContent).toBe("Alpha [3b]");
  });

  test("renderDrawers renders properties and text drawers", () => {
    const doc = makeDoc();
    const node = {
      drawers: [
        {
          name: "PROPERTIES",
          properties: [{ key: "REF", value: "[[denote:42][Plan]]" }],
          text: "",
        },
        {
          name: "LOGBOOK",
          properties: [],
          text: "Checked https://example.com",
        },
      ],
    };
    const out = renderDrawers(doc, null, node, "/denote", "/capture");
    expect(out.children).toHaveLength(2);
    const dl = out.children[0].children[1];
    expect(dl.children[0].textContent).toBe("REF");
    expect(dl.children[1].children[0].href).toBe("/denote/n/42");
    const pre = out.children[1].children[1];
    expect(pre.children[1].href).toBe("https://example.com");
  });
});
