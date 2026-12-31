import assert from "node:assert/strict";
import { describe, test } from "node:test";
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
    assert.strictEqual(resolveOrgLinkHref("javascript:alert(1)", "/denote"), null);
    assert.strictEqual(resolveOrgLinkHref("JAVASCRIPT:alert(1)", "/denote"), null);
    assert.strictEqual(resolveOrgLinkHref("data:text/html,hi", "/denote"), null);
    assert.strictEqual(resolveOrgLinkHref("vbscript:msgbox", "/denote"), null);
    assert.strictEqual(resolveOrgLinkHref("https://example.com", "/denote"), "https://example.com");
    assert.strictEqual(
      resolveOrgLinkHref("denote:20261229T131558::#sec", "/denote/"),
      "/denote/n/20261229T131558#sec",
    );
    assert.strictEqual(resolveOrgLinkHref("denote:20261229T131558", ""), null);
  });

  test("buildCaptureHref builds encoded capture link", () => {
    assert.strictEqual(
      buildCaptureHref("/capture/", "/tmp/a b.org", "Inbox/Sub"),
      "/capture/?file=%2Ftmp%2Fa%20b.org&headline=Inbox%2FSub",
    );
    assert.strictEqual(buildCaptureHref("", "/tmp/a.org", ""), null);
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
    assert.strictEqual(links.length, 2);
    assert.strictEqual(links[0].href, "/denote/n/123");
    assert.ok(links[0].className.includes("ox-link-denote"));
    assert.strictEqual(links[1].href, "/capture/?file=%2Ftmp%2Fa.org");
    const tagGroup = wrap.children.find((n) => n.className === "ox-tag-group");
    assert.deepStrictEqual(
      tagGroup.children.map((c) => c.textContent),
      [":work:", ":urgent:"],
    );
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
    assert.strictEqual(links.length, 2);
    assert.strictEqual(links[0].href, "/denote/n/20261222T223315");
    assert.strictEqual(links[0].textContent, "Declarative managed minor mode macro [7a8i]\u200b");
    assert.strictEqual(links[1].href, "/denote/n/1");
    assert.strictEqual(links[1].textContent, "Alpha [3b]");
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
    assert.strictEqual(out.children.length, 2);
    const dl = out.children[0].children[1];
    assert.strictEqual(dl.children[0].textContent, "REF");
    assert.strictEqual(dl.children[1].children[0].href, "/denote/n/42");
    const pre = out.children[1].children[1];
    assert.strictEqual(pre.children[1].href, "https://example.com");
  });
});
