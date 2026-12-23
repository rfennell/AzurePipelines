import { expect } from "chai";
import { execFileSync } from "child_process";
import * as fse from "fs-extra";
import "mocha";
import * as os from "os";
import * as path from "path";
import { pathToFileURL } from "url";
import { CloneWikiRepo } from "../src/GitWikiFunctions";

describe("Clone wiki repository", () => {
  it("replaces an existing folder with a clone", async () => {
    const root = fse.mkdtempSync(path.join(os.tmpdir(), "wiki-pdf-test-"));
    const source = path.join(root, "source.git");
    const target = path.join(root, "target");
    try {
      execFileSync("git", ["init", "--bare", source]);
      fse.ensureDirSync(target);
      fse.writeFileSync(path.join(target, "old-file"), "old");
      const repo = pathToFileURL(source).href.substring("file://".length);
      let cloneError;
      await CloneWikiRepo("file", repo, target, null, null, () => {}, (error) => {
        cloneError = error;
      }, false, "");
      expect(cloneError).to.equal(undefined);
      expect(fse.existsSync(path.join(target, "old-file"))).to.equal(false);
      expect(fse.existsSync(path.join(target, ".git"))).to.equal(true);
    } finally {
      fse.removeSync(root);
    }
  });
});
