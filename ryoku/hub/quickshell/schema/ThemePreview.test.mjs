import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import vm from "node:vm";

const source = (await readFile(new URL("./ThemePreview.js", import.meta.url), "utf8"))
    .replace(/^\.pragma library\s*/, "");
const preview = {};
vm.runInNewContext(`${source}\nthis.readableInk = readableInk;`, preview);

test("repairs white text on a white preview surface", () => {
    assert.equal(preview.readableInk("#ffffff", "#ffffff"), "#111111");
});

test("repairs dark text on a dark preview surface", () => {
    assert.equal(preview.readableInk("#111111", "#222222"), "#ffffff");
});

test("keeps Dracula's readable light foreground on its dark surface", () => {
    assert.equal(preview.readableInk("#282A36", "#F8F8F2"), "#F8F8F2");
});

test("uses a fallback when the preview has no valid foreground", () => {
    assert.equal(preview.readableInk("#282A36", "", "#abcdef"), "#abcdef");
});
