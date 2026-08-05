import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

import { validateWorkflowSource } from "../scripts/verify-workflow-contract.mjs";

const testDir = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(testDir, "../..");
const workflowPath = path.join(repoRoot, ".github/workflows/build-deploy.yml");
const workflowSource = fs.readFileSync(workflowPath, "utf8");

test("receiver workflow satisfies the fixed test deployment contract", () => {
  assert.doesNotThrow(() => validateWorkflowSource(workflowSource));
});

test("receiver workflow has no workflow_dispatch trigger", () => {
  assert.doesNotMatch(workflowSource, /workflow_dispatch:/);
});

test("receiver workflow requires the dedicated event type", () => {
  assert.throws(
    () =>
      validateWorkflowSource(
        workflowSource.replace(
          "deploy-2x-test-from-private",
          "deploy-from-private",
        ),
      ),
    /dedicated event/i,
  );
});

test("receiver workflow verifies develop ancestry", () => {
  assert.throws(
    () =>
      validateWorkflowSource(
        workflowSource.replace("git merge-base --is-ancestor", "echo skipped"),
      ),
    /develop\/2\.x/i,
  );
});

test("receiver workflow does not continue after external health failure", () => {
  assert.throws(
    () =>
      validateWorkflowSource(
        workflowSource.replace(
          "continue-on-error: false",
          "continue-on-error: true",
        ),
      ),
    /health/i,
  );
});

test("image builds use the GitHub-runner Go module proxy", () => {
  assert.match(
    workflowSource,
    /--build-arg GOPROXY=https:\/\/proxy\.golang\.org,direct/,
  );
});

test("workflow validation rejects removal of the Go module proxy override", () => {
  assert.throws(
    () =>
      validateWorkflowSource(
        workflowSource.replace(
          "--build-arg GOPROXY=https://proxy.golang.org,direct",
          "--no-cache",
        ),
      ),
    /Go module proxy/i,
  );
});

test("server target variables are read once and never interpolated into run scripts", () => {
  for (const name of [
    "YIRENTK_SERVER_HOST",
    "YIRENTK_SERVER_USER",
    "YIRENTK_HOST_PORT",
  ]) {
    const expression = `\${{ vars.${name} }}`;
    assert.equal(
      workflowSource.split(expression).length - 1,
      1,
      `${name} must be read exactly once into a validation environment variable`,
    );
  }
});
