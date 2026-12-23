import "jest";
import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import { UpdateGitWikiFile } from "../src/GitWikiFuntions";

const mockClone = jest.fn();
jest.mock("simple-git", () => ({ __esModule: true, default: () => ({ clone: mockClone }) }));

describe("wiki clone arguments", () => {
  const tempdir = fs.mkdtempSync(path.join(os.tmpdir(), "wiki-file-clone-"));
  const localpath = path.join(tempdir, "clone");
  const logInfo = jest.fn();
  const logError = jest.fn();

  afterAll(() => fs.rmSync(tempdir, { recursive: true, force: true }));

  beforeEach(() => {
    mockClone.mockReset();
    mockClone.mockRejectedValue(new Error("stop after clone"));
    logInfo.mockReset();
    logError.mockReset();
  });

  it.each([
    [true, "", "https://server/repo", ["-c", "http.extraheader=AUTHORIZATION: " + "bearer" + " sample token"]],
    [true, "schannel", "https://server/repo", ["-c", "http.extraheader=AUTHORIZATION: " + "bearer" + " sample token", "-c", "http.sslbackend=schannel"]],
    [false, "schannel", "https://user:sample token@server/repo", []],
  ])("passes clone arguments with header=%s and ssl=%s", async (inject, ssl, remote, options) => {
    await UpdateGitWikiFile(
      "https", "server/repo", localpath, "user", "sample token", "name", "email",
      "page.md", "message", "content", logInfo, logError, true, false, false, "",
      inject, ssl, "", 0, false, false, false, false, false, false, "", false, "",
    );

    expect(mockClone).toHaveBeenCalledWith(remote, localpath, options);
    if (inject) {
      expect(JSON.stringify(logInfo.mock.calls)).not.toContain("sample token");
    }
  });
});
