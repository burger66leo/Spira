import assert from "node:assert/strict";
import { chmod, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import {
  cliRunner,
  parseSnapshot,
  readProfiles,
  setProfileEnabled,
  SpiraError,
} from "../src/spira-client";

function snapshot(revision = "r1") {
  return {
    ok: true,
    revision,
    configuration: {
      schemaVersion: 8,
      actions: [{ privatePayload: "DO-NOT-DISPLAY" }],
      profiles: [
        {
          id: "default",
          identity: { allApplications: {} },
          isEnabled: true,
          isDialEnabled: true,
          gestureBindings: [],
        },
        {
          id: "editor",
          identity: { application: { bundleIdentifier: "com.example.Editor" } },
          isEnabled: false,
          isDialEnabled: false,
          gestureBindings: [],
        },
      ],
    },
  };
}
const hasCode = (code: string) => (error: unknown) =>
  error instanceof SpiraError && error.code === code;

test("summaries expose identity and enablement, never action payloads", () => {
  const value = parseSnapshot(snapshot());
  assert.equal(value.profiles[0].title, "All Applications");
  assert.equal(value.profiles[1].title, "com.example.Editor");
  assert.ok(!JSON.stringify(value.profiles).includes("DO-NOT-DISPLAY"));
});
test("reject malformed profiles and revision; permit native legacy dial default", () => {
  for (const value of [
    { ok: true },
    { ...snapshot(), revision: "" },
    {
      ...snapshot(),
      configuration: { profiles: [{ id: "x", isEnabled: "yes" }] },
    },
  ]) {
    assert.throws(() => parseSnapshot(value), hasCode("invalid_response"));
  }
  assert.equal(
    parseSnapshot({
      ok: true,
      revision: "r1",
      configuration: { profiles: [{ id: "x", isEnabled: true }] },
    }).profiles[0].isDialEnabled,
    true,
  );
});
test("unavailable diagnostics use safe instructions without echoing payload", async () => {
  await assert.rejects(
    readProfiles(async () => ({
      ok: false,
      diagnostics: [
        {
          code: "app_unavailable",
          message: "secret action",
          path: "private path",
        },
      ],
    })),
    (error: unknown) => {
      assert.ok(error instanceof SpiraError);
      assert.equal(error.code, "app_unavailable");
      assert.ok(!error.message.includes("secret"));
      return true;
    },
  );
});
for (const field of ["isEnabled", "isDialEnabled"] as const) {
  test(`${field} preserves all other payloads and applies original revision`, async () => {
    let file = "";
    const calls: string[][] = [];
    await setProfileEnabled(
      async (args) => {
        calls.push(args);
        if (args[1] === "read") return snapshot();
        file = args[2];
        const candidate = JSON.parse(await readFile(file, "utf8"));
        const expected = snapshot().configuration;
        expected.profiles[1][field] = true;
        assert.deepEqual(candidate, expected);
        if (args[1] === "diff")
          return {
            ok: true,
            revision: "r1",
            changedPaths: [`/profiles/1/${field}`],
          };
        assert.deepEqual(args.slice(3), [
          "--expected-revision",
          "r1",
          "--json",
        ]);
        return { ok: true, revision: "r2" };
      },
      "editor",
      field,
      true,
    );
    assert.deepEqual(
      calls.map((call) => call[1]),
      ["read", "diff", "apply"],
    );
    await assert.rejects(readFile(file));
  });
}
test("intervening revision change aborts before apply and cleans temporary candidate", async () => {
  let file = "";
  let applied = false;
  await assert.rejects(
    setProfileEnabled(
      async (args) => {
        if (args[1] === "read") return snapshot();
        file = args[2];
        if (args[1] === "apply") applied = true;
        return {
          ok: true,
          revision: "r2",
          changedPaths: ["/profiles/1/isEnabled"],
        };
      },
      "editor",
      "isEnabled",
      true,
    ),
    hasCode("stale_revision"),
  );
  assert.equal(applied, false);
  await assert.rejects(readFile(file));
});
test("apply conflict is reported without retry; candidate is removed", async () => {
  let applies = 0;
  let file = "";
  await assert.rejects(
    setProfileEnabled(
      async (args) => {
        if (args[1] === "read") return snapshot();
        file = args[2];
        if (args[1] === "diff")
          return {
            ok: true,
            revision: "r1",
            changedPaths: ["/profiles/1/isEnabled"],
          };
        applies++;
        return { ok: false, diagnostics: [{ code: "stale_revision" }] };
      },
      "editor",
      "isEnabled",
      true,
    ),
    hasCode("stale_revision"),
  );
  assert.equal(applies, 1);
  await assert.rejects(readFile(file));
});
test("unrelated diff aborts before apply", async () => {
  await assert.rejects(
    setProfileEnabled(
      async (args) =>
        args[1] === "read"
          ? snapshot()
          : {
              ok: true,
              revision: "r1",
              changedPaths: ["/profiles/1/isEnabled", "/actions/0"],
            },
      "editor",
      "isEnabled",
      true,
    ),
    hasCode("unexpected_diff"),
  );
});
test("missing profile rejected; already-desired setting is a no-op", async () => {
  await assert.rejects(
    setProfileEnabled(async () => snapshot(), "gone", "isEnabled", true),
    hasCode("profile_missing"),
  );
  let calls = 0;
  await setProfileEnabled(
    async () => {
      calls++;
      return snapshot();
    },
    "default",
    "isEnabled",
    true,
  );
  assert.equal(calls, 1);
});
test("runner handles missing binary and rejects relative path", async () => {
  assert.throws(() => cliRunner("spira"), hasCode("cli_path_invalid"));
  await assert.rejects(
    cliRunner("/nonexistent/spira")(["config", "read", "--json"]),
    hasCode("cli_missing"),
  );
});
test("process runner preserves literal args, structured nonzero errors and hides stderr", async () => {
  const root = await mkdtemp(join(tmpdir(), "spira-runner-test-"));
  const file = join(root, "fixture cli");
  try {
    await writeFile(
      file,
      `#!${process.execPath}\nconst args = process.argv.slice(2);\nif (args[0] === "fail") { console.error("secret stderr"); console.log(JSON.stringify({ok:false, diagnostics:[{code:"app_unavailable",message:"secret"}]})); process.exit(1); }\nif (args[0] === "malformed") { console.error("secret stderr"); console.log("oops"); process.exit(1); }\nconsole.log(JSON.stringify({ok:true,args}));\n`,
    );
    await chmod(file, 0o700);
    assert.deepEqual(
      await cliRunner(file)(["$(echo dangerous)", "a;b", "with spaces"]),
      { ok: true, args: ["$(echo dangerous)", "a;b", "with spaces"] },
    );
    await assert.rejects(cliRunner(file)(["fail"]), hasCode("app_unavailable"));
    await assert.rejects(
      cliRunner(file)(["malformed"]),
      hasCode("cli_process_failed"),
    );
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test("oversized process output is bounded and does not leak payloads", async () => {
  const root = await mkdtemp(join(tmpdir(), "spira-output-test-"));
  const file = join(root, "fixture");
  try {
    await writeFile(
      file,
      `#!${process.execPath}\nprocess.stdout.write("sensitive".repeat(500000));\n`,
    );
    await chmod(file, 0o700);
    await assert.rejects(cliRunner(file)([]), (error: unknown) => {
      assert.ok(error instanceof SpiraError);
      assert.equal(error.code, "cli_process_failed");
      assert.ok(!error.message.includes("sensitive"));
      return true;
    });
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
