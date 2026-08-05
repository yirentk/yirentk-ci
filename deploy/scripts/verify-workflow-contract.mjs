#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const requiredContracts = [
  ["deploy-2x-test-from-private", "dedicated event type is required"],
  [
    "deploy/scripts/verify-source-contract.sh",
    "source payload contract gate is required",
  ],
  ["refs/heads/develop/2.x", "develop/2.x source ref is required"],
  [
    "git merge-base --is-ancestor",
    "develop/2.x ancestry verification is required",
  ],
  [
    "2.0.0-dev.N or 2.0.0-rc.N",
    "2.0 dev/RC version verification is required",
  ],
  [
    "YIRENTK_SERVER_HOST must equal 18.141.191.80",
    "fixed test host verification is required",
  ],
  [
    "YIRENTK_SERVER_USER must equal ubuntu",
    "fixed test user verification is required",
  ],
  [
    "YIRENTK_HOST_PORT must equal 29011",
    "fixed test port verification is required",
  ],
  [
    "--build-arg GOPROXY=https://proxy.golang.org,direct",
    "GitHub-runner Go module proxy override is required",
  ],
  [
    "CONFIGURED_SERVER_HOST: ${{ vars.YIRENTK_SERVER_HOST }}",
    "server host variable must be isolated as validation data",
  ],
  [
    "CONFIGURED_SERVER_USER: ${{ vars.YIRENTK_SERVER_USER }}",
    "server user variable must be isolated as validation data",
  ],
  [
    "CONFIGURED_HOST_PORT: ${{ vars.YIRENTK_HOST_PORT }}",
    "server port variable must be isolated as validation data",
  ],
  [
    "https://yirentk.askuy.com/api/healthz",
    "fixed test health endpoint is required",
  ],
  ["continue-on-error: false", "health check must be blocking"],
];

const forbiddenContracts = [
  "11tk.papain.net",
  "121.37.40.8",
  "deploy-bluegreen",
  "windows",
];

export function validateWorkflowSource(source) {
  if (/workflow_dispatch:/.test(source)) {
    throw new Error("receiver workflow must not expose workflow_dispatch");
  }

  for (const [literal, message] of requiredContracts) {
    if (!source.includes(literal)) {
      throw new Error(message);
    }
  }

  for (const name of [
    "YIRENTK_SERVER_HOST",
    "YIRENTK_SERVER_USER",
    "YIRENTK_HOST_PORT",
  ]) {
    const expression = `\${{ vars.${name} }}`;
    if (source.split(expression).length - 1 !== 1) {
      throw new Error(`${name} must only be read into validation environment data`);
    }
  }

  const normalized = source.toLowerCase();
  for (const forbidden of forbiddenContracts) {
    if (normalized.includes(forbidden.toLowerCase())) {
      throw new Error(`receiver workflow contains forbidden target: ${forbidden}`);
    }
  }
}

const scriptPath = fileURLToPath(import.meta.url);
if (process.argv[1] && path.resolve(process.argv[1]) === scriptPath) {
  const repoRoot = path.resolve(path.dirname(scriptPath), "../..");
  const workflowPath = path.join(
    repoRoot,
    ".github/workflows/build-deploy.yml",
  );
  validateWorkflowSource(fs.readFileSync(workflowPath, "utf8"));
  console.log("receiver workflow contract passed");
}
